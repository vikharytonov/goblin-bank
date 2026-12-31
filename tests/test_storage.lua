local T = ...

local function loadCore()
  local ns = {}
  T.loadModule("Core/Namespace.lua", ns)
  T.loadModule("Core/Money.lua", ns)
  T.loadModule("Core/Storage.lua", ns)
  return ns
end

T.describe("Core/Storage", function()
  T.test("Init creates fresh schema v1 DB with default settings when rawDB is nil", function()
    local NS = loadCore()
    local db = NS.Storage.Init(nil)
    T.assertEqual(db.schemaVersion, 1)
    T.assertTableEqual(db.settings, {
      retentionDays = 90,
      minimapAngle = 220,
      showMinimap = true,
      syncTrackedRecipes = false,
    })
    T.assertTableEqual(db.realms, {})
  end)

  T.test("Init preserves existing user values including false and 0 while backfilling missing keys", function()
    local NS = loadCore()
    local rawDB = {
      settings = {
        retentionDays = 0,
        showMinimap = false,
      },
      realms = {
        ["Firemaw-Horde"] = {
          characters = { Thrall = { money = 5000 } },
          ledger = {},
          dailyRollups = {},
        },
      },
    }
    local db = NS.Storage.Init(rawDB)
    T.assertEqual(db, rawDB)
    T.assertEqual(db.schemaVersion, 1)
    T.assertEqual(db.settings.retentionDays, 0)
    T.assertEqual(db.settings.showMinimap, false)
    T.assertEqual(db.settings.minimapAngle, 220)
    T.assertEqual(db.realms["Firemaw-Horde"].characters.Thrall.money, 5000)
  end)

  T.test("GetRealmDB isolates realm and faction buckets cleanly without clobbering existing data", function()
    local NS = loadCore()
    local db = NS.Storage.Init({})

    local horde = NS.Storage.GetRealmDB(db, "Firemaw", "Horde")
    local alliance = NS.Storage.GetRealmDB(db, "Firemaw", "Alliance")

    T.assertNotEqual(horde, alliance)
    T.assertEqual(db.realms["Firemaw-Horde"], horde)
    T.assertEqual(db.realms["Firemaw-Alliance"], alliance)
    T.assertTableEqual(horde, {
      characters = {},
      ledger = {},
      dailyRollups = {},
      excludedChars = {},
      recipes = {},
      vendorPrices = {},
      conversions = {},
      planner = {
        activeItemID = nil,
        historyWindow = 60,
        tracked = {},
      },
      nextId = 0,
    })

    horde.nextId = 7
    local hordeAgain = NS.Storage.GetRealmDB(db, "Firemaw", "Horde")
    T.assertEqual(hordeAgain, horde)
    T.assertEqual(hordeAgain.nextId, 7)
    T.assertEqual(alliance.nextId, 0)
  end)

  T.test("EnsureCharacter registers new alts with default assets and updates existing alts safely", function()
    local NS = loadCore()
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Firemaw", "Horde")

    local created = NS.Storage.EnsureCharacter(realmDB, "Bankalt", "WARRIOR", 1765890000)
    T.assertTableEqual(created, {
      class = "WARRIOR",
      lastSeen = 1765890000,
      money = 0,
      assets = {
        bags = {},
        bank = {},
        mail = {},
        auctions = {},
      },
      assetsValue = 0,
    })

    created.money = 1245030
    created.assetsValue = 840000
    created.assets.bags[1234] = { name = "Runecloth", count = 20, vendorPrice = 400 }

    local updated = NS.Storage.EnsureCharacter(realmDB, "Bankalt", "WARRIOR", 1765893600)
    T.assertEqual(updated, created)
    T.assertEqual(updated.lastSeen, 1765893600)
    T.assertEqual(updated.money, 1245030)
    T.assertEqual(updated.assetsValue, 840000)
    T.assertEqual(updated.assets.bags[1234].count, 20)
  end)

  T.test("EnsureCharacter heals partial saved character records without wiping existing fields", function()
    local NS = loadCore()
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Firemaw", "Horde")
    realmDB.characters.Oldalt = {
      money = 99999,
      assets = { bags = { [42] = { name = "Copper Ore", count = 5, vendorPrice = 5 } } },
    }

    local healed = NS.Storage.EnsureCharacter(realmDB, "Oldalt", "MAGE", 1765900000)
    T.assertEqual(healed.class, "MAGE")
    T.assertEqual(healed.lastSeen, 1765900000)
    T.assertEqual(healed.money, 99999)
    T.assertEqual(healed.assetsValue, 0)
    T.assertEqual(healed.assets.bags[42].count, 5)
    T.assertTableEqual(healed.assets.bank, {})
    T.assertTableEqual(healed.assets.mail, {})
    T.assertTableEqual(healed.assets.auctions, {})
  end)

  T.test("validates invalid arguments cleanly", function()
    local NS = loadCore()
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Firemaw", "Horde")

    T.assertThrows(function() NS.Storage.Init("not-a-table") end, "table or nil")
    T.assertThrows(function() NS.Storage.GetRealmDB(nil, "Firemaw", "Horde") end, "db must be a table")
    T.assertThrows(function() NS.Storage.GetRealmDB(db, "", "Horde") end, "realm must be")
    T.assertThrows(function() NS.Storage.GetRealmDB(db, "Firemaw", "") end, "faction must be")
    T.assertThrows(function() NS.Storage.EnsureCharacter(nil, "Alt", "WARRIOR", 1) end, "realmDB must be")
    T.assertThrows(function() NS.Storage.EnsureCharacter(realmDB, "", "WARRIOR", 1) end, "charName must be")
    T.assertThrows(function() NS.Storage.EnsureCharacter(realmDB, "Alt", "WARRIOR", 0 / 0) end, "nowTs must be")
    T.assertThrows(function() NS.Storage.EnsureCharacter(realmDB, "Alt", "WARRIOR", math.huge) end, "nowTs must be")
  end)

  T.test("GetRealmDB derives nextId from existing ledger entries when healing partial realm bucket", function()
    local NS = loadCore()
    local db = NS.Storage.Init({
      realms = {
        ["Firemaw-Horde"] = {
          ledger = { { id = 3, amount = 100 }, { id = 11, amount = -50 } },
        },
      },
    })
    local realmDB = NS.Storage.GetRealmDB(db, "Firemaw", "Horde")
    T.assertEqual(realmDB.nextId, 11)
    T.assertTableEqual(realmDB.excludedChars, {})
  end)

  T.test("GetRealmDB preserves existing excludedChars map without wiping selections", function()
    local NS = loadCore()
    local db = NS.Storage.Init({
      realms = {
        ["Firemaw-Horde"] = {
          excludedChars = { Bankalt = true },
        },
      },
    })
    local realmDB = NS.Storage.GetRealmDB(db, "Firemaw", "Horde")
    T.assertTableEqual(realmDB.excludedChars, { Bankalt = true })
  end)
end)
