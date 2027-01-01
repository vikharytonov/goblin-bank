local _, NS = ...

local MoneyCollector = {}
NS.MoneyCollector = MoneyCollector

local CATEGORIES = NS.CATEGORIES
local PENDING_TTL_SECONDS = 10
local MAX_12_ITEM_POSTAGE = 390

local function isSecret(api, value)
  return type(api) == "table" and type(api.issecretvalue) == "function" and api.issecretvalue(value) == true
end

local function safeString(api, value)
  if isSecret(api, value) or type(value) ~= "string" or value == "" then
    return nil
  end
  return value
end

local function safeNumber(api, value)
  if isSecret(api, value) or type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
    return nil
  end
  return value
end

local function safeBool(api, value)
  if isSecret(api, value) then
    return false
  end
  return value == true
end

local function parseItemID(api, itemLink)
  if isSecret(api, itemLink) or type(itemLink) ~= "string" then
    return nil
  end
  if type(api.GetItemInfoInstant) == "function" then
    local id = safeNumber(api, api.GetItemInfoInstant(itemLink))
    if id and id > 0 then
      return id
    end
  end
  local idStr = string.match(itemLink, "item:(%d+)")
  return idStr and tonumber(idStr) or nil
end

local function nonNegativeInt(value, api)
  local num = safeNumber(api, value)
  if not num or num < 0 then
    return 0
  end
  return math.floor(num)
end

local function isFreshPending(pending, nowTs)
  return type(pending) == "table" and (nowTs - (pending.ts or 0)) <= PENDING_TTL_SECONDS
end

local function parseItemNameFromLink(api, itemLink)
  if isSecret(api, itemLink) or type(itemLink) ~= "string" then
    return nil
  end
  return string.match(itemLink, "%[([^%]]+)%]")
end

local function computeUnitPrice(amount, qty)
  if type(amount) ~= "number" or type(qty) ~= "number" or qty <= 0 then
    return nil
  end
  return math.floor(math.abs(amount) / qty)
end

