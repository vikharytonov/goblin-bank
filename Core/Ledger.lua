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
  return string.lower(base)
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
    itemID = ctx.itemID,
    itemName = ctx.itemName,
    qty = ctx.qty,
    counterparty = ctx.counterparty,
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
      counterparty = target,
    }, nowTs)
  end

  if postageAmt > 0 then
    entries[#entries + 1] = Ledger.RecordDelta(realmDB, charName, -postageAmt, {
      cat = CATEGORIES.MAIL_POSTAGE,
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
    itemID = ctx.itemID,
    itemName = ctx.itemName,
    qty = ctx.qty,
    counterparty = source or ctx.counterparty,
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
