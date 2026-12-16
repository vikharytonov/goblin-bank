local T = ...

local SECONDS_PER_DAY = 86400

local function loadCore()
  local ns = {}
  T.loadModule("Core/Namespace.lua", ns)
  T.loadModule("Core/Money.lua", ns)
  T.loadModule("Core/Storage.lua", ns)
  T.loadModule("Core/Ledger.lua", ns)
  T.loadModule("Core/Rollup.lua", ns)
  return ns
end

local function makeRealmDB(NS)
  local db = NS.Storage.Init({})
  local realmDB = NS.Storage.GetRealmDB(db, "Firemaw", "Horde")
  local main = NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", 1765890000)
  main.money = 1250000
  main.assetsValue = 450000
  local bank = NS.Storage.EnsureCharacter(realmDB, "Bankalt", "MAGE", 1765890000)
  bank.money = 350000
  bank.assetsValue = 900000
  return realmDB
end

T.describe("Core/Rollup", function()
  T.test("DateKey formats UTC timestamps across day boundaries", function()
    local NS = loadCore()

    T.assertEqual(NS.Rollup.DateKey(0), "1970-01-01")
    -- 2025-12-16 00:00:00 UTC = 1765843200
    T.assertEqual(NS.Rollup.DateKey(1765843200), "2025-12-16")
    T.assertEqual(NS.Rollup.DateKey(1765843200 - 1), "2025-12-15")
    T.assertEqual(NS.Rollup.DateKey(1765843200 + SECONDS_PER_DAY - 1), "2025-12-16")
    T.assertEqual(NS.Rollup.DateKey(1765843200 + SECONDS_PER_DAY), "2025-12-17")
  end)

  T.test("SnapshotDay sums account-wide liquid gold and assets across characters", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)
    local nowTs = 1765843200 + 3600 -- 2025-12-16 01:00:00 UTC

    local day = NS.Rollup.SnapshotDay(realmDB, nowTs)
    T.assertEqual(day.endLiquid, 1600000)
    T.assertEqual(day.endAssets, 1350000)
    T.assertTableEqual(day.byChar, {})
    T.assertEqual(realmDB.dailyRollups["2025-12-16"], day)

    -- Existing byChar is preserved when SnapshotDay updates balances later the same day
    day.byChar.Mainchar = { income = 5000, expense = 1000, byCat = { quest = 5000, repair = -1000 } }
    realmDB.characters.Mainchar.money = 1300000
    realmDB.characters.Bankalt.assetsValue = nil

    local updated = NS.Rollup.SnapshotDay(realmDB, nowTs + 7200)
    T.assertEqual(updated, day)
    T.assertEqual(updated.endLiquid, 1650000)
    T.assertEqual(updated.endAssets, 450000)
    T.assertEqual(updated.byChar.Mainchar.income, 5000)
    T.assertEqual(updated.byChar.Mainchar.byCat.repair, -1000)
  end)

  T.test("SnapshotDay handles empty characters table", function()
    local NS = loadCore()
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Firemaw", "Alliance")

    local day = NS.Rollup.SnapshotDay(realmDB, 1765843200)
    T.assertEqual(day.endLiquid, 0)
    T.assertEqual(day.endAssets, 0)
    T.assertTableEqual(day.byChar, {})
  end)

  T.test("Prune with retentionDays == 0 or negative prunes nothing", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)
    local nowTs = 1765843200

    NS.Ledger.RecordDelta(realmDB, "Mainchar", 10000, { cat = "quest" }, nowTs - 200 * SECONDS_PER_DAY)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -500, { cat = "repair" }, nowTs - 10 * SECONDS_PER_DAY)

    T.assertEqual(NS.Rollup.Prune(realmDB, 0, nowTs), 0)
    T.assertEqual(NS.Rollup.Prune(realmDB, -5, nowTs), 0)
    T.assertEqual(#realmDB.ledger, 2)
    T.assertTableEqual(realmDB.dailyRollups, {})
  end)

  T.test("Prune enforces exact cutoff boundary and preserves order of kept entries", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)
    local nowTs = 1765843200 -- 2025-12-16 00:00:00 UTC
    local retentionDays = 90
    local cutoffTs = nowTs - retentionDays * SECONDS_PER_DAY

    local oldEntry = NS.Ledger.RecordDelta(realmDB, "Mainchar", 1000, { cat = "loot" }, cutoffTs - 1)
    local exactEntry = NS.Ledger.RecordDelta(realmDB, "Mainchar", 2000, { cat = "quest" }, cutoffTs)
    local newerEntry = NS.Ledger.RecordDelta(realmDB, "Mainchar", 3000, { cat = "ah_sale" }, cutoffTs + 1)

    local pruned = NS.Rollup.Prune(realmDB, retentionDays, nowTs)
    T.assertEqual(pruned, 1)
    T.assertEqual(#realmDB.ledger, 2)
    T.assertEqual(realmDB.ledger[1].id, exactEntry.id)
    T.assertEqual(realmDB.ledger[2].id, newerEntry.id)

    local oldDateKey = NS.Rollup.DateKey(oldEntry.ts)
    local bucket = realmDB.dailyRollups[oldDateKey].byChar.Mainchar
    T.assertEqual(bucket.income, 1000)
    T.assertEqual(bucket.expense, 0)
    T.assertEqual(bucket.byCat.loot, 1000)
  end)

  T.test("Prune folds alt transfers into byCat, excludes from income/expense, keeps mail_postage", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)
    local nowTs = 1765843200
    local oldTs = nowTs - 100 * SECONDS_PER_DAY
    local oldDateKey = NS.Rollup.DateKey(oldTs)

    -- Pre-existing snapshot on that day must be preserved
    NS.Rollup.SnapshotDay(realmDB, oldTs)

    NS.Ledger.RecordDelta(realmDB, "Mainchar", 50000, { cat = "ah_sale" }, oldTs + 10)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 25000, { cat = "ah_sale" }, oldTs + 20)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -12000, { cat = "repair" }, oldTs + 30)
    NS.Ledger.RecordMailSend(realmDB, "Mainchar", "Bankalt", 500000, 30, oldTs + 40)
    NS.Ledger.RecordMailReceive(realmDB, "Bankalt", "Mainchar", 500000, nil, oldTs + 50)

    local pruned = NS.Rollup.Prune(realmDB, 90, nowTs)
    T.assertEqual(pruned, 6)
    T.assertEqual(#realmDB.ledger, 0)

    local day = realmDB.dailyRollups[oldDateKey]
    T.assertEqual(day.endLiquid, 1600000)
    T.assertEqual(day.endAssets, 1350000)

    local mainBucket = day.byChar.Mainchar
    T.assertEqual(mainBucket.income, 75000)
    T.assertEqual(mainBucket.expense, 12030)
    T.assertEqual(mainBucket.byCat.ah_sale, 75000)
    T.assertEqual(mainBucket.byCat.repair, -12000)
    T.assertEqual(mainBucket.byCat.transfer_out, -500000)
    T.assertEqual(mainBucket.byCat.mail_postage, -30)

    local bankBucket = day.byChar.Bankalt
    T.assertEqual(bankBucket.income, 0)
    T.assertEqual(bankBucket.expense, 0)
    T.assertEqual(bankBucket.byCat.transfer_in, 500000)
  end)

  T.test("Prune is idempotent and accumulates across multiple prune passes", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)
    local nowTs = 1765843200
    local day1Ts = nowTs - 120 * SECONDS_PER_DAY
    local day2Ts = nowTs - 95 * SECONDS_PER_DAY

    NS.Ledger.RecordDelta(realmDB, "Mainchar", 10000, { cat = "quest" }, day1Ts + 100)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -2500, { cat = "vendor_buy" }, day2Ts + 100)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 4000, { cat = "loot" }, nowTs - 10 * SECONDS_PER_DAY)

    T.assertEqual(NS.Rollup.Prune(realmDB, 90, nowTs), 2)
    T.assertEqual(NS.Rollup.Prune(realmDB, 90, nowTs), 0)

    local day1Key = NS.Rollup.DateKey(day1Ts)
    local day2Key = NS.Rollup.DateKey(day2Ts)
    T.assertEqual(realmDB.dailyRollups[day1Key].byChar.Mainchar.income, 10000)
    T.assertEqual(realmDB.dailyRollups[day2Key].byChar.Mainchar.expense, 2500)
    T.assertEqual(#realmDB.ledger, 1)

    -- Add another entry on day1 and re-prune to verify additive folding
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 5000, { cat = "quest" }, day1Ts + 200)
    T.assertEqual(NS.Rollup.Prune(realmDB, 90, nowTs), 1)
    T.assertEqual(realmDB.dailyRollups[day1Key].byChar.Mainchar.income, 15000)
    T.assertEqual(realmDB.dailyRollups[day1Key].byChar.Mainchar.byCat.quest, 15000)
  end)

  T.test("rejects invalid arguments cleanly", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)

    T.assertThrows(function() NS.Rollup.DateKey(nil) end, "ts must be")
    T.assertThrows(function() NS.Rollup.DateKey(0 / 0) end, "ts must be")
    T.assertThrows(function() NS.Rollup.DateKey(math.huge) end, "ts must be")

    T.assertThrows(function() NS.Rollup.SnapshotDay(nil, 1765843200) end, "realmDB must be")
    T.assertThrows(function() NS.Rollup.SnapshotDay(realmDB, nil) end, "nowTs must be")

    T.assertThrows(function() NS.Rollup.Prune(nil, 90, 1765843200) end, "realmDB must be")
    T.assertThrows(function() NS.Rollup.Prune(realmDB, nil, 1765843200) end, "retentionDays must be")
    T.assertThrows(function() NS.Rollup.Prune(realmDB, 0 / 0, 1765843200) end, "retentionDays must be")
    T.assertThrows(function() NS.Rollup.Prune(realmDB, 1.5, 1765843200) end, "retentionDays must be")
    T.assertThrows(function() NS.Rollup.Prune(realmDB, 90, nil) end, "nowTs must be")
  end)
end)
