local T = ...

local function loadCore()
  local ns = {}
  T.loadModule("Core/Namespace.lua", ns)
  T.loadModule("Core/Money.lua", ns)
  T.loadModule("Core/Storage.lua", ns)
  T.loadModule("Core/Ledger.lua", ns)
  return ns
end

local function makeRealmDB(NS)
  local db = NS.Storage.Init({})
  local realmDB = NS.Storage.GetRealmDB(db, "Firemaw", "Horde")
  NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", 1765890000)
  NS.Storage.EnsureCharacter(realmDB, "Bankalt", "MAGE", 1765890000)
  return realmDB
end

T.describe("Core/Ledger", function()
  T.test("RecordDelta records exact non-zero delta with category and metadata", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)

    local entry = NS.Ledger.RecordDelta(realmDB, "Mainchar", -4520, {
      cat = "repair",
      counterparty = "Smith Argus",
      note = "Full repair",
    }, 1765890100)

    T.assertEqual(entry.id, 1)
    T.assertEqual(entry.ts, 1765890100)
    T.assertEqual(entry.char, "Mainchar")
    T.assertEqual(entry.amount, -4520)
    T.assertEqual(entry.cat, "repair")
    T.assertEqual(entry.counterparty, "Smith Argus")
    T.assertEqual(entry.note, "Full repair")
    T.assertEqual(#realmDB.ledger, 1)
    T.assertEqual(realmDB.nextId, 1)
  end)

  T.test("RecordDelta falls back to other_in and other_out when context or category is nil or unknown", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)

    local e1 = NS.Ledger.RecordDelta(realmDB, "Mainchar", 1500, nil, 1765890100)
    local e2 = NS.Ledger.RecordDelta(realmDB, "Mainchar", -750, {}, 1765890200)
    local e3 = NS.Ledger.RecordDelta(realmDB, "Mainchar", 300, { cat = "bogus_cat" }, 1765890300)
    local e4 = NS.Ledger.RecordDelta(realmDB, "Mainchar", -100, { cat = "bogus_cat" }, 1765890400)

    T.assertEqual(e1.cat, "other_in")
    T.assertEqual(e2.cat, "other_out")
    T.assertEqual(e3.cat, "other_in")
    T.assertEqual(e4.cat, "other_out")
    T.assertEqual(NS.Ledger.RecordDelta(realmDB, "Mainchar", 0, nil, 1765890500), nil)
    T.assertEqual(#realmDB.ledger, 4)
  end)

  T.test("IsKnownAlt detects same-realm/faction alts case-insensitively and strips realm suffix", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)

    T.assertTrue(NS.Ledger.IsKnownAlt(realmDB, "Mainchar", "Bankalt"))
    T.assertTrue(NS.Ledger.IsKnownAlt(realmDB, "Mainchar", "bankalt"))
    T.assertTrue(NS.Ledger.IsKnownAlt(realmDB, "Mainchar", "Bankalt-Firemaw"))
    T.assertFalse(NS.Ledger.IsKnownAlt(realmDB, "Mainchar", "Mainchar"))
    T.assertFalse(NS.Ledger.IsKnownAlt(realmDB, "Mainchar", "Stranger"))
    T.assertFalse(NS.Ledger.IsKnownAlt(realmDB, "Mainchar", nil))
    T.assertFalse(NS.Ledger.IsKnownAlt(realmDB, "Mainchar", ""))
  end)

  T.test("RecordMailSend splits alt-to-alt mail into transfer_out and mail_postage", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)

    local entries = NS.Ledger.RecordMailSend(realmDB, "Mainchar", "Bankalt", 500000, 30, 1765891000)
    T.assertEqual(#entries, 2)

    T.assertEqual(entries[1].cat, "transfer_out")
    T.assertEqual(entries[1].amount, -500000)
    T.assertEqual(entries[1].counterparty, "Bankalt")

    T.assertEqual(entries[2].cat, "mail_postage")
    T.assertEqual(entries[2].amount, -30)
    T.assertEqual(entries[2].counterparty, "Bankalt")

    T.assertEqual(NS.Ledger.SumDeltas(realmDB, "Mainchar"), -500030)
  end)

  T.test("RecordMailSend emits mail_out and mail_postage for external players and handles postage-only mail", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)

    local ext = NS.Ledger.RecordMailSend(realmDB, "Mainchar", "ExternalPlayer", 10000, 30, 1765891100)
    T.assertEqual(#ext, 2)
    T.assertEqual(ext[1].cat, "mail_out")
    T.assertEqual(ext[1].amount, -10000)
    T.assertEqual(ext[2].cat, "mail_postage")
    T.assertEqual(ext[2].amount, -30)

    local postageOnly = NS.Ledger.RecordMailSend(realmDB, "Mainchar", "Bankalt", 0, 30, 1765891200)
    T.assertEqual(#postageOnly, 1)
    T.assertEqual(postageOnly[1].cat, "mail_postage")
    T.assertEqual(postageOnly[1].amount, -30)

    local empty = NS.Ledger.RecordMailSend(realmDB, "Mainchar", "Bankalt", 0, 0, 1765891300)
    T.assertEqual(#empty, 0)
  end)

  T.test("RecordMailReceive emits transfer_in for known alts and ah_sale or mail_in otherwise", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)

    local fromAlt = NS.Ledger.RecordMailReceive(realmDB, "Bankalt", "Mainchar", 500000, nil, 1765892000)
    T.assertEqual(fromAlt.cat, "transfer_in")
    T.assertEqual(fromAlt.amount, 500000)
    T.assertEqual(fromAlt.counterparty, "Mainchar")

    local ahSale = NS.Ledger.RecordMailReceive(realmDB, "Bankalt", "Auction House", 245000, {
      cat = "ah_sale",
      itemID = 14047,
      itemName = "Runecloth",
      qty = 20,
    }, 1765892100)
    T.assertEqual(ahSale.cat, "ah_sale")
    T.assertEqual(ahSale.amount, 245000)
    T.assertEqual(ahSale.itemID, 14047)
    T.assertEqual(ahSale.itemName, "Runecloth")
    T.assertEqual(ahSale.qty, 20)

    local fromPlayer = NS.Ledger.RecordMailReceive(realmDB, "Bankalt", "Friend", 12000, nil, 1765892200)
    T.assertEqual(fromPlayer.cat, "mail_in")
    T.assertEqual(fromPlayer.amount, 12000)
    T.assertEqual(fromPlayer.counterparty, "Friend")
  end)

  T.test("guarantees 100% copper reconciliation across mixed transactions and alt transfers", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)

    local startMain = 1000000
    local startBank = 200000

    NS.Ledger.RecordDelta(realmDB, "Mainchar", 45000, { cat = "quest" }, 1765893000)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -12345, { cat = "repair" }, 1765893100)
    NS.Ledger.RecordMailSend(realmDB, "Mainchar", "Bankalt", 500000, 30, 1765893200)
    NS.Ledger.RecordMailReceive(realmDB, "Bankalt", "Mainchar", 500000, nil, 1765893300)
    NS.Ledger.RecordDelta(realmDB, "Bankalt", -500, nil, 1765893400)

    local endMain = startMain + 45000 - 12345 - 500000 - 30
    local endBank = startBank + 500000 - 500

    T.assertEqual(startMain + NS.Ledger.SumDeltas(realmDB, "Mainchar"), endMain)
    T.assertEqual(startBank + NS.Ledger.SumDeltas(realmDB, "Bankalt"), endBank)
    T.assertEqual((startMain + startBank) + NS.Ledger.SumDeltas(realmDB), endMain + endBank)
  end)

  T.test("rejects invalid arguments cleanly", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)

    T.assertThrows(function() NS.Ledger.RecordDelta(nil, "Mainchar", 100, nil, 1) end, "realmDB must be")
    T.assertThrows(function() NS.Ledger.RecordDelta(realmDB, "", 100, nil, 1) end, "charName must be")
    T.assertThrows(function() NS.Ledger.RecordDelta(realmDB, "Mainchar", 12.5, nil, 1) end, "integer copper")
    T.assertThrows(function() NS.Ledger.RecordMailSend(realmDB, "Mainchar", "Bankalt", -1, 30, 1) end, "non%-negative")
    T.assertThrows(function()
      NS.Ledger.RecordMailSend(realmDB, "Mainchar", "Bankalt", 100, -30, 1)
    end, "non%-negative")
    T.assertThrows(function()
      NS.Ledger.RecordMailReceive(realmDB, "Bankalt", "Mainchar", -100, nil, 1)
    end, "positive")
    T.assertThrows(function() NS.Ledger.RecordDelta(realmDB, "Mainchar", 100, nil, nil) end, "nowTs must be")
    T.assertThrows(function() NS.Ledger.RecordDelta(realmDB, "Mainchar", 100, nil, 0 / 0) end, "nowTs must be")
    T.assertThrows(function() NS.Ledger.RecordDelta(realmDB, "Mainchar", 100, nil, math.huge) end, "nowTs must be")
    T.assertThrows(function() NS.Ledger.Record(realmDB, "bad-entry") end, "entry must be")
    T.assertThrows(function()
      NS.Ledger.Record(realmDB, { char = "Mainchar", ts = 1, amount = 0, cat = "quest" })
    end, "non%-zero")
    T.assertThrows(function()
      NS.Ledger.Record(realmDB, { char = "Mainchar", ts = 1, amount = 100, cat = "repair" })
    end, "mismatches amount sign")
    T.assertThrows(function()
      NS.Ledger.Record(realmDB, { char = "Mainchar", ts = 1, amount = -100, cat = "transfer_in" })
    end, "mismatches amount sign")
  end)

  T.test("enforces category direction sign in RecordDelta and RecordMailReceive", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)

    local e1 = NS.Ledger.RecordDelta(realmDB, "Mainchar", 1000, { cat = "repair" }, 1765894000)
    local e2 = NS.Ledger.RecordDelta(realmDB, "Mainchar", -1000, { cat = "ah_sale" }, 1765894001)
    local e3 = NS.Ledger.RecordDelta(realmDB, "Mainchar", 500, { cat = "transfer_out" }, 1765894002)
    local e4 = NS.Ledger.RecordDelta(realmDB, "Mainchar", -500, { cat = "transfer_in" }, 1765894003)

    T.assertEqual(e1.cat, "other_in")
    T.assertEqual(e2.cat, "other_out")
    T.assertEqual(e3.cat, "other_in")
    T.assertEqual(e4.cat, "other_out")

    local mailExp = NS.Ledger.RecordMailReceive(
      realmDB, "Bankalt", "Stranger", 2000, { cat = "mail_out" }, 1765894004
    )
    local mailXfer = NS.Ledger.RecordMailReceive(
      realmDB, "Bankalt", "Stranger", 2000, { cat = "transfer_in" }, 1765894005
    )
    T.assertEqual(mailExp.cat, "mail_in")
    T.assertEqual(mailXfer.cat, "mail_in")
  end)

  T.test("handles realm-suffixed alts, zero postage, zero receive, and unknown char SumDeltas", function()
    local NS = loadCore()
    local realmDB = makeRealmDB(NS)

    T.assertFalse(NS.Ledger.IsKnownAlt(realmDB, "Mainchar", "Mainchar-Firemaw"))

    local sent = NS.Ledger.RecordMailSend(realmDB, "Mainchar", "bankalt-Firemaw", 25000, nil, 1765895000)
    T.assertEqual(#sent, 1)
    T.assertEqual(sent[1].cat, "transfer_out")
    T.assertEqual(sent[1].amount, -25000)

    local recv = NS.Ledger.RecordMailReceive(realmDB, "Bankalt", "Mainchar-Firemaw", 25000, nil, 1765895001)
    T.assertEqual(recv.cat, "transfer_in")
    T.assertEqual(recv.amount, 25000)

    T.assertNil(NS.Ledger.RecordMailReceive(realmDB, "Bankalt", "Mainchar", 0, nil, 1765895002))
    T.assertEqual(NS.Ledger.SumDeltas(realmDB, "GhostChar"), 0)
  end)

  T.test("distinguishes 3 characters with the same first name in IsKnownAlt", function()
    local NS = loadCore()
    local db = NS.Storage.Init(nil)
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Alliance")
    NS.Storage.EnsureCharacter(realmDB, "John Alpha", "WARRIOR", 1765890000)
    NS.Storage.EnsureCharacter(realmDB, "John Beta", "MAGE", 1765890000)
    NS.Storage.EnsureCharacter(realmDB, "John Gamma", "PRIEST", 1765890000)

    T.assertFalse(NS.Ledger.IsKnownAlt(realmDB, "John Alpha", "John Alpha"))
    T.assertFalse(NS.Ledger.IsKnownAlt(realmDB, "John Alpha", "John Alpha-Doomhowl"))
    T.assertTrue(NS.Ledger.IsKnownAlt(realmDB, "John Alpha", "John Beta"))
    T.assertTrue(NS.Ledger.IsKnownAlt(realmDB, "John Alpha", "  john gamma-Doomhowl "))
    T.assertFalse(NS.Ledger.IsKnownAlt(realmDB, "John Alpha", "John Delta"))
  end)

  T.test("persists structured reporting metadata fields on RecordDelta and RecordMailReceive", function()
    local NS = loadCore()
    local db = NS.Storage.Init(nil)
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")

    local sale = NS.Ledger.RecordDelta(realmDB, "Mainchar", 195000, {
      cat = NS.CATEGORIES.AH_SALE,
      source = "ah_sale",
      itemID = 13468,
      itemName = "Black Lotus",
      qty = 2,
      unitPrice = 97500,
      quality = 2,
      counterparty = "BuyerBob",
      ahCut = 10000,
      ahDeposit = 500,
      note = "cut=10000, deposit=500",
    }, 1765896000)

    T.assertEqual(sale.source, "ah_sale")
    T.assertEqual(sale.unitPrice, 97500)
    T.assertEqual(sale.quality, 2)
    T.assertEqual(sale.ahCut, 10000)
    T.assertEqual(sale.ahDeposit, 500)

    local quest = NS.Ledger.RecordDelta(realmDB, "Mainchar", 15000, {
      cat = NS.CATEGORIES.QUEST,
      source = "quest",
      questID = 4242,
      counterparty = "Thrall",
      note = "For The Horde",
    }, 1765896001)
    T.assertEqual(quest.source, "quest")
    T.assertEqual(quest.questID, 4242)
    T.assertEqual(quest.counterparty, "Thrall")

    local mailSale = NS.Ledger.RecordMailReceive(realmDB, "Mainchar", "Auction House", 50000, {
      cat = NS.CATEGORIES.AH_SALE,
      source = "ah_sale",
      itemID = 14047,
      itemName = "Runecloth",
      qty = 20,
      unitPrice = 2500,
      ahCut = 2500,
      ahDeposit = 100,
    }, 1765896002)
    T.assertEqual(mailSale.source, "ah_sale")
    T.assertEqual(mailSale.unitPrice, 2500)
    T.assertEqual(mailSale.ahCut, 2500)
    T.assertEqual(mailSale.ahDeposit, 100)
  end)

  T.test("NormalizeEntries backfills operation names and reclassifies clue-bearing entries", function()
    local NS = loadCore()
    local db = NS.Storage.Init(nil)
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")

    NS.Ledger.RecordDelta(realmDB, "Mainchar", 500, { cat = "loot" }, 1765896100)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -250, { cat = "repair" }, 1765896101)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -100, { cat = "ah_deposit" }, 1765896102)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -800, { cat = "other_out", note = "taxi" }, 1765896103)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 15000, { cat = "other_in", questID = 77 }, 1765896104)

    local sumBefore = NS.Ledger.SumDeltas(realmDB, "Mainchar")
    local updated = NS.Ledger.NormalizeEntries(realmDB)
    local sumAfter = NS.Ledger.SumDeltas(realmDB, "Mainchar")

    T.assertEqual(sumAfter, sumBefore, "copper total must remain identical")
    T.assertEqual(updated, 5)
    T.assertEqual(realmDB.ledger[1].note, "Coin Loot")
    T.assertEqual(realmDB.ledger[1].source, "loot")
    T.assertEqual(realmDB.ledger[2].note, "Equipment Repair")
    T.assertEqual(realmDB.ledger[3].note, "AH Deposit")
    T.assertEqual(realmDB.ledger[4].cat, "service")
    T.assertEqual(realmDB.ledger[4].source, "taxi")
    T.assertEqual(realmDB.ledger[5].cat, "quest")
    T.assertEqual(realmDB.ledger[5].note, "Quest Reward")
  end)
end)
