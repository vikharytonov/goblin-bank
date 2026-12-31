local T = ...

local function loadCore()
  local ns = {}
  T.loadModule("Core/Namespace.lua", ns)
  T.loadModule("Core/Money.lua", ns)
  return ns
end

T.describe("Core/Namespace", function()
  T.test("initializes addon metadata, schema version, and default settings", function()
    local NS = loadCore()
    T.assertEqual(NS.ADDON_NAME, "GoblinBank")
    T.assertEqual(NS.SCHEMA_VERSION, 1)
    T.assertEqual(NS.COPPER_PER_SILVER, 100)
    T.assertEqual(NS.COPPER_PER_GOLD, 10000)
    T.assertTableEqual(NS.DEFAULT_SETTINGS, {
      retentionDays = 90,
      minimapAngle = 220,
      showMinimap = true,
      syncTrackedRecipes = false,
    })
  end)

  T.test("defines complete category taxonomy with accurate direction and account-total flags", function()
    local NS = loadCore()
    local incomeCats = {
      "ah_sale", "vendor_sell", "loot", "quest", "mail_in", "trade_in", "other_in",
    }
    local expenseCats = {
      "ah_buy", "ah_deposit", "vendor_buy", "repair",
      "mail_postage", "mail_out", "trade_out", "service", "other_out",
    }
    local internalCats = { "transfer_out", "transfer_in" }

    for i = 1, #incomeCats do
      local cat = incomeCats[i]
      T.assertTrue(NS.IsValidCategory(cat), cat)
      T.assertFalse(NS.IsInternalCategory(cat), cat)
      local meta = NS.GetCategoryMeta(cat)
      T.assertEqual(meta.direction, NS.DIRECTIONS.INCOME, cat)
      T.assertTrue(meta.countsInAccountTotals, cat)
    end

    for i = 1, #expenseCats do
      local cat = expenseCats[i]
      T.assertTrue(NS.IsValidCategory(cat), cat)
      T.assertFalse(NS.IsInternalCategory(cat), cat)
      local meta = NS.GetCategoryMeta(cat)
      T.assertEqual(meta.direction, NS.DIRECTIONS.EXPENSE, cat)
      T.assertTrue(meta.countsInAccountTotals, cat)
    end

    for i = 1, #internalCats do
      local cat = internalCats[i]
      T.assertTrue(NS.IsValidCategory(cat), cat)
      T.assertTrue(NS.IsInternalCategory(cat), cat)
      local meta = NS.GetCategoryMeta(cat)
      T.assertEqual(meta.direction, NS.DIRECTIONS.INTERNAL, cat)
      T.assertFalse(meta.countsInAccountTotals, cat)
    end

    T.assertFalse(NS.IsValidCategory("unknown_cat"))
    T.assertFalse(NS.IsValidCategory(nil))
    T.assertNil(NS.GetCategoryMeta("unknown_cat"))
  end)
end)

