local T = ...
local UIMock = dofile("tests/ui_mock.lua")

local DAY = 86400
-- Fixed UTC anchor: 2026-12-16 12:00:00 UTC
local NOW_TS = 1797422400

local function collectVisibleDescendants(root, out)
  local list = out or {}
  if type(root) ~= "table" or type(root.children) ~= "table" then
    return list
  end
  for i = 1, #root.children do
    local child = root.children[i]
    if not child.IsShown or child:IsShown() then
      list[#list + 1] = child
      collectVisibleDescendants(child, list)
    end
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
  local all = collectVisibleDescendants(root)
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

local function findCheckButtonByText(root, label)
  local all = collectVisibleDescendants(root)
  for i = 1, #all do
    local frame = all[i]
    if frame._type == "CheckButton" and frame:IsShown() then
      local fs = frame.Text or frame.text
      if fs and fs:GetText() == label then
        return frame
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
    T.assertTableEqual(origRealmRef.excludedChars, {}, "excludedChars must wipe on realm reset")

    local texts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(texts, "reset", true))
  end)

  T.test("moves character selection from MainFrame header into SettingsTab checkboxes with persistence", function()
    local NS, mock = loadSettingsStack({ nowTs = NOW_TS })
    mock:LoadUI("UI/OverviewTab.lua", NS)
    mock:LoadUI("UI/LedgerTab.lua", NS)
    mock:LoadUI("UI/AssetsTab.lua", NS)

    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    local main = NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS)
    main.money = 100000
    local alt = NS.Storage.EnsureCharacter(realmDB, "Bankalt", "ROGUE", NOW_TS)
    alt.money = 250000
    local herb = NS.Storage.EnsureCharacter(realmDB, "Herbalt", "DRUID", NOW_TS)
    herb.money = 50000

    attachCollectors(NS, db, realmDB, "Mainchar")
    NS.MainFrame.Show()

    local mainFrame = mock.state.byName.GoblinBankMainFrame
    T.assertNil(findButtonByText(mainFrame, "All Characters", false), "header char dropdown must be removed")

    -- Bottom-docked native Blizzard tabs and top-right period filter dropdown
    local overviewTabBtn = findButtonByText(mainFrame, "Overview", true)
    local periodDropdownBtn = findButtonByText(mainFrame, "7d", true)
    T.assertNotNil(overviewTabBtn)
    T.assertNotNil(periodDropdownBtn, "period dropdown button must show current period")
    T.assertNil(findButtonByText(mainFrame, "Today", true), "standalone Today button must be replaced by dropdown")
    T.assertNil(findButtonByText(mainFrame, "30d", true), "standalone 30d button must be replaced by dropdown")
    T.assertNil(findButtonByText(mainFrame, "All", true), "standalone All button must be replaced by dropdown")
    local tabPoint, _, tabRelPoint = overviewTabBtn:GetPoint(1)
    T.assertEqual(tabPoint, "TOPLEFT", "first tab must dock at TOPLEFT of bottom edge")
    T.assertEqual(tabRelPoint, "BOTTOMLEFT", "first tab must anchor to frame BOTTOMLEFT")
    local periodPoint, _, _, _, periodY = periodDropdownBtn:GetPoint(1)
    T.assertEqual(periodPoint, "TOPRIGHT", "period dropdown must anchor at TOPRIGHT")
    T.assertEqual(periodY, -30, "period dropdown must sit in top utility row")

    -- Clicking period dropdown opens menu; choosing an option updates state, label, and closes menu
    periodDropdownBtn:Click()
    local optToday = findButtonByText(mainFrame, "Today", false)
    local opt30d = findButtonByText(mainFrame, "30d", false)
    local optAll = findButtonByText(mainFrame, "All", false)
    T.assertNotNil(optToday, "Today option must appear in opened period menu")
    T.assertNotNil(opt30d, "30d option must appear in opened period menu")
    T.assertNotNil(optAll, "All option must appear in opened period menu")

    opt30d:Click()
    T.assertEqual(NS.MainFrame.GetState().period, "30d")
    T.assertEqual(periodDropdownBtn:GetText(), "30d")
    T.assertNil(findButtonByText(mainFrame, "Today", false), "period menu must hide after selection")

    -- Opening menu and switching tabs closes the popup
    periodDropdownBtn:Click()
    T.assertNotNil(findButtonByText(mainFrame, "Today", false))
    NS.MainFrame.SelectTab("settings")
    T.assertNil(findButtonByText(mainFrame, "Today", false), "period menu must close on tab switch")
    local panel = findVisiblePanel(mock)
    local mainCheck = findCheckButtonByText(panel, "Mainchar")
    local altCheck = findCheckButtonByText(panel, "Bankalt")
    local herbCheck = findCheckButtonByText(panel, "Herbalt")
    T.assertNotNil(mainCheck, "Mainchar checkbox must exist")
    T.assertNotNil(altCheck, "Bankalt checkbox must exist")
    T.assertNotNil(herbCheck, "Herbalt checkbox must exist")
    T.assertTrue(mainCheck:GetChecked())
    T.assertTrue(altCheck:GetChecked())
    T.assertTrue(herbCheck:GetChecked())
    T.assertNil(NS.MainFrame.GetState().charFilter, "all characters checked yields nil filter")

    -- Uncheck Bankalt -> persisted in excludedChars, charFilter includes Mainchar + Herbalt
    altCheck:Click()
    T.assertFalse(altCheck:GetChecked())
    T.assertTrue(realmDB.excludedChars.Bankalt)
    T.assertTableEqual(NS.MainFrame.GetState().charFilter, { Mainchar = true, Herbalt = true })

    -- Switch to Overview and confirm liquid gold reflects only Mainchar (10g) + Herbalt (5g) = 15g
    NS.MainFrame.SelectTab("overview")
    local overviewTexts = collectFontStrings(findVisiblePanel(mock), true)
    T.assertNotNil(findTextIndex(overviewTexts, NS.Money.FormatColored(150000), true))

    -- Reload simulation preserves Bankalt unchecked; newly added alt is checked by default
    local NS2, mock2 = loadSettingsStack({ nowTs = NOW_TS, db = db })
    local realmDB2 = NS2.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    NS2.Storage.EnsureCharacter(realmDB2, "NewAlt", "MAGE", NOW_TS).money = 10000
    attachCollectors(NS2, db, realmDB2, "Mainchar")
    NS2.MainFrame.Show()
    NS2.MainFrame.SelectTab("settings")

    local panel2 = findVisiblePanel(mock2)
    local altCheck2 = findCheckButtonByText(panel2, "Bankalt")
    local newAltCheck = findCheckButtonByText(panel2, "NewAlt")
    T.assertNotNil(altCheck2)
    T.assertNotNil(newAltCheck)
    T.assertFalse(altCheck2:GetChecked(), "excluded character must stay unchecked after reload")
    T.assertTrue(newAltCheck:GetChecked(), "new character must be checked by default")

    -- None and All quick buttons
    local noneBtn = findButtonByText(panel2, "None", true)
    local allBtn = findButtonByText(panel2, "All", true)
    T.assertNotNil(noneBtn, "None button must exist in character section")
    T.assertNotNil(allBtn, "All button must exist in character section")

    noneBtn:Click()
    T.assertTableEqual(NS2.MainFrame.GetState().charFilter, {})
    T.assertFalse(newAltCheck:GetChecked())

    allBtn:Click()
    T.assertNil(NS2.MainFrame.GetState().charFilter)
    T.assertTrue(altCheck2:GetChecked())
    T.assertTrue(newAltCheck:GetChecked())
  end)

  T.test("character checkboxes handle 1/nil GetChecked and >9 characters via virtualized scrolling", function()
    local NS, mock = loadSettingsStack({ nowTs = NOW_TS })
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    for i = 1, 12 do
      local name = string.format("Alt%02d", i)
      NS.Storage.EnsureCharacter(realmDB, name, "WARRIOR", NOW_TS).money = i * 1000
    end
    attachCollectors(NS, db, realmDB, "Alt01")

    NS.MainFrame.Show()
    NS.MainFrame.SelectTab("settings")
    local panel = findVisiblePanel(mock)

    local check1 = findCheckButtonByText(panel, "Alt01")
    T.assertNotNil(check1)
    T.assertNil(findCheckButtonByText(panel, "Alt12"), "Alt12 should be below the 3x3 scroll viewport initially")

    -- Explicit 1 / nil GetChecked normalization
    local origGetChecked = check1.GetChecked
    check1.GetChecked = function()
      return nil
    end
    check1:GetScript("OnClick")(check1)
    T.assertTrue(realmDB.excludedChars.Alt01)

    check1.GetChecked = function()
      return 1
    end
    check1:GetScript("OnClick")(check1)
    T.assertNil(realmDB.excludedChars.Alt01)
    check1.GetChecked = origGetChecked

    -- Scroll down 1 row to bring Alt10..Alt12 into view
    local scrollFrame = mock.state.byName.GoblinBankSettingsCharsScrollFrame
    T.assertNotNil(scrollFrame, "character grid scroll frame must exist")
    scrollFrame:GetScript("OnVerticalScroll")(scrollFrame, 22)
    T.assertNotNil(findCheckButtonByText(panel, "Alt12"), "Alt12 must be visible after scrolling down")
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
