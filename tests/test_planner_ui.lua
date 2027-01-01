local T = ...
local UIMock = dofile("tests/ui_mock.lua")

local NOW_TS = 1577836800 + (20 * 86400)

local function collectFontStrings(root, onlyShown, out)
  local list = out or {}
  if type(root) ~= "table" then
    return list
  end
  if onlyShown and root.IsShown and not root:IsShown() then
    return list
  end
  if type(root.fontStrings) == "table" then
    for i = 1, #root.fontStrings do
      local fs = root.fontStrings[i]
      if not onlyShown or fs:IsShown() then
        list[#list + 1] = fs:GetText() or ""
      end
    end
  end
  if type(root.children) == "table" then
    for i = 1, #root.children do
      collectFontStrings(root.children[i], onlyShown, list)
    end
  end
  return list
end

local function hasText(root, pattern)
  local texts = collectFontStrings(root, true)
  for i = 1, #texts do
    if string.find(texts[i], pattern, 1, true) then
      return true
    end
  end
  return false
end

local function findButton(root, label)
  local function walk(node)
    if type(node) ~= "table" or (node.IsShown and not node:IsShown()) then
      return nil
    end
    if node._type == "Button" and type(node:GetScript("OnClick")) == "function" then
      local txt = node:GetText() or ""
      if txt == label or string.find(txt, label, 1, true) then
        return node
      end
    end
    if type(node.children) == "table" then
      for i = 1, #node.children do
        local hit = walk(node.children[i])
        if hit then
          return hit
        end
      end
    end
    return nil
  end
  return walk(root)
end

local function makeWeekdayRecord(medians)
  local h, l, a = {}, {}, {}
  for w = 1, 7 do
    local p = medians[w]
    if p then
      local d1 = 5 + (w - 1)
      local d2 = d1 + 7
      h[tostring(d1)] = p
      l[tostring(d1)] = p
      h[tostring(d2)] = p
      l[tostring(d2)] = p
      a[tostring(d1)] = 500
      a[tostring(d2)] = 500
    end
  end
  return { m = medians[1] or 100, h = h, l = l, a = a }
end

local function loadPlannerEnv(realmDB, priceDB)
  local uiEnv = UIMock.New({ nowTs = NOW_TS })
  uiEnv.env.AUCTIONATOR_PRICE_DATABASE = priceDB
  uiEnv.env.GetRealmName = function()
    return "Forever"
  end
  uiEnv.env.UnitFactionGroup = function()
    return "Horde"
  end

  local NS = {}
  T.loadModule("Core/Namespace.lua", NS)
  T.loadModule("Core/Money.lua", NS)
  T.loadModule("Core/Storage.lua", NS)
  T.loadModule("Core/PriceAdapters.lua", NS)
  T.loadModule("Core/AuctionatorHistory.lua", NS)
  T.loadModule("Collectors/ProfessionCollector.lua", NS)
  T.loadModule("Core/CraftPlanner.lua", NS)
  uiEnv:LoadUI("UI/Theme.lua", NS)
  uiEnv:LoadUI("UI/MainFrame.lua", NS)
  uiEnv:LoadUI("UI/PlannerTab.lua", NS)

  NS.moneyCollector = {
    GetDB = function()
      return { schemaVersion = 1, realms = { ["Forever-Horde"] = realmDB } }
    end,
    GetRealmDB = function()
      return realmDB
    end,
  }

  return uiEnv, NS
end

T.describe("UI/PlannerTab", function()
  T.test("registers planner tab and renders empty state when no recipes are cached", function()
    local tmpNS = {}
    T.loadModule("Core/Namespace.lua", tmpNS)
    T.loadModule("Core/Storage.lua", tmpNS)
    local db = tmpNS.Storage.Init({})
    local realmDB = tmpNS.Storage.GetRealmDB(db, "Forever", "Horde")

    local uiEnv, NS = loadPlannerEnv(realmDB, nil)
    NS.MainFrame.Show()
    NS.MainFrame.SelectTab("planner")
    local frame = uiEnv.env.GoblinBankMainFrame

    T.assertTrue(hasText(frame, "Open any Profession window"))
    T.assertTrue(hasText(frame, "Type recipe to add..."))
  end)

  T.test("tracks recipes, switches sub-tabs, persists settings, and warns on AH override", function()
    local tmpNS = {}
    T.loadModule("Core/Namespace.lua", tmpNS)
    T.loadModule("Core/Storage.lua", tmpNS)
    local db = tmpNS.Storage.Init({})
    local realmDB = tmpNS.Storage.GetRealmDB(db, "Forever", "Horde")

    realmDB.characters["EngiAlt"] = {
      class = "HUNTER",
      money = 100000,
      assets = {
        bags = { [12365] = { name = "Dense Stone", count = 50, vendorPrice = 10 } },
        bank = {},
        mail = {},
        auctions = {},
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
          { itemID = 15992, name = "Dense Blasting Powder", qty = 1 },
          { itemID = 18256, name = "Imbued Vial", qty = 1 },
        },
      },
    }
    realmDB.vendorPrices[18256] = { name = "Imbued Vial", buyPrice = 300, unlimited = true }

    local priceDB = {
      ["Forever-Horde"] = {
        ["12365"] = makeWeekdayRecord({ 500, 400, 450, 480, 410, 420, 520 }),
        ["15992"] = makeWeekdayRecord({ 1400, 1400, 1400, 1400, 1400, 1400, 1400 }),
        ["15997"] = makeWeekdayRecord({ 42, 36, 40, 30, 35, 38, 48 }),
        ["18042"] = makeWeekdayRecord({ 42, 36, 40, 30, 35, 38, 48 }),
      },
    }

    local uiEnv, NS = loadPlannerEnv(realmDB, priceDB)
    NS.PlannerTab.TrackItem(realmDB, 18042)
    NS.PlannerTab.TrackItem(realmDB, 15992)
    NS.PlannerTab.SetActiveItem(realmDB, 18042)
    NS.PlannerTab.SetWeeklyTarget(realmDB, 18042, 20000)

    NS.MainFrame.Show()
    NS.MainFrame.SelectTab("planner")
    local frame = uiEnv.env.GoblinBankMainFrame

    T.assertTrue(hasText(frame, "HOLD"))
    T.assertTrue(hasText(frame, "Vendor: Imbued Vial"))

    -- Unified top-right Period selector drives Planner historyWindow (no duplicate 30d/60d/All buttons)
    NS.MainFrame.SetPeriod("30d")
    T.assertEqual(realmDB.planner.historyWindow, 30)
    NS.MainFrame.SetPeriod("60d")
    T.assertEqual(realmDB.planner.historyWindow, 60)
    NS.MainFrame.SetPeriod("all")
    T.assertEqual(realmDB.planner.historyWindow, 0)

    local bandsBtn = findButton(frame, "Market Bands")
    T.assertNotNil(bandsBtn)
    bandsBtn:Click()
    T.assertTrue(hasText(frame, "Lowest"))
    T.assertTrue(hasText(frame, "Median"))

    local reagentsBtn = findButton(frame, "Reagents")
    T.assertNotNil(reagentsBtn)
    reagentsBtn:Click()
    T.assertTrue(hasText(frame, "Dense Blasting Powder"))

    NS.PlannerTab.ToggleReagentMode(realmDB, 18042, 15992, true, false)
    NS.MainFrame.Refresh()
    T.assertTrue(hasText(frame, "costs more than crafting"))
  end)

  T.test("parses item links or numeric IDs and tracks via Quest Conversion tab", function()
    local tmpNS = {}
    T.loadModule("Core/Namespace.lua", tmpNS)
    T.loadModule("Core/Storage.lua", tmpNS)
    local db = tmpNS.Storage.Init({})
    local realmDB = tmpNS.Storage.GetRealmDB(db, "Forever", "Horde")

    local _, NS = loadPlannerEnv(realmDB, nil)
    local id1, label1 = NS.PlannerTab.ParseItemInput(
      "|cffffffff|Hitem:18042::::::::60:::::::|h[Thorium Headed Arrows]|h|r"
    )
    local id2, label2 = NS.PlannerTab.ParseItemInput("15997")

    T.assertEqual(id1, 18042)
    T.assertEqual(label1, "Thorium Headed Arrows")
    T.assertEqual(id2, 15997)
    T.assertNil(label2)
  end)

  T.test("attaches + Planner button to TradeSkillFrame and tracks selected recipe on click", function()
    local tmpNS = {}
    T.loadModule("Core/Namespace.lua", tmpNS)
    T.loadModule("Core/Storage.lua", tmpNS)
    local db = tmpNS.Storage.Init({})
    local realmDB = tmpNS.Storage.GetRealmDB(db, "Forever", "Horde")
    realmDB.recipes["EngiAlt"] = {
      [15997] = {
        itemID = 15997,
        name = "Thorium Shells",
        profession = "Engineering",
        yield = 200,
        reagents = { { itemID = 12359, name = "Thorium Bar", qty = 2 } },
      },
    }

    local uiEnv, NS = loadPlannerEnv(realmDB, nil)
    local tsFrame = uiEnv.env.CreateFrame("Frame", "TradeSkillFrame", uiEnv.env.UIParent)
    uiEnv.env.TradeSkillFrame = tsFrame
    uiEnv.env.GetTradeSkillSelectionIndex = function()
      return 2
    end
    uiEnv.env.GetTradeSkillItemLink = function(idx)
      if idx == 2 then
        return "|cffffffff|Hitem:15997::::::::60:::::::|h[Thorium Shells]|h|r"
      end
      return nil
    end

    local btn = NS.PlannerTab.AttachCraftWindowButton()
    T.assertNotNil(btn)
    btn:Click()

    T.assertNotNil(realmDB.planner.tracked[15997])
    T.assertEqual(realmDB.planner.activeItemID, 15997)
  end)

  T.test("syncs Blizzard Track Recipe checkbox only when syncTrackedRecipes setting is enabled", function()
    local tmpNS = {}
    T.loadModule("Core/Namespace.lua", tmpNS)
    T.loadModule("Core/Storage.lua", tmpNS)
    local db = tmpNS.Storage.Init({})
    local realmDB = tmpNS.Storage.GetRealmDB(db, "Forever", "Horde")

    local uiEnv, NS = loadPlannerEnv(realmDB, nil)
    uiEnv.env.C_TradeSkillUI = {
      GetRecipeSchematic = function(recipeID)
        if recipeID == 19800 then
          return { outputItemID = 15997 }
        end
        return nil
      end,
    }

    -- Default is false -> ignored
    local handledOff = NS.PlannerTab.HandleTrackedRecipeUpdate(19800, true, db, realmDB)
    T.assertFalse(handledOff)
    T.assertNil(realmDB.planner.tracked[15997])

    -- Enabled -> tracks on true, untracks on false
    db.settings.syncTrackedRecipes = true
    local handledOn = NS.PlannerTab.HandleTrackedRecipeUpdate(19800, true, db, realmDB)
    T.assertTrue(handledOn)
    T.assertNotNil(realmDB.planner.tracked[15997])

    NS.PlannerTab.HandleTrackedRecipeUpdate(19800, false, db, realmDB)
    T.assertNil(realmDB.planner.tracked[15997])
  end)
end)
