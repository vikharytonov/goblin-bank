local _, NS = ...

local AssetCollector = {}
NS.AssetCollector = AssetCollector

local QUEST_ITEM_CLASS_ID = 12
local BIND_ON_PICKUP = 1
local BIND_QUEST = 4
local DEFAULT_MAX_MAIL_ATTACHMENTS = 16
local DEFAULT_AUCTION_SOLD_FMT = "A buyer has been found for your auction of %s."

local function escapeLuaPattern(text)
  return string.gsub(text, "([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
end

local function extractSoldAuctionItemName(api, message)
  if (type(api.issecretvalue) == "function" and api.issecretvalue(message))
    or type(message) ~= "string"
    or message == ""
  then
    return nil
  end
  local fmt = (type(api.ERR_AUCTION_SOLD_S) == "string" and api.ERR_AUCTION_SOLD_S ~= "")
    and api.ERR_AUCTION_SOLD_S
    or DEFAULT_AUCTION_SOLD_FMT
  local pattern = "^" .. string.gsub(escapeLuaPattern(fmt), "%%%%s", "(.+)") .. "$"
  local itemName = string.match(message, pattern)
  if type(itemName) ~= "string" or itemName == "" then
    return nil
  end
  return itemName
end

local function getCItem(api)
  return api.C_Item or (type(api._env) == "table" and api._env.C_Item or nil)
end

local function getCContainer(api)
  return api.C_Container or (type(api._env) == "table" and api._env.C_Container or nil)
end

local function getItemInfoInstantFn(api)
  if type(api.GetItemInfoInstant) == "function" then
    return api.GetItemInfoInstant
  end
  local cItem = getCItem(api)
  if type(cItem) == "table" and type(cItem.GetItemInfoInstant) == "function" then
    return cItem.GetItemInfoInstant
  end
  return nil
end

local function getItemInfoFn(api)
  if type(api.GetItemInfo) == "function" then
    return api.GetItemInfo
  end
  local cItem = getCItem(api)
  if type(cItem) == "table" and type(cItem.GetItemInfo) == "function" then
    return cItem.GetItemInfo
  end
  return nil
end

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
  local instantFn = getItemInfoInstantFn(api)
  if instantFn then
    local id = safeNumber(api, instantFn(itemLink))
    if id and id > 0 then
      return id
    end
  end
  local idStr = string.match(itemLink, "item:(%d+)")
  return idStr and tonumber(idStr) or nil
end

local function parseNameFromLink(api, itemLink)
  if isSecret(api, itemLink) or type(itemLink) ~= "string" then
    return nil
  end
  return string.match(itemLink, "%[(.-)%]")
end

local function getContainerNumSlots(api, bagID)
  local cCont = getCContainer(api)
  if type(cCont) == "table" and type(cCont.GetContainerNumSlots) == "function" then
    return safeNumber(api, cCont.GetContainerNumSlots(bagID)) or 0
  end
  if type(api.GetContainerNumSlots) == "function" then
    return safeNumber(api, api.GetContainerNumSlots(bagID)) or 0
  end
  return 0
end

local function getContainerSlotInfo(api, bagID, slot)
  local cCont = getCContainer(api)
  if type(cCont) == "table" and type(cCont.GetContainerItemInfo) == "function" then
    local info = cCont.GetContainerItemInfo(bagID, slot)
    if type(info) ~= "table" then
      return nil
    end
    local link = safeString(api, info.hyperlink)
    if not link and type(cCont.GetContainerItemLink) == "function" then
      link = safeString(api, cCont.GetContainerItemLink(bagID, slot))
    end
    local itemID = safeNumber(api, info.itemID) or parseItemID(api, link)
    if not itemID or itemID <= 0 then
      return nil
    end
    local stackCount = safeNumber(api, info.stackCount)
    return itemID, (stackCount and stackCount > 0) and stackCount or 1, safeBool(api, info.isBound), link
  end

  if type(api.GetContainerItemInfo) == "function" then
    local _, itemCount, _, _, _, _, itemLink, _, _, itemID, isBound = api.GetContainerItemInfo(bagID, slot)
    if not itemCount and not itemLink and not itemID then
      return nil
    end
    local safeLink = safeString(api, itemLink)
    if not safeLink and type(api.GetContainerItemLink) == "function" then
      safeLink = safeString(api, api.GetContainerItemLink(bagID, slot))
    end
    local resolvedID = safeNumber(api, itemID) or parseItemID(api, safeLink)
    if not resolvedID or resolvedID <= 0 then
      return nil
    end
    local countNum = safeNumber(api, itemCount)
    return resolvedID, (countNum and countNum > 0) and countNum or 1, safeBool(api, isBound), safeLink
  end

  return nil
end

local function inspectSellableItem(api, itemID, itemLink, isBound, fallbackName)
  if type(itemID) ~= "number" or itemID <= 0 then
    return nil, nil, false
  end
  if isBound then
    return nil, nil, false
  end

  local name, vendorPrice, classID, bindType
  local uncached = false
  local infoFn = getItemInfoFn(api)
  if infoFn then
    local n, _, _, _, _, _, _, _, _, _, sellPrice, itemClassID, _, itemBindType =
      infoFn(itemLink or itemID)
    name = n
    vendorPrice = sellPrice
    classID = itemClassID
    bindType = itemBindType
    if n == nil then
      uncached = true
    end
  end

  if classID == nil then
    local instantFn = getItemInfoInstantFn(api)
    if instantFn then
      local _, _, _, _, _, instantClassID = instantFn(itemLink or itemID)
      classID = instantClassID
    end
  end

  if classID == QUEST_ITEM_CLASS_ID then
    return nil, nil, false
  end
  if bindType == BIND_ON_PICKUP or bindType == BIND_QUEST then
    return nil, nil, false
  end

  local cItem = getCItem(api)
  local cItemName = (name == nil and type(cItem) == "table" and type(cItem.GetItemNameByID) == "function")
    and cItem.GetItemNameByID(itemID)
    or nil
  local resolvedName = name
    or fallbackName
    or parseNameFromLink(api, itemLink)
    or cItemName
    or ("Item #" .. tostring(itemID))
  local resolvedVendor = type(vendorPrice) == "number" and vendorPrice > 0 and math.floor(vendorPrice) or 0
  return resolvedName, resolvedVendor, uncached
end

local function addToBucket(bucket, itemID, name, count, vendorPrice)
  if type(count) ~= "number" or count ~= count or count == math.huge or count <= 0 then
    return
  end
  local qty = math.floor(count)
  if qty <= 0 then
    return
  end
  local existing = bucket[itemID]
  if existing then
    existing.count = existing.count + qty
    if existing.vendorPrice == 0 and vendorPrice > 0 then
      existing.vendorPrice = vendorPrice
    end
  else
    bucket[itemID] = {
      name = name,
      count = qty,
      vendorPrice = vendorPrice,
    }
  end
end

local function scanBagList(api, bagIDs, pendingIDs, bucketName)
  local bucket = {}
  for i = 1, #bagIDs do
    local bagID = bagIDs[i]
    local numSlots = getContainerNumSlots(api, bagID)
    for slot = 1, numSlots do
      local itemID, count, isBound, itemLink = getContainerSlotInfo(api, bagID, slot)
      if itemID then
        local name, vendorPrice, uncached = inspectSellableItem(api, itemID, itemLink, isBound, nil)
        if uncached then
          pendingIDs[itemID] = bucketName
        end
        if name then
          addToBucket(bucket, itemID, name, count, vendorPrice)
        end
      end
    end
  end
  return bucket
end

local function parseInboxAttachment(api, mailIndex, attachIndex)
  local itemLink = type(api.GetInboxItemLink) == "function" and api.GetInboxItemLink(mailIndex, attachIndex) or nil
  local attName, attItemID, attCount
  if type(api.GetInboxItem) == "function" then
    local name, col2, col3, col4, col5 = api.GetInboxItem(mailIndex, attachIndex)
    attName = name
    -- 6-return (name, itemID, texture, count, quality, canUse) has numeric col2/col4/col5; 5-return has count in col3.
    if type(col5) == "number" or (type(col2) == "number" and type(col4) == "number") then
      attItemID = type(col2) == "number" and col2 > 0 and col2 or nil
      attCount = type(col4) == "number" and col4 or 1
    else
      attCount = type(col3) == "number" and col3 or 1
    end
  end
  local itemID = parseItemID(api, itemLink) or attItemID
  return itemID, itemLink, attName, attCount
end

local function scanMailInbox(api, pendingIDs)
  local bucket = {}
  if type(api.GetInboxNumItems) ~= "function" then
    return bucket
  end
  local numItems = api.GetInboxNumItems() or 0
  local maxAttachments = type(api.ATTACHMENTS_MAX_RECEIVE) == "number"
    and api.ATTACHMENTS_MAX_RECEIVE
    or DEFAULT_MAX_MAIL_ATTACHMENTS

  for mailIndex = 1, numItems do
    local hasAttachments = true
    if type(api.GetInboxHeaderInfo) == "function" then
      local _, _, _, _, _, _, _, hasItem = api.GetInboxHeaderInfo(mailIndex)
      hasAttachments = hasItem ~= nil and hasItem ~= 0 and hasItem ~= false
    end

    if hasAttachments then
      for attachIndex = 1, maxAttachments do
        local itemID, itemLink, attName, attCount = parseInboxAttachment(api, mailIndex, attachIndex)
        if itemID then
          local name, vendorPrice, uncached = inspectSellableItem(api, itemID, itemLink, false, attName)
          if uncached then
            pendingIDs[itemID] = "mail"
          end
          if name then
            addToBucket(bucket, itemID, name, attCount or 1, vendorPrice)
          end
        end
      end
    end
  end
  return bucket
end

local function getCAuctionHouse(api)
  return api.C_AuctionHouse or (type(api._env) == "table" and api._env.C_AuctionHouse or nil)
end

local function bucketsEqual(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then
    return false
  end
  for id, itemA in pairs(a) do
    local itemB = b[id]
    if type(itemB) ~= "table"
        or itemA.name ~= itemB.name
        or itemA.count ~= itemB.count
        or itemA.vendorPrice ~= itemB.vendorPrice then
      return false
    end
  end
  for id in pairs(b) do
    if a[id] == nil then
      return false
    end
  end
  return true
end

local function scanOwnedAuctions(api, pendingIDs)
  local bucket = {}
  local ah = getCAuctionHouse(api)
  if type(ah) == "table"
      and type(ah.GetNumOwnedAuctions) == "function"
      and type(ah.GetOwnedAuctionInfo) == "function" then
    local numOwned = ah.GetNumOwnedAuctions() or 0
    for i = 1, numOwned do
      local info = ah.GetOwnedAuctionInfo(i)
      -- Skip already-sold auctions (status == 1) to avoid double-counting gold in transit.
      if type(info) == "table" and info.status ~= 1 then
        local itemLink = info.itemLink
        local keyID = type(info.itemKey) == "table" and info.itemKey.itemID or nil
        local itemID = (type(keyID) == "number" and keyID > 0) and keyID or parseItemID(api, itemLink)
        if itemID then
          local name, vendorPrice, uncached = inspectSellableItem(api, itemID, itemLink, false, nil)
          if uncached then
            pendingIDs[itemID] = "auctions"
          end
          if name then
            addToBucket(bucket, itemID, name, info.quantity or 1, vendorPrice)
          end
        end
      end
    end
    return bucket
  end

  if type(api.GetNumAuctionItems) ~= "function" or type(api.GetAuctionItemInfo) ~= "function" then
    return bucket
  end
  local numBatch = api.GetNumAuctionItems("owner") or 0
  for i = 1, numBatch do
    local aucName, _, count, _, _, _, _, _, _, _, _, _, _, _, _, saleStatus, aucItemID =
      api.GetAuctionItemInfo("owner", i)
    -- Skip already-sold auctions (saleStatus == 1) to avoid double-counting gold in transit.
    if saleStatus ~= 1 then
      local itemLink = type(api.GetAuctionItemLink) == "function" and api.GetAuctionItemLink("owner", i) or nil
      local itemID = (type(aucItemID) == "number" and aucItemID > 0) and aucItemID or parseItemID(api, itemLink)
      if itemID then
        local name, vendorPrice, uncached = inspectSellableItem(api, itemID, itemLink, false, aucName)
        if uncached then
          pendingIDs[itemID] = "auctions"
        end
        if name then
          addToBucket(bucket, itemID, name, count or 1, vendorPrice)
        end
      end
    end
  end
  return bucket
end

function AssetCollector.New(bus, api, dbGetter, priceEnvOrGetter)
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
    _priceEnvOrGetter = priceEnvOrGetter,
    _db = nil,
    _realmDB = nil,
    _charName = nil,
    _inBank = false,
    _inMail = false,
    _inAuctionHouse = false,
    _pendingItemIDs = {},
  }

  local function getNow()
    return type(api.time) == "function" and api.time() or 0
  end

  local function resolvePriceEnv()
    if type(collector._priceEnvOrGetter) == "function" then
      return collector._priceEnvOrGetter()
    end
    return collector._priceEnvOrGetter
  end

  local function resolveCharacter()
    local rawDB
    if type(collector._dbGetter) == "function" then
      rawDB = collector._dbGetter()
    else
      GoblinBankDB = NS.Storage.Init(GoblinBankDB)
      rawDB = GoblinBankDB
    end

    local db = NS.Storage.Init(rawDB)
    local liveRealm = type(api.GetRealmName) == "function" and safeString(api, api.GetRealmName()) or nil
    local hasLiveRealm = liveRealm ~= nil
    local realm = hasLiveRealm and liveRealm or "UnknownRealm"
    local faction = type(api.UnitFactionGroup) == "function" and safeString(api, api.UnitFactionGroup("player")) or nil
    if not faction then
      faction = "Neutral"
    end
    local charName = nil
    if type(api.UnitName) == "function" then
      local first, second = api.UnitName("player")
      charName = NS.CombineUnitName(first, second, hasLiveRealm and liveRealm or nil, api.issecretvalue)
    end
    if type(charName) ~= "string" or charName == "" then
      return nil, nil
    end

    local classToken = "UNKNOWN"
    if type(api.UnitClass) == "function" then
      local localizedClass, englishClass = api.UnitClass("player")
      classToken = safeString(api, englishClass) or safeString(api, localizedClass) or "UNKNOWN"
    end

    local nowTs = getNow()
    local realmDB = NS.Storage.GetRealmDB(db, realm, faction)
    local charDB = NS.Storage.EnsureCharacter(realmDB, charName, classToken, nowTs)

    collector._db = db
    collector._realmDB = realmDB
    collector._charName = charName
    return realmDB, charDB
  end

  local function commitBucket(bucketName, newBucket)
    local realmDB, charDB = resolveCharacter()
    if not realmDB or not charDB then
      return
    end
    local unchanged = bucketsEqual(charDB.assets[bucketName], newBucket)
    charDB.assets[bucketName] = newBucket

    if NS.PriceAdapters then
      local totalValue = NS.PriceAdapters.ValueAssetMap(charDB.assets, resolvePriceEnv())
      charDB.assetsValue = totalValue
    end

    if NS.Rollup then
      NS.Rollup.SnapshotDay(realmDB, getNow())
    end
    if not unchanged then
      bus:Fire("ASSETS_UPDATED", realmDB, collector._charName, bucketName)
    end
  end

  function collector:GetRealmDB()
    return self._realmDB
  end

  local function getMaxPlayerBagSlot()
    if type(collector._api.NUM_TOTAL_EQUIPPED_BAG_SLOTS) == "number" then
      return collector._api.NUM_TOTAL_EQUIPPED_BAG_SLOTS
    end
    if type(collector._api.NUM_BAG_SLOTS) == "number" then
      return collector._api.NUM_BAG_SLOTS
    end
    return 4
  end

  function collector:ScanBags()
    local bagIDs = {}
    local maxBag = getMaxPlayerBagSlot()
    for bagID = 0, maxBag do
      bagIDs[#bagIDs + 1] = bagID
    end
    commitBucket("bags", scanBagList(self._api, bagIDs, self._pendingItemIDs, "bags"))
  end

  function collector:ScanBank()
    local bagIDs = { type(self._api.BANK_CONTAINER) == "number" and self._api.BANK_CONTAINER or -1 }
    local firstBankBag = getMaxPlayerBagSlot() + 1
    local numBankBags = type(self._api.NUM_BANKBAGSLOTS) == "number" and self._api.NUM_BANKBAGSLOTS or 6
    for bagID = firstBankBag, firstBankBag + numBankBags - 1 do
      bagIDs[#bagIDs + 1] = bagID
    end
    commitBucket("bank", scanBagList(self._api, bagIDs, self._pendingItemIDs, "bank"))
  end

  function collector:ScanMail()
    local _, charDB = resolveCharacter()
    if charDB then
      charDB.hasPendingMail = nil
    end
    commitBucket("mail", scanMailInbox(self._api, self._pendingItemIDs))
  end

  function collector:ScanAuctions()
    local _, charDB = resolveCharacter()
    if charDB then
      charDB.pendingSales = nil
    end
    commitBucket("auctions", scanOwnedAuctions(self._api, self._pendingItemIDs))
  end

  local function syncPendingMailFlag()
    if collector._inMail then
      return
    end
    if type(collector._api.HasNewMail) == "function" and not collector._api.HasNewMail() then
      return
    end
    local realmDB, charDB = resolveCharacter()
    if not realmDB or not charDB then
      return
    end
    if not charDB.hasPendingMail then
      charDB.hasPendingMail = true
      bus:Fire("ASSETS_UPDATED", realmDB, collector._charName, "mail")
    end
  end

  function collector:Start()
    bus:Register("PLAYER_LOGIN", function()
      self:ScanBags()
      if type(self._api.HasNewMail) == "function" and self._api.HasNewMail() then
        syncPendingMailFlag()
      end
    end)
    bus:Register("PLAYER_ENTERING_WORLD", function()
      self:ScanBags()
      if type(self._api.HasNewMail) == "function" and self._api.HasNewMail() then
        syncPendingMailFlag()
      end
    end)
    bus:Register("PLAYER_LEAVING_WORLD", function()
      self._inBank = false
      self._inMail = false
      self._inAuctionHouse = false
    end)
    bus:Register("BAG_UPDATE_DELAYED", function()
      self:ScanBags()
      if self._inBank then
        self:ScanBank()
      end
    end)
    bus:Register("BANKFRAME_OPENED", function()
      self._inBank = true
      self:ScanBank()
    end)
    bus:Register("BANKFRAME_CLOSED", function()
      self._inBank = false
    end)
    bus:Register("PLAYERBANKSLOTS_CHANGED", function()
      if self._inBank then
        self:ScanBank()
      end
    end)
    bus:Register("MAIL_SHOW", function()
      self._inMail = true
      if type(self._api.GetInboxNumItems) == "function" then
        local numItems = self._api.GetInboxNumItems() or 0
        if numItems > 0 then
          self:ScanMail()
        end
      end
    end)
    bus:Register("MAIL_CLOSED", function()
      self._inMail = false
    end)
    bus:Register("MAIL_INBOX_UPDATE", function()
      if self._inMail then
        self:ScanMail()
      end
    end)
    bus:Register("UPDATE_PENDING_MAIL", function()
      syncPendingMailFlag()
    end)
    bus:Register("CHAT_MSG_SYSTEM", function(_, message)
      local itemName = extractSoldAuctionItemName(self._api, message)
      if not itemName then
        return
      end
      local realmDB, charDB = resolveCharacter()
      if not realmDB or not charDB then
        return
      end
      if type(charDB.pendingSales) ~= "table" then
        charDB.pendingSales = {}
      end
      charDB.pendingSales[itemName] = (charDB.pendingSales[itemName] or 0) + 1
      bus:Fire("ASSETS_UPDATED", realmDB, collector._charName, "auctions")
    end)
    bus:Register("AUCTION_HOUSE_SHOW", function()
      self._inAuctionHouse = true
      local ah = getCAuctionHouse(self._api)
      if type(ah) == "table" then
        if type(ah.GetNumOwnedAuctions) == "function" and (ah.GetNumOwnedAuctions() or 0) > 0 then
          self:ScanAuctions()
        end
        if type(ah.QueryOwnedAuctions) == "function" then
          pcall(ah.QueryOwnedAuctions, {})
        end
      end
    end)
    bus:Register("AUCTION_HOUSE_CLOSED", function()
      self._inAuctionHouse = false
    end)
    bus:Register("OWNED_AUCTIONS_UPDATED", function()
      if self._inAuctionHouse then
        self:ScanAuctions()
      end
    end)
    bus:Register("AUCTION_HOUSE_AUCTION_CREATED", function()
      if not self._inAuctionHouse then
        return
      end
      local ah = getCAuctionHouse(self._api)
      if type(ah) == "table" and type(ah.QueryOwnedAuctions) == "function" then
        pcall(ah.QueryOwnedAuctions, {})
      end
    end)
    bus:Register("AUCTION_OWNED_LIST_UPDATE", function()
      if self._inAuctionHouse then
        self:ScanAuctions()
      end
    end)
    bus:Register("GET_ITEM_INFO_RECEIVED", function(_, itemID, success)
      local safeID = safeNumber(self._api, itemID)
      if not safeBool(self._api, success) or not safeID then
        return
      end
      local bucket = self._pendingItemIDs[safeID]
      if not bucket then
        return
      end
      self._pendingItemIDs[safeID] = nil
      if bucket == "bags" then
        self:ScanBags()
      elseif bucket == "bank" and self._inBank then
        self:ScanBank()
      elseif bucket == "mail" and self._inMail then
        self:ScanMail()
      elseif bucket == "auctions" and self._inAuctionHouse then
        self:ScanAuctions()
      end
    end)
  end

  return collector
end

if NS.bus and NS.liveAPI then
  local function getLivePriceEnv()
    return {
      Auctionator = Auctionator,
      aux = aux,
      TSM_API = TSM_API,
    }
  end
  NS.assetCollector = AssetCollector.New(NS.bus, NS.liveAPI, nil, getLivePriceEnv)
  NS.assetCollector:Start()
end
