local T = ...

local DAY = 86400
-- Fixed UTC anchor: 2026-12-16 12:00:00 UTC
local NOW_TS = 1797422400
local TODAY_START = math.floor(NOW_TS / DAY) * DAY

local function loadCore()
  local ns = {}
  T.loadModule("Core/Namespace.lua", ns)
  T.loadModule("Core/Money.lua", ns)
  T.loadModule("Core/Storage.lua", ns)
  T.loadModule("Core/Ledger.lua", ns)
  T.loadModule("Core/Analytics.lua", ns)
  return ns
end

local function makeRealmDB(NS)
  local db = NS.Storage.Init({})
  local realmDB = NS.Storage.GetRealmDB(db, "Firemaw", "Horde")
  local main = NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS)
  main.money = 1200000
  main.assetsValue = 500000
  local alt = NS.Storage.EnsureCharacter(realmDB, "Bankalt", "MAGE", NOW_TS)
  alt.money = 300000
  alt.assetsValue = 250000
  return realmDB
end

T.describe("Core/Analytics", function()
  T.test("Summarize filters raw ledger entries by today, 7d, 30d, and all boundaries", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)

    -- Today (exact start of UTC day and nowTs)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 10000, { cat = "quest" }, TODAY_START)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -2000, { cat = "repair" }, NOW_TS)
    -- 1 second before today start (inside 7d, outside today)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 20000, { cat = "loot" }, TODAY_START - 1)
    -- Exact 7d boundary (inside 7d) and 1 second older (outside 7d, inside 30d)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 30000, { cat = "vendor_sell" }, NOW_TS - 7 * DAY)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 40000, { cat = "ah_sale" }, NOW_TS - 7 * DAY - 1)
    -- Exact 30d boundary (inside 30d) and 1 second older (only in all)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 50000, { cat = "mail_in" }, NOW_TS - 30 * DAY)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 60000, { cat = "trade_in" }, NOW_TS - 30 * DAY - 1)
    -- Future entry relative to NOW_TS (excluded from bounded periods)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 99999, { cat = "quest" }, NOW_TS + 1)

    local today = NS.Analytics.Summarize(realmDB, { period = "today", nowTs = NOW_TS })
    T.assertEqual(today.income, 10000)
    T.assertEqual(today.expense, 2000)
    T.assertEqual(today.netFlow, 8000)
    T.assertEqual(today.liquid, 1500000)
    T.assertEqual(today.assets, 750000)
    T.assertEqual(today.netWorth, 2250000)

    local week = NS.Analytics.Summarize(realmDB, { period = "7d", nowTs = NOW_TS })
    T.assertEqual(week.income, 60000)
    T.assertEqual(week.expense, 2000)
    T.assertEqual(week.netFlow, 58000)

    local month = NS.Analytics.Summarize(realmDB, { period = "30d", nowTs = NOW_TS })
    T.assertEqual(month.income, 150000)
    T.assertEqual(month.expense, 2000)
    T.assertEqual(month.netFlow, 148000)

    local all = NS.Analytics.Summarize(realmDB, { period = "all", nowTs = NOW_TS })
    T.assertEqual(all.income, 210000)
    T.assertEqual(all.expense, 2000)
    T.assertEqual(all.netFlow, 208000)
  end)

  T.test("Summarize excludes alt transfers account-wide while keeping mail_postage", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)

    NS.Ledger.RecordDelta(realmDB, "Mainchar", 100000, { cat = "ah_sale" }, NOW_TS - 100)
    NS.Ledger.RecordMailSend(realmDB, "Mainchar", "Bankalt", 500000, 30, NOW_TS - 50)
    NS.Ledger.RecordMailReceive(realmDB, "Bankalt", "Mainchar", 500000, nil, NOW_TS - 40)

    local acct = NS.Analytics.Summarize(realmDB, { period = "today", nowTs = NOW_TS })
    T.assertEqual(acct.income, 100000)
    T.assertEqual(acct.expense, 30)
    T.assertEqual(acct.netFlow, 99970)
    T.assertNil(acct.byCategory.transfer_out)
    T.assertNil(acct.byCategory.transfer_in)
    T.assertNotNil(acct.byCategory.mail_postage)
    T.assertEqual(acct.byCategory.mail_postage.amount, -30)
    T.assertEqual(acct.byCategory.mail_postage.absAmount, 30)
    T.assertEqual(acct.byCategory.mail_postage.share, 1)

    -- Even with includeTransfers = true, account-wide mode excludes internal transfers
    local acctForced = NS.Analytics.Summarize(realmDB, {
      period = "today",
      nowTs = NOW_TS,
      includeTransfers = true,
    })
    T.assertEqual(acctForced.income, 100000)
    T.assertEqual(acctForced.expense, 30)
    T.assertNil(acctForced.byCategory.transfer_out)
    T.assertNil(acctForced.byCategory.transfer_in)
  end)

  T.test("Summarize supports single-character filtering with optional transfer inclusion", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)

    NS.Ledger.RecordDelta(realmDB, "Mainchar", 50000, { cat = "quest" }, NOW_TS - 100)
    NS.Ledger.RecordMailSend(realmDB, "Mainchar", "Bankalt", 200000, 30, NOW_TS - 50)
    NS.Ledger.RecordMailReceive(realmDB, "Bankalt", "Mainchar", 200000, nil, NOW_TS - 40)
    NS.Ledger.RecordDelta(realmDB, "Bankalt", 10000, { cat = "ah_sale" }, NOW_TS - 30)

    -- Default single-character view excludes transfers
    local mainDefault = NS.Analytics.Summarize(realmDB, {
      period = "today",
      char = "Mainchar",
      nowTs = NOW_TS,
    })
    T.assertEqual(mainDefault.income, 50000)
    T.assertEqual(mainDefault.expense, 30)
    T.assertEqual(mainDefault.netFlow, 49970)
    T.assertEqual(mainDefault.liquid, 1200000)
    T.assertEqual(mainDefault.assets, 500000)
    T.assertEqual(mainDefault.netWorth, 1700000)
    T.assertNil(mainDefault.byCategory.transfer_out)

    -- Single-character view with includeTransfers = true includes transfer_out / transfer_in
    local mainWithXfer = NS.Analytics.Summarize(realmDB, {
      period = "today",
      char = "Mainchar",
      nowTs = NOW_TS,
      includeTransfers = true,
    })
    T.assertEqual(mainWithXfer.income, 50000)
    T.assertEqual(mainWithXfer.expense, 200030)
    T.assertEqual(mainWithXfer.netFlow, -150030)
    T.assertNotNil(mainWithXfer.byCategory.transfer_out)
    T.assertEqual(mainWithXfer.byCategory.transfer_out.amount, -200000)
    T.assertEqual(mainWithXfer.expenseCategories[1].cat, "transfer_out")
    T.assertEqual(mainWithXfer.expenseCategories[2].cat, "mail_postage")

    local altWithXfer = NS.Analytics.Summarize(realmDB, {
      period = "today",
      char = "Bankalt",
      nowTs = NOW_TS,
      includeTransfers = true,
    })
    T.assertEqual(altWithXfer.income, 210000)
    T.assertEqual(altWithXfer.expense, 0)
    T.assertEqual(altWithXfer.netFlow, 210000)
    T.assertEqual(altWithXfer.incomeCategories[1].cat, "transfer_in")
    T.assertEqual(altWithXfer.incomeCategories[2].cat, "ah_sale")
  end)

  T.test("Summarize merges dailyRollups and raw ledger with accurate shares and sorting", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)

    local date3DaysAgo = os.date("!%Y-%m-%d", NOW_TS - 3 * DAY)
    local date20DaysAgo = os.date("!%Y-%m-%d", NOW_TS - 20 * DAY)

    realmDB.dailyRollups[date3DaysAgo] = {
      endLiquid = 1000000,
      endAssets = 400000,
      byChar = {
        Mainchar = {
          income = 100000,
          expense = 25000,
          byCat = {
            ah_sale = 100000,
            repair = -25000,
            transfer_out = -50000,
          },
        },
        Bankalt = {
          income = 0,
          expense = 0,
          byCat = {
            transfer_in = 50000,
          },
        },
      },
    }
    realmDB.dailyRollups[date20DaysAgo] = {
      endLiquid = 800000,
      endAssets = 300000,
      byChar = {
        Mainchar = {
          income = 300000,
          expense = 75000,
          byCat = {
            quest = 300000,
            ah_buy = -75000,
          },
        },
      },
    }

    -- Raw ledger entries today
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 100000, { cat = "loot" }, NOW_TS - 10)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -25000, { cat = "vendor_buy" }, NOW_TS - 5)

    local week = NS.Analytics.Summarize(realmDB, { period = "7d", nowTs = NOW_TS })
    T.assertEqual(week.income, 200000)
    T.assertEqual(week.expense, 50000)
    T.assertEqual(week.netFlow, 150000)
    T.assertNil(week.byCategory.transfer_out)
    T.assertNil(week.byCategory.transfer_in)

    -- Tied absAmount (100000 vs 100000) breaks deterministically by category name ("ah_sale" < "loot")
    T.assertEqual(#week.incomeCategories, 2)
    T.assertEqual(week.incomeCategories[1].cat, "ah_sale")
    T.assertEqual(week.incomeCategories[1].share, 0.5)
    T.assertEqual(week.incomeCategories[1].label, "AH Sales")
    T.assertEqual(week.incomeCategories[1].direction, "income")
    T.assertEqual(week.incomeCategories[2].cat, "loot")
    T.assertEqual(week.incomeCategories[2].share, 0.5)

    T.assertEqual(#week.expenseCategories, 2)
    T.assertEqual(week.expenseCategories[1].cat, "repair")
    T.assertEqual(week.expenseCategories[1].share, 0.5)
    T.assertEqual(week.expenseCategories[2].cat, "vendor_buy")
    T.assertEqual(week.expenseCategories[2].share, 0.5)

    -- 30d includes both rollup days + raw ledger
    local month = NS.Analytics.Summarize(realmDB, { period = "30d", nowTs = NOW_TS })
    T.assertEqual(month.income, 500000)
    T.assertEqual(month.expense, 125000)
    T.assertEqual(month.incomeCategories[1].cat, "quest")
    T.assertEqual(month.incomeCategories[1].share, 0.6)
  end)

  T.test("DrillDownCategory aggregates by itemID, itemName, counterparty, and Other fallback", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)

    -- Same itemID across two sales (merges amount, qty, count)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 120000, {
      cat = "ah_sale",
      itemID = 14047,
      itemName = "Runecloth",
      qty = 20,
      counterparty = "BuyerA",
    }, NOW_TS - 100)
    NS.Ledger.RecordDelta(realmDB, "Bankalt", 80000, {
      cat = "ah_sale",
      itemID = 14047,
      itemName = "Runecloth",
      qty = 10,
      counterparty = "BuyerB",
    }, NOW_TS - 90)
    -- Item without itemID (groups by itemName)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 250000, {
      cat = "ah_sale",
      itemName = "Black Lotus",
      qty = 1,
    }, NOW_TS - 80)
    -- Counterparty fallback (no itemID or itemName)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 50000, {
      cat = "ah_sale",
      counterparty = "Auction House",
    }, NOW_TS - 70)
    -- Other fallback (no itemID, itemName, or counterparty)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 50000, {
      cat = "ah_sale",
    }, NOW_TS - 60)
    -- Outside period (excluded from today)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 900000, {
      cat = "ah_sale",
      itemID = 13468,
      itemName = "Old Lotus",
      qty = 5,
    }, NOW_TS - 10 * DAY)
    -- Different category (excluded)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 300000, {
      cat = "quest",
      itemName = "Quest Reward",
    }, NOW_TS - 50)

    local rows = NS.Analytics.DrillDownCategory(realmDB, "ah_sale", {
      period = "today",
      nowTs = NOW_TS,
    })
    T.assertEqual(#rows, 4)

    -- Sorted desc by absAmount: 250000, 200000, 50000 ("Other" < "counterparty:Auction House")
    T.assertEqual(rows[1].itemName, "Black Lotus")
    T.assertEqual(rows[1].amount, 250000)
    T.assertEqual(rows[1].absAmount, 250000)
    T.assertEqual(rows[1].qty, 1)
    T.assertEqual(rows[1].count, 1)

    T.assertEqual(rows[2].itemID, 14047)
    T.assertEqual(rows[2].itemName, "Runecloth")
    T.assertEqual(rows[2].amount, 200000)
    T.assertEqual(rows[2].absAmount, 200000)
    T.assertEqual(rows[2].qty, 30)
    T.assertEqual(rows[2].count, 2)

    T.assertEqual(rows[3].absAmount, 50000)
    T.assertEqual(rows[4].absAmount, 50000)
    T.assertTrue(rows[3].key < rows[4].key)

    -- Single-character drill-down
    local altRows = NS.Analytics.DrillDownCategory(realmDB, "ah_sale", {
      period = "today",
      char = "Bankalt",
      nowTs = NOW_TS,
    })
    T.assertEqual(#altRows, 1)
    T.assertEqual(altRows[1].itemID, 14047)
    T.assertEqual(altRows[1].amount, 80000)
    T.assertEqual(altRows[1].qty, 10)
    T.assertEqual(altRows[1].count, 1)
  end)

  T.test("GetChartSeries merges dailyRollups with today live balances in chronological order", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)

    local d40 = os.date("!%Y-%m-%d", NOW_TS - 40 * DAY)
    local d10 = os.date("!%Y-%m-%d", NOW_TS - 10 * DAY)
    local d2 = os.date("!%Y-%m-%d", NOW_TS - 2 * DAY)
    local todayDate = os.date("!%Y-%m-%d", NOW_TS)

    realmDB.dailyRollups[d40] = { endLiquid = 500000, endAssets = 100000, byChar = {} }
    realmDB.dailyRollups[d10] = { endLiquid = 900000, endAssets = 200000, byChar = {} }
    realmDB.dailyRollups[d2] = { endLiquid = 1100000, endAssets = 300000, byChar = {} }
    -- Stale rollup for today should be updated with live character balances (1500000 / 750000)
    realmDB.dailyRollups[todayDate] = { endLiquid = 1200000, endAssets = 400000, byChar = {} }

    local series7d = NS.Analytics.GetChartSeries(realmDB, "7d", NOW_TS)
    T.assertEqual(#series7d, 2)
    T.assertTableEqual(series7d[1], {
      date = d2,
      liquid = 1100000,
      assets = 300000,
      netWorth = 1400000,
    })
    T.assertTableEqual(series7d[2], {
      date = todayDate,
      liquid = 1500000,
      assets = 750000,
      netWorth = 2250000,
    })

    local series30d = NS.Analytics.GetChartSeries(realmDB, "30d", NOW_TS)
    T.assertEqual(#series30d, 3)
    T.assertEqual(series30d[1].date, d10)
    T.assertEqual(series30d[2].date, d2)
    T.assertEqual(series30d[3].date, todayDate)

    local seriesAll = NS.Analytics.GetChartSeries(realmDB, "all", NOW_TS)
    T.assertEqual(#seriesAll, 4)
    T.assertEqual(seriesAll[1].date, d40)
    T.assertEqual(seriesAll[4].date, todayDate)

    local seriesToday = NS.Analytics.GetChartSeries(realmDB, "today", NOW_TS)
    T.assertEqual(#seriesToday, 1)
    T.assertEqual(seriesToday[1].date, todayDate)
    T.assertEqual(seriesToday[1].netWorth, 2250000)

    -- Empty realmDB returns empty series
    local emptyDB = NS.Storage.GetRealmDB(NS.Storage.Init({}), "EmptyRealm", "Alliance")
    local emptySeries = NS.Analytics.GetChartSeries(emptyDB, "7d", NOW_TS)
    T.assertEqual(#emptySeries, 0)
  end)

  T.test("GetChartSeries skips pruned-only rollup days without balance snapshots", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)
    local prunedOnlyDay = os.date("!%Y-%m-%d", NOW_TS - 5 * DAY)
    local snapshotDay = os.date("!%Y-%m-%d", NOW_TS - 2 * DAY)
    local todayDate = os.date("!%Y-%m-%d", NOW_TS)

    realmDB.dailyRollups[prunedOnlyDay] = {
      byChar = {
        Thrall = { income = 50000, expense = 0, byCat = { ah_sale = 50000 } },
      },
    }
    realmDB.dailyRollups[snapshotDay] = {
      endLiquid = 1000000,
      endAssets = 500000,
      byChar = {},
    }

    local series = NS.Analytics.GetChartSeries(realmDB, "7d", NOW_TS)
    T.assertEqual(#series, 2)
    T.assertEqual(series[1].date, snapshotDay)
    T.assertEqual(series[2].date, todayDate)
  end)

  T.test("rejects invalid arguments cleanly", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)

    T.assertThrows(function() NS.Analytics.Summarize(nil, { period = "all" }) end, "realmDB must be")
    T.assertThrows(function() NS.Analytics.Summarize(realmDB, "bad") end, "opts must be")
    T.assertThrows(function() NS.Analytics.Summarize(realmDB, { period = "90d", nowTs = NOW_TS }) end, "period")
    T.assertThrows(function() NS.Analytics.Summarize(realmDB, { period = "today" }) end, "nowTs")
    T.assertThrows(function() NS.Analytics.Summarize(realmDB, { period = "7d", nowTs = 0 / 0 }) end, "nowTs")
    T.assertThrows(function() NS.Analytics.DrillDownCategory(realmDB, "", { period = "all" }) end, "category")
    T.assertThrows(function() NS.Analytics.GetChartSeries(realmDB, "bad", NOW_TS) end, "period")
    T.assertThrows(function() NS.Analytics.GetChartSeries(realmDB, "7d", nil) end, "nowTs")
  end)
end)
