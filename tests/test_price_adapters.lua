local T = ...

local function loadCore()
  local ns = {}
  T.loadModule("Core/Namespace.lua", ns)
  T.loadModule("Core/PriceAdapters.lua", ns)
  return ns
end

T.describe("Core/PriceAdapters", function()
  T.test("ResolvePrice evaluates adapters strictly in Auctionator -> Aux -> TSM -> Vendor order", function()
    local NS = loadCore()
    local calls = {}

    local env = {
      Auctionator = {
        API = {
          v1 = {
            GetAuctionPriceByItemID = function(callerID, itemID)
              calls[#calls + 1] = { "auctionator", callerID, itemID }
              return 50000
            end,
          },
        },
      },
      aux = {
        get_market_value = function(itemID)
          calls[#calls + 1] = { "aux", itemID }
          return 40000
        end,
      },
      TSM_API = {
        GetCustomPriceValue = function(priceSource, itemString)
          calls[#calls + 1] = { "tsm", priceSource, itemString }
          return 30000
        end,
      },
    }

    local result = NS.PriceAdapters.ResolvePrice(14047, 400, env)
    T.assertTableEqual(result, { unitPrice = 50000, source = "AH" })
    T.assertEqual(#calls, 1)
    T.assertTableEqual(calls[1], { "auctionator", "GoblinBank", 14047 })
  end)

  T.test("ResolvePrice falls back to Aux when Auctionator is absent or returns nil", function()
    local NS = loadCore()

    local envAuxLower = {
      Auctionator = {
        API = {
          v1 = {
            GetAuctionPriceByItemID = function()
              return nil
            end,
          },
        },
      },
      aux = {
        get_market_value = function(itemID)
          T.assertEqual(itemID, 14047)
          return 42000
        end,
      },
      TSM_API = {
        GetCustomPriceValue = function()
          return 30000
        end,
      },
    }
    T.assertTableEqual(
      NS.PriceAdapters.ResolvePrice(14047, 400, envAuxLower),
      { unitPrice = 42000, source = "AH" }
    )

    local envAuxUpper = {
      Aux = {
        GetMarketValue = function(itemID)
          T.assertEqual(itemID, 14047)
          return 41000
        end,
      },
    }
    T.assertTableEqual(
      NS.PriceAdapters.ResolvePrice(14047, 400, envAuxUpper),
      { unitPrice = 41000, source = "AH" }
    )

    local envAuxAddon = {
      aux_addon = {
        get_market_value = function(itemID)
          T.assertEqual(itemID, 14047)
          return 39000
        end,
      },
    }
    T.assertTableEqual(
      NS.PriceAdapters.ResolvePrice(14047, 400, envAuxAddon),
      { unitPrice = 39000, source = "AH" }
    )

    local envAuxFn = {
      aux = function(itemID)
        T.assertEqual(itemID, 14047)
        return 38500
      end,
    }
    T.assertTableEqual(
      NS.PriceAdapters.ResolvePrice(14047, 400, envAuxFn),
      { unitPrice = 38500, source = "AH" }
    )
  end)

  T.test("ResolvePrice falls back to TSM when Auctionator and Aux are absent", function()
    local NS = loadCore()
    local seenSource, seenItemString

    local env = {
      TSM_API = {
        GetCustomPriceValue = function(priceSource, itemString)
          seenSource = priceSource
          seenItemString = itemString
          return 25000
        end,
      },
    }

    local result = NS.PriceAdapters.ResolvePrice(13444, 500, env)
    T.assertTableEqual(result, { unitPrice = 25000, source = "AH" })
    T.assertEqual(seenSource, "DBMarket")
    T.assertEqual(seenItemString, "i:13444")
  end)

  T.test("ResolvePrice falls back to Vendor when AH addons are missing or unpriced", function()
    local NS = loadCore()

    T.assertTableEqual(
      NS.PriceAdapters.ResolvePrice(14047, 400, nil),
      { unitPrice = 400, source = "Vendor" }
    )
    T.assertTableEqual(
      NS.PriceAdapters.ResolvePrice(14047, 400, {}),
      { unitPrice = 400, source = "Vendor" }
    )
  end)

  T.test("ResolvePrice returns None when all adapters and vendorPrice fail or are unpriced", function()
    local NS = loadCore()

    T.assertTableEqual(
      NS.PriceAdapters.ResolvePrice(14047, nil, nil),
      { unitPrice = 0, source = "None" }
    )
    T.assertTableEqual(
      NS.PriceAdapters.ResolvePrice(14047, 0, {}),
      { unitPrice = 0, source = "None" }
    )
    T.assertTableEqual(
      NS.PriceAdapters.ResolvePrice(14047, -50, {}),
      { unitPrice = 0, source = "None" }
    )
    T.assertTableEqual(
      NS.PriceAdapters.ResolvePrice(14047, 0 / 0, {}),
      { unitPrice = 0, source = "None" }
    )
    T.assertTableEqual(
      NS.PriceAdapters.ResolvePrice(14047, math.huge, {}),
      { unitPrice = 0, source = "None" }
    )
  end)

  T.test("ResolvePrice catches thrown errors in every external adapter via pcall", function()
    local NS = loadCore()

    local env = {
      Auctionator = {
        API = {
          v1 = {
            GetAuctionPriceByItemID = function()
              error("auctionator boom")
            end,
          },
        },
      },
      aux = {
        get_market_value = function()
          error("aux boom")
        end,
      },
      TSM_API = {
        GetCustomPriceValue = function()
          error("tsm boom")
        end,
      },
    }

    T.assertTableEqual(
      NS.PriceAdapters.ResolvePrice(14047, 750, env),
      { unitPrice = 750, source = "Vendor" }
    )

    env.TSM_API.GetCustomPriceValue = function()
      return 12345
    end
    T.assertTableEqual(
      NS.PriceAdapters.ResolvePrice(14047, 750, env),
      { unitPrice = 12345, source = "AH" }
    )
  end)

  T.test("ResolvePrice falls through on nil, 0, negative, string, NaN, inf, and sub-copper values", function()
    local NS = loadCore()
    local invalidReturns = { nil, 0, -100, "500", true, {}, 0 / 0, math.huge, -math.huge, 0.99 }

    for i = 1, #invalidReturns do
      local badVal = invalidReturns[i]
      local env = {
        Auctionator = {
          API = {
            v1 = {
              GetAuctionPriceByItemID = function()
                return badVal
              end,
            },
          },
        },
        aux = {
          get_market_value = function()
            return badVal
          end,
        },
        TSM_API = {
          GetCustomPriceValue = function()
            return 9000 + i
          end,
        },
      }
      T.assertTableEqual(
        NS.PriceAdapters.ResolvePrice(1000 + i, 50, env),
        { unitPrice = 9000 + i, source = "AH" }
      )
    end
  end)

  T.test("ResolvePrice floors positive fractional prices to integer copper", function()
    local NS = loadCore()
    local env = {
      TSM_API = {
        GetCustomPriceValue = function()
          return 1234.99
        end,
      },
    }

    T.assertTableEqual(
      NS.PriceAdapters.ResolvePrice(14047, 400, env),
      { unitPrice = 1234, source = "AH" }
    )
    T.assertTableEqual(
      NS.PriceAdapters.ResolvePrice(14047, 49.8, nil),
      { unitPrice = 49, source = "Vendor" }
    )
    T.assertTableEqual(
      NS.PriceAdapters.ResolvePrice(14047, 0.9, nil),
      { unitPrice = 0, source = "None" }
    )
  end)

  T.test("CreateResolver returns a bound resolver function for an injected environment", function()
    local NS = loadCore()
    local resolver = NS.PriceAdapters.CreateResolver({
      aux = {
        get_market_value = function(itemID)
          if itemID == 100 then
            return 1500
          end
          return nil
        end,
      },
    })

    T.assertTableEqual(resolver(100, 200), { unitPrice = 1500, source = "AH" })
    T.assertTableEqual(resolver(200, 200), { unitPrice = 200, source = "Vendor" })
    T.assertTableEqual(resolver(300, 0), { unitPrice = 0, source = "None" })
  end)

  T.test("ValueAssetMap sums sellable copper across bags, bank, mail, and auctions", function()
    local NS = loadCore()
    local assets = {
      bags = {
        [14047] = { name = "Runecloth", count = 20, vendorPrice = 400 },
        [13444] = { name = "Major Mana Potion", count = 5, vendorPrice = 500 },
      },
      bank = {
        [12360] = { name = "Arcanite Bar", count = 2, vendorPrice = 1000 },
      },
      mail = {
        [14047] = { name = "Runecloth", count = 10, vendorPrice = 400 },
      },
      auctions = {
        [13468] = { name = "Black Lotus", count = 1, vendorPrice = 0 },
      },
    }

    local ahPrices = {
      [14047] = 1000,
      [12360] = 50000,
      [13468] = 250000,
    }
    local env = {
      Auctionator = {
        API = {
          v1 = {
            GetAuctionPriceByItemID = function(_, itemID)
              return ahPrices[itemID]
            end,
          },
        },
      },
    }

    local total, breakdown = NS.PriceAdapters.ValueAssetMap(assets, env)
    T.assertTableEqual(breakdown, {
      bags = 20 * 1000 + 5 * 500,
      bank = 2 * 50000,
      mail = 10 * 1000,
      auctions = 1 * 250000,
    })
    T.assertEqual(total, 22500 + 100000 + 10000 + 250000)
  end)

  T.test("ValueAssetMap accepts custom resolver function or nil vendor fallback", function()
    local NS = loadCore()
    local assets = {
      bags = {
        [10] = { name = "Linen Cloth", count = 10, vendorPrice = 13 },
      },
      bank = {
        [20] = { name = "Wool Cloth", count = 4, vendorPrice = 33 },
      },
      mail = {},
      auctions = {},
    }

    local vendorTotal, vendorBreakdown = NS.PriceAdapters.ValueAssetMap(assets, nil)
    T.assertEqual(vendorTotal, 10 * 13 + 4 * 33)
    T.assertTableEqual(vendorBreakdown, {
      bags = 130,
      bank = 132,
      mail = 0,
      auctions = 0,
    })

    local fnTotal, fnBreakdown = NS.PriceAdapters.ValueAssetMap(assets, function(itemID)
      if itemID == 10 then
        return { unitPrice = 50, source = "AH" }
      end
      return { unitPrice = 100, source = "AH" }
    end)
    T.assertEqual(fnTotal, 10 * 50 + 4 * 100)
    T.assertTableEqual(fnBreakdown, {
      bags = 500,
      bank = 400,
      mail = 0,
      auctions = 0,
    })
  end)

  T.test("ValueAssetMap ignores missing buckets, invalid counts, and throwing custom resolvers", function()
    local NS = loadCore()

    local nilTotal, nilBreakdown = NS.PriceAdapters.ValueAssetMap(nil, nil)
    T.assertEqual(nilTotal, 0)
    T.assertTableEqual(nilBreakdown, { bags = 0, bank = 0, mail = 0, auctions = 0 })

    local assets = {
      bags = {
        [1] = { name = "Zero Count", count = 0, vendorPrice = 100 },
        [2] = { name = "Negative Count", count = -5, vendorPrice = 100 },
        [3] = { name = "NaN Count", count = 0 / 0, vendorPrice = 100 },
        [4] = { name = "Inf Count", count = math.huge, vendorPrice = 100 },
        [5] = { name = "Valid Item", count = 3, vendorPrice = 200 },
        [6] = "not-a-table",
      },
    }

    local total, breakdown = NS.PriceAdapters.ValueAssetMap(assets, function(itemID, vendorPrice)
      if itemID == 5 then
        return { unitPrice = vendorPrice, source = "Vendor" }
      end
      error("resolver failure")
    end)
    T.assertEqual(total, 600)
    T.assertTableEqual(breakdown, { bags = 600, bank = 0, mail = 0, auctions = 0 })
  end)
end)
