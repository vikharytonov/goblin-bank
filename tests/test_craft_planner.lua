local T = ...

local NS = {}
T.loadModule("Core/Namespace.lua", NS)
T.loadModule("Core/Storage.lua", NS)
T.loadModule("Core/PriceAdapters.lua", NS)
T.loadModule("Core/AuctionatorHistory.lua", NS)
T.loadModule("Collectors/ProfessionCollector.lua", NS)
T.loadModule("Core/CraftPlanner.lua", NS)

local CP = NS.CraftPlanner
local AH = NS.AuctionatorHistory

local function makeWeekdayRecord(mediansByWeekday, postedByWeekday)
  local baseMonday = 5
  local h, l, a = {}, {}, {}
  for w = 1, 7 do
    local price = mediansByWeekday[w]
    if price then
      local d1 = baseMonday + (w - 1)
      local d2 = d1 + 7
      h[tostring(d1)] = price
      l[tostring(d1)] = price
      h[tostring(d2)] = price
      l[tostring(d2)] = price
      local p = postedByWeekday and postedByWeekday[w] or nil
      if p then
        a[tostring(d1)] = p
        a[tostring(d2)] = p
      end
    end
  end
  return { m = mediansByWeekday[1] or 100, h = h, l = l, a = a }
end

local function buildThoriumScenario()
  local db = NS.Storage.Init({})
  local realmDB = NS.Storage.GetRealmDB(db, "Forever", "Horde")

  realmDB.characters["MinerAlt"] = {
    class = "WARRIOR",
    money = 500000,
    assets = {
      bags = { [10620] = { name = "Thorium Ore", count = 120, vendorPrice = 50 } },
      bank = { [10620] = { name = "Thorium Ore", count = 80, vendorPrice = 50 } },
      mail = {},
      auctions = {},
    },
  }
  realmDB.characters["EngiAlt"] = {
    class = "HUNTER",
    money = 300000,
    assets = {
      bags = { [18042] = { name = "Thorium Headed Arrows", count = 4000, vendorPrice = 1 } },
      bank = {},
      mail = {},
      auctions = {},
    },
  }

  realmDB.recipes["MinerAlt"] = {
    [12359] = {
      itemID = 12359,
      name = "Thorium Bar",
      profession = "Mining",
      yield = 1,
      reagents = { { itemID = 10620, name = "Thorium Ore", qty = 1 } },
    },
  }
  realmDB.recipes["EngiAlt"] = {
    [15992] = {
      itemID = 15992,
      name = "Dense Blasting Powder",
      profession = "Engineering",
      yield = 1,
      reagents = { { itemID = 12365, name = "Dense Stone", qty = 2 } },
    },
    [15997] = {
      itemID = 15997,
      name = "Thorium Shells",
      profession = "Engineering",
      yield = 200,
      reagents = {
        { itemID = 12359, name = "Thorium Bar", qty = 2 },
        { itemID = 15992, name = "Dense Blasting Powder", qty = 1 },
      },
    },
  }

  local priceDB = {
    ["Forever-Horde"] = {
      -- Ore: cheapest Wed(3)=1950, Sat(6)=1950, Fri(5)=1980
      ["10620"] = makeWeekdayRecord(
        { 2200, 2150, 1950, 2100, 1980, 1950, 2300 },
        { 500, 500, 600, 500, 600, 600, 400 }
      ),
      -- Dense Stone: cheapest Tue(2)=400, Fri(5)=410, Sat(6)=430
      ["12365"] = makeWeekdayRecord(
        { 500, 400, 480, 490, 410, 430, 520 },
        { 600, 600, 600, 600, 600, 600, 400 }
      ),
      -- Intermediate Dense Blasting Powder is overpriced (1200 vs 2*410=820)
      ["15992"] = makeWeekdayRecord(
        { 1200, 1200, 1200, 1200, 1200, 1200, 1200 },
        { 100, 100, 100, 100, 100, 100, 100 }
      ),
      -- Thorium Bar
      ["12359"] = makeWeekdayRecord(
        { 2400, 2400, 2400, 2400, 2400, 2400, 2400 },
        { 200, 200, 200, 200, 200, 200, 200 }
      ),
      -- Arrows: peak Sun(7)=48, Mon(1)=42, Wed(3)=40; floor Thu(4)=32
      ["18042"] = makeWeekdayRecord(
        { 42, 36, 40, 32, 35, 37, 48 },
        { 50000, 40000, 40000, 30000, 40000, 40000, 60000 }
      ),
    },
  }

  return realmDB, priceDB
