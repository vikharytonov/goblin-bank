local T = ...
local WowMock = require("tests.wow_mock")

local NS = {}
T.loadModule("Core/Namespace.lua", NS)
T.loadModule("Core/Storage.lua", NS)
T.loadModule("Collectors/EventBus.lua", NS)
T.loadModule("Collectors/ProfessionCollector.lua", NS)

local PC = NS.ProfessionCollector

local function createCollector(opts)
  local mock = WowMock.New(opts)
  local db = NS.Storage.Init({})
  local bus = NS.EventBus.New(mock.api)
  local collector = PC.New(bus, mock.api, db)
  collector:Start()
  return mock, db, collector
end

T.describe("Collectors/ProfessionCollector", function()
    T.test("caches known Classic TradeSkill recipes per character on TRADE_SKILL_SHOW", function()
      local mock, db = createCollector({ charName = "Griz", realm = "Forever", faction = "Horde", nowTs = 1767180000 })
      mock.api.GetTradeSkillLine = function()
        return "Engineering", 300, 300
      end
      mock.api.GetNumTradeSkills = function()
        return 2
      end
      mock.api.GetTradeSkillInfo = function(index)
        if index == 1 then
          return "Ammunition", "header"
        end
        return "Thorium Shells", "trivial", 5, false
      end
      mock.api.GetTradeSkillItemLink = function(index)
        if index == 2 then
          return "|cffffffff|Hitem:15997::::::::60:::::::|h[Thorium Shells]|h|r"
        end
        return nil
      end
      mock.api.GetTradeSkillNumMade = function()
        return 200, 200
      end
      mock.api.GetTradeSkillNumReagents = function()
        return 2
      end
      mock.api.GetTradeSkillReagentInfo = function(_, reagentIndex)
        if reagentIndex == 1 then
          return "Thorium Bar", "icon", 2, 10
        end
        return "Dense Blasting Powder", "icon", 1, 5
      end
      mock.api.GetTradeSkillReagentItemLink = function(_, reagentIndex)
        if reagentIndex == 1 then
          return "|cffffffff|Hitem:12359::::::::60:::::::|h[Thorium Bar]|h|r"
        end
        return "|cffffffff|Hitem:15992::::::::60:::::::|h[Dense Blasting Powder]|h|r"
      end

      mock:FireEvent("TRADE_SKILL_SHOW")

      local realmDB = NS.Storage.GetRealmDB(db, "Forever", "Horde")
      local recipe = realmDB.recipes["Griz"][15997]
      T.assertNotNil(recipe)
      T.assertEqual(recipe.name, "Thorium Shells")
      T.assertEqual(recipe.profession, "Engineering")
      T.assertEqual(recipe.yield, 200)
      T.assertEqual(#recipe.reagents, 2)
      T.assertEqual(recipe.reagents[1].itemID, 12359)
      T.assertEqual(recipe.reagents[1].qty, 2)
      T.assertEqual(recipe.reagents[2].itemID, 15992)
      T.assertEqual(recipe.reagents[2].qty, 1)
    end)

    T.test("caches unlimited-stock WoW: Forever merchant prices and ignores limited stock", function()
      local mock, db = createCollector({ charName = "Griz", realm = "Forever", faction = "Horde", nowTs = 1767180000 })
      mock.api.GetMerchantNumItems = function()
        return 3
      end
      mock.api.GetMerchantItemInfo = function(index)
        if index == 1 then
          return "Imbued Vial", "icon", 1500, 5, -1, true, false
        elseif index == 2 then
          return "Limited Recipe", "icon", 5000, 1, 1, true, false
        end
        return "Free Token", "icon", 0, 1, -1, true, false
      end
      mock.api.GetMerchantItemLink = function(index)
        local ids = { 18256, 20001, 20002 }
        return "|cffffffff|Hitem:" .. tostring(ids[index]) .. "::::::::60:::::::|h[Item]|h|r"
      end

      mock:FireEvent("MERCHANT_SHOW")

      local realmDB = NS.Storage.GetRealmDB(db, "Forever", "Horde")
      T.assertNotNil(realmDB.vendorPrices[18256])
      T.assertEqual(realmDB.vendorPrices[18256].buyPrice, 300)
      T.assertTrue(realmDB.vendorPrices[18256].unlimited)
      T.assertNil(realmDB.vendorPrices[20001])
      T.assertNil(realmDB.vendorPrices[20002])
    end)

    T.test("guards secret merchant and tradeskill values without throwing", function()
      local secret = {}
      local mock, db = createCollector({ charName = "Griz", realm = "Forever", faction = "Horde" })
      mock.api.issecretvalue = function(v)
        return v == secret
      end
      mock.api.GetMerchantNumItems = function()
        return 1
      end
      mock.api.GetMerchantItemInfo = function()
        return secret, "icon", secret, 1, -1, true, false
      end
      mock.api.GetMerchantItemLink = function()
        return secret
      end
      mock.api.GetTradeSkillLine = function()
        return secret, 300, 300
      end
      mock.api.GetNumTradeSkills = function()
        return 1
      end
      mock.api.GetTradeSkillInfo = function()
        return secret, "trivial", 1, false
      end

      mock:FireEvent("MERCHANT_SHOW")
      mock:FireEvent("TRADE_SKILL_SHOW")

      local realmDB = NS.Storage.GetRealmDB(db, "Forever", "Horde")
      T.assertTableEqual(realmDB.vendorPrices, {})
    end)

    T.test("merges built-in virtual conversions with custom add and remove mappings", function()
      local db = NS.Storage.Init({})
      local realmDB = NS.Storage.GetRealmDB(db, "Forever", "Horde")

      local defaults = PC.GetConversions(realmDB)
      T.assertNotNil(defaults[18042])
      T.assertEqual(defaults[18042].sourceItemID, 15997)
      T.assertEqual(defaults[18042].ratio, 1)

      PC.SetConversion(realmDB, 90001, 90000, 2, "Custom Vendor Swap")
      local merged = PC.GetConversions(realmDB)
      T.assertEqual(merged[90001].sourceItemID, 90000)
      T.assertEqual(merged[90001].ratio, 2)

      PC.RemoveConversion(realmDB, 90001)
      local afterRemove = PC.GetConversions(realmDB)
      T.assertNil(afterRemove[90001])
      T.assertNotNil(afterRemove[18042])
    end)

    T.test("scans late-loaded C_TradeSkillUI on TRADE_SKILL_DATA_SOURCE_CHANGED", function()
      local mock, db = createCollector({ charName = "Griz", realm = "Forever", faction = "Horde", nowTs = 1767180000 })
      mock.api._env.C_TradeSkillUI = {
        GetBaseProfessionInfo = function()
          return { professionName = "Engineering" }
        end,
        GetAllRecipeIDs = function()
          return { 19800 }
        end,
        GetRecipeInfo = function()
          return { name = "Thorium Shells", learned = true }
        end,
        GetRecipeSchematic = function()
          return {
            outputItemID = 15997,
            quantityMin = 200,
            quantityMax = 200,
            reagentSlotSchematics = {
              { required = true, quantityRequired = 2, reagents = { { itemID = 12359 } } },
              { required = true, quantityRequired = 1, reagents = { { itemID = 15992 } } },
            },
          }
        end,
      }

      mock:FireEvent("TRADE_SKILL_DATA_SOURCE_CHANGED")

      local realmDB = NS.Storage.GetRealmDB(db, "Forever", "Horde")
      local recipe = realmDB.recipes["Griz"][15997]
      T.assertNotNil(recipe)
      T.assertEqual(recipe.name, "Thorium Shells")
      T.assertEqual(recipe.yield, 200)
      T.assertEqual(#recipe.reagents, 2)
    end)

    T.test("falls back to C_TradeSkillUI.GetRecipeNumReagents when GetRecipeSchematic is absent", function()
      local mock, db = createCollector({ charName = "Griz", realm = "Forever", faction = "Horde", nowTs = 1767180000 })
      mock.api._env.C_TradeSkillUI = {
        GetTradeSkillLine = function()
          return 202, "Engineering", 300, 300
        end,
        GetAllRecipeIDs = function()
          return { 19800 }
        end,
        GetRecipeInfo = function()
          return { name = "Thorium Shells", learned = true }
        end,
        GetRecipeItemLink = function()
          return "|cffffffff|Hitem:15997::::::::60:::::::|h[Thorium Shells]|h|r"
        end,
        GetRecipeNumItemsProduced = function()
          return 200, 200
        end,
        GetRecipeNumReagents = function()
          return 1
        end,
        GetRecipeReagentInfo = function()
          return "Thorium Bar", "icon", 2, 10
        end,
        GetRecipeReagentItemLink = function()
          return "|cffffffff|Hitem:12359::::::::60:::::::|h[Thorium Bar]|h|r"
        end,
      }

      mock:FireEvent("TRADE_SKILL_SHOW")

      local realmDB = NS.Storage.GetRealmDB(db, "Forever", "Horde")
      local recipe = realmDB.recipes["Griz"][15997]
      T.assertNotNil(recipe)
      T.assertEqual(recipe.yield, 200)
      T.assertEqual(recipe.reagents[1].itemID, 12359)
      T.assertEqual(recipe.reagents[1].name, "Thorium Bar")
    end)

    T.test("continues scanning remaining recipes when one recipe schematic throws", function()
      local mock, db = createCollector({ charName = "Griz", realm = "Forever", faction = "Horde", nowTs = 1767180000 })
      mock.api._env.C_TradeSkillUI = {
        GetBaseProfessionInfo = function()
          error("unsupported")
        end,
        GetAllRecipeIDs = function()
          return { 1, 2 }
        end,
        GetRecipeInfo = function(id)
          if id == 1 then
            error("bad recipe")
          end
          return { name = "Reagent Bot", learned = true }
        end,
        GetRecipeSchematic = function()
          return {
            outputItemID = 279950,
            quantityMin = 1,
            quantityMax = 1,
            reagentSlotSchematics = {
              { required = true, quantityRequired = 1, reagents = { { itemID = 4359 } } },
            },
          }
        end,
      }

      mock:FireEvent("TRADE_SKILL_DATA_SOURCE_CHANGED")

      local realmDB = NS.Storage.GetRealmDB(db, "Forever", "Horde")
      T.assertNotNil(realmDB.recipes["Griz"][279950])
      T.assertEqual(realmDB.recipes["Griz"][279950].reagents[1].itemID, 4359)
    end)
  end)
