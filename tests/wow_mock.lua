-- Deterministic WoW Classic / WoW: Forever API & EventBus mock harness for offline tests.

local WowMock = {}

local function createMockFrame(state)
  local frame = {
    _events = {},
    _scripts = {},
  }

  function frame:RegisterEvent(event)
    self._events[event] = true
  end

  function frame:UnregisterEvent(event)
    self._events[event] = nil
  end

  function frame:IsEventRegistered(event)
    return self._events[event] == true
  end

  function frame:SetScript(scriptName, handler)
    self._scripts[scriptName] = handler
  end

  function frame:FireEvent(event, ...)
    if self._events[event] and type(self._scripts.OnEvent) == "function" then
      self._scripts.OnEvent(self, event, ...)
    end
  end

  state.frames[#state.frames + 1] = frame
  return frame
end

function WowMock.New(opts)
  local cfg = type(opts) == "table" and opts or {}

  local env = cfg.env or {
    RepairAllItems = function() end,
    BuyMerchantItem = function() end,
    BuybackItem = function() end,
    BuyTrainerService = function() end,
    PurchaseSlot = function() end,
    SendMail = function() end,
    TakeInboxMoney = function() end,
    TakeInboxItem = function() end,
    AutoLootMailItem = function() end,
    GetQuestReward = function() end,
    TakeTaxiNode = function() end,
    ConfirmTalentWipe = function() end,
    PlaceAuctionBid = function() end,
    PostAuction = function() end,
    StartAuction = function() end,
    UseContainerItem = function() end,
  }

  local state = {
    nowTs = cfg.nowTs or 1765890000,
    charName = cfg.charName or "Thrall",
    charSurname = cfg.charSurname,
    class = cfg.class or "SHAMAN",
    faction = cfg.faction or "Horde",
    realm = cfg.realm or "Doomhowl",
    money = cfg.money or 100000,
    frames = {},
    hooks = {},
    env = env,
    inbox = {},
    merchantItems = {},
    buybackItems = {},
    trainerServices = {},
    taxiNodes = {},
    auctionSellItem = nil,
    questTitle = nil,
    questID = nil,
    inRepairMode = false,
    repairCost = 0,
    sendMailMoney = 0,
    sendMailPrice = 30,
    tradeTarget = nil,
    playerTradeMoney = 0,
    targetTradeMoney = 0,
    npcName = nil,
    bags = {},
    ownedAuctions = {},
    listAuctions = {},
    items = {},
    useCContainer = cfg.useCContainer ~= false,
    hasNewMail = false,
  }

  local mock = {
    state = state,
  }

  local function runHooks(fnName, ...)
    local list = state.hooks[fnName]
    if not list then
      return
    end
    for i = 1, #list do
      list[i](...)
    end
  end

  local api = {
    _env = env,
  }

  function api.CreateFrame()
    return createMockFrame(state)
  end

  function api.hooksecurefunc(arg1, arg2, arg3)
    local fnName, cb, targetEnv, hookKey
    if type(arg1) == "table" then
      targetEnv = arg1
      fnName = arg2
      cb = arg3
      hookKey = tostring(arg1) .. "." .. tostring(fnName)
    else
      targetEnv = env
      fnName = arg1
      cb = arg2
      hookKey = fnName
    end
    if type(fnName) ~= "string" or type(cb) ~= "function" then
      error("Usage: hooksecurefunc([table,] functionName, hookfunc)", 2)
    end
    if type(targetEnv[fnName]) ~= "function" then
      error("Attempting to hook a non-existent function " .. fnName, 2)
    end
    state.hooks[hookKey] = state.hooks[hookKey] or {}
    state.hooks[hookKey][#state.hooks[hookKey] + 1] = cb
  end

  function api.time()
    return state.nowTs
  end

  function api.GetMoney()
    return state.money
  end

  function api.UnitName(unit)
    if unit == "player" then
      return state.charName, state.charSurname
    end
    if unit == "npc" or unit == "NPC" then
      return state.tradeTarget or state.npcName
    end
    return nil
  end

  function api.UnitClass(unit)
    if unit == "player" then
      return state.class, state.class
    end
    return nil, nil
  end

  function api.UnitFactionGroup(unit)
    if unit == "player" then
      return state.faction, state.faction
    end
    return nil, nil
  end

  function api.GetRealmName()
    return state.realm
  end

  function api.GetSendMailMoney()
    return state.sendMailMoney
  end

  function api.GetSendMailPrice()
    return state.sendMailPrice
  end

  function api.GetInboxHeaderInfo(mailIndex)
    local mail = state.inbox[mailIndex]
    if not mail then
      return nil
    end
    local hasItem = mail.hasItem
    if hasItem == nil then
      hasItem = (type(mail.attachments) == "table" and next(mail.attachments) ~= nil) or mail.itemName ~= nil
    end
    return nil, nil, mail.sender, mail.subject, mail.money or 0, mail.codAmount or 0, 30, hasItem and 1 or nil
  end

  function api.GetInboxInvoiceInfo(mailIndex)
    local mail = state.inbox[mailIndex]
    if not mail or not mail.invoice then
      return nil
    end
    local inv = mail.invoice
    return inv.invoiceType, inv.itemName, inv.playerName, inv.bid or 0, inv.buyout or 0,
      inv.deposit or 0, inv.consignment or 0, 0, 0, 0, inv.count or 1
  end

  function api.GetInboxItem(mailIndex, attachIndex)
    if attachIndex == nil then
      error("Usage: GetInboxItem(index, itemIndex)", 2)
    end
    local mail = state.inbox[mailIndex]
    if not mail then
      return nil
    end
    if type(mail.attachments) == "table" then
      local att = mail.attachments[attachIndex]
      if not att then
        return nil
      end
      -- 6-return signature: name, itemID, texture, count, quality, canUse
      return att.name, att.itemID, "Interface\\Icons\\INV_Misc_QuestionMark", att.count or 1, 1, true
    end
    if attachIndex ~= 1 or not mail.itemName then
      return nil
    end
    return mail.itemName, mail.itemID, "Interface\\Icons\\INV_Misc_QuestionMark", mail.qty or 1, 1, true
  end

  function api.GetInboxItemLink(mailIndex, attachIndex)
    if attachIndex == nil then
      error("Usage: GetInboxItemLink(index, itemIndex)", 2)
    end
    local mail = state.inbox[mailIndex]
    if not mail then
      return nil
    end
    if type(mail.attachments) == "table" then
      local att = mail.attachments[attachIndex]
      return att and att.itemLink or nil
    end
    if attachIndex ~= 1 then
      return nil
    end
    return mail.itemLink
  end

  function api.HasNewMail()
    return state.hasNewMail == true
  end

  api.ERR_AUCTION_SOLD_S = "A buyer has been found for your auction of %s."

  function api.GetInboxNumItems()
    local maxIdx = 0
    for idx in pairs(state.inbox) do
      if type(idx) == "number" and idx > maxIdx then
        maxIdx = idx
      end
    end
    return maxIdx, maxIdx
  end

  local function resolveItemInfoInstant(itemLinkOrID)
    local itemID
    if type(itemLinkOrID) == "number" then
      itemID = itemLinkOrID
    elseif type(itemLinkOrID) == "string" then
      local idStr = string.match(itemLinkOrID, "item:(%d+)")
      if idStr then
        itemID = tonumber(idStr)
      end
    end
    if not itemID then
      return nil
    end
    local info = state.items[itemID]
    local classID = info and info.classID or nil
    return itemID, nil, nil, nil, nil, classID
  end

  function api.GetItemInfo(itemLinkOrID)
    local itemID = resolveItemInfoInstant(itemLinkOrID)
    local info = itemID and state.items[itemID] or nil
    if not info then
      return nil
    end
    -- Returns: name, link, quality, iLevel, reqLevel, class, subClass, maxStack, equipSlot,
    --          texture, vendorPrice, classID, subClassID, bindType
    return info.name, info.link, info.quality or 1, 1, 1, "", "", 20, "",
      "Interface\\Icons\\INV_Misc_QuestionMark", info.vendorPrice or 0, info.classID or 7, 0, info.bindType or 0
  end

  api.NUM_BAG_SLOTS = 4
  api.NUM_BANKBAGSLOTS = 6
  api.BANK_CONTAINER = -1

  local function getContainerNumSlots(bagID)
    local bag = state.bags[bagID]
    return type(bag) == "table" and (bag.numSlots or #bag) or 0
  end

  local function getLegacyContainerItemInfo(bagID, slot)
    local bag = state.bags[bagID]
    local entry = type(bag) == "table" and bag[slot] or nil
    if not entry then
      return nil
    end
    return "Interface\\Icons\\INV_Misc_QuestionMark", entry.count or 1, false, 1, false, false,
      entry.itemLink, false, false, entry.itemID, entry.isBound == true
  end

  local function getLegacyContainerItemLink(bagID, slot)
    local bag = state.bags[bagID]
    local entry = type(bag) == "table" and bag[slot] or nil
    return entry and entry.itemLink or nil
  end

  api.GetContainerNumSlots = getContainerNumSlots
  api.GetContainerItemInfo = getLegacyContainerItemInfo
  api.GetContainerItemLink = getLegacyContainerItemLink

  if state.useCContainer then
    api.C_Container = {
      GetContainerNumSlots = getContainerNumSlots,
      GetContainerItemInfo = function(bagID, slot)
        local bag = state.bags[bagID]
        local entry = type(bag) == "table" and bag[slot] or nil
        if not entry then
          return nil
        end
        return {
          itemID = entry.itemID,
          stackCount = entry.count or 1,
          isBound = entry.isBound == true,
          hyperlink = entry.itemLink,
        }
      end,
      GetContainerItemLink = getLegacyContainerItemLink,
      UseContainerItem = function(bagID, slot)
        local list = state.hooks[tostring(api.C_Container) .. ".UseContainerItem"]
        if list then
          for i = 1, #list do
            list[i](bagID, slot)
          end
        end
      end,
    }
  end

  function api.GetNumAuctionItems(listType)
    if listType == "owner" then
      return #state.ownedAuctions, #state.ownedAuctions
    end
    if listType == "list" then
      return #state.listAuctions, #state.listAuctions
    end
    return 0, 0
  end

  function api.GetAuctionItemInfo(listType, index)
    local source = listType == "owner" and state.ownedAuctions
      or (listType == "list" and state.listAuctions or nil)
    local auc = source and source[index] or nil
    if not auc then
      return nil
    end
    return auc.name, "Interface\\Icons\\INV_Misc_QuestionMark", auc.count or 1, 1, true, 1, 0,
      auc.minBid or 0, 0, auc.buyout or 0, 0, nil, nil, auc.owner or state.charName, auc.owner or state.charName,
      auc.saleStatus or 0, auc.itemID, true
  end

  function api.GetAuctionItemLink(listType, index)
    local source = listType == "owner" and state.ownedAuctions
      or (listType == "list" and state.listAuctions or nil)
    local auc = source and source[index] or nil
    return auc and auc.itemLink or nil
  end

  function api.GetMerchantItemInfo(index)
    local item = state.merchantItems[index]
    if not item then
      return nil
    end
    return item.name, nil, item.price or 0, item.qty or 1, -1, true, item.extendedCost or false
  end

  function api.GetMerchantItemLink(index)
    local item = state.merchantItems[index]
    if not item then
      return nil
    end
    return item.itemLink
  end

  function api.GetBuybackItemInfo(index)
    local item = state.buybackItems[index]
    if not item then
      return nil
    end
    return item.name, "Interface\\Icons\\INV_Misc_QuestionMark", item.price or 0, item.qty or 1
  end

  function api.GetBuybackItemLink(index)
    local item = state.buybackItems[index]
    return item and item.itemLink or nil
  end

  function api.GetTrainerServiceInfo(index)
    local svc = state.trainerServices[index]
    if not svc then
      return nil
    end
    return svc.name, svc.subText, svc.category or "available"
  end

  function api.TaxiNodeName(slotIndex)
    return state.taxiNodes[slotIndex]
  end

  function api.GetAuctionSellItemInfo()
    local s = state.auctionSellItem
    if not s then
      return nil
    end
    return s.name, "Interface\\Icons\\INV_Misc_QuestionMark", s.count or 1, s.quality or 1, true, s.price or 0
  end

  function api.GetTitleText()
    return state.questTitle
  end

  function api.GetQuestID()
    return state.questID
  end

  function api.InRepairMode()
    return state.inRepairMode == true
  end

  api.C_MerchantFrame = {
    SellAllJunkItems = function()
      local list = state.hooks[tostring(api.C_MerchantFrame) .. ".SellAllJunkItems"]
      if list then
        for i = 1, #list do
          list[i]()
        end
      end
    end,
  }

  api.C_Item = {
    GetItemID = function(itemLocation)
      if type(itemLocation) ~= "table" then
        return nil
      end
      if type(itemLocation.itemID) == "number" then
        return itemLocation.itemID
      end
      local bag = state.bags[itemLocation.bagID]
      local entry = type(bag) == "table" and bag[itemLocation.slotIndex] or nil
      return entry and entry.itemID or nil
    end,
    GetItemNameByID = function(itemID)
      local info = state.items[itemID]
      return info and info.name or nil
    end,
    GetItemInfo = api.GetItemInfo,
  }

  function api.GetRepairAllCost()
    return state.repairCost, state.repairCost > 0
  end

  function api.GetPlayerTradeMoney()
    return state.playerTradeMoney
  end

  function api.GetTargetTradeMoney()
    return state.targetTradeMoney
  end

  api.GetItemInfoInstant = resolveItemInfoInstant

  mock.api = api

  function mock:AdvanceTime(seconds)
    self.state.nowTs = self.state.nowTs + seconds
  end

  function mock:FireEvent(event, ...)
    for i = 1, #self.state.frames do
      self.state.frames[i]:FireEvent(event, ...)
    end
  end

  function mock:SetMoney(copper, silent)
    self.state.money = copper
    if not silent then
      self:FireEvent("PLAYER_MONEY")
    end
  end

  function mock:AddMoney(delta)
    self.state.money = self.state.money + delta
    self:FireEvent("PLAYER_MONEY")
  end

  function mock:SetMerchantItem(index, item)
    self.state.merchantItems[index] = item
  end

  function mock:SetRepairCost(cost)
    self.state.repairCost = cost
  end

  function mock:SetInboxMail(index, mail)
    self.state.inbox[index] = mail
  end

  function mock:CallRepairAllItems(useGuild)
    runHooks("RepairAllItems", useGuild)
    if not useGuild and self.state.repairCost > 0 then
      local cost = self.state.repairCost
      self.state.repairCost = 0
      self:AddMoney(-cost)
    end
  end

  function mock:CallBuyMerchantItem(index, quantity)
    local item = self.state.merchantItems[index]
    runHooks("BuyMerchantItem", index, quantity)
    local qty = quantity or (item and item.qty) or 1
    if item and item.price and item.price > 0 then
      local unitBatch = item.qty or 1
      local totalCost = math.floor((item.price * qty) / unitBatch)
      self:AddMoney(-totalCost)
    end
  end

  function mock:CallSendMail(recipient, subject, body, attachedGold, postage)
    self.state.sendMailMoney = attachedGold or 0
    self.state.sendMailPrice = postage == nil and 30 or postage
    self:FireEvent("SEND_MAIL_MONEY_CHANGED")
    runHooks("SendMail", recipient, subject or "", body or "")
    local total = self.state.sendMailMoney + self.state.sendMailPrice
    self.state.sendMailMoney = 0
    if total > 0 then
      self:AddMoney(-total)
    end
  end

  function mock:CallTakeInboxMoney(mailIndex)
    local mail = self.state.inbox[mailIndex]
    runHooks("TakeInboxMoney", mailIndex)
    if mail and mail.money and mail.money > 0 then
      local amt = mail.money
      mail.money = 0
      self:AddMoney(amt)
    end
  end

  function mock:CallTakeInboxItem(mailIndex, attachIndex)
    local mail = self.state.inbox[mailIndex]
    local slot = attachIndex or 1
    runHooks("TakeInboxItem", mailIndex, slot)
    if mail and mail.codAmount and mail.codAmount > 0 then
      local cod = mail.codAmount
      mail.codAmount = 0
      self:AddMoney(-cod)
    end
  end

  function mock:CallAutoLootMailItem(mailIndex)
    local mail = self.state.inbox[mailIndex]
    runHooks("AutoLootMailItem", mailIndex)
    if mail and mail.money and mail.money > 0 then
      local amt = mail.money
      mail.money = 0
      self:AddMoney(amt)
    elseif mail and mail.codAmount and mail.codAmount > 0 then
      local cod = mail.codAmount
      mail.codAmount = 0
      self:AddMoney(-cod)
    end
  end

  function mock:CallPlaceAuctionBid(listType, index, bid)
    runHooks("PlaceAuctionBid", listType, index, bid)
    if bid and bid > 0 then
      self:AddMoney(-bid)
    end
  end

  function mock:CallPostAuction(minBid, buyoutPrice, runTime, stackSize, numStacks, depositCost)
    runHooks("PostAuction", minBid, buyoutPrice, runTime, stackSize, numStacks)
    if depositCost and depositCost > 0 then
      self:AddMoney(-depositCost)
    end
  end

  function mock:CallStartAuction(minBid, buyoutPrice, runTime, depositCost)
    runHooks("StartAuction", minBid, buyoutPrice, runTime)
    if depositCost and depositCost > 0 then
      self:AddMoney(-depositCost)
    end
  end

  function mock:DefineItem(itemID, info)
    self.state.items[itemID] = info
  end

  function mock:SetBagSlots(bagID, slots)
    self.state.bags[bagID] = slots
  end

  function mock:SetOwnedAuctions(list)
    self.state.ownedAuctions = list or {}
  end

  function mock:SetListAuctions(list)
    self.state.listAuctions = list or {}
  end

  function mock:EnableModernAuctionHouse()
    local ah = {}
    local function runTableHooks(fnName, ...)
      local list = self.state.hooks[tostring(ah) .. "." .. fnName]
      if not list then
        return
      end
      for i = 1, #list do
        list[i](...)
      end
    end
    ah.SendSearchQuery = function(itemKey)
      runTableHooks("SendSearchQuery", itemKey)
    end
    ah.StartCommoditiesPurchase = function(itemID, quantity)
      runTableHooks("StartCommoditiesPurchase", itemID, quantity)
    end
    ah.ConfirmCommoditiesPurchase = function(itemID, quantity, totalCost)
      runTableHooks("ConfirmCommoditiesPurchase", itemID, quantity)
      if totalCost and totalCost > 0 then
        self:AddMoney(-totalCost)
      end
    end
    ah.PlaceBid = function(auctionID, bidAmount)
      runTableHooks("PlaceBid", auctionID, bidAmount)
      if bidAmount and bidAmount > 0 then
        self:AddMoney(-bidAmount)
      end
    end
    ah.PostCommodity = function(item, duration, quantity, unitPrice, depositCost)
      runTableHooks("PostCommodity", item, duration, quantity, unitPrice)
      if depositCost and depositCost > 0 then
        self:AddMoney(-depositCost)
      end
    end
    ah.PostItem = function(item, duration, quantity, bid, buyout, depositCost)
      runTableHooks("PostItem", item, duration, quantity, bid, buyout)
      if depositCost and depositCost > 0 then
        self:AddMoney(-depositCost)
      end
    end
    ah._searchResults = {}
    ah._ownedAuctions = {}
    ah._queryOwnedCalls = 0
    ah.GetNumItemSearchResults = function(itemKey)
      local list = itemKey and itemKey.itemID and ah._searchResults[itemKey.itemID] or nil
      return list and #list or 0
    end
    ah.GetItemSearchResultInfo = function(itemKey, index)
      local list = itemKey and itemKey.itemID and ah._searchResults[itemKey.itemID] or nil
      return list and list[index] or nil
    end
    ah.QueryOwnedAuctions = function()
      ah._queryOwnedCalls = ah._queryOwnedCalls + 1
    end
    ah.GetNumOwnedAuctions = function()
      return #ah._ownedAuctions
    end
    ah.GetOwnedAuctionInfo = function(index)
      return ah._ownedAuctions[index]
    end
    self.api.C_AuctionHouse = ah
    return ah
  end

  function mock:CallTakeTaxiNode(slotIndex, cost)
    runHooks("TakeTaxiNode", slotIndex)
    if cost and cost > 0 then
      self:AddMoney(-cost)
    end
  end

  function mock:CallBuybackItem(index)
    local item = self.state.buybackItems[index]
    runHooks("BuybackItem", index)
    if item and item.price and item.price > 0 then
      self:AddMoney(-item.price)
    end
  end

  function mock:CallBuyTrainerService(index, cost)
    runHooks("BuyTrainerService", index)
    if cost and cost > 0 then
      self:AddMoney(-cost)
    end
  end

  function mock:CallPurchaseSlot(cost)
    runHooks("PurchaseSlot")
    if cost and cost > 0 then
      self:AddMoney(-cost)
    end
  end

  function mock:CallSellAllJunkItems(overrideDelta)
    local total = 0
    for bagID = 0, (self.api.NUM_BAG_SLOTS or 4) do
      local bag = self.state.bags[bagID]
      if type(bag) == "table" then
        local numSlots = bag.numSlots or #bag
        for slot = 1, numSlots do
          local entry = bag[slot]
          if entry and entry.itemID then
            local info = self.state.items[entry.itemID]
            if info and info.quality == 0 and (info.vendorPrice or 0) > 0 then
              total = total + (info.vendorPrice * (entry.count or 1))
            end
          end
        end
      end
    end
    self.api.C_MerchantFrame.SellAllJunkItems()
    local delta = overrideDelta ~= nil and overrideDelta or total
    if delta ~= 0 then
      self:AddMoney(delta)
    end
  end

  return mock
end

return WowMock
