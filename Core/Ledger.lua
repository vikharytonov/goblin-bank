local _, NS = ...

local Ledger = {}
NS.Ledger = Ledger

local CATEGORIES = NS.CATEGORIES
local DIRECTIONS = NS.DIRECTIONS

local function assertRealmDB(realmDB)
  if type(realmDB) ~= "table" then
    error("realmDB must be a table", 3)
  end
  if type(realmDB.ledger) ~= "table" then
    realmDB.ledger = {}
  end
  if type(realmDB.nextId) ~= "number" then
    local maxId = 0
    for i = 1, #realmDB.ledger do
      local entry = realmDB.ledger[i]
      if type(entry) == "table" and type(entry.id) == "number" and entry.id > maxId then
        maxId = entry.id
      end
    end
    realmDB.nextId = maxId
  end
end

local function assertCharName(charName)
  if type(charName) ~= "string" or charName == "" then
    error("charName must be a non-empty string", 3)
  end
end

local function assertTimestamp(nowTs)
  if type(nowTs) ~= "number" or nowTs ~= nowTs or nowTs == math.huge or nowTs == -math.huge then
    error("nowTs must be a finite number", 3)
  end
end

local function assertCopper(value, name)
  if NS.Money and NS.Money.Add then
    return NS.Money.Add(value, 0)
  end
  if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
    error((name or "amount") .. " must be a finite integer copper amount", 3)
  end
  if math.floor(value) ~= value then
    error((name or "amount") .. " must be a finite integer copper amount", 3)
  end
  return value == 0 and 0 or value
end

local function normalizeCounterparty(value, name)
  if value == nil or value == "" then
    return nil
  end
  if type(value) ~= "string" then
    error(name .. " must be a string or nil", 3)
  end
  return value
end

local function normalizeName(name)
  if type(name) ~= "string" or name == "" then
    return nil
  end
  local base = string.match(name, "^([^%-]+)") or name
  local trimmed = string.match(base, "^%s*(.-)%s*$") or base
  if trimmed == "" then
    return nil
  end
  return string.lower(trimmed)
end

local function isCategoryValidForDelta(cat, amount)
  local meta = NS.GetCategoryMeta and NS.GetCategoryMeta(cat) or nil
  if not meta then
    return false
  end
  if amount > 0 then
    return meta.direction == DIRECTIONS.INCOME or cat == CATEGORIES.TRANSFER_IN
  end
  return meta.direction == DIRECTIONS.EXPENSE or cat == CATEGORIES.TRANSFER_OUT
end

local function resolveCategory(delta, context)
  local cat = type(context) == "table" and context.cat or nil
  if isCategoryValidForDelta(cat, delta) then
    return cat
  end
  return delta > 0 and CATEGORIES.OTHER_IN or CATEGORIES.OTHER_OUT
end

function Ledger.IsKnownAlt(realmDB, charName, counterparty)
  if type(realmDB) ~= "table" or type(realmDB.characters) ~= "table" then
    return false
  end
  local targetNorm = normalizeName(counterparty)
  if not targetNorm then
    return false
  end
  local selfNorm = normalizeName(charName)
  if selfNorm and targetNorm == selfNorm then
    return false
  end
  for existingName in pairs(realmDB.characters) do
    if normalizeName(existingName) == targetNorm then
      return true
    end
  end
  return false
end

function Ledger.Record(realmDB, entry)
  assertRealmDB(realmDB)
  if type(entry) ~= "table" then
    error("entry must be a table", 2)
  end
  assertCharName(entry.char)
  assertTimestamp(entry.ts)
  local amount = assertCopper(entry.amount, "amount")
  if amount == 0 then
    error("amount must be non-zero copper", 2)
  end
  if not isCategoryValidForDelta(entry.cat, amount) then
    error("entry.cat is invalid or mismatches amount sign", 2)
  end

  local id = realmDB.nextId + 1
  realmDB.nextId = id
  entry.id = id
  entry.amount = amount
  realmDB.ledger[#realmDB.ledger + 1] = entry
  return entry
end

function Ledger.RecordDelta(realmDB, charName, delta, context, nowTs)
  assertRealmDB(realmDB)
  assertCharName(charName)
  assertTimestamp(nowTs)
  local amount = assertCopper(delta, "delta")
  if amount == 0 then
    return nil
  end

  local ctx = type(context) == "table" and context or {}
  local entry = {
    ts = nowTs,
    char = charName,
    amount = amount,
    cat = resolveCategory(amount, ctx),
    source = ctx.source,
    itemID = ctx.itemID,
    itemName = ctx.itemName,
    qty = ctx.qty,
    unitPrice = ctx.unitPrice,
    quality = ctx.quality,
    counterparty = ctx.counterparty,
    questID = ctx.questID,
    ahCut = ctx.ahCut,
    ahDeposit = ctx.ahDeposit,
    note = ctx.note,
  }
  return Ledger.Record(realmDB, entry)
end

function Ledger.RecordMailSend(realmDB, charName, recipient, attachedGold, postage, nowTs)
  assertRealmDB(realmDB)
  assertCharName(charName)
  assertTimestamp(nowTs)
  local target = normalizeCounterparty(recipient, "recipient")

  local goldAmt = assertCopper(attachedGold == nil and 0 or attachedGold, "attachedGold")
  local postageAmt = assertCopper(postage == nil and 0 or postage, "postage")
  if goldAmt < 0 or postageAmt < 0 then
    error("attachedGold and postage must be non-negative copper amounts", 2)
  end

  local entries = {}
  local isAlt = Ledger.IsKnownAlt(realmDB, charName, target)

  if goldAmt > 0 then
    entries[#entries + 1] = Ledger.RecordDelta(realmDB, charName, -goldAmt, {
      cat = isAlt and CATEGORIES.TRANSFER_OUT or CATEGORIES.MAIL_OUT,
      source = "mail_send",
      counterparty = target,
    }, nowTs)
  end

  if postageAmt > 0 then
    entries[#entries + 1] = Ledger.RecordDelta(realmDB, charName, -postageAmt, {
      cat = CATEGORIES.MAIL_POSTAGE,
      source = "mail_postage",
      counterparty = target,
    }, nowTs)
  end

  return entries
