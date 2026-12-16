local T = ...
local UIMock = dofile("tests/ui_mock.lua")

local DAY = 86400
-- Fixed UTC anchor: 2026-12-16 12:00:00 UTC
local NOW_TS = 1797422400

local function collectDescendants(root, out)
  local list = out or {}
  if type(root) ~= "table" or type(root.children) ~= "table" then
    return list
  end
  for i = 1, #root.children do
    local child = root.children[i]
    list[#list + 1] = child
    collectDescendants(child, list)
  end
  return list
end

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
        list[#list + 1] = { fs = fs, text = fs:GetText() }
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

local function findTextIndex(entries, pattern, plain)
  for i = 1, #entries do
    if string.find(entries[i].text or "", pattern, 1, plain ~= false) then
      return i, entries[i]
    end
  end
  return nil, nil
end

local function findButtonByText(root, pattern, exact)
  local all = collectDescendants(root)
  for i = 1, #all do
    local frame = all[i]
    if frame._type == "Button" and frame:IsShown() and type(frame:GetScript("OnClick")) == "function" then
      local txt = frame:GetText() or ""
      if (exact and txt == pattern) or (not exact and string.find(txt, pattern, 1, true)) then
        return frame
      end
      if type(frame.fontStrings) == "table" then
        for j = 1, #frame.fontStrings do
          local fsText = frame.fontStrings[j]:GetText() or ""
          if (exact and fsText == pattern) or (not exact and string.find(fsText, pattern, 1, true)) then
            return frame
          end
        end
      end
    end
  end
  return nil
end

local function loadSettingsStack(opts)
  local mock = UIMock.New(opts)
  local NS = {}
  T.loadModule("Core/Namespace.lua", NS)
  T.loadModule("Core/Money.lua", NS)
  T.loadModule("Core/Storage.lua", NS)
  T.loadModule("Core/Ledger.lua", NS)
  T.loadModule("Core/Rollup.lua", NS)
  T.loadModule("Core/Analytics.lua", NS)
  mock:LoadUI("UI/MinimapButton.lua", NS)
  mock:LoadUI("UI/MainFrame.lua", NS)
  mock:LoadUI("UI/SettingsTab.lua", NS)
  return NS, mock
end

local function attachCollectors(NS, db, realmDB, charName)
  NS.moneyCollector = {
    GetDB = function()
      return db
    end,
    GetRealmDB = function()
      return realmDB
    end,
    GetCharName = function()
      return charName
    end,
  }
end

local function getMainContentFrame(mock)
  local main = mock.state.byName.GoblinBankMainFrame
  T.assertNotNil(main, "GoblinBankMainFrame must exist")
  for i = 1, #main.children do
    local child = main.children[i]
    if child._template == "InsetFrameTemplate" and #child.children > 0 then
      local content = child.children[1]
      if content and #content.children > 0 then
        return content
      end
    end
  end
  return nil
end

local function findVisiblePanel(mock)
  local content = getMainContentFrame(mock)
  T.assertNotNil(content)
  for i = 1, #content.children do
    if content.children[i]:IsShown() then
      return content.children[i]
    end
  end
  return nil
end

T.describe("UI/SettingsTab", function()
  T.test("registers settings tab and persists retentionDays selection", function()
    local NS, mock = loadSettingsStack({ nowTs = NOW_TS })
    T.assertNotNil(NS.SettingsTab)

    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    attachCollectors(NS, db, realmDB, "Mainchar")

    NS.MainFrame.Show()
    NS.MainFrame.SelectTab("settings")

    local panel = findVisiblePanel(mock)
    T.assertNotNil(panel)
    local texts = collectFontStrings(panel, true)
    T.assertNil(findTextIndex(texts, "Collecting character data...", true))

    local btn30 = findButtonByText(panel, "30d", true)
    local btn90 = findButtonByText(panel, "90d", true)
    local btn180 = findButtonByText(panel, "180d", true)
    local btn365 = findButtonByText(panel, "365d", true)
    local btnUnlim = findButtonByText(panel, "Unlimited", true)
    T.assertNotNil(btn30)
    T.assertNotNil(btn90)
    T.assertNotNil(btn180)
    T.assertNotNil(btn365)
    T.assertNotNil(btnUnlim)

    T.assertFalse(btn90:IsEnabled(), "default 90d button should be highlighted/disabled")
    T.assertTrue(btn30:IsEnabled())

    btn30:Click()
    T.assertEqual(db.settings.retentionDays, 30)
    T.assertFalse(btn30:IsEnabled())
    T.assertTrue(btn90:IsEnabled())

    btn180:Click()
    T.assertEqual(db.settings.retentionDays, 180)

    btn365:Click()
    T.assertEqual(db.settings.retentionDays, 365)

    btnUnlim:Click()
    T.assertEqual(db.settings.retentionDays, 0)
    T.assertFalse(btnUnlim:IsEnabled())
    T.assertTrue(btn365:IsEnabled())
  end)

  T.test("minimap checkbox handles true and 1, toggles MinimapButton, and persists across reload", function()
    local NS, mock = loadSettingsStack({ nowTs = NOW_TS })
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    mock.env.GoblinBankDB = db
    attachCollectors(NS, db, realmDB, "Mainchar")

    NS.MinimapButton.Init()
    local minimapBtn = mock.state.byName.GoblinBankMinimapButton
    T.assertNotNil(minimapBtn)
    T.assertTrue(minimapBtn:IsShown())

    NS.MainFrame.Show()
    NS.MainFrame.SelectTab("settings")

    local check = mock.state.byName.GoblinBankSettingsMinimapCheck
    T.assertNotNil(check, "GoblinBankSettingsMinimapCheck must exist")
    T.assertTrue(check:GetChecked())

    -- Toggle off via Click()
    check:Click()
    T.assertEqual(db.settings.showMinimap, false)
    T.assertFalse(minimapBtn:IsShown())
    T.assertFalse(check:GetChecked())

    -- Toggle back on via Click()
    check:Click()
    T.assertEqual(db.settings.showMinimap, true)
    T.assertTrue(minimapBtn:IsShown())
    T.assertTrue(check:GetChecked())

    -- Explicit 1 / nil GetChecked normalization (WoW 16001 vs Classic)
    local origGetChecked = check.GetChecked
    check.GetChecked = function()
      return nil
    end
    check:GetScript("OnClick")(check)
    T.assertEqual(db.settings.showMinimap, false)
    T.assertFalse(minimapBtn:IsShown())

    check.GetChecked = function()
      return 1
    end
    check:GetScript("OnClick")(check)
    T.assertEqual(db.settings.showMinimap, true)
    T.assertTrue(minimapBtn:IsShown())
    check.GetChecked = origGetChecked

    -- Persist false and simulate /reload
    check:Click()
    T.assertEqual(db.settings.showMinimap, false)
    db.settings.retentionDays = 180

    local NS2, mock2 = loadSettingsStack({ nowTs = NOW_TS, db = db })
    local realmDB2 = NS2.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    attachCollectors(NS2, db, realmDB2, "Mainchar")
    NS2.MinimapButton.Init()
    NS2.MainFrame.Show()
    NS2.MainFrame.SelectTab("settings")

    local minimapBtn2 = mock2.state.byName.GoblinBankMinimapButton
    local check2 = mock2.state.byName.GoblinBankSettingsMinimapCheck
    T.assertFalse(minimapBtn2:IsShown(), "hidden minimap state must persist across reload")
    T.assertFalse(check2:GetChecked(), "checkbox must sync from saved showMinimap = false")

    local panel2 = findVisiblePanel(mock2)
    local btn180 = findButtonByText(panel2, "180d", true)
    T.assertFalse(btn180:IsEnabled(), "saved retentionDays = 180 must highlight 180d on reload")
  end)

  T.test("Prune Now invokes Rollup.Prune and SnapshotDay, updates status, and refreshes MainFrame", function()
    local NS, mock = loadSettingsStack({ nowTs = NOW_TS })
    local db = NS.Storage.Init({ settings = { retentionDays = 30 } })
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    local main = NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS)
    main.money = 100000

    NS.Ledger.RecordDelta(realmDB, "Mainchar", 15000, { cat = "quest" }, NOW_TS - 45 * DAY)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 25000, { cat = "loot" }, NOW_TS - 35 * DAY)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 35000, { cat = "ah_sale" }, NOW_TS - 5 * DAY)
    attachCollectors(NS, db, realmDB, "Mainchar")

    NS.MainFrame.Show()
    NS.MainFrame.SelectTab("settings")
    local panel = findVisiblePanel(mock)

    local refreshCount = 0
    local origRefresh = NS.MainFrame.Refresh
    NS.MainFrame.Refresh = function(...)
      refreshCount = refreshCount + 1
      return origRefresh(...)
    end

    local pruneBtn = findButtonByText(panel, "Prune Now", true)
    T.assertNotNil(pruneBtn, "Prune Now button must exist")
    pruneBtn:Click()

    T.assertEqual(#realmDB.ledger, 1)
    T.assertEqual(realmDB.ledger[1].amount, 35000)
    T.assertNotNil(realmDB.dailyRollups[NS.FormatUTCDate(NOW_TS)])
    T.assertEqual(realmDB.dailyRollups[NS.FormatUTCDate(NOW_TS)].endLiquid, 100000)
    T.assertTrue(refreshCount >= 1, "Prune Now must refresh MainFrame")

    local texts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(texts, "Pruned 2", true))

    -- Second prune finds 0 entries
    pruneBtn:Click()
    texts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(texts, "Pruned 0", true))
  end)

  T.test("Reset Realm Data confirms via StaticPopup, wipes in-place, re-seeds char, clears filter", function()
    local NS, mock = loadSettingsStack({
      nowTs = NOW_TS,
      charName = "Mainchar",
      class = "WARRIOR",
      money = 543210,
    })
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    local origRealmRef = realmDB

    local main = NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS - 10)
    main.money = 1000
    local alt = NS.Storage.EnsureCharacter(realmDB, "OldAlt", "MAGE", NOW_TS - 10)
    alt.money = 999999
    NS.Ledger.RecordDelta(realmDB, "OldAlt", 50000, { cat = "loot" }, NOW_TS - 5)
    realmDB.dailyRollups["2026-12-01"] = { endLiquid = 999999, endAssets = 0, byChar = {} }

    attachCollectors(NS, db, realmDB, "Mainchar")
    NS.MainFrame.Show()
    NS.MainFrame.SetCharFilter("OldAlt")
    NS.MainFrame.SelectTab("settings")

    local dialog = mock.env.StaticPopupDialogs.GOBLINBANK_RESET_REALM
    T.assertNotNil(dialog, "GOBLINBANK_RESET_REALM popup dialog must be registered")
    T.assertEqual(dialog.button1, "Reset")
    T.assertEqual(dialog.button2, "Cancel")
    T.assertTrue(dialog.whileDead)
    T.assertTrue(dialog.hideOnEscape)

    local panel = findVisiblePanel(mock)
    local resetBtn = findButtonByText(panel, "Reset Realm Data", true)
    T.assertNotNil(resetBtn, "Reset Realm Data button must exist")

    -- Clicking Reset shows popup WITHOUT wiping yet
    resetBtn:Click()
    T.assertEqual(mock.state.activePopup, "GOBLINBANK_RESET_REALM")
    T.assertEqual(#origRealmRef.ledger, 1)
    T.assertNotNil(origRealmRef.characters.OldAlt)

    -- Cancelling preserves data
    mock:CancelPopup("GOBLINBANK_RESET_REALM")
    T.assertEqual(#origRealmRef.ledger, 1)
    T.assertNotNil(origRealmRef.characters.OldAlt)

    -- Confirming wipes in-place, re-seeds active online char with GetMoney(), snapshots day, clears filter
    resetBtn:Click()
    mock:ConfirmPopup("GOBLINBANK_RESET_REALM")

    T.assertEqual(NS.moneyCollector:GetRealmDB(), origRealmRef, "must mutate realmDB in-place")
    T.assertEqual(origRealmRef.nextId, 0)
    T.assertEqual(#origRealmRef.ledger, 0)
    T.assertNil(origRealmRef.characters.OldAlt)
    T.assertNil(origRealmRef.dailyRollups["2026-12-01"])

    local reseeded = origRealmRef.characters.Mainchar
    T.assertNotNil(reseeded, "active online character must be re-seeded")
    T.assertEqual(reseeded.money, 543210)

    local todayRollup = origRealmRef.dailyRollups[NS.FormatUTCDate(NOW_TS)]
    T.assertNotNil(todayRollup)
    T.assertEqual(todayRollup.endLiquid, 543210)

    T.assertNil(NS.MainFrame.GetState().charFilter, "stale charFilter must clear after reset")

    local texts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(texts, "reset", true))
  end)

  T.test("handles nil db and nil realmDB gracefully without errors", function()
    local NS, mock = loadSettingsStack({ nowTs = NOW_TS })
    attachCollectors(NS, nil, nil, nil)

    NS.MainFrame.Show()
    NS.MainFrame.SelectTab("settings")
    local panel = findVisiblePanel(mock)
    T.assertNotNil(panel)

    local btn30 = findButtonByText(panel, "30d", true)
    local pruneBtn = findButtonByText(panel, "Prune Now", true)
    local resetBtn = findButtonByText(panel, "Reset Realm Data", true)
    T.assertNotNil(btn30)
    T.assertNotNil(pruneBtn)
    T.assertNotNil(resetBtn)

    btn30:Click()
    pruneBtn:Click()
    resetBtn:Click()
    if mock.state.activePopup == "GOBLINBANK_RESET_REALM" then
      mock:ConfirmPopup("GOBLINBANK_RESET_REALM")
    end
  end)
end)
