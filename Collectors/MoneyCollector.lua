local _, NS = ...

local MoneyCollector = {}
NS.MoneyCollector = MoneyCollector

local CATEGORIES = NS.CATEGORIES
local PENDING_TTL_SECONDS = 10
local MAX_12_ITEM_POSTAGE = 390

local function parseItemID(api, itemLink)
  if type(itemLink) ~= "string" then
    return nil
  end
  if type(api.GetItemInfoInstant) == "function" then
    local id = api.GetItemInfoInstant(itemLink)
    if type(id) == "number" and id > 0 then
      return id
    end
  end
  local idStr = string.match(itemLink, "item:(%d+)")
  return idStr and tonumber(idStr) or nil
end

local function nonNegativeInt(value)
  if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge or value < 0 then
    return 0
  end
  return math.floor(value)
end

local function isFreshPending(pending, nowTs)
  return type(pending) == "table" and (nowTs - (pending.ts or 0)) <= PENDING_TTL_SECONDS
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
    _inMerchant = false,
    _inMail = false,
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
    _pending = nil,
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

  local function setPending(kind, data)
    local entry = type(data) == "table" and data or {}
    entry.kind = kind
    entry.ts = getNow()
    collector._pending = entry
  end

  local function resetTradeState()
    collector._inTrade = false
    collector._tradeTarget = nil
    collector._tradeAccepted = false
    collector._tradeCancelled = false
    collector._tradePlayerMoney = 0
    collector._tradeTargetMoney = 0
  end

  local function resetFrameFlags()
    collector._inMerchant = false
    collector._inMail = false
    collector._inAuctionHouse = false
    collector._inLoot = false
    collector._inQuest = false
    collector._inService = nil
    resetTradeState()
  end

  local function ensureInitialized()
    if collector._initialized then
      return true
    end
    local rawDB = resolveDB()
    local db = NS.Storage.Init(rawDB)
    local realm = type(api.GetRealmName) == "function" and api.GetRealmName() or nil
    if type(realm) ~= "string" or realm == "" then
      realm = "UnknownRealm"
    end
    local faction = type(api.UnitFactionGroup) == "function" and api.UnitFactionGroup("player") or nil
    if type(faction) ~= "string" or faction == "" then
      faction = "Neutral"
    end
    local charName = type(api.UnitName) == "function" and api.UnitName("player") or nil
    if type(charName) ~= "string" or charName == "" then
      return false
    end

    local classToken = "UNKNOWN"
    if type(api.UnitClass) == "function" then
      local localizedClass, englishClass = api.UnitClass("player")
      classToken = englishClass or localizedClass or "UNKNOWN"
    end

    local nowTs = getNow()
    local realmDB = NS.Storage.GetRealmDB(db, realm, faction)
    local charDB = NS.Storage.EnsureCharacter(realmDB, charName, classToken, nowTs)
    local currentMoney = type(api.GetMoney) == "function" and (api.GetMoney() or 0) or 0
    charDB.money = currentMoney

    if NS.Rollup then
      local retentionDays = db.settings and db.settings.retentionDays or 0
      NS.Rollup.Prune(realmDB, retentionDays, nowTs)
      NS.Rollup.SnapshotDay(realmDB, nowTs)
    end

    collector._db = db
    collector._realmDB = realmDB
    collector._charName = charName
    collector._lastMoney = currentMoney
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

  local function resolveItemName(itemID)
    if type(itemID) ~= "number" or itemID <= 0 then
      return nil
    end
    if type(api.GetItemInfo) == "function" then
      local name = api.GetItemInfo(itemID)
      if type(name) == "string" and name ~= "" then
        return name
      end
    end
    local cItem = api.C_Item or (type(api._env) == "table" and api._env.C_Item or nil)
    if type(cItem) == "table" then
      if type(cItem.GetItemNameByID) == "function" then
        local name = cItem.GetItemNameByID(itemID)
        if type(name) == "string" and name ~= "" then
          return name
        end
      end
      if type(cItem.GetItemInfo) == "function" then
        local name = cItem.GetItemInfo(itemID)
        if type(name) == "string" and name ~= "" then
          return name
        end
      end
    end
    local ah = api.C_AuctionHouse or (type(api._env) == "table" and api._env.C_AuctionHouse or nil)
    if type(ah) == "table" and type(ah.GetItemKeyInfo) == "function" then
      local info = ah.GetItemKeyInfo({ itemID = itemID })
      if type(info) == "table" and type(info.itemName) == "string" and info.itemName ~= "" then
        return info.itemName
      end
    end
    return nil
  end

  local function classifyActiveContext(delta)
    if collector._inMerchant then
      return { cat = delta > 0 and CATEGORIES.VENDOR_SELL or CATEGORIES.VENDOR_BUY }
    end
    if collector._inAuctionHouse then
      if delta < 0 and collector._lastAHItemID then
        return {
          cat = CATEGORIES.AH_BUY,
          itemID = collector._lastAHItemID,
          itemName = resolveItemName(collector._lastAHItemID),
          qty = collector._lastAHQty or 1,
        }
      end
      return { cat = delta > 0 and CATEGORIES.AH_SALE or CATEGORIES.AH_BUY }
    end
    if collector._inTrade then
      return {
        cat = delta > 0 and CATEGORIES.TRADE_IN or CATEGORIES.TRADE_OUT,
        counterparty = collector._tradeTarget,
      }
    end
    if collector._inQuest and delta > 0 then
      return { cat = CATEGORIES.QUEST }
    end
    if collector._inLoot and delta > 0 then
      collector._lastLootTs = getNow()
      return { cat = CATEGORIES.LOOT }
    end
    if collector._inService and delta < 0 then
      return { cat = CATEGORIES.SERVICE, note = collector._inService }
    end
    if collector._inMail then
      return { cat = delta > 0 and CATEGORIES.MAIL_IN or CATEGORIES.MAIL_OUT }
    end
    return nil
  end

  local function handleDelta(delta, nowTs)
    local pending = collector._pending
    collector._pending = nil

    if isFreshPending(pending, nowTs) then
      if pending.kind == "send_mail" and delta < 0 then
        recordPendingSendMail(delta, pending, nowTs)
        return
      end
      if pending.kind == "ah_sale_mail" and delta > 0 then
        NS.Ledger.RecordDelta(collector._realmDB, collector._charName, delta, pending, nowTs)
        return
      end
      if pending.kind == "mail_receive" and delta > 0 then
        NS.Ledger.RecordMailReceive(collector._realmDB, collector._charName, pending.sender, delta, pending, nowTs)
        return
      end
      if pending.kind == "cod_pay" and delta < 0 then
        NS.Ledger.RecordDelta(collector._realmDB, collector._charName, delta, {
          cat = CATEGORIES.MAIL_OUT,
          counterparty = pending.sender,
          itemID = pending.itemID,
          itemName = pending.itemName,
          qty = pending.qty,
          note = "COD",
        }, nowTs)
        return
      end
      if pending.kind == "trade_close" then
        NS.Ledger.RecordDelta(collector._realmDB, collector._charName, delta, {
          cat = delta > 0 and CATEGORIES.TRADE_IN or CATEGORIES.TRADE_OUT,
          counterparty = pending.counterparty,
        }, nowTs)
        return
      end
      if pending.cat then
        local matchesSign = (delta > 0 and pending.expectPositive) or (delta < 0 and not pending.expectPositive)
        if matchesSign then
          NS.Ledger.RecordDelta(collector._realmDB, collector._charName, delta, pending, nowTs)
          return
        end
      end
    end

    local ctx = classifyActiveContext(delta)
    NS.Ledger.RecordDelta(collector._realmDB, collector._charName, delta, ctx, nowTs)
  end

  local function onPlayerMoney()
    if not ensureInitialized() then
      return
    end
    local currentMoney = type(api.GetMoney) == "function" and (api.GetMoney() or 0) or 0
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
      setPending("ah_sale_mail", {
        cat = CATEGORIES.AH_SALE,
        counterparty = playerName or sender,
        itemName = itemName,
        qty = count or 1,
        note = buildInvoiceNote(deposit, consignment),
      })
      return true
    end

    if mailMoney and mailMoney > 0 then
      setPending("mail_receive", {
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
    if type(api.GetInboxItemLink) == "function" then
      itemID = parseItemID(api, api.GetInboxItemLink(mailIndex, slot))
    end

    setPending("cod_pay", {
      sender = mailSender,
      itemID = itemID,
      itemName = itemName,
      qty = qty,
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
      setPending("ah_buy", {
        cat = CATEGORIES.AH_BUY,
        itemID = itemID,
        itemName = itemName or resolveItemName(itemID),
        qty = qty,
        expectPositive = false,
      })
    end)

    bus:Hook("PostAuction", function()
      setPending("ah_deposit", { cat = CATEGORIES.AH_DEPOSIT, expectPositive = false })
    end)

    bus:Hook("StartAuction", function()
      setPending("ah_deposit", { cat = CATEGORIES.AH_DEPOSIT, expectPositive = false })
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
        setPending("ah_buy", {
          cat = CATEGORIES.AH_BUY,
          itemID = resolvedID,
          itemName = resolveItemName(resolvedID),
          qty = qty,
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
        setPending("ah_buy", {
          cat = CATEGORIES.AH_BUY,
          itemID = itemID,
          itemName = resolveItemName(itemID),
          qty = qty,
          expectPositive = false,
        })
      end)

      bus:HookTable(ah, "C_AuctionHouse", "PostCommodity", function()
        setPending("ah_deposit", { cat = CATEGORIES.AH_DEPOSIT, expectPositive = false })
      end)

      bus:HookTable(ah, "C_AuctionHouse", "PostItem", function()
        setPending("ah_deposit", { cat = CATEGORIES.AH_DEPOSIT, expectPositive = false })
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
      if loadedName == "Blizzard_AuctionUI" or loadedName == "Blizzard_AuctionHouseUI" then
        tryInstallAuctionHooks()
      end
    end)
    bus:Register("PLAYER_MONEY", onPlayerMoney)

    bus:Register("MERCHANT_SHOW", function()
      self._inMerchant = true
    end)
    bus:Register("MERCHANT_CLOSED", function()
      self._inMerchant = false
    end)

    bus:Register("MAIL_SHOW", function()
      self._inMail = true
      self._cachedSendMailMoney = 0
    end)
    bus:Register("MAIL_CLOSED", function()
      self._inMail = false
      self._cachedSendMailMoney = 0
    end)
    bus:Register("SEND_MAIL_MONEY_CHANGED", function()
      if type(api.GetSendMailMoney) == "function" then
        self._cachedSendMailMoney = nonNegativeInt(api.GetSendMailMoney())
      end
    end)
    bus:Register("MAIL_FAILED", function()
      if self._pending and self._pending.kind == "send_mail" then
        self._pending = nil
      end
    end)

    bus:Register("AUCTION_HOUSE_SHOW", function()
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
      resetTradeState()
      self._inTrade = true
      self._tradeTarget = type(api.UnitName) == "function" and api.UnitName("npc") or nil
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
      if playerAccepted == 1 and targetAccepted == 1 then
        self._tradeAccepted = true
      end
      if type(api.GetPlayerTradeMoney) == "function" then
        self._tradePlayerMoney = nonNegativeInt(api.GetPlayerTradeMoney())
      end
      if type(api.GetTargetTradeMoney) == "function" then
        self._tradeTargetMoney = nonNegativeInt(api.GetTargetTradeMoney())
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
    end)
    bus:Register("QUEST_TURNED_IN", function(_, _, _, moneyReward)
      self._inQuest = true
      if moneyReward == nil or (type(moneyReward) == "number" and moneyReward > 0) then
        setPending("quest", { cat = CATEGORIES.QUEST, expectPositive = true })
      end
    end)
    bus:Register("QUEST_FINISHED", function()
      self._inQuest = false
    end)

    bus:Register("LOOT_OPENED", function()
      self._inLoot = true
    end)
    bus:Register("LOOT_CLOSED", function()
      self._inLoot = false
    end)
    bus:Register("CHAT_MSG_MONEY", function()
      if self._inMerchant or self._inTrade or self._inMail then
        return
      end
      local nowTs = getNow()
      if self._lastLootTs and (nowTs - self._lastLootTs) <= 2 then
        return
      end
      setPending("loot", { cat = CATEGORIES.LOOT, expectPositive = true })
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
    bus:Register("CONFIRM_TALENT_WIPE", function()
      setPending("service", { cat = CATEGORIES.SERVICE, note = "respec", expectPositive = false })
    end)

    bus:Hook("GetQuestReward", function()
      setPending("quest", { cat = CATEGORIES.QUEST, expectPositive = true })
    end)

    bus:Hook("TakeTaxiNode", function()
      setPending("service", { cat = CATEGORIES.SERVICE, note = "taxi", expectPositive = false })
    end)

    bus:Hook("ConfirmTalentWipe", function()
      setPending("service", { cat = CATEGORIES.SERVICE, note = "respec", expectPositive = false })
    end)

    bus:Hook("RepairAllItems", function(useGuild)
      if useGuild then
        return
      end
      if type(api.GetRepairAllCost) == "function" then
        local cost = api.GetRepairAllCost()
        if type(cost) == "number" and cost <= 0 then
          return
        end
      end
      setPending("repair", { cat = CATEGORIES.REPAIR, expectPositive = false })
    end)

    bus:Hook("BuyMerchantItem", function(index, quantity)
      local itemName, price, batchQty, extendedCost = nil, nil, 1, false
      if type(api.GetMerchantItemInfo) == "function" then
        local name, _, itemPrice, itemQty, _, _, isExtended = api.GetMerchantItemInfo(index)
        itemName = name
        price = itemPrice
        batchQty = itemQty or 1
        extendedCost = isExtended
      end
      if type(price) == "number" and price <= 0 and extendedCost then
        return
      end
      if type(price) == "number" and price <= 0 then
        return
      end
      local itemLink = type(api.GetMerchantItemLink) == "function" and api.GetMerchantItemLink(index) or nil
      setPending("vendor_buy", {
        cat = CATEGORIES.VENDOR_BUY,
        itemID = parseItemID(api, itemLink),
        itemName = itemName,
        qty = quantity or batchQty or 1,
        expectPositive = false,
      })
    end)

    local function onMerchantUseContainerItem(bagID, slot)
      if not self._inMerchant or type(bagID) ~= "number" or type(slot) ~= "number" then
        return
      end
      local itemID, qty, itemLink = nil, 1, nil
      local cCont = api.C_Container or (type(api._env) == "table" and api._env.C_Container or nil)
      if type(cCont) == "table" and type(cCont.GetContainerItemInfo) == "function" then
        local info = cCont.GetContainerItemInfo(bagID, slot)
        if type(info) == "table" then
          itemID = info.itemID
          qty = (type(info.stackCount) == "number" and info.stackCount > 0) and info.stackCount or 1
          itemLink = info.hyperlink
        end
      elseif type(api.GetContainerItemInfo) == "function" then
        local _, itemCount, _, _, _, _, link, _, _, id = api.GetContainerItemInfo(bagID, slot)
        itemID = id
        qty = (type(itemCount) == "number" and itemCount > 0) and itemCount or 1
        itemLink = link
      end
      if not itemID and itemLink then
        itemID = parseItemID(api, itemLink)
      end
      if itemID then
        setPending("vendor_sell", {
          cat = CATEGORIES.VENDOR_SELL,
          itemID = itemID,
          itemName = resolveItemName(itemID),
          qty = qty,
          expectPositive = true,
        })
      end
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
