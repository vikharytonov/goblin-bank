local T = ...
local WowMock = dofile("tests/wow_mock.lua")

local function loadCollectorStack()
  local NS = {}
  T.loadModule("Core/Namespace.lua", NS)
  T.loadModule("Core/Money.lua", NS)
  T.loadModule("Core/Storage.lua", NS)
  T.loadModule("Core/Ledger.lua", NS)
  T.loadModule("Core/Rollup.lua", NS)
  T.loadModule("Collectors/EventBus.lua", NS)
  T.loadModule("Collectors/MoneyCollector.lua", NS)
  return NS
end

local function setupSession(opts)
  local cfg = type(opts) == "table" and opts or {}
  local NS = loadCollectorStack()
  local mock = WowMock.New(cfg)
  local rawDB = cfg.rawDB or {}
  local bus = NS.EventBus.New(mock.api)
  local collector = NS.MoneyCollector.New(bus, mock.api, function()
    return rawDB
  end)
  collector:Start()
  mock:FireEvent("PLAYER_LOGIN")
  return NS, mock, bus, collector, rawDB
end

T.describe("Collectors/EventBus & MoneyCollector", function()
  T.test("EventBus supports Register, Unregister during dispatch, Emit, and guards missing globals", function()
    local NS = loadCollectorStack()
    local mock = WowMock.New({
      env = {
        RepairAllItems = function() end,
      },
    })
    local bus = NS.EventBus.New(mock.api)
    local calls = 0
    local h1
    h1 = function()
      calls = calls + 1
      bus:Unregister("CUSTOM_EVENT", h1)
    end
    local h2 = function()
      calls = calls + 10
    end

    bus:Register("CUSTOM_EVENT", h1)
    bus:Register("CUSTOM_EVENT", h2)
    bus:Emit("CUSTOM_EVENT")
    T.assertEqual(calls, 11)
    bus:Emit("CUSTOM_EVENT")
    T.assertEqual(calls, 21)

    T.assertTrue(bus:Hook("RepairAllItems", function() end))
    T.assertFalse(bus:Hook("NonExistentGlobal", function() end))
    T.assertThrows(function() bus:Register(123, function() end) end, "Register requires")
    T.assertThrows(function() bus:Hook("RepairAllItems", "bad") end, "Hook requires")
  end)

  T.test("login initializes DB, registers character, snapshots day, and prunes old entries", function()
    local nowTs = 1765890000
    local rawDB = {
      schemaVersion = 1,
      settings = { retentionDays = 30, minimapAngle = 220, showMinimap = true },
      realms = {
        ["Doomhowl-Horde"] = {
          characters = {
            BankAlt = { class = "WARRIOR", lastSeen = nowTs - 100, money = 50000, assetsValue = 10000 },
          },
          ledger = {
            { id = 1, ts = nowTs - 40 * 86400, char = "Thrall", amount = 25000, cat = "loot" },
            { id = 2, ts = nowTs - 5 * 86400, char = "Thrall", amount = 10000, cat = "quest" },
          },
          dailyRollups = {},
          nextId = 2,
        },
      },
    }

    local NS, _, _, collector, db = setupSession({
      nowTs = nowTs,
      money = 123456,
      rawDB = rawDB,
    })

    local realmDB = collector:GetRealmDB()
    T.assertNotNil(realmDB)
    T.assertEqual(db.schemaVersion, NS.SCHEMA_VERSION)
    T.assertEqual(realmDB.characters.Thrall.money, 123456)
    T.assertEqual(realmDB.characters.Thrall.class, "SHAMAN")
    T.assertEqual(#realmDB.ledger, 1)
    T.assertEqual(realmDB.ledger[1].id, 2)

    local todayKey = NS.FormatUTCDate(nowTs)
    T.assertEqual(realmDB.dailyRollups[todayKey].endLiquid, 123456 + 50000)
    T.assertEqual(realmDB.dailyRollups[todayKey].endAssets, 10000)
  end)

  T.test("attributes merchant repair, buy with item metadata, ignores guild repair, and vendor sell", function()
    local NS, mock, _, collector = setupSession({ money = 500000 })
    local realmDB = collector:GetRealmDB()

    mock:FireEvent("MERCHANT_SHOW")
    -- Guild repair should not arm repair pending or hijack subsequent vendor buy.
    mock:SetRepairCost(5000)
    mock:CallRepairAllItems(true)

    mock:SetMerchantItem(1, {
      name = "Super Healing Potion",
      price = 10000,
      qty = 5,
      itemLink = "|cffffffff|Hitem:13446::::::::60:::::::|h[Super Healing Potion]|h|r",
    })
    mock:CallBuyMerchantItem(1, nil)

    -- Actual personal repair
    mock:SetRepairCost(4250)
    mock:CallRepairAllItems(false)

    -- Selling an item while merchant window is open produces a positive delta.
    mock:DefineItem(2589, { name = "Linen Cloth", vendorPrice = 1500, classID = 7, bindType = 0 })
    mock:SetBagSlots(0, {
      {
        itemID = 2589,
        count = 5,
        isBound = false,
        itemLink = "|cffffffff|Hitem:2589::::::::60:::::::|h[Linen Cloth]|h|r",
      },
    })
    if mock.api.C_Container and mock.api.C_Container.UseContainerItem then
      mock.api.C_Container.UseContainerItem(0, 1)
    end
    mock:AddMoney(7500)
    mock:FireEvent("MERCHANT_CLOSED")

    T.assertEqual(#realmDB.ledger, 3)

    T.assertEqual(realmDB.ledger[1].cat, NS.CATEGORIES.VENDOR_BUY)
    T.assertEqual(realmDB.ledger[1].amount, -10000)
    T.assertEqual(realmDB.ledger[1].itemID, 13446)
    T.assertEqual(realmDB.ledger[1].itemName, "Super Healing Potion")
    T.assertEqual(realmDB.ledger[1].qty, 5)

    T.assertEqual(realmDB.ledger[2].cat, NS.CATEGORIES.REPAIR)
    T.assertEqual(realmDB.ledger[2].amount, -4250)

    T.assertEqual(realmDB.ledger[3].cat, NS.CATEGORIES.VENDOR_SELL)
    T.assertEqual(realmDB.ledger[3].amount, 7500)
    T.assertEqual(realmDB.ledger[3].itemID, 2589)
    T.assertEqual(realmDB.ledger[3].itemName, "Linen Cloth")
    T.assertEqual(realmDB.ledger[3].qty, 5)
  end)

  T.test("SendMail splits alt transfers + postage, handles MAIL_FAILED, and recovers pre-cleared gold", function()
    local NS, mock, _, collector = setupSession({ money = 1000000 })
    local realmDB = collector:GetRealmDB()
    NS.Storage.EnsureCharacter(realmDB, "BankAlt", "WARRIOR", mock.state.nowTs)

    mock:FireEvent("MAIL_SHOW")
    mock:CallSendMail("BankAlt-Doomhowl", "Weekly deposit", "", 250000, 30)
    mock:CallSendMail("Stranger", "Craft tip", "", 50000, 30)
    mock:CallSendMail("BankAlt", "Item only", "", 0, 30)

    -- MAIL_FAILED clears pending so next delta is not misattributed
    mock.state.sendMailMoney = 10000
    mock.state.sendMailPrice = 30
    mock:FireEvent("SEND_MAIL_MONEY_CHANGED")
    mock.state.hooks.SendMail[1]("BankAlt", "Will fail", "")
    mock:FireEvent("MAIL_FAILED")
    mock:FireEvent("MAIL_CLOSED")
    mock:AddMoney(-100)

    T.assertEqual(#realmDB.ledger, 6)

    T.assertEqual(realmDB.ledger[1].cat, NS.CATEGORIES.TRANSFER_OUT)
    T.assertEqual(realmDB.ledger[1].amount, -250000)
    T.assertEqual(realmDB.ledger[2].cat, NS.CATEGORIES.MAIL_POSTAGE)
    T.assertEqual(realmDB.ledger[2].amount, -30)

    T.assertEqual(realmDB.ledger[3].cat, NS.CATEGORIES.MAIL_OUT)
    T.assertEqual(realmDB.ledger[3].amount, -50000)
    T.assertEqual(realmDB.ledger[4].cat, NS.CATEGORIES.MAIL_POSTAGE)
    T.assertEqual(realmDB.ledger[4].amount, -30)

    T.assertEqual(realmDB.ledger[5].cat, NS.CATEGORIES.MAIL_POSTAGE)
    T.assertEqual(realmDB.ledger[5].amount, -30)

    T.assertEqual(realmDB.ledger[6].cat, NS.CATEGORIES.OTHER_OUT)
    T.assertEqual(realmDB.ledger[6].amount, -100)
  end)

  T.test("TakeInboxMoney, TakeInboxItem, and AutoLootMailItem handle AH invoices, alt mail, and COD", function()
    local NS, mock, _, collector = setupSession({ money = 100000 })
    local realmDB = collector:GetRealmDB()
    NS.Storage.EnsureCharacter(realmDB, "BankAlt", "WARRIOR", mock.state.nowTs)

    mock:FireEvent("MAIL_SHOW")

    -- 1. AH Sale Invoice via TakeInboxMoney (even if buyer shares a name with an alt!)
    mock:SetInboxMail(1, {
      sender = "Auction House",
      subject = "Auction successful: Black Lotus",
      money = 950500,
      invoice = {
        invoiceType = "seller",
        itemName = "Black Lotus",
        playerName = "BankAlt",
        bid = 1000000,
        buyout = 1000000,
        deposit = 500,
        consignment = 50000,
        count = 1,
      },
    })
    mock:CallTakeInboxMoney(1)

    -- 2. Shift-click (AutoLootMailItem) incoming gold from known alt
    mock:SetInboxMail(2, {
      sender = "BankAlt",
      subject = "Raid consumes",
      money = 200000,
    })
    mock:CallAutoLootMailItem(2)

    -- 3. Incoming gold from external player
    mock:SetInboxMail(3, {
      sender = "Guildie",
      subject = "Split",
      money = 40000,
    })
    mock:CallTakeInboxMoney(3)

    -- 4. COD payment on TakeInboxItem with attachIndex
    mock:SetInboxMail(4, {
      sender = "Alchemist",
      subject = "Flask COD",
      codAmount = 150000,
      itemName = "Flask of the Titans",
      qty = 1,
      itemLink = "|cff1eff00|Hitem:13510::::::::60:::::::|h[Flask of the Titans]|h|r",
    })
    mock:CallTakeInboxItem(4, 1)

    mock:FireEvent("MAIL_CLOSED")

    T.assertEqual(#realmDB.ledger, 4)

    local ahEntry = realmDB.ledger[1]
    T.assertEqual(ahEntry.cat, NS.CATEGORIES.AH_SALE)
    T.assertEqual(ahEntry.amount, 950500)
    T.assertEqual(ahEntry.itemName, "Black Lotus")
    T.assertEqual(ahEntry.qty, 1)
    T.assertEqual(ahEntry.counterparty, "BankAlt")
    T.assertTrue(type(ahEntry.note) == "string" and string.find(ahEntry.note, "cut=50000", 1, true) ~= nil)
    T.assertTrue(string.find(ahEntry.note, "deposit=500", 1, true) ~= nil)

    T.assertEqual(realmDB.ledger[2].cat, NS.CATEGORIES.TRANSFER_IN)
    T.assertEqual(realmDB.ledger[2].amount, 200000)
    T.assertEqual(realmDB.ledger[2].counterparty, "BankAlt")

    T.assertEqual(realmDB.ledger[3].cat, NS.CATEGORIES.MAIL_IN)
    T.assertEqual(realmDB.ledger[3].amount, 40000)

    T.assertEqual(realmDB.ledger[4].cat, NS.CATEGORIES.MAIL_OUT)
    T.assertEqual(realmDB.ledger[4].amount, -150000)
    T.assertEqual(realmDB.ledger[4].itemID, 13510)
    T.assertEqual(realmDB.ledger[4].itemName, "Flask of the Titans")
  end)

  T.test("handles LoadOnDemand AH hooks, post-close trade/quest timing, loot race, and reconciliation", function()
    -- Start without AH globals to verify LoadOnDemand Blizzard_AuctionUI hooking.
    local lodEnv = {
      RepairAllItems = function() end,
      BuyMerchantItem = function() end,
      SendMail = function() end,
      TakeInboxMoney = function() end,
      TakeInboxItem = function() end,
      AutoLootMailItem = function() end,
      GetQuestReward = function() end,
      TakeTaxiNode = function() end,
      ConfirmTalentWipe = function() end,
    }
    local NS, mock, bus, collector = setupSession({ money = 500000, env = lodEnv })
    local realmDB = collector:GetRealmDB()
    local startMoney = mock.state.money
    local updates = 0
    bus:On("LEDGER_UPDATED", function()
      updates = updates + 1
    end)

    -- Load Blizzard_AuctionUI dynamically (Classic StartAuction + PlaceAuctionBid)
    lodEnv.PlaceAuctionBid = function() end
    lodEnv.StartAuction = function() end
    mock:FireEvent("ADDON_LOADED", "Blizzard_AuctionUI")

    mock:FireEvent("AUCTION_HOUSE_SHOW")
    mock:SetListAuctions({
      {
        name = "Flask of Supreme Power",
        count = 2,
        itemID = 13512,
        itemLink = "|cff1eff00|Hitem:13512::::::::60:::::::|h[Flask of Supreme Power]|h|r",
      },
    })
    mock:CallPlaceAuctionBid("list", 1, 80000)
    mock:CallStartAuction(50000, 60000, 2, 1200)
    mock:FireEvent("AUCTION_HOUSE_CLOSED")

    -- Trade where TRADE_CLOSED fires BEFORE PLAYER_MONEY
    mock.state.tradeTarget = "TradePal"
    mock:FireEvent("TRADE_SHOW")
    mock.state.targetTradeMoney = 35000
    mock:FireEvent("TRADE_MONEY_CHANGED")
    mock:FireEvent("TRADE_ACCEPT_UPDATE", 1, 1)
    mock:FireEvent("TRADE_CLOSED")
    mock:AddMoney(35000)

    -- Cancelled trade should NOT hijack next unrelated delta
    mock.state.tradeTarget = "CancelPal"
    mock:FireEvent("TRADE_SHOW")
    mock:FireEvent("TRADE_REQUEST_CANCEL")
    mock:FireEvent("TRADE_CLOSED")
    mock:AddMoney(-500)

    -- Quest where QUEST_FINISHED fires before PLAYER_MONEY
    mock:FireEvent("QUEST_TURNED_IN", 100, 0, 12000)
    mock:FireEvent("QUEST_FINISHED")
    mock:AddMoney(12000)

    -- Loot where PLAYER_MONEY fires before CHAT_MSG_MONEY (should not hijack later vendor sell)
    mock:FireEvent("LOOT_OPENED")
    mock:AddMoney(850)
    mock:FireEvent("CHAT_MSG_MONEY")
    mock:FireEvent("LOOT_CLOSED")

    -- Taxi via TakeTaxiNode after TAXIMAP_CLOSED
    mock:FireEvent("TAXIMAP_OPENED")
    mock:FireEvent("TAXIMAP_CLOSED")
    mock:CallTakeTaxiNode(1, 350)

    -- Trainer & Respec
    mock:FireEvent("TRAINER_SHOW")
    mock:AddMoney(-45000)
    mock:FireEvent("TRAINER_CLOSED")

    mock:FireEvent("CONFIRM_TALENT_WIPE")
    mock:AddMoney(-50000)

    -- Stale pending TTL expiry -> falls back to other_in
    mock:AdvanceTime(30)
    mock:AddMoney(999)

    -- Zero delta should not emit an entry
    mock:FireEvent("PLAYER_MONEY")

    local expectedCats = {
      NS.CATEGORIES.AH_BUY,
      NS.CATEGORIES.AH_DEPOSIT,
      NS.CATEGORIES.TRADE_IN,
      NS.CATEGORIES.OTHER_OUT,
      NS.CATEGORIES.QUEST,
      NS.CATEGORIES.LOOT,
      NS.CATEGORIES.SERVICE,
      NS.CATEGORIES.SERVICE,
      NS.CATEGORIES.SERVICE,
      NS.CATEGORIES.OTHER_IN,
    }

    T.assertEqual(#realmDB.ledger, #expectedCats)
    for i = 1, #expectedCats do
      T.assertEqual(realmDB.ledger[i].cat, expectedCats[i])
    end

    T.assertEqual(realmDB.ledger[1].itemID, 13512)
    T.assertEqual(realmDB.ledger[1].itemName, "Flask of Supreme Power")
    T.assertEqual(realmDB.ledger[1].qty, 2)
    T.assertEqual(realmDB.ledger[3].counterparty, "TradePal")
    T.assertEqual(updates, #expectedCats)
    T.assertEqual(startMoney + NS.Ledger.SumDeltas(realmDB, "Thrall"), mock.state.money)
    T.assertEqual(realmDB.characters.Thrall.money, mock.state.money)
  end)

  T.test("handles empty-string GetRealmName and UnitFactionGroup without crashing", function()
    local _, _, _, collector = setupSession({
      realm = "",
      faction = "",
      money = 4200,
    })
    local realmDB = collector:GetRealmDB()
    T.assertNotNil(realmDB)
    T.assertEqual(realmDB.characters.Thrall.money, 4200)
  end)

  T.test("captures itemID, itemName, and qty from modern C_AuctionHouse commodity and item purchases", function()
    local NS, mock, _, collector = setupSession({ money = 500000 })
    local realmDB = collector:GetRealmDB()
    local ah = mock:EnableModernAuctionHouse()
    mock:DefineItem(13468, { name = "Black Lotus", vendorPrice = 1000, classID = 7, bindType = 0 })
    mock:DefineItem(19019, { name = "Thunderfury", vendorPrice = 10000, classID = 2, bindType = 2 })

    mock:FireEvent("ADDON_LOADED", "Blizzard_AuctionHouseUI")
    mock:FireEvent("AUCTION_HOUSE_SHOW")

    -- Commodity purchase (e.g. herbs/ore/potions)
    ah.StartCommoditiesPurchase(13468, 3)
    ah.ConfirmCommoditiesPurchase(13468, 3, 150000)

    -- Item search + PlaceBid purchase
    ah.SendSearchQuery({ itemID = 19019 })
    ah.PlaceBid(98765, 100000)

    -- Commodity posting deposit
    ah.PostCommodity({}, 2, 1, 50000, 1200)

    mock:FireEvent("AUCTION_HOUSE_CLOSED")

    T.assertEqual(#realmDB.ledger, 3)

    T.assertEqual(realmDB.ledger[1].cat, NS.CATEGORIES.AH_BUY)
    T.assertEqual(realmDB.ledger[1].amount, -150000)
    T.assertEqual(realmDB.ledger[1].itemID, 13468)
    T.assertEqual(realmDB.ledger[1].itemName, "Black Lotus")
    T.assertEqual(realmDB.ledger[1].qty, 3)

    T.assertEqual(realmDB.ledger[2].cat, NS.CATEGORIES.AH_BUY)
    T.assertEqual(realmDB.ledger[2].amount, -100000)
    T.assertEqual(realmDB.ledger[2].itemID, 19019)
    T.assertEqual(realmDB.ledger[2].itemName, "Thunderfury")

    T.assertEqual(realmDB.ledger[3].cat, NS.CATEGORIES.AH_DEPOSIT)
    T.assertEqual(realmDB.ledger[3].amount, -1200)
  end)

  T.test("maps auctionID via ITEM_SEARCH_RESULTS_UPDATED and falls back to COMMODITY_SEARCH_RESULTS_UPDATED", function()
    local NS, mock, _, collector = setupSession({ money = 500000 })
    local realmDB = collector:GetRealmDB()
    local ah = mock:EnableModernAuctionHouse()
    mock:DefineItem(12808, { name = "Essence of Undeath", vendorPrice = 500, classID = 7, bindType = 0 })
    mock:DefineItem(14047, { name = "Runecloth", vendorPrice = 400, classID = 7, bindType = 0 })

    mock:FireEvent("AUCTION_HOUSE_SHOW")

    -- Non-commodity item search results populate auctionID -> itemID mapping without SendSearchQuery
    ah._searchResults[12808] = {
      { auctionID = 55501, quantity = 4 },
    }
    mock:FireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 12808 })
    ah.PlaceBid(55501, 40000)

    -- Commodity search event caches itemID even if PLAYER_MONEY fires without hook
    mock:FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 14047)
    mock:AddMoney(-12000)

    mock:FireEvent("AUCTION_HOUSE_CLOSED")

    T.assertEqual(#realmDB.ledger, 2)
    T.assertEqual(realmDB.ledger[1].cat, NS.CATEGORIES.AH_BUY)
    T.assertEqual(realmDB.ledger[1].itemID, 12808)
    T.assertEqual(realmDB.ledger[1].itemName, "Essence of Undeath")
    T.assertEqual(realmDB.ledger[1].qty, 4)

    T.assertEqual(realmDB.ledger[2].cat, NS.CATEGORIES.AH_BUY)
    T.assertEqual(realmDB.ledger[2].itemID, 14047)
    T.assertEqual(realmDB.ledger[2].itemName, "Runecloth")
  end)
end)