local function buildInvoiceNote(deposit, consignment)
  local parts = {}
  if type(consignment) == "number" and consignment > 0 then
    parts[#parts + 1] = "cut=" .. tostring(consignment)
  end
  if type(deposit) == "number" and deposit > 0 then
    parts[#parts + 1] = "deposit=" .. tostring(deposit)
  end
  if #parts == 0 then
    return nil
  end
  return table.concat(parts, ", ")
end

function MoneyCollector.New(bus, api, dbGetter)
  if type(bus) ~= "table" then
    error("bus must be a table", 2)
  end
  if type(api) ~= "table" then
    error("api must be a table", 2)
  end

  local collector = {
    _bus = bus,
    _api = api,
    _dbGetter = dbGetter,
    _db = nil,
    _realmDB = nil,
    _charName = nil,
    _lastMoney = nil,
    _initialized = false,
    _isFallbackRealm = false,
    _isFallbackFaction = false,
    _inMerchant = false,
    _inMail = false,
    _inBank = false,
    _inAuctionHouse = false,
    _inTrade = false,
    _inLoot = false,
    _inQuest = false,
    _inService = nil,
    _tradeTarget = nil,
    _tradeAccepted = false,
    _tradeCancelled = false,
    _tradePlayerMoney = 0,
    _tradeTargetMoney = 0,
    _cachedSendMailMoney = 0,
    _lastAHItemID = nil,
    _lastAHQty = nil,
    _auctionIDToItem = {},
    _lastLootTs = nil,
    _lootClosedTs = nil,
    _unmatchedLootCount = 0,
    _lastQuestTitle = nil,
    _lastQuestID = nil,
    _merchantJunkSnapshot = nil,
    _pendingQueue = {},
  }

  local function getNow()
    return type(api.time) == "function" and api.time() or 0
  end

  local function resolveDB()
    if type(collector._dbGetter) == "function" then
      return collector._dbGetter()
    end
    GoblinBankDB = NS.Storage.Init(GoblinBankDB)
    return GoblinBankDB
  end

  local function prunePendingQueue(nowTs)
    local q = collector._pendingQueue
    local writeIdx = 1
    for i = 1, #q do
      if isFreshPending(q[i], nowTs) then
        q[writeIdx] = q[i]
        writeIdx = writeIdx + 1
      end
    end
    for i = writeIdx, #q do
      q[i] = nil
    end
  end

  local function setPending(kind, data)
    local nowTs = getNow()
    prunePendingQueue(nowTs)
    local entry = type(data) == "table" and data or {}
    entry.kind = kind
    entry.ts = nowTs
    local q = collector._pendingQueue
    q[#q + 1] = entry
  end

  local function removeLastPendingKind(kind)
    local q = collector._pendingQueue
    for i = #q, 1, -1 do
      if q[i].kind == kind then
        table.remove(q, i)
        return
      end
    end
  end

  local function isSecretValue(value)
    return type(api.issecretvalue) == "function" and api.issecretvalue(value) == true
  end

  local function getNpcName()
    if type(api.UnitName) ~= "function" then
      return nil
    end
    local first, second = api.UnitName("npc")
    if isSecretValue(first) or type(first) ~= "string" or first == "" then
      return nil
    end
    if isSecretValue(second) then
      second = nil
    end
    local liveRealm = type(api.GetRealmName) == "function" and api.GetRealmName() or nil
    local realmName = (not isSecretValue(liveRealm) and type(liveRealm) == "string" and liveRealm ~= "")
      and liveRealm or nil
    if NS.CombineUnitName then
      return NS.CombineUnitName(first, second, realmName)
    end
    return first
  end

  local function resetTradeState()
    collector._inTrade = false
    collector._tradeTarget = nil
    collector._tradeAccepted = false
    collector._tradeCancelled = false
    collector._tradePlayerMoney = 0
    collector._tradeTargetMoney = 0
  end

  local function clearLootGrace()
    collector._lootClosedTs = nil
    collector._unmatchedLootCount = 0
  end

  local function resetFrameFlags()
    collector._inMerchant = false
    collector._inMail = false
    collector._inBank = false
    collector._inAuctionHouse = false
    collector._inLoot = false
    collector._inQuest = false
    collector._inService = nil
    collector._merchantJunkSnapshot = nil
    collector._lastQuestTitle = nil
    collector._lastQuestID = nil
    clearLootGrace()
    resetTradeState()
  end

  local function ensureInitialized()
    local liveRealm = type(api.GetRealmName) == "function" and safeString(api, api.GetRealmName()) or nil
    local hasLiveRealm = liveRealm ~= nil
    local liveFaction = type(api.UnitFactionGroup) == "function"
      and safeString(api, api.UnitFactionGroup("player"))
      or nil
    local hasLiveFaction = liveFaction ~= nil

    if collector._initialized then
      local realmImproved = collector._isFallbackRealm and hasLiveRealm
      local factionImproved = collector._isFallbackFaction and hasLiveFaction
      if not realmImproved and not factionImproved then
        return true
      end
    end

    local rawDB = resolveDB()
    local db = NS.Storage.Init(rawDB)
    local realm = hasLiveRealm and liveRealm or "UnknownRealm"
    local faction = hasLiveFaction and liveFaction or "Neutral"
    local charName = nil
    if type(api.UnitName) == "function" then
      local first, second = api.UnitName("player")
      charName = NS.CombineUnitName(first, second, hasLiveRealm and liveRealm or nil, api.issecretvalue)
    end
    if type(charName) ~= "string" or charName == "" then
      return false
    end

    local classToken = "UNKNOWN"
    if type(api.UnitClass) == "function" then
      local localizedClass, englishClass = api.UnitClass("player")
      classToken = safeString(api, englishClass) or safeString(api, localizedClass) or "UNKNOWN"
    end

    local nowTs = getNow()
    local realmDB = NS.Storage.GetRealmDB(db, realm, faction)
    local charDB = NS.Storage.EnsureCharacter(realmDB, charName, classToken, nowTs)
    local currentMoney = type(api.GetMoney) == "function" and nonNegativeInt(api.GetMoney(), api) or 0
    charDB.money = currentMoney

    if NS.Ledger and NS.Ledger.NormalizeEntries then
      NS.Ledger.NormalizeEntries(realmDB)
    end

    if NS.Rollup then
      local retentionDays = db.settings and db.settings.retentionDays or 0
      NS.Rollup.Prune(realmDB, retentionDays, nowTs)
      NS.Rollup.SnapshotDay(realmDB, nowTs)
    end

    collector._db = db
    collector._realmDB = realmDB
    collector._charName = charName
    collector._lastMoney = currentMoney
    collector._isFallbackRealm = not hasLiveRealm
    collector._isFallbackFaction = not hasLiveFaction
    collector._initialized = true
    return true
  end

  local function recordPendingSendMail(delta, pending, nowTs)
    local absDelta = math.abs(delta)
    local attached = nonNegativeInt(pending.attachedGold)
    local postage = nonNegativeInt(pending.postage)

    if attached + postage == absDelta then
      NS.Ledger.RecordMailSend(collector._realmDB, collector._charName, pending.recipient, attached, postage, nowTs)
      return
    end

    -- If GetSendMailMoney() already cleared before the post-hook, recover attached gold above postage.
    if attached == 0 and absDelta > MAX_12_ITEM_POSTAGE and postage <= absDelta then
      local inferredGold = absDelta - postage
      NS.Ledger.RecordMailSend(collector._realmDB, collector._charName, pending.recipient, inferredGold, postage, nowTs)
      return
    end

    local recordedAttached = math.min(attached, absDelta)
    local recordedPostage = math.min(postage, absDelta - recordedAttached)
    if recordedAttached > 0 or recordedPostage > 0 then
      NS.Ledger.RecordMailSend(
        collector._realmDB,
        collector._charName,
        pending.recipient,
        recordedAttached,
        recordedPostage,
        nowTs
      )
    end

    local remainder = absDelta - recordedAttached - recordedPostage
    if remainder > 0 then
      NS.Ledger.RecordDelta(collector._realmDB, collector._charName, -remainder, {
        cat = CATEGORIES.MAIL_POSTAGE,
        counterparty = pending.recipient,
      }, nowTs)
    end
  end

  local function resolveItemMeta(itemID, itemLink)
    local name, quality, vendorPrice = nil, nil, nil
    local safeID = safeNumber(api, itemID)
    local safeLink = safeString(api, itemLink)
    local query = (safeID and safeID > 0) and safeID or safeLink
    if query ~= nil then
      if type(api.GetItemInfo) == "function" then
        local n, _, q, _, _, _, _, _, _, _, sell = api.GetItemInfo(query)
        name = safeString(api, n)
        quality = safeNumber(api, q)
        local sellNum = safeNumber(api, sell)
        if sellNum and sellNum > 0 then
          vendorPrice = math.floor(sellNum)
        end
      end
      local cItem = api.C_Item or (type(api._env) == "table" and api._env.C_Item or nil)
      if type(cItem) == "table" then
        if (name == nil or quality == nil or vendorPrice == nil) and type(cItem.GetItemInfo) == "function" then
          local n, _, q, _, _, _, _, _, _, _, sell = cItem.GetItemInfo(query)
          if name == nil then
            name = safeString(api, n)
          end
          if quality == nil then
            quality = safeNumber(api, q)
          end
          local sellNum = safeNumber(api, sell)
          if vendorPrice == nil and sellNum and sellNum > 0 then
            vendorPrice = math.floor(sellNum)
          end
        end
        if name == nil and safeID and safeID > 0 and type(cItem.GetItemNameByID) == "function" then
          name = safeString(api, cItem.GetItemNameByID(safeID))
        end
      end
      if name == nil and safeID and safeID > 0 then
        local ah = api.C_AuctionHouse or (type(api._env) == "table" and api._env.C_AuctionHouse or nil)
        if type(ah) == "table" and type(ah.GetItemKeyInfo) == "function" then
          local info = ah.GetItemKeyInfo({ itemID = safeID })
          if type(info) == "table" then
            name = safeString(api, info.itemName)
          end
        end
      end
    end
    if name == nil and safeLink then
      name = parseItemNameFromLink(api, safeLink)
    end
    return name, quality, vendorPrice
  end

  local function resolveItemName(itemID, itemLink)
    local name = resolveItemMeta(itemID, itemLink)
    return name
  end

  local function readContainerSlot(bagID, slot)
    local cCont = api.C_Container or (type(api._env) == "table" and api._env.C_Container or nil)
    if type(cCont) == "table" and type(cCont.GetContainerItemInfo) == "function" then
      local info = cCont.GetContainerItemInfo(bagID, slot)
      if type(info) ~= "table" then
        return nil
      end
      local link = safeString(api, info.hyperlink)
      local id = safeNumber(api, info.itemID) or parseItemID(api, link)
      if not id or id <= 0 then
        return nil
      end
      local stack = safeNumber(api, info.stackCount)
      local qty = (stack and stack > 0) and stack or 1
      return id, qty, link, safeBool(api, info.hasNoValue), safeNumber(api, info.quality)
    end
    if type(api.GetContainerItemInfo) == "function" then
      local _, itemCount, _, q, _, _, link, _, hasNoValue, id = api.GetContainerItemInfo(bagID, slot)
      local safeLink = safeString(api, link)
      local resolvedID = safeNumber(api, id) or parseItemID(api, safeLink)
      if not resolvedID or resolvedID <= 0 then
        return nil
      end
      local countNum = safeNumber(api, itemCount)
      local qty = (countNum and countNum > 0) and countNum or 1
      return resolvedID, qty, safeLink, safeBool(api, hasNoValue), safeNumber(api, q)
    end
    return nil
  end

  local function getBagSlotCount(bagID)
    local cCont = api.C_Container or (type(api._env) == "table" and api._env.C_Container or nil)
    if type(cCont) == "table" and type(cCont.GetContainerNumSlots) == "function" then
      return nonNegativeInt(cCont.GetContainerNumSlots(bagID), api)
    end
    if type(api.GetContainerNumSlots) == "function" then
      return nonNegativeInt(api.GetContainerNumSlots(bagID), api)
    end
    return 0
  end

  local function scanBagJunkItems()
    local items = {}
    local maxBag = type(api.NUM_BAG_SLOTS) == "number" and api.NUM_BAG_SLOTS or 4
    for bagID = 0, maxBag do
      local numSlots = getBagSlotCount(bagID)
      for slot = 1, numSlots do
        local itemID, qty, itemLink, hasNoValue, slotQuality = readContainerSlot(bagID, slot)
        if itemID and not hasNoValue then
          local name, infoQuality, vendorPrice = resolveItemMeta(itemID, itemLink)
          local quality = infoQuality ~= nil and infoQuality or slotQuality
          if quality == 0 and type(vendorPrice) == "number" and vendorPrice > 0 then
            items[#items + 1] = {
              itemID = itemID,
              itemName = name,
              qty = qty,
              unitPrice = vendorPrice,
              quality = 0,
              expectedCopper = vendorPrice * qty,
            }
          end
        end
      end
    end
    return items
  end

  local function resolveItemFromLocation(itemLocation)
    if type(itemLocation) ~= "table" then
      return nil, nil
    end
    local itemID = nil
    local itemLink = nil
    local cItem = api.C_Item or (type(api._env) == "table" and api._env.C_Item or nil)
    if type(cItem) == "table" and type(cItem.GetItemID) == "function" then
      local ok, id = pcall(cItem.GetItemID, itemLocation)
      if ok and type(id) == "number" and id > 0 then
        itemID = id
      end
    end
    if not itemID and type(itemLocation.itemID) == "number" and itemLocation.itemID > 0 then
      itemID = itemLocation.itemID
    end
    if not itemID and type(itemLocation.bagID) == "number" and type(itemLocation.slotIndex) == "number" then
      local slotID, _, slotLink = readContainerSlot(itemLocation.bagID, itemLocation.slotIndex)
      itemID = slotID
      itemLink = slotLink
    end
    return itemID, itemLink
  end

  local function classifyActiveContext(delta)
    if collector._inMerchant then
      local npc = getNpcName()
      if delta < 0 and type(api.InRepairMode) == "function" and api.InRepairMode() then
        return {
          cat = CATEGORIES.REPAIR,
          source = "repair_item",
          counterparty = npc,
          note = "Item Repair",
        }
      end
      return {
        cat = delta > 0 and CATEGORIES.VENDOR_SELL or CATEGORIES.VENDOR_BUY,
        source = delta > 0 and "vendor_sell" or "vendor_buy",
        counterparty = npc,
      }
    end
    if collector._inAuctionHouse then
      if delta < 0 and collector._lastAHItemID then
        local name, quality = resolveItemMeta(collector._lastAHItemID)
        local qty = collector._lastAHQty or 1
        return {
          cat = CATEGORIES.AH_BUY,
          source = "ah_buy",
          itemID = collector._lastAHItemID,
          itemName = name,
          qty = qty,
          unitPrice = computeUnitPrice(delta, qty),
          quality = quality,
        }
      end
      return {
        cat = delta > 0 and CATEGORIES.AH_SALE or CATEGORIES.AH_BUY,
        source = delta > 0 and "ah_sale" or "ah_buy",
      }
    end
    if collector._inTrade then
      return {
        cat = delta > 0 and CATEGORIES.TRADE_IN or CATEGORIES.TRADE_OUT,
        source = "trade",
        counterparty = collector._tradeTarget,
      }
    end
    if collector._inQuest and delta > 0 then
      return {
        cat = CATEGORIES.QUEST,
        source = "quest",
        questID = collector._lastQuestID,
        counterparty = getNpcName(),
        note = collector._lastQuestTitle,
      }
    end
    if collector._inLoot and delta > 0 then
      collector._lastLootTs = getNow()
      collector._unmatchedLootCount = collector._unmatchedLootCount + 1
      return { cat = CATEGORIES.LOOT, source = "loot", note = "Coin Loot" }
    end
    if collector._inService and delta < 0 then
      local svcNote = (NS.GetSourceLabel and NS.GetSourceLabel(collector._inService)) or collector._inService
      return {
        cat = CATEGORIES.SERVICE,
        source = collector._inService,
        counterparty = getNpcName(),
        note = svcNote,
      }
    end
    if collector._inBank and delta < 0 then
      return {
        cat = CATEGORIES.SERVICE,
        source = "bank_tab",
        counterparty = getNpcName(),
        note = "Bank Tab",
      }
    end
    if collector._inMail then
      return {
        cat = delta > 0 and CATEGORIES.MAIL_IN or CATEGORIES.MAIL_OUT,
        source = delta > 0 and "mail_receive" or "mail_send",
      }
    end
    if delta > 0 and collector._lootClosedTs and (getNow() - collector._lootClosedTs) <= 2 then
      collector._lootClosedTs = nil
      collector._lastLootTs = getNow()
      collector._unmatchedLootCount = collector._unmatchedLootCount + 1
      return { cat = CATEGORIES.LOOT, source = "loot", note = "Coin Loot" }
    end
    return nil
  end

  local function recordVendorEntry(item, copper, nowTs)
    NS.Ledger.RecordDelta(collector._realmDB, collector._charName, copper, {
      cat = CATEGORIES.VENDOR_SELL,
      source = item.source or "vendor_sell",
      itemID = item.itemID,
      itemName = item.itemName,
      qty = item.qty,
      unitPrice = item.unitPrice or computeUnitPrice(copper, item.qty),
      quality = item.quality,
      counterparty = item.counterparty or getNpcName(),
    }, nowTs)
  end

  local function reconcileVendorSellBatch(delta, nowTs)
    local q = collector._pendingQueue
    local idxs = {}
    for i = 1, #q do
      if q[i].kind == "vendor_sell" then
        idxs[#idxs + 1] = i
      end
    end
    if #idxs == 0 then
      return false
    end

    local head = q[idxs[1]]
    if head.expectedCopper == delta then
      table.remove(q, idxs[1])
      recordVendorEntry(head, delta, nowTs)
      return true
    end

    -- Exact prefix sum match (coalesced SellAllJunkItems or rapid UseContainerItem batch).
    local runningSum = 0
    for k = 1, #idxs do
      local exp = q[idxs[k]].expectedCopper or 0
      if exp <= 0 then
        break
      end
      runningSum = runningSum + exp
      if runningSum == delta then
        local batch = {}
        for j = k, 1, -1 do
          batch[j] = table.remove(q, idxs[j])
        end
        for j = 1, k do
          recordVendorEntry(batch[j], batch[j].expectedCopper, nowTs)
        end
        return true
      end
    end

    -- Exact single-item match anywhere in queued vendor sells (handles out-of-order responses).
    for k = 2, #idxs do
      if q[idxs[k]].expectedCopper == delta then
        local matched = table.remove(q, idxs[k])
        recordVendorEntry(matched, delta, nowTs)
        return true
      end
    end

    if #idxs == 1 then
      table.remove(q, idxs[1])
      recordVendorEntry(head, delta, nowTs)
      return true
    end

    -- Partial/extra delta reconciliation: allocate known items without exceeding delta, then reconcile remainder.
    local remaining = delta
    local consumed = {}
    local unpricedIdx = nil
    for k = 1, #idxs do
      local idx = idxs[k]
      local exp = q[idx].expectedCopper or 0
      if exp > 0 and exp <= remaining then
        consumed[#consumed + 1] = { idx = idx, item = q[idx], copper = exp }
        remaining = remaining - exp
      elseif exp <= 0 and not unpricedIdx then
        unpricedIdx = idx
      end
    end
    if remaining > 0 and unpricedIdx then
      consumed[#consumed + 1] = { idx = unpricedIdx, item = q[unpricedIdx], copper = remaining }
      remaining = 0
    end
    if #consumed > 0 then
      table.sort(consumed, function(a, b)
        return a.idx > b.idx
      end)
      for i = 1, #consumed do
        table.remove(q, consumed[i].idx)
      end
      for i = #consumed, 1, -1 do
        recordVendorEntry(consumed[i].item, consumed[i].copper, nowTs)
      end
      if remaining > 0 then
        NS.Ledger.RecordDelta(collector._realmDB, collector._charName, remaining, {
          cat = CATEGORIES.VENDOR_SELL,
          source = "vendor_sell",
          counterparty = getNpcName(),
        }, nowTs)
      end
      return true
    end

    return false
  end

  local function pendingMatchesDelta(pending, delta)
    if pending.kind == "send_mail" or pending.kind == "cod_pay" then
      return delta < 0
    end
    if pending.kind == "ah_sale_mail" or pending.kind == "mail_receive" then
      return delta > 0
    end
    if pending.kind == "trade_close" then
      return true
    end
    if pending.cat then
      return (delta > 0 and pending.expectPositive) or (delta < 0 and not pending.expectPositive)
    end
    return false
  end

  local function popMatchingPending(delta)
    local q = collector._pendingQueue
    for i = 1, #q do
      if pendingMatchesDelta(q[i], delta) then
        return table.remove(q, i)
      end
    end
    return nil
  end

  local function tryReclassifyRecentOther(expectedAmount, updates)
    local realmDB = collector._realmDB
    if type(realmDB) ~= "table" or type(realmDB.ledger) ~= "table" or #realmDB.ledger == 0 then
      return false
    end
    local nowTs = getNow()
    local ledger = realmDB.ledger
    for i = #ledger, math.max(1, #ledger - 3), -1 do
      local entry = ledger[i]
      if type(entry) == "table"
          and entry.char == collector._charName
          and entry.cat == CATEGORIES.OTHER_IN
          and (nowTs - (entry.ts or 0)) <= 2
          and (expectedAmount == nil or entry.amount == expectedAmount) then
        for k, v in pairs(updates) do
          entry[k] = v
        end
        bus:Fire("LEDGER_UPDATED", realmDB, collector._charName)
        return true
      end
    end
    return false
  end

  local function handleDelta(delta, nowTs)
    prunePendingQueue(nowTs)

    local firstMatch = nil
    local q = collector._pendingQueue
    for i = 1, #q do
      if pendingMatchesDelta(q[i], delta) then
        firstMatch = q[i]
        break
      end
    end

    if delta > 0 and firstMatch and firstMatch.kind == "vendor_sell" and reconcileVendorSellBatch(delta, nowTs) then
      return
    end

    local pending = popMatchingPending(delta)
    if pending then
      if pending.kind == "send_mail" then
        recordPendingSendMail(delta, pending, nowTs)
        return
      end
      if pending.kind == "ah_sale_mail" then
        pending.unitPrice = pending.unitPrice or computeUnitPrice(delta, pending.qty)
        NS.Ledger.RecordDelta(collector._realmDB, collector._charName, delta, pending, nowTs)
        return
      end
      if pending.kind == "mail_receive" then
        NS.Ledger.RecordMailReceive(collector._realmDB, collector._charName, pending.sender, delta, pending, nowTs)
        return
      end
      if pending.kind == "cod_pay" then
        NS.Ledger.RecordDelta(collector._realmDB, collector._charName, delta, {
          cat = CATEGORIES.MAIL_OUT,
          source = "cod",
          counterparty = pending.sender,
          itemID = pending.itemID,
          itemName = pending.itemName,
          qty = pending.qty,
          unitPrice = computeUnitPrice(delta, pending.qty),
          quality = pending.quality,
          note = "COD",
        }, nowTs)
        return
      end
      if pending.kind == "trade_close" then
        NS.Ledger.RecordDelta(collector._realmDB, collector._charName, delta, {
          cat = delta > 0 and CATEGORIES.TRADE_IN or CATEGORIES.TRADE_OUT,
          source = "trade",
          counterparty = pending.counterparty,
        }, nowTs)
        return
      end
      if pending.cat then
        if pending.unitPrice == nil and pending.cat ~= CATEGORIES.AH_DEPOSIT and pending.qty then
          pending.unitPrice = computeUnitPrice(delta, pending.qty)
        end
        NS.Ledger.RecordDelta(collector._realmDB, collector._charName, delta, pending, nowTs)
        return
      end
    end

    local ctx = classifyActiveContext(delta)
    NS.Ledger.RecordDelta(collector._realmDB, collector._charName, delta, ctx, nowTs)
  end

  local function onPlayerMoney()
    if not ensureInitialized() then
      return
    end
    local liveMoney = type(api.GetMoney) == "function" and safeNumber(api, api.GetMoney()) or nil
    if liveMoney == nil then
      return
    end
    local currentMoney = math.max(0, math.floor(liveMoney))
    local delta = currentMoney - (collector._lastMoney or currentMoney)
    collector._lastMoney = currentMoney

    local charDB = collector._realmDB.characters[collector._charName]
    if type(charDB) == "table" then
      charDB.money = currentMoney
    end

    if delta == 0 then
      return
    end

    local nowTs = getNow()
    handleDelta(delta, nowTs)

    if NS.Rollup then
      NS.Rollup.SnapshotDay(collector._realmDB, nowTs)
    end
    bus:Fire("LEDGER_UPDATED", collector._realmDB, collector._charName)
  end

  local function inspectInboxMoney(mailIndex)
    local sender, mailMoney
    if type(api.GetInboxHeaderInfo) == "function" then
      local _, _, mailSender, _, money = api.GetInboxHeaderInfo(mailIndex)
      sender = mailSender
      mailMoney = nonNegativeInt(money)
    end

    local invoiceType, itemName, playerName, deposit, consignment, count
    if type(api.GetInboxInvoiceInfo) == "function" then
      local invType, invItem, invPlayer, _, _, invDeposit, invCut, _, _, _, invCount =
        api.GetInboxInvoiceInfo(mailIndex)
      invoiceType = invType
      itemName = invItem
      playerName = invPlayer
      deposit = invDeposit
      consignment = invCut
      count = invCount
    end

    if invoiceType == "seller" then
      local ahCut = nonNegativeInt(consignment)
      local ahDeposit = nonNegativeInt(deposit)
      local itemID, quality = nil, nil
      if type(itemName) == "string" and itemName ~= "" and type(api.GetItemInfo) == "function" then
        local _, link, q = api.GetItemInfo(itemName)
        itemID = parseItemID(api, link)
        if type(q) == "number" then
          quality = q
        end
      end
      setPending("ah_sale_mail", {
        cat = CATEGORIES.AH_SALE,
        source = "ah_sale",
        counterparty = playerName or sender,
        itemID = itemID,
        itemName = itemName,
        qty = (type(count) == "number" and count > 0) and count or 1,
        quality = quality,
        ahCut = ahCut > 0 and ahCut or nil,
        ahDeposit = ahDeposit > 0 and ahDeposit or nil,
        note = buildInvoiceNote(deposit, consignment),
      })
      return true
    end

    if mailMoney and mailMoney > 0 then
      setPending("mail_receive", {
        source = "mail_receive",
        sender = sender,
        counterparty = sender,
      })
      return true
    end

    return false
  end

  local function inspectInboxCOD(mailIndex, attachIndex)
    if type(api.GetInboxHeaderInfo) ~= "function" then
      return false
    end
    local _, _, mailSender, _, _, codAmount = api.GetInboxHeaderInfo(mailIndex)
    if type(codAmount) ~= "number" or codAmount <= 0 then
      return false
    end

    local slot = attachIndex or 1
    local itemName, qty = nil, 1
    if type(api.GetInboxItem) == "function" then
      local name, _, _, itemCount = api.GetInboxItem(mailIndex, slot)
      itemName = name
      qty = itemCount or 1
    end

    local itemID = nil
    local itemLink = nil
    if type(api.GetInboxItemLink) == "function" then
      itemLink = api.GetInboxItemLink(mailIndex, slot)
      itemID = parseItemID(api, itemLink)
    end
    local resolvedName, quality = resolveItemMeta(itemID, itemLink)

    setPending("cod_pay", {
      sender = mailSender,
      itemID = itemID,
      itemName = itemName or resolvedName,
      qty = qty,
      quality = quality,
    })
    return true
  end

  local function tryInstallAuctionHooks()
    bus:Hook("PlaceAuctionBid", function(listType, index, bid)
      if type(bid) == "number" and bid <= 0 then
        return
      end
      local itemName, qty, itemID = nil, 1, nil
      if type(listType) == "string" and type(index) == "number" then
        if type(api.GetAuctionItemInfo) == "function" then
          local name, _, count, _, _, _, _, _, _, _, _, _, _, _, _, _, aucItemID =
            api.GetAuctionItemInfo(listType, index)
          itemName = name
          if type(count) == "number" and count > 0 then
            qty = count
          end
          if type(aucItemID) == "number" and aucItemID > 0 then
            itemID = aucItemID
          end
        end
        if not itemID and type(api.GetAuctionItemLink) == "function" then
          itemID = parseItemID(api, api.GetAuctionItemLink(listType, index))
        end
      end
      local resolvedName, quality = resolveItemMeta(itemID)
      setPending("ah_buy", {
        cat = CATEGORIES.AH_BUY,
        source = "ah_buy",
        itemID = itemID,
        itemName = itemName or resolvedName,
        qty = qty,
        quality = quality,
        expectPositive = false,
      })
    end)

    local function enqueueLegacyAuctionDeposit(stackSize, numStacks)
      local itemName, qty, quality = nil, nil, nil
      if type(api.GetAuctionSellItemInfo) == "function" then
        local name, _, count, q = api.GetAuctionSellItemInfo()
        if type(name) == "string" and name ~= "" then
          itemName = name
        end
        if type(count) == "number" and count > 0 then
          qty = count
        end
        if type(q) == "number" then
          quality = q
        end
      end
      if type(stackSize) == "number" and stackSize > 0 then
        qty = stackSize * ((type(numStacks) == "number" and numStacks > 0) and numStacks or 1)
      end
      setPending("ah_deposit", {
        cat = CATEGORIES.AH_DEPOSIT,
        source = "ah_post",
        itemName = itemName,
        qty = qty,
        quality = quality,
        note = "AH Deposit",
        expectPositive = false,
      })
    end

    bus:Hook("PostAuction", function(_, _, _, stackSize, numStacks)
      enqueueLegacyAuctionDeposit(stackSize, numStacks)
    end)

    bus:Hook("StartAuction", function()
      enqueueLegacyAuctionDeposit(nil, nil)
    end)

    local ah = api.C_AuctionHouse or (type(api._env) == "table" and api._env.C_AuctionHouse or nil)
    if type(ah) == "table" then
      bus:HookTable(ah, "C_AuctionHouse", "SendSearchQuery", function(itemKey)
        if type(itemKey) == "table" and type(itemKey.itemID) == "number" and itemKey.itemID > 0 then
          collector._lastAHItemID = itemKey.itemID
          collector._lastAHQty = 1
        end
      end)

      bus:HookTable(ah, "C_AuctionHouse", "StartCommoditiesPurchase", function(itemID, quantity)
        if type(itemID) == "number" and itemID > 0 then
          collector._lastAHItemID = itemID
          collector._lastAHQty = (type(quantity) == "number" and quantity > 0) and quantity or 1
        end
      end)

      bus:HookTable(ah, "C_AuctionHouse", "ConfirmCommoditiesPurchase", function(itemID, quantity)
        local resolvedID = (type(itemID) == "number" and itemID > 0) and itemID or collector._lastAHItemID
        local qty = (type(quantity) == "number" and quantity > 0) and quantity or collector._lastAHQty or 1
        local name, quality = resolveItemMeta(resolvedID)
        setPending("ah_buy", {
          cat = CATEGORIES.AH_BUY,
          source = "ah_buy",
          itemID = resolvedID,
          itemName = name,
          qty = qty,
          quality = quality,
          expectPositive = false,
        })
      end)

      bus:HookTable(ah, "C_AuctionHouse", "PlaceBid", function(auctionID, bidAmount)
        if type(bidAmount) == "number" and bidAmount <= 0 then
          return
        end
        local mapped = type(auctionID) == "number" and collector._auctionIDToItem[auctionID] or nil
        local itemID = mapped and mapped.itemID or collector._lastAHItemID
        local qty = mapped and mapped.qty or 1
        if not mapped and type(ah.GetAuctionInfoByID) == "function" and type(auctionID) == "number" then
          local info = ah.GetAuctionInfoByID(auctionID)
          if type(info) == "table" then
            if type(info.itemKey) == "table" and type(info.itemKey.itemID) == "number" then
              itemID = info.itemKey.itemID
            end
            if type(info.quantity) == "number" and info.quantity > 0 then
              qty = info.quantity
            end
          end
        end
        local name, quality = resolveItemMeta(itemID)
        setPending("ah_buy", {
          cat = CATEGORIES.AH_BUY,
          source = "ah_buy",
          itemID = itemID,
          itemName = name,
          qty = qty,
          quality = quality,
          expectPositive = false,
        })
      end)

      bus:HookTable(ah, "C_AuctionHouse", "PostCommodity", function(itemLocation, _, quantity)
        local itemID, itemLink = resolveItemFromLocation(itemLocation)
        local name, quality = resolveItemMeta(itemID, itemLink)
        setPending("ah_deposit", {
          cat = CATEGORIES.AH_DEPOSIT,
          source = "ah_post",
          itemID = itemID,
          itemName = name,
          qty = (type(quantity) == "number" and quantity > 0) and quantity or 1,
          quality = quality,
          note = "AH Deposit",
          expectPositive = false,
        })
      end)

      bus:HookTable(ah, "C_AuctionHouse", "PostItem", function(itemLocation, _, quantity)
        local itemID, itemLink = resolveItemFromLocation(itemLocation)
        local name, quality = resolveItemMeta(itemID, itemLink)
        setPending("ah_deposit", {
          cat = CATEGORIES.AH_DEPOSIT,
          source = "ah_post",
          itemID = itemID,
          itemName = name,
          qty = (type(quantity) == "number" and quantity > 0) and quantity or 1,
          quality = quality,
          note = "AH Deposit",
          expectPositive = false,
        })
      end)
    end
  end

  function collector:GetDB()
    return self._db
  end

  function collector:GetRealmDB()
    return self._realmDB
  end

  function collector:GetCharName()
    return self._charName
  end

  function collector:Start()
    bus:Register("PLAYER_LOGIN", function()
      ensureInitialized()
    end)
    bus:Register("PLAYER_ENTERING_WORLD", function()
      ensureInitialized()
    end)
    bus:Register("PLAYER_LEAVING_WORLD", resetFrameFlags)
    bus:Register("ADDON_LOADED", function(_, loadedName)
      local safeName = safeString(api, loadedName)
      if safeName == "Blizzard_AuctionUI" or safeName == "Blizzard_AuctionHouseUI" then
        tryInstallAuctionHooks()
      end
    end)
    bus:Register("PLAYER_MONEY", onPlayerMoney)

    bus:Register("MERCHANT_SHOW", function()
      clearLootGrace()
      self._inMail = false
      self._inBank = false
      self._inMerchant = true
      self._merchantJunkSnapshot = scanBagJunkItems()
    end)
    bus:Register("MERCHANT_CLOSED", function()
      self._inMerchant = false
      self._merchantJunkSnapshot = nil
    end)
    bus:Register("BAG_UPDATE_DELAYED", function()
      if self._inMerchant then
        self._merchantJunkSnapshot = scanBagJunkItems()
      end
    end)

    bus:Register("MAIL_SHOW", function()
      clearLootGrace()
      self._inBank = false
      self._inMail = true
      self._cachedSendMailMoney = 0
    end)
    bus:Register("MAIL_CLOSED", function()
      self._inMail = false
      self._cachedSendMailMoney = 0
    end)
    bus:Register("BANKFRAME_OPENED", function()
      clearLootGrace()
      self._inMail = false
      self._inBank = true
    end)
    bus:Register("BANKFRAME_CLOSED", function()
      self._inBank = false
    end)
    bus:Register("SEND_MAIL_MONEY_CHANGED", function()
      if type(api.GetSendMailMoney) == "function" then
        self._cachedSendMailMoney = nonNegativeInt(api.GetSendMailMoney())
      end
    end)
    bus:Register("MAIL_FAILED", function()
      removeLastPendingKind("send_mail")
    end)

    bus:Register("AUCTION_HOUSE_SHOW", function()
      clearLootGrace()
      self._inMail = false
      self._inBank = false
      self._inAuctionHouse = true
      tryInstallAuctionHooks()
    end)
    bus:Register("AUCTION_HOUSE_CLOSED", function()
      self._inAuctionHouse = false
      self._lastAHItemID = nil
      self._lastAHQty = nil
      self._auctionIDToItem = {}
    end)
    bus:Register("ITEM_SEARCH_RESULTS_UPDATED", function(_, itemKey)
      if type(itemKey) ~= "table" or type(itemKey.itemID) ~= "number" or itemKey.itemID <= 0 then
        return
      end
      self._lastAHItemID = itemKey.itemID
      self._lastAHQty = 1
      local ah = api.C_AuctionHouse or (type(api._env) == "table" and api._env.C_AuctionHouse or nil)
      if type(ah) == "table"
          and type(ah.GetNumItemSearchResults) == "function"
          and type(ah.GetItemSearchResultInfo) == "function" then
        local count = ah.GetNumItemSearchResults(itemKey) or 0
        for i = 1, count do
          local res = ah.GetItemSearchResultInfo(itemKey, i)
          if type(res) == "table" and type(res.auctionID) == "number" then
            self._auctionIDToItem[res.auctionID] = {
              itemID = itemKey.itemID,
              qty = (type(res.quantity) == "number" and res.quantity > 0) and res.quantity or 1,
            }
          end
        end
      end
    end)
    bus:Register("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, itemID)
      if type(itemID) == "number" and itemID > 0 then
        self._lastAHItemID = itemID
        self._lastAHQty = 1
      end
    end)

    bus:Register("TRADE_SHOW", function()
      clearLootGrace()
      resetTradeState()
      self._inTrade = true
      self._tradeTarget = getNpcName()
    end)
    bus:Register("TRADE_MONEY_CHANGED", function()
      if type(api.GetTargetTradeMoney) == "function" then
        self._tradeTargetMoney = nonNegativeInt(api.GetTargetTradeMoney())
      end
    end)
    bus:Register("PLAYER_TRADE_MONEY", function()
      if type(api.GetPlayerTradeMoney) == "function" then
        self._tradePlayerMoney = nonNegativeInt(api.GetPlayerTradeMoney())
      end
    end)
    bus:Register("TRADE_ACCEPT_UPDATE", function(_, playerAccepted, targetAccepted)
      if safeNumber(api, playerAccepted) == 1 and safeNumber(api, targetAccepted) == 1 then
        self._tradeAccepted = true
      end
      if type(api.GetPlayerTradeMoney) == "function" then
        self._tradePlayerMoney = nonNegativeInt(api.GetPlayerTradeMoney(), api)
      end
      if type(api.GetTargetTradeMoney) == "function" then
        self._tradeTargetMoney = nonNegativeInt(api.GetTargetTradeMoney(), api)
      end
    end)
    bus:Register("TRADE_REQUEST_CANCEL", function()
      self._tradeCancelled = true
    end)
    bus:Register("TRADE_CLOSED", function()
      local shouldArm = self._inTrade
        and not self._tradeCancelled
        and (self._tradeAccepted or self._tradePlayerMoney > 0 or self._tradeTargetMoney > 0)
      local counterparty = self._tradeTarget
      resetTradeState()
      if shouldArm then
        setPending("trade_close", { counterparty = counterparty })
      end
    end)

    bus:Register("QUEST_COMPLETE", function()
      self._inQuest = true
      self._lastQuestTitle = type(api.GetTitleText) == "function" and safeString(api, api.GetTitleText()) or nil
      self._lastQuestID = type(api.GetQuestID) == "function" and safeNumber(api, api.GetQuestID()) or nil
    end)
    bus:Register("QUEST_TURNED_IN", function(_, questID, _, moneyReward)
      self._inQuest = true
      local safeQuestID = safeNumber(api, questID)
      local resolvedQuestID = (safeQuestID and safeQuestID > 0) and safeQuestID or self._lastQuestID
      self._lastQuestID = resolvedQuestID
      local liveTitle = type(api.GetTitleText) == "function" and safeString(api, api.GetTitleText()) or nil
      local title = self._lastQuestTitle or liveTitle
      local note = title or "Quest Reward"
      local safeReward = safeNumber(api, moneyReward)
      if safeReward and safeReward > 0 then
        local upgraded = tryReclassifyRecentOther(safeReward, {
          cat = CATEGORIES.QUEST,
          source = "quest",
          questID = resolvedQuestID,
          counterparty = getNpcName(),
          note = note,
        })
        if upgraded then
          return
        end
      end
      if moneyReward == nil or isSecretValue(moneyReward) or (safeReward and safeReward > 0) then
        setPending("quest", {
          cat = CATEGORIES.QUEST,
          source = "quest",
          questID = resolvedQuestID,
          counterparty = getNpcName(),
          note = note,
          expectPositive = true,
        })
      end
    end)
    bus:Register("QUEST_FINISHED", function()
      self._inQuest = false
      self._lastQuestTitle = nil
      self._lastQuestID = nil
    end)

    bus:Register("LOOT_OPENED", function()
      self._inLoot = true
      self._lootClosedTs = nil
    end)
    bus:Register("LOOT_CLOSED", function()
      self._inLoot = false
      self._lootClosedTs = getNow()
    end)
    bus:Register("CHAT_MSG_MONEY", function()
      if self._inMerchant or self._inTrade or self._inMail then
        return
      end
      local nowTs = getNow()
      if tryReclassifyRecentOther(nil, {
        cat = CATEGORIES.LOOT,
        source = "loot",
        note = "Coin Loot",
      }) then
        self._lastLootTs = nowTs
        return
      end
      if self._unmatchedLootCount > 0 and self._lastLootTs and (nowTs - self._lastLootTs) <= 2 then
        self._unmatchedLootCount = self._unmatchedLootCount - 1
        return
      end
      self._unmatchedLootCount = 0
      setPending("loot", { cat = CATEGORIES.LOOT, source = "loot", note = "Coin Loot", expectPositive = true })
    end)

    bus:Register("TAXIMAP_OPENED", function()
      self._inService = "taxi"
    end)
    bus:Register("TAXIMAP_CLOSED", function()
      self._inService = nil
    end)
    bus:Register("TRAINER_SHOW", function()
      self._inService = "trainer"
    end)
    bus:Register("TRAINER_CLOSED", function()
      self._inService = nil
    end)
    bus:Register("BARBER_SHOP_OPEN", function()
      self._inService = "barber"
    end)
    bus:Register("BARBER_SHOP_CLOSE", function()
      self._inService = nil
    end)
    bus:Register("TRANSMOGRIFY_OPEN", function()
      self._inService = "transmog"
    end)
    bus:Register("TRANSMOGRIFY_CLOSE", function()
      self._inService = nil
    end)
    bus:Register("CONFIRM_TALENT_WIPE", function()
      setPending("service", {
        cat = CATEGORIES.SERVICE,
        source = "respec",
        counterparty = getNpcName(),
        note = "respec",
        expectPositive = false,
      })
    end)

    bus:Hook("GetQuestReward", function()
      local title = self._lastQuestTitle or (type(api.GetTitleText) == "function" and api.GetTitleText() or nil)
      local questID = self._lastQuestID or (type(api.GetQuestID) == "function" and api.GetQuestID() or nil)
      setPending("quest", {
        cat = CATEGORIES.QUEST,
        source = "quest",
        questID = questID,
        counterparty = getNpcName(),
        note = title,
        expectPositive = true,
      })
    end)

    bus:Hook("TakeTaxiNode", function(slotIndex)
      local dest = (type(api.TaxiNodeName) == "function" and type(slotIndex) == "number")
        and api.TaxiNodeName(slotIndex)
        or nil
      setPending("service", {
        cat = CATEGORIES.SERVICE,
        source = "taxi",
        counterparty = getNpcName(),
        note = (type(dest) == "string" and dest ~= "") and dest or "taxi",
        expectPositive = false,
      })
    end)

    bus:Hook("BuyTrainerService", function(index)
      local svcName = (type(api.GetTrainerServiceInfo) == "function" and type(index) == "number")
        and api.GetTrainerServiceInfo(index)
        or nil
      setPending("service", {
        cat = CATEGORIES.SERVICE,
        source = "trainer",
        counterparty = getNpcName(),
        note = (type(svcName) == "string" and svcName ~= "") and svcName or "trainer",
        expectPositive = false,
      })
    end)

    bus:Hook("PurchaseSlot", function()
      setPending("service", {
        cat = CATEGORIES.SERVICE,
        source = "bank_slot",
        counterparty = getNpcName(),
        note = "Bank Bag Slot",
        expectPositive = false,
      })
    end)

    bus:Hook("BuyReagentBank", function()
      setPending("service", {
        cat = CATEGORIES.SERVICE,
        source = "bank_tab",
        counterparty = getNpcName(),
        note = "Reagent Bank",
        expectPositive = false,
      })
    end)

    local cBank = api.C_Bank or (type(api._env) == "table" and api._env.C_Bank or nil)
    if type(cBank) == "table" then
      bus:HookTable(cBank, "C_Bank", "PurchaseBankTab", function()
        setPending("service", {
          cat = CATEGORIES.SERVICE,
          source = "bank_tab",
          counterparty = getNpcName(),
          note = "Bank Tab",
          expectPositive = false,
        })
      end)
    end

    bus:Hook("ConfirmTalentWipe", function()
      setPending("service", {
        cat = CATEGORIES.SERVICE,
        source = "respec",
        counterparty = getNpcName(),
        note = "respec",
        expectPositive = false,
      })
    end)

    bus:Hook("RepairAllItems", function(useGuild)
      if safeBool(api, useGuild) then
        return
      end
      if type(api.GetRepairAllCost) == "function" then
        local cost = safeNumber(api, api.GetRepairAllCost())
        if cost ~= nil and cost <= 0 then
          return
        end
      end
      setPending("repair", {
        cat = CATEGORIES.REPAIR,
        source = "repair_all",
        counterparty = getNpcName(),
        note = "Repair All",
        expectPositive = false,
      })
    end)

    bus:Hook("BuyMerchantItem", function(index, quantity)
      local safeIndex = safeNumber(api, index)
      local safeQtyArg = safeNumber(api, quantity)
      local itemName, price, batchQty, extendedCost = nil, nil, 1, false
      if safeIndex and type(api.GetMerchantItemInfo) == "function" then
        local name, _, itemPrice, itemQty, _, _, isExtended = api.GetMerchantItemInfo(safeIndex)
        itemName = safeString(api, name)
        price = safeNumber(api, itemPrice)
        local qtyNum = safeNumber(api, itemQty)
        batchQty = (qtyNum and qtyNum > 0) and qtyNum or 1
        extendedCost = safeBool(api, isExtended)
      end
      if price ~= nil and price <= 0 and extendedCost then
        return
      end
      if price ~= nil and price <= 0 then
        return
      end
      local rawLink = (safeIndex and type(api.GetMerchantItemLink) == "function")
        and api.GetMerchantItemLink(safeIndex)
        or nil
      local itemLink = safeString(api, rawLink)
      local itemID = parseItemID(api, itemLink)
      local resolvedName, quality = resolveItemMeta(itemID, itemLink)
      setPending("vendor_buy", {
        cat = CATEGORIES.VENDOR_BUY,
        source = "vendor_buy",
        itemID = itemID,
        itemName = itemName or resolvedName,
        qty = (safeQtyArg and safeQtyArg > 0) and safeQtyArg or batchQty or 1,
        quality = quality,
        counterparty = getNpcName(),
        expectPositive = false,
      })
    end)

    bus:Hook("BuybackItem", function(index)
      local safeIndex = safeNumber(api, index)
      local itemName, price, qty = nil, nil, 1
      if safeIndex and type(api.GetBuybackItemInfo) == "function" then
        local name, _, itemPrice, itemQty = api.GetBuybackItemInfo(safeIndex)
        itemName = safeString(api, name)
        price = safeNumber(api, itemPrice)
        local qtyNum = safeNumber(api, itemQty)
        if qtyNum and qtyNum > 0 then
          qty = qtyNum
        end
      end
      if price ~= nil and price <= 0 then
        return
      end
      local rawLink = (safeIndex and type(api.GetBuybackItemLink) == "function")
        and api.GetBuybackItemLink(safeIndex)
        or nil
      local itemLink = safeString(api, rawLink)
      local itemID = parseItemID(api, itemLink)
      local resolvedName, quality = resolveItemMeta(itemID, itemLink)
      setPending("vendor_buy", {
        cat = CATEGORIES.VENDOR_BUY,
        source = "buyback",
        itemID = itemID,
        itemName = itemName or resolvedName,
        qty = qty,
        quality = quality,
        counterparty = getNpcName(),
        expectPositive = false,
      })
    end)

    local function onMerchantUseContainerItem(bagID, slot)
      local safeBag = safeNumber(api, bagID)
      local safeSlot = safeNumber(api, slot)
      if not self._inMerchant or not safeBag or not safeSlot then
        return
      end
      if type(api.InRepairMode) == "function" and safeBool(api, api.InRepairMode()) then
        return
      end
      local itemID, qty, itemLink, hasNoValue, slotQuality = readContainerSlot(safeBag, safeSlot)
      if not itemID or hasNoValue then
        return
      end
      local name, infoQuality, vendorPrice = resolveItemMeta(itemID, itemLink)
      local quality = infoQuality ~= nil and infoQuality or slotQuality
      setPending("vendor_sell", {
        cat = CATEGORIES.VENDOR_SELL,
        source = "vendor_sell",
        itemID = itemID,
        itemName = name or resolveItemName(itemID, itemLink),
        qty = qty,
        unitPrice = vendorPrice,
        quality = quality,
        expectedCopper = (type(vendorPrice) == "number" and vendorPrice > 0) and (vendorPrice * qty) or 0,
        counterparty = getNpcName(),
        expectPositive = true,
      })
    end

    local function onSellAllJunkItems()
      local junk = scanBagJunkItems()
      if #junk == 0 and type(self._merchantJunkSnapshot) == "table" then
        junk = self._merchantJunkSnapshot
      end
      local npc = getNpcName()
      for i = 1, #junk do
        local item = junk[i]
        setPending("vendor_sell", {
          cat = CATEGORIES.VENDOR_SELL,
          source = "sell_junk",
          itemID = item.itemID,
          itemName = item.itemName,
          qty = item.qty,
          unitPrice = item.unitPrice,
          quality = item.quality,
          expectedCopper = item.expectedCopper,
          counterparty = npc,
          expectPositive = true,
        })
      end
    end

    local cMerchant = api.C_MerchantFrame or (type(api._env) == "table" and api._env.C_MerchantFrame or nil)
    if type(cMerchant) == "table" then
      bus:HookTable(cMerchant, "C_MerchantFrame", "SellAllJunkItems", onSellAllJunkItems)
    end

    local cCont = api.C_Container or (type(api._env) == "table" and api._env.C_Container or nil)
    if type(cCont) == "table" then
      bus:HookTable(cCont, "C_Container", "UseContainerItem", onMerchantUseContainerItem)
    end
    bus:Hook("UseContainerItem", onMerchantUseContainerItem)

    bus:Hook("SendMail", function(recipient)
      local liveGold = type(api.GetSendMailMoney) == "function" and nonNegativeInt(api.GetSendMailMoney()) or 0
      local attachedGold = liveGold > 0 and liveGold or nonNegativeInt(self._cachedSendMailMoney)
      local postage = type(api.GetSendMailPrice) == "function" and nonNegativeInt(api.GetSendMailPrice()) or 0
      self._cachedSendMailMoney = 0
      if attachedGold + postage <= 0 then
        return
      end
      setPending("send_mail", {
        recipient = recipient,
        attachedGold = attachedGold,
        postage = postage,
      })
    end)

    bus:Hook("TakeInboxMoney", function(mailIndex)
      inspectInboxMoney(mailIndex)
    end)

    bus:Hook("TakeInboxItem", function(mailIndex, attachIndex)
      inspectInboxCOD(mailIndex, attachIndex)
    end)

    bus:Hook("AutoLootMailItem", function(mailIndex)
      if not inspectInboxMoney(mailIndex) then
        inspectInboxCOD(mailIndex, 1)
      end
    end)

    tryInstallAuctionHooks()
  end

  return collector
end

if NS.bus and NS.liveAPI then
  NS.moneyCollector = MoneyCollector.New(NS.bus, NS.liveAPI)
  NS.moneyCollector:Start()
end