T.describe("Core/Money", function()
  T.test("Split decomposes zero, positive, negative, and large copper values accurately", function()
    local NS = loadCore()
    local s, g, sv, c

    s, g, sv, c = NS.Money.Split(0)
    T.assertTableEqual({ s, g, sv, c }, { 0, 0, 0, 0 })

    s, g, sv, c = NS.Money.Split(99)
    T.assertTableEqual({ s, g, sv, c }, { 1, 0, 0, 99 })

    s, g, sv, c = NS.Money.Split(100)
    T.assertTableEqual({ s, g, sv, c }, { 1, 0, 1, 0 })

    s, g, sv, c = NS.Money.Split(12345)
    T.assertTableEqual({ s, g, sv, c }, { 1, 1, 23, 45 })

    s, g, sv, c = NS.Money.Split(-12345)
    T.assertTableEqual({ s, g, sv, c }, { -1, 1, 23, 45 })

    s, g, sv, c = NS.Money.Split(100000000)
    T.assertTableEqual({ s, g, sv, c }, { 1, 10000, 0, 0 })

    s, g, sv, c = NS.Money.Split(987654321099)
    T.assertTableEqual({ s, g, sv, c }, { 1, 98765432, 10, 99 })

    s, g, sv, c = NS.Money.Split(-987654321099)
    T.assertTableEqual({ s, g, sv, c }, { -1, 98765432, 10, 99 })
  end)

  T.test("Format handles 0, copper-only, silver, gold, negative, and large values", function()
    local NS = loadCore()
    T.assertEqual(NS.Money.Format(0), "0c")
    T.assertEqual(NS.Money.Format(1), "1c")
    T.assertEqual(NS.Money.Format(99), "99c")
    T.assertEqual(NS.Money.Format(100), "1s 0c")
    T.assertEqual(NS.Money.Format(9999), "99s 99c")
    T.assertEqual(NS.Money.Format(10000), "1g 0s 0c")
    T.assertEqual(NS.Money.Format(12345), "1g 23s 45c")
    T.assertEqual(NS.Money.Format(-1), "-1c")
    T.assertEqual(NS.Money.Format(-100), "-1s 0c")
    T.assertEqual(NS.Money.Format(-12345), "-1g 23s 45c")
    T.assertEqual(NS.Money.Format(100000000), "10000g 0s 0c")
    T.assertEqual(NS.Money.Format(12345678901), "1234567g 89s 1c")
  end)

  T.test("FormatSigned prefixes positive values with +, keeps 0 unsigned, and negative with -", function()
    local NS = loadCore()
    T.assertEqual(NS.Money.FormatSigned(0), "0c")
    T.assertEqual(NS.Money.FormatSigned(45), "+45c")
    T.assertEqual(NS.Money.FormatSigned(-45), "-45c")
    T.assertEqual(NS.Money.FormatSigned(12345), "+1g 23s 45c")
    T.assertEqual(NS.Money.FormatSigned(-12345), "-1g 23s 45c")
  end)

  T.test("FormatColored and FormatSignedColored emit WoW color escape sequences", function()
    local NS = loadCore()
    T.assertEqual(NS.Money.FormatColored(0), "0|cffeda55fc|r")
    T.assertEqual(
      NS.Money.FormatColored(12345),
      "1|cffffd700g|r 23|cffc7c7cfs|r 45|cffeda55fc|r"
    )
    T.assertEqual(
      NS.Money.FormatSignedColored(12345),
      "+1|cffffd700g|r 23|cffc7c7cfs|r 45|cffeda55fc|r"
    )
    T.assertEqual(
      NS.Money.FormatSignedColored(-12345),
      "-1|cffffd700g|r 23|cffc7c7cfs|r 45|cffeda55fc|r"
    )
  end)

  T.test("FromGSC, Add, and Sub perform exact integer copper math", function()
    local NS = loadCore()
    T.assertEqual(NS.Money.FromGSC(0, 0, 0), 0)
    T.assertEqual(NS.Money.FromGSC(1, 23, 45), 12345)
    T.assertEqual(NS.Money.FromGSC(10000, 0, 0), 100000000)
    T.assertEqual(NS.Money.Add(100000000, 2345), 100002345)
    T.assertEqual(NS.Money.Sub(100000000, 100000001), -1)
    T.assertEqual(NS.Money.Add(-500, 500), 0)
  end)

  T.test("rejects non-integer, nil, NaN, and infinite copper inputs", function()
    local NS = loadCore()
    T.assertThrows(function() NS.Money.Format(nil) end, "integer copper")
    T.assertThrows(function() NS.Money.Format("100") end, "integer copper")
    T.assertThrows(function() NS.Money.Format(0 / 0) end, "integer copper")
    T.assertThrows(function() NS.Money.Format(math.huge) end, "integer copper")
    T.assertThrows(function() NS.Money.Format(-math.huge) end, "integer copper")
    T.assertThrows(function() NS.Money.Format(12.5) end, "integer copper")
    T.assertThrows(function() NS.Money.Add(1, 0.5) end, "integer copper")
    T.assertThrows(function() NS.Money.Sub(nil, 1) end, "integer copper")
    T.assertThrows(function() NS.Money.FromGSC(1, -1, 0) end, "non%-negative")
    T.assertThrows(function() NS.Money.FromGSC(false, 0, 0) end, "integer copper")
  end)

  T.test("enforces IEEE 754 safe integer ceiling and normalizes -0", function()
    local NS = loadCore()
    local maxSafe = 9007199254740991
    local sign, g, s, c = NS.Money.Split(maxSafe)
    T.assertTableEqual({ sign, g, s, c }, { 1, 900719925474, 9, 91 })
    T.assertEqual(NS.Money.Format(maxSafe), "900719925474g 9s 91c")

    T.assertThrows(function() NS.Money.Add(maxSafe, 1) end, "exact integer copper range")
    T.assertThrows(function() NS.Money.Sub(-maxSafe, 1) end, "exact integer copper range")
    T.assertThrows(function() NS.Money.FromGSC(900719925474, 9, 92) end, "exact integer copper range")

    local negZero = -0
    T.assertEqual(NS.Money.Format(negZero), "0c")
    T.assertEqual(1 / NS.Money.FromGSC(negZero, negZero, negZero), math.huge)
    T.assertEqual(1 / NS.Money.Add(negZero, negZero), math.huge)
    T.assertEqual(1 / NS.Money.Sub(negZero, 0), math.huge)
  end)
end)
