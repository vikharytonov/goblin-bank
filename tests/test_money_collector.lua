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

  T.test("re-resolves realm bucket on PLAYER_ENTERING_WORLD when GetRealmName was empty at login", function()
    local sharedDB = {}
    local _, mock, _, collector = setupSession({
      realm = "",
      faction = "Horde",
      charName = "John Alpha",
      money = 12345,
      rawDB = sharedDB,
    })

    T.assertNotNil(sharedDB.realms["UnknownRealm-Horde"])

    mock.state.realm = "Doomhowl"
    mock:FireEvent("PLAYER_ENTERING_WORLD")

    local realmDB = collector:GetRealmDB()
    T.assertEqual(realmDB, sharedDB.realms["Doomhowl-Horde"])
    T.assertEqual(realmDB.characters["John Alpha"].money, 12345)
  end)

  T.test("combines two-return UnitName(player) into First Last and separates 3 same-first-name alts", function()
    local sharedDB = {}
    local chars = {
      { first = "Orgrim", last = "Doomhammer", money = 10000 },
      { first = "Orgrim", last = "Frostwolf", money = 25000 },
      { first = "Orgrim", last = "Blackhand", money = 50000 },
    }
    local lastRealmDB = nil

    for i = 1, #chars do
      local c = chars[i]
      local _, _, _, collector = setupSession({
        realm = "",
        faction = "Horde",
        charName = c.first,
        charSurname = c.last,
        money = c.money,
        rawDB = sharedDB,
      })
      T.assertEqual(collector:GetCharName(), c.first .. " " .. c.last)
      lastRealmDB = collector:GetRealmDB()
    end

    T.assertNil(lastRealmDB.characters["Orgrim"])
    T.assertEqual(lastRealmDB.characters["Orgrim Doomhammer"].money, 10000)
    T.assertEqual(lastRealmDB.characters["Orgrim Frostwolf"].money, 25000)
    T.assertEqual(lastRealmDB.characters["Orgrim Blackhand"].money, 50000)
  end)

  T.test("logs per-item records with exact copper for SellAllJunkItems and rapid UseContainerItem", function()
    local NS, mock, _, collector = setupSession({ money = 10000 })
    local realmDB = collector:GetRealmDB()
    local startMoney = mock.state.money

    mock.state.npcName = "Junk Buyer"
    mock:DefineItem(1001, { name = "Cracked Fang", quality = 0, vendorPrice = 15 })
    mock:DefineItem(1002, { name = "Ruined Pelt", quality = 0, vendorPrice = 25 })
    mock:DefineItem(1003, { name = "Good Cloth", quality = 1, vendorPrice = 100 })
    mock:SetBagSlots(0, {
      [1] = { itemID = 1001, count = 4 }, -- 60c
      [2] = { itemID = 1002, count = 3 }, -- 75c
      [3] = { itemID = 1003, count = 2 }, -- not junk (quality 1)
    })

    mock:FireEvent("MERCHANT_SHOW")
    -- Native Blizzard Sell All Junk coalesces into one PLAYER_MONEY (+135c) -> splits into 2 entries
    mock:CallSellAllJunkItems()

    T.assertEqual(#realmDB.ledger, 2)
    T.assertEqual(realmDB.ledger[1].cat, NS.CATEGORIES.VENDOR_SELL)
    T.assertEqual(realmDB.ledger[1].source, "sell_junk")
    T.assertEqual(realmDB.ledger[1].itemID, 1001)
    T.assertEqual(realmDB.ledger[1].itemName, "Cracked Fang")
    T.assertEqual(realmDB.ledger[1].qty, 4)
    T.assertEqual(realmDB.ledger[1].unitPrice, 15)
    T.assertEqual(realmDB.ledger[1].quality, 0)
    T.assertEqual(realmDB.ledger[1].amount, 60)
    T.assertEqual(realmDB.ledger[1].counterparty, "Junk Buyer")

    T.assertEqual(realmDB.ledger[2].cat, NS.CATEGORIES.VENDOR_SELL)
    T.assertEqual(realmDB.ledger[2].source, "sell_junk")
    T.assertEqual(realmDB.ledger[2].itemID, 1002)
    T.assertEqual(realmDB.ledger[2].itemName, "Ruined Pelt")
    T.assertEqual(realmDB.ledger[2].qty, 3)
    T.assertEqual(realmDB.ledger[2].unitPrice, 25)
    T.assertEqual(realmDB.ledger[2].quality, 0)
    T.assertEqual(realmDB.ledger[2].amount, 75)

    -- Rapid auto-sell addon calling UseContainerItem twice before 1 coalesced PLAYER_MONEY
    mock:DefineItem(1004, { name = "Chipped Claw", quality = 0, vendorPrice = 10 })
    mock:DefineItem(1005, { name = "Torn Fur", quality = 0, vendorPrice = 30 })
    mock:SetBagSlots(1, {
      [1] = { itemID = 1004, count = 5 }, -- 50c
      [2] = { itemID = 1005, count = 2 }, -- 60c
    })
    mock.api.C_Container.UseContainerItem(1, 1)
    mock.api.C_Container.UseContainerItem(1, 2)
    mock:AddMoney(110)

    T.assertEqual(#realmDB.ledger, 4)
    T.assertEqual(realmDB.ledger[3].itemID, 1004)
    T.assertEqual(realmDB.ledger[3].itemName, "Chipped Claw")
    T.assertEqual(realmDB.ledger[3].qty, 5)
    T.assertEqual(realmDB.ledger[3].amount, 50)
    T.assertEqual(realmDB.ledger[4].itemID, 1005)
    T.assertEqual(realmDB.ledger[4].itemName, "Torn Fur")
    T.assertEqual(realmDB.ledger[4].qty, 2)
    T.assertEqual(realmDB.ledger[4].amount, 60)

    -- Reconciles exact copper even if delta exceeds known queued prices
    mock:SetBagSlots(1, {
      [1] = { itemID = 1004, count = 2 }, -- 20c
    })
    mock:CallSellAllJunkItems(35) -- extra 15c remainder
    T.assertEqual(startMoney + NS.Ledger.SumDeltas(realmDB, "Thrall"), mock.state.money)
    mock:FireEvent("MERCHANT_CLOSED")
  end)

  T.test("logs AH deposit item metadata across rapid posts and queued batch AH sale mails", function()
    local NS, mock, _, collector = setupSession({ money = 200000 })
    local realmDB = collector:GetRealmDB()
    local startMoney = mock.state.money

    local ah = mock:EnableModernAuctionHouse()
    mock:DefineItem(13468, { name = "Black Lotus", quality = 2, vendorPrice = 500 })
    mock:DefineItem(14047, { name = "Runecloth", quality = 1, vendorPrice = 400 })
    mock:SetBagSlots(0, {
      [1] = { itemID = 13468, count = 3 },
      [2] = { itemID = 14047, count = 20 },
    })

    mock:FireEvent("AUCTION_HOUSE_SHOW")
    -- Two rapid AH posts queued before PLAYER_MONEY events arrive
    ah.PostCommodity({ bagID = 0, slotIndex = 1 }, 2, 3, 95000, 0)
    ah.PostItem({ bagID = 0, slotIndex = 2 }, 3, 20, 4000, 5000, 0)
    mock:AddMoney(-1500)
    mock:AddMoney(-400)

    -- Legacy StartAuction uses GetAuctionSellItemInfo
    mock.state.auctionSellItem = { name = "Arcane Crystal", count = 2, quality = 2 }
    mock:CallStartAuction(50000, 60000, 2, 300)
    mock:FireEvent("AUCTION_HOUSE_CLOSED")

    T.assertEqual(#realmDB.ledger, 3)
    T.assertEqual(realmDB.ledger[1].cat, NS.CATEGORIES.AH_DEPOSIT)
    T.assertEqual(realmDB.ledger[1].source, "ah_post")
    T.assertEqual(realmDB.ledger[1].itemID, 13468)
    T.assertEqual(realmDB.ledger[1].itemName, "Black Lotus")
    T.assertEqual(realmDB.ledger[1].qty, 3)
    T.assertEqual(realmDB.ledger[1].amount, -1500)

    T.assertEqual(realmDB.ledger[2].cat, NS.CATEGORIES.AH_DEPOSIT)
    T.assertEqual(realmDB.ledger[2].source, "ah_post")
    T.assertEqual(realmDB.ledger[2].itemID, 14047)
    T.assertEqual(realmDB.ledger[2].itemName, "Runecloth")
    T.assertEqual(realmDB.ledger[2].qty, 20)
    T.assertEqual(realmDB.ledger[2].amount, -400)

    T.assertEqual(realmDB.ledger[3].cat, NS.CATEGORIES.AH_DEPOSIT)
    T.assertEqual(realmDB.ledger[3].itemName, "Arcane Crystal")
    T.assertEqual(realmDB.ledger[3].qty, 2)
    T.assertEqual(realmDB.ledger[3].amount, -300)

    -- Rapid batch AH sale mail looting ("Open All") preserves both invoices
    mock:SetInboxMail(1, {
      sender = "Auction House",
      money = 190000,
      invoice = {
        invoiceType = "seller",
        itemName = "Black Lotus",
        playerName = "BuyerOne",
        deposit = 500,
        consignment = 10000,
        count = 2,
      },
    })
    mock:SetInboxMail(2, {
      sender = "Auction House",
      money = 4750,
      invoice = {
        invoiceType = "seller",
        itemName = "Runecloth",
        playerName = "BuyerTwo",
        deposit = 100,
        consignment = 250,
        count = 20,
      },
    })

    mock:FireEvent("MAIL_SHOW")
    -- Both TakeInboxMoney hooks fire before PLAYER_MONEY events arrive
    mock.state.hooks.TakeInboxMoney[1](1)
    mock.state.hooks.TakeInboxMoney[1](2)
    mock:AddMoney(190000)
    mock:AddMoney(4750)
    mock:FireEvent("MAIL_CLOSED")

    T.assertEqual(#realmDB.ledger, 5)
    local sale1 = realmDB.ledger[4]
    T.assertEqual(sale1.cat, NS.CATEGORIES.AH_SALE)
    T.assertEqual(sale1.source, "ah_sale")
    T.assertEqual(sale1.itemName, "Black Lotus")
    T.assertEqual(sale1.qty, 2)
    T.assertEqual(sale1.unitPrice, 95000)
    T.assertEqual(sale1.ahCut, 10000)
    T.assertEqual(sale1.ahDeposit, 500)
    T.assertEqual(sale1.counterparty, "BuyerOne")
    T.assertEqual(sale1.amount, 190000)

    local sale2 = realmDB.ledger[5]
    T.assertEqual(sale2.cat, NS.CATEGORIES.AH_SALE)
    T.assertEqual(sale2.source, "ah_sale")
    T.assertEqual(sale2.itemName, "Runecloth")
    T.assertEqual(sale2.qty, 20)
    T.assertEqual(sale2.ahCut, 250)
    T.assertEqual(sale2.ahDeposit, 100)
    T.assertEqual(sale2.counterparty, "BuyerTwo")
    T.assertEqual(sale2.amount, 4750)

    T.assertEqual(startMoney + NS.Ledger.SumDeltas(realmDB, "Thrall"), mock.state.money)
  end)

  T.test("logs Buyback, single-item repair, trainer skill, taxi destination, bank slot, and quest metadata", function()
    local NS, mock, _, collector = setupSession({ money = 500000 })
    local realmDB = collector:GetRealmDB()
    local startMoney = mock.state.money

    -- Merchant Buyback + single-item repair
    mock.state.npcName = "Armorer Grim"
    mock:DefineItem(2589, { name = "Linen Cloth", quality = 1, vendorPrice = 13 })
    mock.state.buybackItems[1] = {
      name = "Linen Cloth",
      price = 130,
      qty = 10,
      itemLink = "|cffffffff|Hitem:2589::::::::60:::::::|h[Linen Cloth]|h|r",
    }
    mock:FireEvent("MERCHANT_SHOW")
    mock:CallBuybackItem(1)

    mock.state.inRepairMode = true
    mock:AddMoney(-450)
    mock.state.inRepairMode = false
    mock:FireEvent("MERCHANT_CLOSED")

    -- Trainer service with skill name
    mock.state.npcName = "Warrior Trainer"
    mock.state.trainerServices[3] = { name = "Whirlwind", subText = "Rank 1" }
    mock:FireEvent("TRAINER_SHOW")
    mock:CallBuyTrainerService(3, 12000)
    mock:FireEvent("TRAINER_CLOSED")

    -- Taxi with destination node name
    mock.state.npcName = "Doras"
    mock.state.taxiNodes[5] = "Crossroads, The Barrens"
    mock:FireEvent("TAXIMAP_OPENED")
    mock:CallTakeTaxiNode(5, 85)
    mock:FireEvent("TAXIMAP_CLOSED")

    -- Bank bag slot purchase
    mock.state.npcName = "Banker Karus"
    mock:CallPurchaseSlot(100000)

    -- Quest reward with questID, title, and quest giver
    mock.state.npcName = "Thrall"
    mock.state.questTitle = "The Admiral's Orders"
    mock.state.questID = 830
    mock:FireEvent("QUEST_COMPLETE")
    mock:FireEvent("QUEST_TURNED_IN", 830, 5000, 25000)
    mock:AddMoney(25000)
    mock:FireEvent("QUEST_FINISHED")

    T.assertEqual(#realmDB.ledger, 6)

    T.assertEqual(realmDB.ledger[1].cat, NS.CATEGORIES.VENDOR_BUY)
    T.assertEqual(realmDB.ledger[1].source, "buyback")
    T.assertEqual(realmDB.ledger[1].itemID, 2589)
    T.assertEqual(realmDB.ledger[1].itemName, "Linen Cloth")
    T.assertEqual(realmDB.ledger[1].qty, 10)
    T.assertEqual(realmDB.ledger[1].unitPrice, 13)
    T.assertEqual(realmDB.ledger[1].counterparty, "Armorer Grim")

    T.assertEqual(realmDB.ledger[2].cat, NS.CATEGORIES.REPAIR)
    T.assertEqual(realmDB.ledger[2].source, "repair_item")
    T.assertEqual(realmDB.ledger[2].counterparty, "Armorer Grim")
    T.assertEqual(realmDB.ledger[2].amount, -450)

    T.assertEqual(realmDB.ledger[3].cat, NS.CATEGORIES.SERVICE)
    T.assertEqual(realmDB.ledger[3].source, "trainer")
    T.assertEqual(realmDB.ledger[3].note, "Whirlwind")
    T.assertEqual(realmDB.ledger[3].counterparty, "Warrior Trainer")

    T.assertEqual(realmDB.ledger[4].cat, NS.CATEGORIES.SERVICE)
    T.assertEqual(realmDB.ledger[4].source, "taxi")
    T.assertEqual(realmDB.ledger[4].note, "Crossroads, The Barrens")
    T.assertEqual(realmDB.ledger[4].counterparty, "Doras")

    T.assertEqual(realmDB.ledger[5].cat, NS.CATEGORIES.SERVICE)
    T.assertEqual(realmDB.ledger[5].source, "bank_slot")
    T.assertEqual(realmDB.ledger[5].note, "Bank Bag Slot")
    T.assertEqual(realmDB.ledger[5].amount, -100000)

    T.assertEqual(realmDB.ledger[6].cat, NS.CATEGORIES.QUEST)
    T.assertEqual(realmDB.ledger[6].source, "quest")
    T.assertEqual(realmDB.ledger[6].questID, 830)
    T.assertEqual(realmDB.ledger[6].note, "The Admiral's Orders")
    T.assertEqual(realmDB.ledger[6].counterparty, "Thrall")

    T.assertEqual(startMoney + NS.Ledger.SumDeltas(realmDB, "Thrall"), mock.state.money)
  end)

  T.test("upgrades late CHAT_MSG_MONEY and QUEST_TURNED_IN from other_in and tracks barber/transmog", function()
    local NS, mock, _, collector = setupSession({ money = 100000 })
    local realmDB = collector:GetRealmDB()
    local startMoney = mock.state.money

    -- Party/auto-loot where PLAYER_MONEY fires before CHAT_MSG_MONEY
    mock:AddMoney(420)
    T.assertEqual(realmDB.ledger[1].cat, NS.CATEGORIES.OTHER_IN)
    mock:FireEvent("CHAT_MSG_MONEY", "You loot 4 Silver, 20 Copper")
    T.assertEqual(realmDB.ledger[1].cat, NS.CATEGORIES.LOOT)
    T.assertEqual(realmDB.ledger[1].source, "loot")
    T.assertEqual(realmDB.ledger[1].note, "Coin Loot")

    -- Quest reward where PLAYER_MONEY fires before QUEST_TURNED_IN
    mock.state.questTitle = "Bounty on Murlocs"
    mock:AddMoney(8500)
    T.assertEqual(realmDB.ledger[2].cat, NS.CATEGORIES.OTHER_IN)
    mock:FireEvent("QUEST_TURNED_IN", 901, 1200, 8500)
    T.assertEqual(realmDB.ledger[2].cat, NS.CATEGORIES.QUEST)
    T.assertEqual(realmDB.ledger[2].source, "quest")
    T.assertEqual(realmDB.ledger[2].questID, 901)
    T.assertEqual(realmDB.ledger[2].note, "Bounty on Murlocs")

    -- Barber shop & Transmog service expenses
    mock:FireEvent("BARBER_SHOP_OPEN")
    mock:AddMoney(-1500)
    mock:FireEvent("BARBER_SHOP_CLOSE")

    mock:FireEvent("TRANSMOGRIFY_OPEN")
    mock:AddMoney(-3200)
    mock:FireEvent("TRANSMOGRIFY_CLOSE")

    T.assertEqual(realmDB.ledger[3].cat, NS.CATEGORIES.SERVICE)
    T.assertEqual(realmDB.ledger[3].source, "barber")
    T.assertEqual(realmDB.ledger[3].note, "Barber Shop")

    T.assertEqual(realmDB.ledger[4].cat, NS.CATEGORIES.SERVICE)
    T.assertEqual(realmDB.ledger[4].source, "transmog")
    T.assertEqual(realmDB.ledger[4].note, "Transmogrification")

    T.assertEqual(startMoney + NS.Ledger.SumDeltas(realmDB, "Thrall"), mock.state.money)
  end)

  T.test("classifies auto-loot after LOOT_CLOSED and rapid back-to-back loots as loot", function()
    local NS, mock, _, collector = setupSession({ money = 50000 })
    local realmDB = collector:GetRealmDB()
    local startMoney = mock.state.money

    -- Case 1: Auto-loot closes loot frame before PLAYER_MONEY arrives
    mock:FireEvent("LOOT_OPENED")
    mock:FireEvent("LOOT_CLOSED")
    mock:AddMoney(310)
    T.assertEqual(realmDB.ledger[1].cat, NS.CATEGORIES.LOOT)
    T.assertEqual(realmDB.ledger[1].note, "Coin Loot")

    -- Case 2: Mob 1 normal loot + Mob 2 within same second via CHAT_MSG_MONEY
    mock:FireEvent("LOOT_OPENED")
    mock:AddMoney(220)
    mock:FireEvent("CHAT_MSG_MONEY", "You loot 2 Silver, 20 Copper")
    mock:FireEvent("LOOT_CLOSED")
    mock:FireEvent("CHAT_MSG_MONEY", "You loot 1 Silver, 80 Copper")
    mock:AddMoney(180)
    T.assertEqual(realmDB.ledger[2].cat, NS.CATEGORIES.LOOT)
    T.assertEqual(realmDB.ledger[3].cat, NS.CATEGORIES.LOOT)

    -- Case 3: Two back-to-back party shared loots within same second (PLAYER_MONEY before CHAT_MSG_MONEY)
    mock:AddMoney(95)
    mock:FireEvent("CHAT_MSG_MONEY", "Your share of the loot is 95 Copper.")
    mock:AddMoney(105)
    mock:FireEvent("CHAT_MSG_MONEY", "Your share of the loot is 1 Silver, 5 Copper.")
    T.assertEqual(realmDB.ledger[4].cat, NS.CATEGORIES.LOOT)
    T.assertEqual(realmDB.ledger[5].cat, NS.CATEGORIES.LOOT)

    -- Case 4: Opening merchant right after LOOT_CLOSED must never hijack vendor_sell as loot
    mock:FireEvent("LOOT_OPENED")
    mock:FireEvent("LOOT_CLOSED")
    mock:FireEvent("MERCHANT_SHOW")
    mock:AddMoney(500)
    mock:FireEvent("MERCHANT_CLOSED")
    T.assertEqual(realmDB.ledger[6].cat, NS.CATEGORIES.VENDOR_SELL)

    T.assertEqual(startMoney + NS.Ledger.SumDeltas(realmDB, "Thrall"), mock.state.money)
  end)

  T.test("ignores secret UnitName(npc) values on merchant, quest, and trade events", function()
    local NS, mock, _, collector = setupSession({
      money = 10000,
      nowTs = 1765890000,
    })
    local secretNpc = "Secret Dungeon NPC"
    mock.api.issecretvalue = function(value)
      return value == secretNpc
    end
    mock.api.UnitName = function(unit)
      if unit == "npc" then
        return secretNpc, nil
      end
      return "Thrall", nil
    end

    mock:FireEvent("MERCHANT_SHOW")
    mock:AddMoney(250)
    mock:FireEvent("MERCHANT_CLOSED")

    mock:FireEvent("QUEST_COMPLETE")
    mock:AddMoney(500)

    mock:FireEvent("TRADE_SHOW")
    T.assertNil(collector._tradeTarget)
    mock:FireEvent("TRADE_CLOSED")

    local realmDB = collector:GetRealmDB()
    T.assertEqual(#realmDB.ledger, 2)
    T.assertEqual(realmDB.ledger[1].cat, NS.CATEGORIES.VENDOR_SELL)
    T.assertNil(realmDB.ledger[1].counterparty)
    T.assertEqual(realmDB.ledger[2].cat, NS.CATEGORIES.QUEST)
    T.assertNil(realmDB.ledger[2].counterparty)
  end)

  T.test("handles secret merchant, container, repair, and event payloads without errors", function()
    local NS, mock, _, collector = setupSession({
      money = 10000,
      nowTs = 1765890000,
    })
    local secretStr = "Secret Ale Mug"
    local secretLink = "|cffffffff|Hitem:11325::::::::60:::::::|h[Dark Iron Ale Mug]|h|r"
    local secretNum = 424242
    local secrets = {
      [secretStr] = true,
      [secretLink] = true,
      [secretNum] = true,
    }
    mock.api.issecretvalue = function(value)
      return secrets[value] == true
    end
    mock.api.GetMerchantItemInfo = function()
      return secretStr, nil, secretNum, secretNum, nil, nil, false
    end
    mock.api.GetMerchantItemLink = function()
      return secretLink
    end
    mock.api.GetRepairAllCost = function()
      return secretNum, true
    end
    mock.api.GetTitleText = function()
      return secretStr
    end
    mock.api.GetQuestID = function()
      return secretNum
    end

    mock:FireEvent("ADDON_LOADED", secretStr)
    mock:FireEvent("MERCHANT_SHOW")
    mock:CallBuyMerchantItem(1, secretNum)
    mock:AddMoney(-500)
    mock.api.C_Container.UseContainerItem(secretNum, 1)
    mock:CallRepairAllItems(false)
    mock:AddMoney(-200)
    mock:FireEvent("MERCHANT_CLOSED")
    mock:FireEvent("QUEST_TURNED_IN", secretNum, 0, secretNum)

    local realmDB = collector:GetRealmDB()
    T.assertEqual(#realmDB.ledger, 2)
    T.assertEqual(realmDB.ledger[1].cat, NS.CATEGORIES.VENDOR_BUY)
    T.assertNil(realmDB.ledger[1].itemName)
    T.assertNil(realmDB.ledger[1].itemID)
    T.assertEqual(realmDB.ledger[2].cat, NS.CATEGORIES.REPAIR)
  end)

  T.test("attributes C_Bank.PurchaseBankTab and BANKFRAME_OPENED as service even if MAIL_CLOSED missed", function()
    local cBank = {
      PurchaseBankTab = function() end,
    }
    local NS, mock, _, collector = setupSession({
      money = 5000000,
      nowTs = 1765890000,
      env = {
        C_Bank = cBank,
      },
    })
    local realmDB = collector:GetRealmDB()

    -- Simulate stale _inMail flag (e.g. MAIL_SHOW without trailing MAIL_CLOSED) before visiting the bank.
    mock:FireEvent("MAIL_SHOW")
    mock:FireEvent("BANKFRAME_OPENED")

    -- Purchase 2 bank tabs via modern C_Bank.PurchaseBankTab API.
    cBank.PurchaseBankTab(0)
    mock:AddMoney(-100000)
    cBank.PurchaseBankTab(0)
    mock:AddMoney(-250000)

    -- Unhooked negative delta while bank frame is open still classifies as bank_tab service, not mail_send.
    mock:AddMoney(-500000)
    mock:FireEvent("BANKFRAME_CLOSED")

    T.assertEqual(#realmDB.ledger, 3)
    for i = 1, 3 do
      T.assertEqual(realmDB.ledger[i].cat, NS.CATEGORIES.SERVICE)
      T.assertEqual(realmDB.ledger[i].source, "bank_tab")
      T.assertEqual(realmDB.ledger[i].note, "Bank Tab")
    end
    T.assertEqual(realmDB.ledger[1].amount, -100000)
    T.assertEqual(realmDB.ledger[2].amount, -250000)
    T.assertEqual(realmDB.ledger[3].amount, -500000)
  end)
end)