end

T.describe("Core/CraftPlanner", function()
  T.test("expands cross-alt BOM through virtual conversion and generates gross Mon..Sun schedule", function()
    local realmDB, priceDB = buildThoriumScenario()
    local nowTs = AH.EPOCH_2020_01_01 + (20 * 86400)

    local plan = CP.BuildPlan({
      realmDB = realmDB,
      outputItemID = 18042,
      weeklyTarget = 100000,
      windowDays = 0,
      nowTs = nowTs,
      priceDB = priceDB,
      realmKey = "Forever-Horde",
    })

    T.assertTrue(plan.ok)
    T.assertEqual(plan.craftsNeeded, 500)
    T.assertEqual(plan.actualOutputQty, 100000)
    T.assertEqual(plan.ownedOutput, 4000)
    T.assertEqual(plan.reagentOwned[10620], 200)

    -- Gross weekly target is NEVER reduced by owned stock: 500 crafts * 2 bars * 1 ore = 1000 Ore
    local totalOreScheduled = 0
    local totalStoneScheduled = 0
    local totalArrowsScheduled = 0
    for w = 1, 7 do
      local day = plan.schedule[w]
      for i = 1, #day.buys do
        if day.buys[i].itemID == 10620 then
          totalOreScheduled = totalOreScheduled + day.buys[i].qty
        elseif day.buys[i].itemID == 12365 then
          totalStoneScheduled = totalStoneScheduled + day.buys[i].qty
        end
      end
      if day.sell then
        totalArrowsScheduled = totalArrowsScheduled + day.sell.qty
      end
    end

    T.assertEqual(totalOreScheduled, 1000)
    T.assertEqual(totalStoneScheduled, 1000)
    T.assertEqual(totalArrowsScheduled, 100000)
    -- Thu (weekday 4) is floor (32c) -> must be Hold
    T.assertTrue(plan.schedule[4].hold)
    T.assertNil(plan.schedule[4].sell)
    T.assertTrue(plan.summary.netProfit > 0)
    T.assertTrue(plan.summary.roiPercent > 40)
  end)

  T.test("warns when user overrides an intermediate reagent to Buy on AH at a loss", function()
    local realmDB, priceDB = buildThoriumScenario()
    local nowTs = AH.EPOCH_2020_01_01 + (20 * 86400)

    local plan = CP.BuildPlan({
      realmDB = realmDB,
      outputItemID = 18042,
      weeklyTarget = 100000,
      windowDays = 0,
      nowTs = nowTs,
      priceDB = priceDB,
      realmKey = "Forever-Horde",
      reagentModes = { [15992] = "ah" },
    })

    T.assertTrue(plan.ok)
    T.assertTrue(#plan.warnings >= 1)
    T.assertEqual(plan.warnings[1].itemID, 15992)
    T.assertTrue(plan.warnings[1].extraCopper > 0)
  end)

  T.test("advises Buy from Vendor for unlimited-stock vendor reagents and omits them from AH buy days", function()
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Forever", "Horde")
    realmDB.recipes["AlchAlt"] = {
      [13446] = {
        itemID = 13446,
        name = "Major Healing Potion",
        profession = "Alchemy",
        yield = 1,
        reagents = {
          { itemID = 13465, name = "Mountain Silversage", qty = 1 },
          { itemID = 18256, name = "Imbued Vial", qty = 1 },
        },
      },
    }
    realmDB.vendorPrices[18256] = { name = "Imbued Vial", buyPrice = 300, unlimited = true }
    local priceDB = {
      ["Forever-Horde"] = {
        ["13465"] = makeWeekdayRecord({ 5000, 4500, 4600, 5200, 4800, 4700, 5500 }, { 50, 50, 50, 50, 50, 50, 50 }),
        ["18256"] = makeWeekdayRecord({ 900, 900, 900, 900, 900, 900, 900 }, { 20, 20, 20, 20, 20, 20, 20 }),
        ["13446"] = makeWeekdayRecord({ 8000, 7500, 7800, 7000, 8200, 8400, 9000 }, { 40, 40, 40, 40, 40, 40, 40 }),
      },
    }

    local plan = CP.BuildPlan({
      realmDB = realmDB,
      outputItemID = 13446,
      weeklyTarget = 20,
      windowDays = 0,
      nowTs = AH.EPOCH_2020_01_01 + (20 * 86400),
      priceDB = priceDB,
      realmKey = "Forever-Horde",
    })

    T.assertTrue(plan.ok)
    T.assertEqual(#plan.vendorBuys, 1)
    T.assertEqual(plan.vendorBuys[1].itemID, 18256)
    T.assertEqual(plan.vendorBuys[1].qty, 20)
    T.assertEqual(plan.vendorBuys[1].unitPrice, 300)
    for w = 1, 7 do
      for i = 1, #plan.schedule[w].buys do
        T.assertNotEqual(plan.schedule[w].buys[i].itemID, 18256)
      end
    end
  end)

  T.test("applies realized ledger deposit drag and falls back to PriceAdapters when Auctionator is missing", function()
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Forever", "Horde")
    local nowTs = AH.EPOCH_2020_01_01 + (30 * 86400)
    realmDB.recipes["AlchAlt"] = {
      [13446] = {
        itemID = 13446,
        name = "Major Healing Potion",
        profession = "Alchemy",
        yield = 1,
        reagents = { { itemID = 13465, name = "Mountain Silversage", qty = 1 } },
      },
    }
    realmDB.ledger = {
      { id = 1, ts = nowTs - 86400, char = "AlchAlt", cat = "ah_sale", amount = 85000, itemID = 13446, qty = 10 },
      { id = 2, ts = nowTs - 86400, char = "AlchAlt", cat = "ah_deposit", amount = -5000, itemID = 13446, qty = 10 },
    }
    local resolver = NS.PriceAdapters.CreateResolver({
      tsm = function(itemID)
        if itemID == 13465 then return 4000 end
        if itemID == 13446 then return 9000 end
        return nil
      end,
    })

    local plan = CP.BuildPlan({
      realmDB = realmDB,
      outputItemID = 13446,
      weeklyTarget = 10,
      windowDays = 60,
      nowTs = nowTs,
      priceDB = nil,
      realmKey = "Forever-Horde",
      priceResolver = resolver,
    })

    T.assertTrue(plan.ok)
    T.assertTrue(plan.outputNoWeekdayHistory)
    T.assertEqual(plan.realized.soldQty, 10)
    T.assertEqual(plan.realized.lostDepositPerUnit, 500)
    T.assertEqual(plan.summary.expectedLostDeposits, 5000)
    T.assertEqual(plan.summary.totalMatCost, 40000)
  end)

  T.test("respects supply caps and falls back to 40/40/20 split when supply is sparse", function()
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Forever", "Horde")
    realmDB.recipes["EngiAlt"] = {
      [15992] = {
        itemID = 15992,
        name = "Dense Blasting Powder",
        profession = "Engineering",
        yield = 1,
        reagents = { { itemID = 12365, name = "Dense Stone", qty = 1 } },
      },
    }
    -- No posted supply recorded -> must fall back cleanly to 40/40/20 split
    local priceDB = {
      ["Forever-Horde"] = {
        ["12365"] = makeWeekdayRecord({ 500, 400, 410, 420, 600, 600, 600 }, nil),
        ["15992"] = makeWeekdayRecord({ 900, 800, 850, 700, 950, 920, 980 }, nil),
      },
    }

    local plan = CP.BuildPlan({
      realmDB = realmDB,
      outputItemID = 15992,
      weeklyTarget = 100,
      windowDays = 0,
      nowTs = AH.EPOCH_2020_01_01 + (20 * 86400),
      priceDB = priceDB,
      realmKey = "Forever-Horde",
    })

    T.assertTrue(plan.ok)
    T.assertEqual(plan.schedule[2].buys[1].qty, 40)
    T.assertEqual(plan.schedule[3].buys[1].qty, 40)
    T.assertEqual(plan.schedule[4].buys[1].qty, 20)
  end)
end)