end

function Ledger.RecordMailReceive(realmDB, charName, sender, amount, context, nowTs)
  assertRealmDB(realmDB)
  assertCharName(charName)
  assertTimestamp(nowTs)
  local source = normalizeCounterparty(sender, "sender")

  local amt = assertCopper(amount, "amount")
  if amt < 0 then
    error("amount must be a positive copper amount", 2)
  end
  if amt == 0 then
    return nil
  end

  local ctx = type(context) == "table" and context or {}
  local isAlt = Ledger.IsKnownAlt(realmDB, charName, source)
  local cat
  if isAlt then
    cat = CATEGORIES.TRANSFER_IN
  else
    local ctxMeta = NS.GetCategoryMeta and NS.GetCategoryMeta(ctx.cat) or nil
    if ctxMeta and ctxMeta.direction == DIRECTIONS.INCOME then
      cat = ctx.cat
    else
      cat = CATEGORIES.MAIL_IN
    end
  end

  return Ledger.RecordDelta(realmDB, charName, amt, {
    cat = cat,
    source = ctx.source or "mail_receive",
    itemID = ctx.itemID,
    itemName = ctx.itemName,
    qty = ctx.qty,
    unitPrice = ctx.unitPrice,
    quality = ctx.quality,
    counterparty = source or ctx.counterparty,
    ahCut = ctx.ahCut,
    ahDeposit = ctx.ahDeposit,
    note = ctx.note,
  }, nowTs)
end

function Ledger.SumDeltas(realmDB, charName)
  assertRealmDB(realmDB)
  local total = 0
  for i = 1, #realmDB.ledger do
    local entry = realmDB.ledger[i]
    if charName == nil or entry.char == charName then
      total = NS.Money.Add(total, entry.amount)
    end
  end
  return total
end

local DEFAULT_CATEGORY_DETAILS = {
  loot = { source = "loot", note = "Coin Loot" },
  quest = { source = "quest", note = "Quest Reward" },
  repair = { source = "repair_all", note = "Equipment Repair" },
  ah_deposit = { source = "ah_post", note = "AH Deposit" },
  mail_postage = { source = "mail_postage", note = "Mail Postage" },
  service = { source = "service", note = "NPC Service" },
  vendor_sell = { source = "vendor_sell", note = "Vendor Sale" },
  vendor_buy = { source = "vendor_buy", note = "Vendor Purchase" },
  ah_sale = { source = "ah_sale", note = "AH Sale" },
  ah_buy = { source = "ah_buy", note = "AH Purchase" },
  mail_in = { source = "mail_receive", note = "Mail Received" },
  mail_out = { source = "mail_send", note = "Mail Sent" },
  trade_in = { source = "trade", note = "Player Trade" },
  trade_out = { source = "trade", note = "Player Trade" },
}

local SERVICE_NOTE_HINTS = {
  taxi = "taxi",
  trainer = "trainer",
  respec = "respec",
  barber = "barber",
  transmog = "transmog",
}

local function hasPrimaryDetail(entry)
  return entry.itemID ~= nil
    or (type(entry.itemName) == "string" and entry.itemName ~= "")
    or (type(entry.counterparty) == "string" and entry.counterparty ~= "")
    or (type(entry.note) == "string" and entry.note ~= "")
end

function Ledger.NormalizeEntries(realmDB)
  assertRealmDB(realmDB)
  local updated = 0
  local ledger = realmDB.ledger
  for i = 1, #ledger do
    local entry = ledger[i]
    if type(entry) == "table" and type(entry.amount) == "number" then
      local changed = false
      if entry.cat == CATEGORIES.OTHER_OUT and entry.amount < 0 then
        local noteLower = type(entry.note) == "string" and string.lower(entry.note) or nil
        if noteLower and SERVICE_NOTE_HINTS[noteLower] then
          entry.cat = CATEGORIES.SERVICE
          entry.source = entry.source or SERVICE_NOTE_HINTS[noteLower]
          changed = true
        elseif entry.note == "COD" then
          entry.cat = CATEGORIES.MAIL_OUT
          entry.source = entry.source or "cod"
          changed = true
        end
      elseif entry.cat == CATEGORIES.OTHER_IN and entry.amount > 0 then
        if type(entry.questID) == "number" and entry.questID > 0 then
          entry.cat = CATEGORIES.QUEST
          entry.source = entry.source or "quest"
          changed = true
        elseif type(entry.note) == "string" and string.find(entry.note, "cut=", 1, true) then
          entry.cat = CATEGORIES.AH_SALE
          entry.source = entry.source or "ah_sale"
          changed = true
        end
      end

      local defaults = DEFAULT_CATEGORY_DETAILS[entry.cat]
      if defaults then
        if entry.source == nil then
          entry.source = defaults.source
          changed = true
        end
        if not hasPrimaryDetail(entry) then
          entry.note = defaults.note
          changed = true
        end
      end

      if changed then
        updated = updated + 1
      end
    end
  end
  return updated
end
