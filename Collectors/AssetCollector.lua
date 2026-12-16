local _, NS = ...

local AssetCollector = {}
NS.AssetCollector = AssetCollector

local QUEST_ITEM_CLASS_ID = 12
local BIND_ON_PICKUP = 1
local BIND_QUEST = 4
local DEFAULT_MAX_MAIL_ATTACHMENTS = 16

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

local function parseNameFromLink(itemLink)
  if type(itemLink) ~= "string" then
    return nil
  end
  return string.match(itemLink, "%[(.-)%]")
end

local function getContainerNumSlots(api, bagID)
  if type(api.C_Container) == "table" and type(api.C_Container.GetContainerNumSlots) == "function" then
    return api.C_Container.GetContainerNumSlots(bagID) or 0
  end
  if type(api.GetContainerNumSlots) == "function" then
    return api.GetContainerNumSlots(bagID) or 0
  end
  return 0
end

local function getContainerSlotInfo(api, bagID, slot)
  if type(api.C_Container) == "table" and type(api.C_Container.GetContainerItemInfo) == "function" then
    local info = api.C_Container.GetContainerItemInfo(bagID, slot)
    if type(info) ~= "table" then
      return nil
    end
    local link = info.hyperlink
    if not link and type(api.C_Container.GetContainerItemLink) == "function" then
      link = api.C_Container.GetContainerItemLink(bagID, slot)
    end
    local itemID = info.itemID or parseItemID(api, link)
    return itemID, info.stackCount or 1, info.isBound == true, link
  end

  if type(api.GetContainerItemInfo) == "function" then
    local _, itemCount, _, _, _, _, itemLink, _, _, itemID, isBound = api.GetContainerItemInfo(bagID, slot)
    if not itemCount and not itemLink and not itemID then
      return nil
    end
    if not itemLink and type(api.GetContainerItemLink) == "function" then
      itemLink = api.GetContainerItemLink(bagID, slot)
    end
    local resolvedID = itemID or parseItemID(api, itemLink)
    return resolvedID, itemCount or 1, isBound == true, itemLink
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
  if type(api.GetItemInfo) == "function" then
    local n, _, _, _, _, _, _, _, _, _, sellPrice, itemClassID, _, itemBindType =
      api.GetItemInfo(itemLink or itemID)
    name = n
    vendorPrice = sellPrice
    classID = itemClassID
    bindType = itemBindType
    if n == nil then
      uncached = true
    end
  end

  if classID == nil and type(api.GetItemInfoInstant) == "function" then
    local _, _, _, _, _, instantClassID = api.GetItemInfoInstant(itemLink or itemID)
    classID = instantClassID
  end

  if classID == QUEST_ITEM_CLASS_ID then
    return nil, nil, false
  end
  if bindType == BIND_ON_PICKUP or bindType == BIND_QUEST then
    return nil, nil, false
  end

  local resolvedName = name or fallbackName or parseNameFromLink(itemLink) or ("Item #" .. tostring(itemID))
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
    -- 6-return (name, itemID, texture, count, quality, canUse) has numeric col5; 5-return has boolean col5.
    if type(col5) == "number" then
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

local function scanOwnedAuctions(api, pendingIDs)
  local bucket = {}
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
      return nil, nil
    end

    local classToken = "UNKNOWN"
    if type(api.UnitClass) == "function" then
      local localizedClass, englishClass = api.UnitClass("player")
      classToken = englishClass or localizedClass or "UNKNOWN"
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
    charDB.assets[bucketName] = newBucket

    if NS.PriceAdapters then
      local totalValue = NS.PriceAdapters.ValueAssetMap(charDB.assets, resolvePriceEnv())
      charDB.assetsValue = totalValue
    end

    if NS.Rollup then
      NS.Rollup.SnapshotDay(realmDB, getNow())
    end
    bus:Fire("ASSETS_UPDATED", realmDB, collector._charName, bucketName)
  end

  function collector:GetRealmDB()
    return self._realmDB
  end

  function collector:ScanBags()
    local bagIDs = {}
    local maxBag = type(self._api.NUM_BAG_SLOTS) == "number" and self._api.NUM_BAG_SLOTS or 4
    for bagID = 0, maxBag do
      bagIDs[#bagIDs + 1] = bagID
    end
    commitBucket("bags", scanBagList(self._api, bagIDs, self._pendingItemIDs, "bags"))
  end

  function collector:ScanBank()
    local bagIDs = { type(self._api.BANK_CONTAINER) == "number" and self._api.BANK_CONTAINER or -1 }
    local firstBankBag = (type(self._api.NUM_BAG_SLOTS) == "number" and self._api.NUM_BAG_SLOTS or 4) + 1
    local numBankBags = type(self._api.NUM_BANKBAGSLOTS) == "number" and self._api.NUM_BANKBAGSLOTS or 6
    for bagID = firstBankBag, firstBankBag + numBankBags - 1 do
      bagIDs[#bagIDs + 1] = bagID
    end
    commitBucket("bank", scanBagList(self._api, bagIDs, self._pendingItemIDs, "bank"))
  end

  function collector:ScanMail()
    commitBucket("mail", scanMailInbox(self._api, self._pendingItemIDs))
  end

  function collector:ScanAuctions()
    commitBucket("auctions", scanOwnedAuctions(self._api, self._pendingItemIDs))
  end

  function collector:Start()
    bus:Register("PLAYER_LOGIN", function()
      self:ScanBags()
    end)
    bus:Register("PLAYER_ENTERING_WORLD", function()
      self:ScanBags()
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
    end)
    bus:Register("MAIL_CLOSED", function()
      self._inMail = false
    end)
    bus:Register("MAIL_INBOX_UPDATE", function()
      if self._inMail then
        self:ScanMail()
      end
    end)
    bus:Register("AUCTION_HOUSE_SHOW", function()
      self._inAuctionHouse = true
    end)
    bus:Register("AUCTION_HOUSE_CLOSED", function()
      self._inAuctionHouse = false
    end)
    bus:Register("AUCTION_OWNED_LIST_UPDATE", function()
      if self._inAuctionHouse then
        self:ScanAuctions()
      end
    end)
    bus:Register("GET_ITEM_INFO_RECEIVED", function(_, itemID, success)
      if not success or not itemID then
        return
      end
      local bucket = self._pendingItemIDs[itemID]
      if not bucket then
        return
      end
      self._pendingItemIDs[itemID] = nil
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
