local T = ...
local WowMock = dofile("tests/wow_mock.lua")

local function loadAssetStack()
  local NS = {}
  T.loadModule("Core/Namespace.lua", NS)
  T.loadModule("Core/Money.lua", NS)
  T.loadModule("Core/Storage.lua", NS)
  T.loadModule("Core/Ledger.lua", NS)
  T.loadModule("Core/Rollup.lua", NS)
  T.loadModule("Core/PriceAdapters.lua", NS)
  T.loadModule("Collectors/EventBus.lua", NS)
  T.loadModule("Collectors/AssetCollector.lua", NS)
  return NS
end

local function makeLink(itemID, name)
  return string.format("|cffffffff|Hitem:%d::::::::60:::::::|h[%s]|h|r", itemID, name)
end

local function setupSession(opts)
  local cfg = type(opts) == "table" and opts or {}
  local NS = loadAssetStack()
  local mock = WowMock.New(cfg)
  local rawDB = cfg.rawDB or {}
  local bus = NS.EventBus.New(mock.api)
  local collector = NS.AssetCollector.New(bus, mock.api, function()
    return rawDB
  end, cfg.priceEnv)
  collector:Start()
  return NS, mock, bus, collector, rawDB
end

T.describe("Collectors/AssetCollector", function()
  T.test("snapshots bags, bank, mail, and active auctions while excluding soulbound and quest items", function()
    local priceEnv = {
      Auctionator = {
        API = {
          v1 = {
            GetAuctionPriceByItemID = function(_, itemID)
              if itemID == 13468 then
                return 500000 -- Black Lotus: 50g
              end
              if itemID == 13464 then
                return 20000 -- Golden Sansam: 2g
              end
              return nil
            end,
          },
        },
      },
    }

    local NS, mock, bus, collector = setupSession({
      nowTs = 1765890000,
      money = 100000,
      priceEnv = priceEnv,
    })

    local updates = 0
    bus:On("ASSETS_UPDATED", function()
      updates = updates + 1
    end)

    mock:DefineItem(13468, { name = "Black Lotus", vendorPrice = 1000, classID = 7, bindType = 0 })
    mock:DefineItem(13464, { name = "Golden Sansam", vendorPrice = 500, classID = 7, bindType = 0 })
    mock:DefineItem(6948, { name = "Hearthstone", vendorPrice = 0, classID = 0, bindType = 1 })
    mock:DefineItem(12345, { name = "Quest Relic", vendorPrice = 0, classID = 12, bindType = 0 })
    mock:DefineItem(2589, { name = "Linen Cloth", vendorPrice = 13, classID = 7, bindType = 0 })
    mock:DefineItem(19019, { name = "Bound Blade", vendorPrice = 10000, classID = 2, bindType = 2 })

    -- Bags: 2 stacks of Black Lotus (1 + 2 = 3), Hearthstone (BoP), Quest Relic (class 12), Bound Blade (isBound)
    mock:SetBagSlots(0, {
      { itemID = 13468, count = 1, isBound = false, itemLink = makeLink(13468, "Black Lotus") },
      { itemID = 6948, count = 1, isBound = true, itemLink = makeLink(6948, "Hearthstone") },
      { itemID = 12345, count = 1, isBound = false, itemLink = makeLink(12345, "Quest Relic") },
      { itemID = 19019, count = 1, isBound = true, itemLink = makeLink(19019, "Bound Blade") },
    })
    mock:SetBagSlots(1, {
      { itemID = 13468, count = 2, isBound = false, itemLink = makeLink(13468, "Black Lotus") },
    })

    -- Bank: 10 Golden Sansam in BANK_CONTAINER (-1) + 20 Linen Cloth in bank bag 5
    mock:SetBagSlots(-1, {
      { itemID = 13464, count = 10, isBound = false, itemLink = makeLink(13464, "Golden Sansam") },
      { itemID = 6948, count = 1, isBound = false, itemLink = makeLink(6948, "Hearthstone") },
    })
    mock:SetBagSlots(5, {
      { itemID = 2589, count = 20, isBound = false, itemLink = makeLink(2589, "Linen Cloth") },
    })

    -- Mail: 5 Golden Sansam (with nil itemLink using 6-return itemID!) + 1 Quest Relic (excluded)
    mock:SetInboxMail(1, {
      sender = "BankAlt",
      attachments = {
        [1] = { name = "Golden Sansam", itemID = 13464, count = 5, itemLink = nil },
        [2] = { name = "Quest Relic", itemID = 12345, count = 1, itemLink = makeLink(12345, "Quest Relic") },
      },
    })

    -- Active auctions: 1 live Black Lotus + 1 already-sold auction (saleStatus == 1, excluded)
    mock:SetOwnedAuctions({
      { itemID = 13468, name = "Black Lotus", count = 1, saleStatus = 0, itemLink = makeLink(13468, "Black Lotus") },
      {
        itemID = 13464,
        name = "Golden Sansam",
        count = 20,
        saleStatus = 1,
        itemLink = makeLink(13464, "Golden Sansam"),
      },
    })

    mock:FireEvent("PLAYER_LOGIN")
    mock:FireEvent("BANKFRAME_OPENED")
    mock:FireEvent("MAIL_SHOW")
    mock:FireEvent("MAIL_INBOX_UPDATE")
    mock:FireEvent("AUCTION_HOUSE_SHOW")
    mock:FireEvent("AUCTION_OWNED_LIST_UPDATE")

    local realmDB = collector:GetRealmDB()
    local charDB = realmDB.characters.Thrall

    T.assertTableEqual(charDB.assets.bags, {
      [13468] = { name = "Black Lotus", count = 3, vendorPrice = 1000 },
    })
    T.assertTableEqual(charDB.assets.bank, {
      [13464] = { name = "Golden Sansam", count = 10, vendorPrice = 500 },
      [2589] = { name = "Linen Cloth", count = 20, vendorPrice = 13 },
    })
    T.assertTableEqual(charDB.assets.mail, {
      [13464] = { name = "Golden Sansam", count = 5, vendorPrice = 500 },
    })
    T.assertTableEqual(charDB.assets.auctions, {
      [13468] = { name = "Black Lotus", count = 1, vendorPrice = 1000 },
    })

    T.assertEqual(charDB.assetsValue, 2300260)
    local todayKey = NS.FormatUTCDate(mock.state.nowTs)
    T.assertEqual(realmDB.dailyRollups[todayKey].endAssets, 2300260)
    T.assertEqual(updates, 4)
  end)

  T.test("closed bank, mail, and AH frames preserve existing snapshots across trailing events and zoning", function()
    local _, mock, _, collector = setupSession({ nowTs = 1765890000 })
    mock:DefineItem(2589, { name = "Linen Cloth", vendorPrice = 100, classID = 7, bindType = 0 })

    mock:SetBagSlots(0, {
      { itemID = 2589, count = 10, isBound = false, itemLink = makeLink(2589, "Linen Cloth") },
    })
    mock:SetBagSlots(-1, {
      { itemID = 2589, count = 50, isBound = false, itemLink = makeLink(2589, "Linen Cloth") },
    })
    mock:SetInboxMail(1, {
      sender = "BankAlt",
      attachments = {
        [1] = { name = "Linen Cloth", itemID = 2589, count = 5, itemLink = makeLink(2589, "Linen Cloth") },
      },
    })
    mock:SetOwnedAuctions({
      { itemID = 2589, name = "Linen Cloth", count = 20, saleStatus = 0, itemLink = makeLink(2589, "Linen Cloth") },
    })

    mock:FireEvent("PLAYER_LOGIN")
    mock:FireEvent("BANKFRAME_OPENED")
    mock:FireEvent("MAIL_SHOW")
    mock:FireEvent("MAIL_INBOX_UPDATE")
    mock:FireEvent("AUCTION_HOUSE_SHOW")
    mock:FireEvent("AUCTION_OWNED_LIST_UPDATE")

    -- Simulate zoning while frames were open; PLAYER_LEAVING_WORLD must clear all open flags.
    mock:FireEvent("PLAYER_LEAVING_WORLD")

    mock:SetBagSlots(0, {})
    mock:SetBagSlots(-1, {})
    mock.state.inbox = {}
    mock:SetOwnedAuctions({})

    mock:FireEvent("BAG_UPDATE_DELAYED")
    mock:FireEvent("PLAYERBANKSLOTS_CHANGED")
    mock:FireEvent("MAIL_INBOX_UPDATE")
    mock:FireEvent("AUCTION_OWNED_LIST_UPDATE")

    local charDB = collector:GetRealmDB().characters.Thrall
    T.assertTableEqual(charDB.assets.bags, {})
    T.assertEqual(charDB.assets.bank[2589].count, 50)
    T.assertEqual(charDB.assets.mail[2589].count, 5)
    T.assertEqual(charDB.assets.auctions[2589].count, 20)
    T.assertEqual(charDB.assetsValue, 7500)
  end)

  T.test("refreshes uncached items when GET_ITEM_INFO_RECEIVED arrives", function()
    local _, mock, _, collector = setupSession({ nowTs = 1765890000 })
    -- Item 9999 is not yet in GetItemInfo cache on login
    mock:SetBagSlots(0, {
      { itemID = 9999, count = 2, isBound = false, itemLink = makeLink(9999, "Mystery Herb") },
    })
    mock:FireEvent("PLAYER_LOGIN")
    local charDB = collector:GetRealmDB().characters.Thrall
    T.assertEqual(charDB.assets.bags[9999].vendorPrice, 0)
    T.assertEqual(charDB.assetsValue, 0)

    -- Item info arrives asynchronously
    mock:DefineItem(9999, { name = "Mystery Herb", vendorPrice = 250, classID = 7, bindType = 0 })
    mock:FireEvent("GET_ITEM_INFO_RECEIVED", 9999, true)

    T.assertEqual(charDB.assets.bags[9999].vendorPrice, 250)
    T.assertEqual(charDB.assetsValue, 500)
  end)

  T.test("supports legacy Classic GetContainerItemInfo with sparse slots, link-parsed IDs, and isBound", function()
    local _, mock, _, collector = setupSession({
      nowTs = 1765890000,
      useCContainer = false,
    })
    mock:DefineItem(2589, { name = "Linen Cloth", vendorPrice = 50, classID = 7, bindType = 0 })
    mock:DefineItem(19019, { name = "Bound Blade", vendorPrice = 10000, classID = 2, bindType = 2 })

    -- Sparse bag with numSlots = 4: slot 1 empty, slot 2 nil itemID (parsed from link), slot 4 bound
    mock:SetBagSlots(0, {
      numSlots = 4,
      [2] = { count = 4, isBound = false, itemLink = makeLink(2589, "Linen Cloth") },
      [4] = { itemID = 19019, count = 1, isBound = true, itemLink = makeLink(19019, "Bound Blade") },
    })

    mock:FireEvent("PLAYER_LOGIN")
    local charDB = collector:GetRealmDB().characters.Thrall
    T.assertTableEqual(charDB.assets.bags, {
      [2589] = { name = "Linen Cloth", count = 4, vendorPrice = 50 },
    })
    T.assertEqual(charDB.assetsValue, 200)
  end)

  T.test("handles empty-string GetRealmName and UnitFactionGroup without crashing", function()
    local _, mock, _, collector = setupSession({
      nowTs = 1765890000,
      realm = "",
      faction = "",
    })
    mock:FireEvent("PLAYER_LOGIN")
    T.assertNotNil(collector:GetRealmDB())
  end)

  T.test("values bags and filters BoP/quest items via C_Item when legacy GetItemInfo globals are nil", function()
    local _, mock, _, collector = setupSession({
      nowTs = 1765890000,
      charName = "John Alpha",
    })

    local origGetItemInfo = mock.api.GetItemInfo
    local origGetItemInfoInstant = mock.api.GetItemInfoInstant
    mock.api.GetItemInfo = nil
    mock.api.GetItemInfoInstant = nil
    mock.api.C_Item = {
      GetItemInfo = origGetItemInfo,
      GetItemInfoInstant = origGetItemInfoInstant,
    }
    mock.api.NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5

    mock:DefineItem(2589, { name = "Linen Cloth", vendorPrice = 13, classID = 7, bindType = 0 })
    mock:DefineItem(6948, { name = "Hearthstone", vendorPrice = 0, classID = 0, bindType = 1 })
    mock:DefineItem(12345, { name = "Quest Relic", vendorPrice = 500, classID = 12, bindType = 0 })
    mock:DefineItem(13468, { name = "Black Lotus", vendorPrice = 1000, classID = 7, bindType = 0 })

    mock:SetBagSlots(0, {
      { itemID = 2589, count = 10, isBound = false, itemLink = makeLink(2589, "Linen Cloth") },
      { itemID = 6948, count = 1, isBound = false, itemLink = makeLink(6948, "Hearthstone") },
      { itemID = 12345, count = 1, isBound = false, itemLink = makeLink(12345, "Quest Relic") },
    })
    mock:SetBagSlots(5, {
      { itemID = 13468, count = 2, isBound = false, itemLink = makeLink(13468, "Black Lotus") },
    })

    mock:FireEvent("PLAYER_LOGIN")
    local charDB = collector:GetRealmDB().characters["John Alpha"]
    T.assertTableEqual(charDB.assets.bags, {
      [2589] = { name = "Linen Cloth", count = 10, vendorPrice = 13 },
      [13468] = { name = "Black Lotus", count = 2, vendorPrice = 1000 },
    })
    T.assertEqual(charDB.assetsValue, 2130)
  end)

  T.test("tracks 3 characters with the same first name independently with separate bag values", function()
    local sharedDB = {}
    local chars = {
      { name = "John Alpha", itemID = 2589, itemName = "Linen Cloth", vendorPrice = 100, count = 2 },
      { name = "John Beta", itemID = 2592, itemName = "Wool Cloth", vendorPrice = 300, count = 3 },
      { name = "John Gamma", itemID = 4306, itemName = "Silk Cloth", vendorPrice = 500, count = 4 },
    }
    local lastRealmDB = nil

    for i = 1, #chars do
      local c = chars[i]
      local _, mock, _, collector = setupSession({
        nowTs = 1765890000 + i,
        charName = c.name,
        rawDB = sharedDB,
      })
      mock:DefineItem(c.itemID, { name = c.itemName, vendorPrice = c.vendorPrice, classID = 7, bindType = 0 })
      mock:SetBagSlots(0, {
        { itemID = c.itemID, count = c.count, isBound = false, itemLink = makeLink(c.itemID, c.itemName) },
      })
      mock:FireEvent("PLAYER_LOGIN")
      lastRealmDB = collector:GetRealmDB()
    end

    T.assertEqual(lastRealmDB.characters["John Alpha"].assetsValue, 200)
    T.assertEqual(lastRealmDB.characters["John Beta"].assetsValue, 900)
    T.assertEqual(lastRealmDB.characters["John Gamma"].assetsValue, 2000)
  end)

  T.test("combines two-return UnitName(player) into First Last for 3 characters with same first name", function()
    local sharedDB = {}
    local chars = {
      { first = "Orgrim", last = "Doomhammer", itemID = 2589, itemName = "Linen Cloth", vendorPrice = 100, count = 2 },
      { first = "Orgrim", last = "Frostwolf", itemID = 2592, itemName = "Wool Cloth", vendorPrice = 300, count = 3 },
      { first = "Orgrim", last = "Blackhand", itemID = 4306, itemName = "Silk Cloth", vendorPrice = 500, count = 4 },
    }
    local lastRealmDB = nil

    for i = 1, #chars do
      local c = chars[i]
      local _, mock, _, collector = setupSession({
        nowTs = 1765890000 + i,
        realm = "",
        faction = "Horde",
        charName = c.first,
        charSurname = c.last,
        rawDB = sharedDB,
      })
      mock:DefineItem(c.itemID, { name = c.itemName, vendorPrice = c.vendorPrice, classID = 7, bindType = 0 })
      mock:SetBagSlots(0, {
        { itemID = c.itemID, count = c.count, isBound = false, itemLink = makeLink(c.itemID, c.itemName) },
      })
      mock:FireEvent("PLAYER_LOGIN")
      lastRealmDB = collector:GetRealmDB()
    end

    T.assertNil(lastRealmDB.characters["Orgrim"])
    T.assertEqual(lastRealmDB.characters["Orgrim Doomhammer"].assetsValue, 200)
    T.assertEqual(lastRealmDB.characters["Orgrim Frostwolf"].assetsValue, 900)
    T.assertEqual(lastRealmDB.characters["Orgrim Blackhand"].assetsValue, 2000)
  end)

  T.test("snapshots modern C_AuctionHouse owned auctions via OWNED_AUCTIONS_UPDATED and skips sold", function()
    local _, mock, _, collector = setupSession({ nowTs = 1765890000 })
    local ah = mock:EnableModernAuctionHouse()
    -- Simulate modern WoW 16001 where legacy GetNumAuctionItems is absent
    mock.api.GetNumAuctionItems = nil
    mock.api.GetAuctionItemInfo = nil

    mock:DefineItem(13468, { name = "Black Lotus", vendorPrice = 1000, classID = 7, bindType = 0 })
    mock:DefineItem(14047, { name = "Runecloth", vendorPrice = 400, classID = 7, bindType = 0 })
    ah._ownedAuctions = {
      {
        auctionID = 1,
        itemKey = { itemID = 13468 },
        quantity = 2,
        status = 0,
        itemLink = makeLink(13468, "Black Lotus"),
      },
      {
        auctionID = 2,
        itemKey = { itemID = 14047 },
        quantity = 20,
        status = 1, -- sold, must be excluded
        itemLink = makeLink(14047, "Runecloth"),
      },
    }

    mock:FireEvent("PLAYER_LOGIN")
    mock:FireEvent("AUCTION_HOUSE_SHOW")
    T.assertEqual(ah._queryOwnedCalls, 1, "AUCTION_HOUSE_SHOW should trigger QueryOwnedAuctions")

    mock:FireEvent("OWNED_AUCTIONS_UPDATED")
    local charDB = collector:GetRealmDB().characters.Thrall
    T.assertTableEqual(charDB.assets.auctions, {
      [13468] = { name = "Black Lotus", count = 2, vendorPrice = 1000 },
    })
    T.assertEqual(charDB.assetsValue, 2000)

    -- Closing AH preserves snapshot across trailing OWNED_AUCTIONS_UPDATED
    mock:FireEvent("AUCTION_HOUSE_CLOSED")
    ah._ownedAuctions = {}
    mock:FireEvent("OWNED_AUCTIONS_UPDATED")
    T.assertEqual(charDB.assets.auctions[13468].count, 2)
  end)

  T.test("scans populated mailbox on MAIL_SHOW even without trailing MAIL_INBOX_UPDATE", function()
    local _, mock, _, collector = setupSession({ nowTs = 1765890000 })
    mock:DefineItem(13464, { name = "Golden Sansam", vendorPrice = 500, classID = 7, bindType = 0 })
    mock:SetInboxMail(1, {
      sender = "BankAlt",
      attachments = {
        [1] = { name = "Golden Sansam", itemID = 13464, count = 7, itemLink = makeLink(13464, "Golden Sansam") },
      },
    })

    mock:FireEvent("PLAYER_LOGIN")
    mock:FireEvent("MAIL_SHOW")
    local charDB = collector:GetRealmDB().characters.Thrall
    T.assertTableEqual(charDB.assets.mail, {
      [13464] = { name = "Golden Sansam", count = 7, vendorPrice = 500 },
    })
    T.assertEqual(charDB.assetsValue, 3500)
  end)

  T.test("tracks live UPDATE_PENDING_MAIL and ERR_AUCTION_SOLD_S and clears on mailbox/AH refresh", function()
    local _, mock, _, collector = setupSession({ nowTs = 1765890000 })
    local ah = mock:EnableModernAuctionHouse()
    mock:FireEvent("PLAYER_LOGIN")

    -- New mail arrives while away from mailbox
    mock.state.hasNewMail = true
    mock:FireEvent("UPDATE_PENDING_MAIL")
    local charDB = collector:GetRealmDB().characters.Thrall
    T.assertTrue(charDB.hasPendingMail, "UPDATE_PENDING_MAIL must flag hasPendingMail")

    -- AH sale system message arrives while out in the world
    mock:FireEvent("CHAT_MSG_SYSTEM", "A buyer has been found for your auction of Black Lotus.")
    mock:FireEvent("CHAT_MSG_SYSTEM", "A buyer has been found for your auction of Black Lotus.")
    T.assertNotNil(charDB.pendingSales)
    T.assertEqual(charDB.pendingSales["Black Lotus"], 2)

    -- Unrelated system message is ignored
    mock:FireEvent("CHAT_MSG_SYSTEM", "You are now Away: AFK")
    T.assertEqual(charDB.pendingSales["Black Lotus"], 2)

    -- Opening mailbox clears hasPendingMail after scan
    mock.state.hasNewMail = false
    mock:FireEvent("MAIL_SHOW")
    mock:FireEvent("MAIL_INBOX_UPDATE")
    T.assertNil(charDB.hasPendingMail, "scanning mailbox must clear hasPendingMail")

    -- Opening AH and refreshing owned auctions clears pendingSales
    ah._ownedAuctions = {}
    mock:FireEvent("AUCTION_HOUSE_SHOW")
    mock:FireEvent("OWNED_AUCTIONS_UPDATED")
    T.assertNil(charDB.pendingSales, "authoritative AH scan must clear pendingSales")
  end)

  T.test("ignores secret CHAT_MSG_SYSTEM payloads without recording pendingSales", function()
    local _, mock, _, collector = setupSession({ nowTs = 1765890000 })
    local secretMsg = "A buyer has been found for your auction of Black Lotus."
    mock.api.issecretvalue = function(value)
      return value == secretMsg
    end
    mock:FireEvent("PLAYER_LOGIN")

    mock:FireEvent("CHAT_MSG_SYSTEM", secretMsg)

    local charDB = collector:GetRealmDB().characters.Thrall
    T.assertNil(charDB.pendingSales)
  end)

  T.test("ignores secret GET_ITEM_INFO_RECEIVED and container slot values", function()
    local _, mock, _, collector = setupSession({ nowTs = 1765890000 })
    local secretID = 999991
    local secretLink = "|cffffffff|Hitem:999991::::::::60:::::::|h[Secret Boss Drop]|h|r"
    local secrets = {
      [secretID] = true,
      [secretLink] = true,
    }
    mock.api.issecretvalue = function(value)
      return secrets[value] == true
    end
    mock.api.C_Container = {
      GetContainerNumSlots = function(bagID)
        return bagID == 0 and 1 or 0
      end,
      GetContainerItemInfo = function()
        return {
          itemID = secretID,
          hyperlink = secretLink,
          stackCount = 1,
          isBound = false,
        }
      end,
    }

    mock:FireEvent("PLAYER_LOGIN")
    mock:FireEvent("GET_ITEM_INFO_RECEIVED", secretID, true)
    mock:FireEvent("BAG_UPDATE_DELAYED")

    local charDB = collector:GetRealmDB().characters.Thrall
    T.assertNil(charDB.assets.bags[secretID])
  end)
end)
