local T = ...

local NS = {}
T.loadModule("Core/Namespace.lua", NS)
T.loadModule("Core/AuctionatorHistory.lua", NS)

local AH = NS.AuctionatorHistory

T.describe("Core/AuctionatorHistory", function()
    T.test("maps Auctionator day indices since 2020-01-01 to Mon..Sun weekdays", function()
      T.assertEqual(AH.DayIndexToWeekday(0), 3)
      T.assertEqual(AH.DayIndexToWeekday(1), 4)
      T.assertEqual(AH.DayIndexToWeekday(4), 7)
      T.assertEqual(AH.DayIndexToWeekday(5), 1)
      T.assertEqual(AH.DayIndexToWeekday(6), 2)
      T.assertEqual(AH.DayIndexToWeekday(7), 3)
      T.assertEqual(AH.WEEKDAYS[AH.DayIndexToWeekday(5)], "Mon")
      T.assertEqual(AH.WEEKDAYS[AH.DayIndexToWeekday(4)], "Sun")
    end)

    T.test("aggregates lowest, median, highest, avgPosted, and lowConfidence per weekday", function()
      local record = {
        m = 45,
        h = {
          ["5"] = 42,
          ["12"] = 46,
          ["19"] = 40,
          ["11"] = 52,
        },
        l = {
          ["5"] = 38,
          ["12"] = 46,
          ["19"] = 36,
          ["11"] = 48,
        },
        a = {
          ["5"] = 1000,
          ["12"] = 1400,
          ["19"] = 1200,
          ["11"] = 800,
        },
      }

      local result = AH.AggregateWeekdays(record, { windowDays = 0 })

      T.assertTrue(result.hasHistory)
      T.assertEqual(result.totalDays, 4)
      T.assertEqual(result.latestPrice, 45)

      local mon = result.weekdays[1]
      T.assertEqual(mon.day, "Mon")
      T.assertEqual(mon.n, 3)
      T.assertEqual(mon.lowest, 36)
      T.assertEqual(mon.median, 40)
      T.assertEqual(mon.highest, 46)
      T.assertEqual(mon.avgPosted, 1200)
      T.assertFalse(mon.lowConfidence)

      local sun = result.weekdays[7]
      T.assertEqual(sun.day, "Sun")
      T.assertEqual(sun.n, 1)
      T.assertEqual(sun.lowest, 48)
      T.assertEqual(sun.median, 50)
      T.assertEqual(sun.highest, 52)
      T.assertEqual(sun.avgPosted, 800)
      T.assertTrue(sun.lowConfidence)

      local tue = result.weekdays[2]
      T.assertEqual(tue.n, 0)
      T.assertNil(tue.median)
      T.assertNil(tue.avgPosted)
      T.assertTrue(tue.lowConfidence)
    end)

    T.test("enforces exact rolling window boundaries for 30d, 60d, and All (0)", function()
      local nowTs = AH.EPOCH_2020_01_01 + (100 * 86400)
      local record = {
        h = {
          ["40"] = 100,
          ["41"] = 200,
          ["70"] = 300,
          ["71"] = 400,
          ["100"] = 500,
        },
        a = {
          ["40"] = 10,
          ["41"] = 20,
          ["70"] = 30,
          ["71"] = 40,
          ["100"] = 50,
        },
      }

      local w30 = AH.AggregateWeekdays(record, { windowDays = 30, nowTs = nowTs })
      local w60 = AH.AggregateWeekdays(record, { windowDays = 60, nowTs = nowTs })
      local wAll = AH.AggregateWeekdays(record, { windowDays = 0, nowTs = nowTs })

      T.assertEqual(w30.totalDays, 2)
      T.assertEqual(w60.totalDays, 4)
      T.assertEqual(wAll.totalDays, 5)
    end)

    T.test("resolves item records by Realm-Faction key or Realm fallback and degrades cleanly when missing", function()
      local priceDB = {
        ["Forever EU"] = {
          ["18042"] = {
            m = 44,
            h = { ["5"] = 40, ["12"] = 44 },
            a = { ["5"] = 500, ["12"] = 700 },
          },
        },
      }

      local found = AH.GetItemHistory(priceDB, "Forever EU-Horde", 18042, {
        fallbackRealm = "Forever EU",
        windowDays = 0,
      })
      local missing = AH.GetItemHistory(priceDB, "Forever EU-Horde", 99999, {
        fallbackRealm = "Forever EU",
        windowDays = 60,
      })
      local nilDB = AH.GetItemHistory(nil, "Forever EU-Horde", 18042, { windowDays = 60 })

      T.assertTrue(found.hasHistory)
      T.assertEqual(found.weekdays[1].median, 42)
      T.assertFalse(missing.hasHistory)
      T.assertEqual(missing.totalDays, 0)
      T.assertTrue(missing.weekdays[1].lowConfidence)
      T.assertFalse(nilDB.hasHistory)
      T.assertEqual(#nilDB.weekdays, 7)
    end)

    T.test("ignores invalid, zero, negative, and NaN entries in Auctionator records", function()
      local nan = 0 / 0
      local record = {
        m = -5,
        h = { ["5"] = 0, ["12"] = -10, ["19"] = nan, ["26"] = 250, ["bad"] = 999 },
        l = { ["26"] = 250 },
        a = { ["26"] = 40, ["12"] = -3 },
      }

      local result = AH.AggregateWeekdays(record, { windowDays = 0 })

      T.assertTrue(result.hasHistory)
      T.assertEqual(result.totalDays, 1)
      T.assertNil(result.latestPrice)
      T.assertEqual(result.weekdays[1].median, 250)
      T.assertEqual(result.weekdays[1].avgPosted, 40)
    end)

    T.test("matches space-separated Auctionator realm keys and single-realm DB fallback", function()
      local spaceDB = {
        __dbversion = 8,
        ["Forever EU Horde"] = {
          ["18042"] = { m = 48, h = { ["5"] = 44, ["12"] = 48 }, a = { ["5"] = 1000, ["12"] = 1200 } },
        },
      }
      local r1 = AH.GetItemHistory(spaceDB, "Forever EU-Horde", 18042, {
        fallbackRealm = "Forever EU",
        windowDays = 0,
      })
      local r2 = AH.GetItemHistory(spaceDB, "OtherKey", 18042, {
        fallbackRealm = "OtherRealm",
        windowDays = 0,
      })

      T.assertTrue(r1.hasHistory)
      T.assertEqual(r1.weekdays[1].median, 46)
      T.assertTrue(r2.hasHistory)
      T.assertEqual(r2.weekdays[1].avgPosted, 1100)
    end)
  end)
