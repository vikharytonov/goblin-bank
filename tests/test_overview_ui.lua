local T = ...
local UIMock = dofile("tests/ui_mock.lua")

local DAY = 86400
-- Fixed UTC anchor: 2026-12-16 12:00:00 UTC
local NOW_TS = 1797422400

local function stripColors(text)
  local s = tostring(text or "")
  s = string.gsub(s, "|c%x%x%x%x%x%x%x%x", "")
  s = string.gsub(s, "|r", "")
  return s
end

local function isNonFinite(v)
  return type(v) == "number" and (v ~= v or v == math.huge or v == -math.huge)
end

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

local function findHoverColumns(root, onlyShown)
  local all = collectDescendants(root)
  local cols = {}
  for i = 1, #all do
    local frame = all[i]
    if type(frame.GetScript) == "function" and type(frame:GetScript("OnEnter")) == "function" then
      if not onlyShown or frame:IsShown() then
        cols[#cols + 1] = frame
      end
    end
  end
  return cols
end

local function findClickableByText(root, substring)
  local all = collectDescendants(root)
  for i = 1, #all do
    local frame = all[i]
    if frame._type == "Button" and frame:IsShown() and type(frame:GetScript("OnClick")) == "function" then
      if string.find(frame:GetText() or "", substring, 1, true) then
        return frame
      end
      if type(frame.fontStrings) == "table" then
        for j = 1, #frame.fontStrings do
          local fs = frame.fontStrings[j]
          if string.find(fs:GetText() or "", substring, 1, true) then
            return frame
          end
        end
      end
    end
  end
  return nil
end

local function assertNoNaNInRegion(region, label)
  T.assertFalse(isNonFinite(region._width), label .. " width must be finite")
  T.assertFalse(isNonFinite(region._height), label .. " height must be finite")
  if type(region._points) == "table" then
    for i = 1, #region._points do
      local p = region._points[i]
      T.assertFalse(isNonFinite(p.x), label .. " point x must be finite")
      T.assertFalse(isNonFinite(p.y), label .. " point y must be finite")
    end
  end
end

local function assertNoNaNInTree(root)
  assertNoNaNInRegion(root, "root")
  if type(root.textures) == "table" then
    for i = 1, #root.textures do
      assertNoNaNInRegion(root.textures[i], "texture")
    end
  end
  if type(root.fontStrings) == "table" then
    for i = 1, #root.fontStrings do
      assertNoNaNInRegion(root.fontStrings[i], "fontString")
    end
  end
  local desc = collectDescendants(root)
  for i = 1, #desc do
    local child = desc[i]
    assertNoNaNInRegion(child, "child")
    if type(child.textures) == "table" then
      for j = 1, #child.textures do
        assertNoNaNInRegion(child.textures[j], "child texture")
      end
    end
    if type(child.fontStrings) == "table" then
      for j = 1, #child.fontStrings do
        assertNoNaNInRegion(child.fontStrings[j], "child fontString")
      end
    end
  end
end

local function tooltipContains(tooltip, substring)
  for i = 1, #tooltip.lines do
    local line = tooltip.lines[i]
    if string.find(line.left or "", substring, 1, true)
      or string.find(line.right or "", substring, 1, true) then
      return true
    end
  end
  return false
end

local function getColumnColorTextures(col)
  local list = {}
  if type(col.textures) == "table" then
    for i = 1, #col.textures do
      local tex = col.textures[i]
      if tex._color ~= nil then
        list[#list + 1] = tex
      end
    end
  end
  return list
end

local function loadUIStack(opts)
  local mock = UIMock.New(opts)
  local NS = {}
  T.loadModule("Core/Namespace.lua", NS)
  T.loadModule("Core/Money.lua", NS)
  T.loadModule("Core/Storage.lua", NS)
  T.loadModule("Core/Ledger.lua", NS)
  T.loadModule("Core/Rollup.lua", NS)
  T.loadModule("Core/Analytics.lua", NS)
  mock:LoadUI("UI/Theme.lua", NS)
  mock:LoadUI("UI/MainFrame.lua", NS)
  mock:LoadUI("UI/ChartWidget.lua", NS)
  mock:LoadUI("UI/OverviewTab.lua", NS)
  return NS, mock
end

local function attachCollectors(NS, db, realmDB)
  NS.moneyCollector = {
    GetDB = function()
      return db
    end,
    GetRealmDB = function()
      return realmDB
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

local function findVisibleOverviewPanel(mock)
  local content = getMainContentFrame(mock)
  T.assertNotNil(content, "MainFrame contentFrame must exist")
  for i = 1, #content.children do
    if content.children[i]:IsShown() then
      return content.children[i]
    end
  end
  return nil
end

T.describe("UI/ChartWidget", function()
  T.test("renders empty hint for 0 points without errors or NaN", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local parent = mock.env.CreateFrame("Frame", nil, mock.env.UIParent)
    local widget = NS.ChartWidget.Create(parent, 640, 125)

    T.assertNotNil(widget)
    T.assertNotNil(widget.frame)
    T.assertEqual(type(widget.SetData), "function")

    widget.SetData({})
    assertNoNaNInTree(widget.frame)
    T.assertEqual(#findHoverColumns(widget.frame, true), 0)

    local texts = collectFontStrings(widget.frame, true)
    T.assertNotNil(findTextIndex(texts, "No balance history for this period.", true))

    widget.SetData({}, "Nothing recorded yet.")
    texts = collectFontStrings(widget.frame, true)
    T.assertNotNil(findTextIndex(texts, "Nothing recorded yet.", true))

    widget.SetData(nil)
    assertNoNaNInTree(widget.frame)
    T.assertEqual(#findHoverColumns(widget.frame, true), 0)
  end)

  T.test("renders single data point without division-by-zero and shows axis labels", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local parent = mock.env.CreateFrame("Frame", nil, mock.env.UIParent)
    local widget = NS.ChartWidget.Create(parent, 640, 125)

    widget.SetData({
      { date = "2026-12-16", liquid = 123456, assets = 50000, netWorth = 173456 },
    })

    assertNoNaNInTree(widget.frame)
    local cols = findHoverColumns(widget.frame, true)
    T.assertEqual(#cols, 1)

    local colTex = getColumnColorTextures(cols[1])
    T.assertEqual(#colTex, 2)
    T.assertTrue(colTex[1]:IsShown())
    T.assertTrue(colTex[2]:IsShown())
    T.assertTrue(colTex[1]:GetHeight() >= 1)
    T.assertTrue(colTex[2]:GetHeight() >= 1)

    local pt2, relTo2 = colTex[2]:GetPoint(1)
    T.assertEqual(pt2, "BOTTOMLEFT")
    T.assertEqual(relTo2, cols[1], "assets texture must anchor directly to column frame")

    local texts = collectFontStrings(widget.frame, true)
    T.assertNotNil(findTextIndex(texts, "2026-12-16", true))
    local foundZero = false
    local foundMax = false
    local expectedMax = NS.Money.Format(173456)
    for i = 1, #texts do
      local plain = stripColors(texts[i].text)
      if plain == "0c" then
        foundZero = true
      end
      if string.find(plain, expectedMax, 1, true) then
        foundMax = true
      end
    end
    T.assertTrue(foundZero, "Y-axis should show 0c baseline")
    T.assertTrue(foundMax, "Y-axis should show max netWorth formatted")
  end)

  T.test("renders 95 points in bounded slots, reuses frames, and limits X-axis labels to 3", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local parent = mock.env.CreateFrame("Frame", nil, mock.env.UIParent)
    local widget = NS.ChartWidget.Create(parent, 640, 125)

    local series95 = {}
    for i = 1, 95 do
      local ts = NOW_TS - (95 - i) * DAY
      series95[i] = {
        date = NS.FormatUTCDate(ts),
        liquid = i * 10000,
        assets = i * 5000,
        netWorth = i * 15000,
      }
    end

    widget.SetData(series95)
    assertNoNaNInTree(widget.frame)

    local cols95 = findHoverColumns(widget.frame, true)
    T.assertEqual(#cols95, 95)

    local prevRight = -1
    for i = 1, #cols95 do
      local col = cols95[i]
      local w = col:GetWidth()
      T.assertTrue(w >= 1, "column width must be >= 1px")
      local _, _, _, x = col:GetPoint(1)
      T.assertTrue(x >= 0, "column x must stay inside plot bounds")
      T.assertTrue(x >= prevRight - 0.001, "column slots must not overlap")
      prevRight = x + w
      T.assertTrue(prevRight <= 640 + 0.001, "column right edge must stay within widget width")
    end

    local texts = collectFontStrings(widget.frame, true)
    local dateLabels = {}
    for i = 1, #texts do
      if string.match(texts[i].text or "", "^%d%d%d%d%-%d%d%-%d%d$") then
        dateLabels[#dateLabels + 1] = texts[i].text
      end
    end
    T.assertTrue(#dateLabels >= 2 and #dateLabels <= 3, "should render at most 3 X-axis date labels")
    T.assertEqual(dateLabels[1], series95[1].date)
    T.assertEqual(dateLabels[#dateLabels], series95[95].date)

    local poolDescCount = #collectDescendants(widget.frame)

    local series10 = {}
    for i = 1, 10 do
      series10[i] = series95[i]
    end
    widget.SetData(series10)
    T.assertEqual(#findHoverColumns(widget.frame, true), 10)
    T.assertEqual(#collectDescendants(widget.frame), poolDescCount, "shorter dataset must reuse pooled frames")

    widget.SetData(series95)
    T.assertEqual(#findHoverColumns(widget.frame, true), 95)
    T.assertEqual(#collectDescendants(widget.frame), poolDescCount, "repeated SetData must not allocate new frames")
  end)

  T.test("clamps negative/zero values, hides 0-height textures, and displays hover tooltip", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local parent = mock.env.CreateFrame("Frame", nil, mock.env.UIParent)
    local widget = NS.ChartWidget.Create(parent, 640, 125)

    widget.SetData({
      { date = "2026-12-15", liquid = -5000, assets = 0, netWorth = -5000 },
      { date = "2026-12-16", liquid = 0, assets = 10000, netWorth = 10000 },
    })
    assertNoNaNInTree(widget.frame)

    local cols = findHoverColumns(widget.frame, true)
    T.assertEqual(#cols, 2)

    -- Column 1: both clamped <= 0, so both color textures must be hidden
    local tex1 = getColumnColorTextures(cols[1])
    T.assertEqual(#tex1, 2)
    T.assertFalse(tex1[1]:IsShown(), "negative liquid texture must be hidden")
    T.assertFalse(tex1[2]:IsShown(), "zero assets texture must be hidden")

    -- Column 2: liquid == 0 hidden, assets > 0 shown & anchored directly to col at yOffset = 0
    local tex2 = getColumnColorTextures(cols[2])
    T.assertEqual(#tex2, 2)
    T.assertFalse(tex2[1]:IsShown(), "zero liquid texture must be hidden")
    T.assertTrue(tex2[2]:IsShown(), "positive assets texture must be shown")
    T.assertTrue(tex2[2]:GetHeight() >= 1)
    local pt, relTo, relPoint, _, yOff = tex2[2]:GetPoint(1)
    T.assertEqual(pt, "BOTTOMLEFT")
    T.assertEqual(relTo, cols[2])
    T.assertEqual(relPoint, "BOTTOMLEFT")
    T.assertEqual(yOff, 0)

    -- Hover tooltip shows un-clamped negative values and hides on OnLeave
    local tooltip = mock.env.GameTooltip
    cols[1]:GetScript("OnEnter")(cols[1])
    T.assertTrue(tooltip.shown)
    T.assertEqual(tooltip.owner, cols[1])
    T.assertTrue(tooltipContains(tooltip, "2026-12-15"))
    T.assertTrue(tooltipContains(tooltip, "Liquid Gold"))
    T.assertTrue(tooltipContains(tooltip, "Sellable Assets"))
    T.assertTrue(tooltipContains(tooltip, "Total Net Worth"))
    T.assertTrue(tooltipContains(tooltip, NS.Money.FormatColored(-5000)))

    cols[1]:GetScript("OnLeave")(cols[1])
    T.assertFalse(tooltip.shown)
  end)

  T.test("renders paired cashflow bars with legend and tooltip via SetCashflowData", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local parent = mock.env.CreateFrame("Frame", nil, mock.env.UIParent)
    local widget = NS.ChartWidget.Create(parent, 640, 125)

    widget.SetCashflowData({})
    local emptyTexts = collectFontStrings(widget.frame, true)
    T.assertNotNil(findTextIndex(emptyTexts, "No cashflow activity for this period.", true))

    widget.SetCashflowData({
      { date = "2026-12-15", income = 260000, expense = 120000, netFlow = 140000 },
      { date = "2026-12-16", income = 50000, expense = 0, netFlow = 50000 },
    })
    assertNoNaNInTree(widget.frame)

    local texts = collectFontStrings(widget.frame, true)
    T.assertNotNil(findTextIndex(texts, "Daily Cashflow", true))
    T.assertNotNil(findTextIndex(texts, "Earned", true))
    T.assertNotNil(findTextIndex(texts, "Spent", true))

    local cols = findHoverColumns(widget.frame, true)
    T.assertEqual(#cols, 2)

    local tex1 = getColumnColorTextures(cols[1])
    T.assertEqual(#tex1, 2)
    T.assertTrue(tex1[1]:IsShown())
    T.assertTrue(tex1[2]:IsShown())
    T.assertTrue(tex1[1]:GetHeight() > tex1[2]:GetHeight(), "26g income bar must be taller than 12g expense bar")

    local tex2 = getColumnColorTextures(cols[2])
    T.assertTrue(tex2[1]:IsShown())
    T.assertFalse(tex2[2]:IsShown(), "zero expense bar must be hidden")

    local tooltip = mock.env.GameTooltip
    cols[1]:GetScript("OnEnter")(cols[1])
    T.assertTrue(tooltip.shown)
    T.assertTrue(tooltipContains(tooltip, "Earned"))
    T.assertTrue(tooltipContains(tooltip, "Spent"))
    T.assertTrue(tooltipContains(tooltip, "Net Cashflow"))
    T.assertTrue(tooltipContains(tooltip, NS.Money.FormatSignedColored(140000)))
    cols[1]:GetScript("OnLeave")(cols[1])
    T.assertFalse(tooltip.shown)
  end)

  T.test("uses subtle themed hover band without white highlight and caps bar width on small series", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local parent = mock.env.CreateFrame("Frame", nil, mock.env.UIParent)
    local widget = NS.ChartWidget.Create(parent, 640, 125)

    widget.SetCashflowData({
      { date = "2026-12-15", income = 200000, expense = 80000, netFlow = 120000 },
      { date = "2026-12-16", income = 100000, expense = 40000, netFlow = 60000 },
    })

    local cols = findHoverColumns(widget.frame, true)
    T.assertEqual(#cols, 2)
    T.assertNil(cols[1]._highlightTexture, "chart columns must not use blinding WHITE8X8 additive highlight")
    T.assertTrue(cols[1]:GetWidth() <= 48, "bar width must be capped cleanly for small datasets")

    local hoverBand = cols[1]._hoverBand
    T.assertNotNil(hoverBand, "chart must provide subtle hover band texture")
    T.assertFalse(hoverBand:IsShown(), "hover band must stay hidden before hover")

    cols[1]:GetScript("OnEnter")(cols[1])
    T.assertTrue(hoverBand:IsShown(), "hover band must show on column hover")
    local _, _, _, alpha = hoverBand:GetColorTexture()
    T.assertTrue(alpha ~= nil and alpha > 0 and alpha <= 0.25, "hover band alpha must stay subtle")

    cols[1]:GetScript("OnLeave")(cols[1])
    T.assertFalse(hoverBand:IsShown(), "hover band must hide on mouse leave")
  end)

  T.test("renders diverging Cumulative Profit bars across loss and profit days with tooltip", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local parent = mock.env.CreateFrame("Frame", nil, mock.env.UIParent)
    local widget = NS.ChartWidget.Create(parent, 640, 125)

    T.assertEqual(type(widget.SetProfitData), "function")
    widget.SetProfitData({})
    local emptyTexts = collectFontStrings(widget.frame, true)
    T.assertNotNil(findTextIndex(emptyTexts, "No profit activity for this period.", true))

    widget.SetProfitData({
      { date = "2026-12-14", income = 0, expense = 80000, dayNet = -80000, cumulative = -80000 },
      { date = "2026-12-15", income = 100000, expense = 0, dayNet = 100000, cumulative = 20000 },
      { date = "2026-12-16", income = 60000, expense = 10000, dayNet = 50000, cumulative = 70000 },
    })
    assertNoNaNInTree(widget.frame)

    local texts = collectFontStrings(widget.frame, true)
    T.assertNotNil(findTextIndex(texts, "Cumulative Profit", true))
    T.assertNotNil(findTextIndex(texts, "Profit", true))
    T.assertNotNil(findTextIndex(texts, "Loss", true))

    local cols = findHoverColumns(widget.frame, true)
    T.assertEqual(#cols, 3)

    -- Day 1 is negative cumulative -> secondary (loss) bar shown, primary (profit) bar hidden
    local tex1 = getColumnColorTextures(cols[1])
    T.assertFalse(tex1[1]:IsShown(), "negative cumulative day must hide positive bar")
    T.assertTrue(tex1[2]:IsShown(), "negative cumulative day must show loss bar")
    T.assertTrue(tex1[2]:GetHeight() >= 1)

    -- Day 3 is positive cumulative -> primary (profit) bar shown, secondary (loss) bar hidden
    local tex3 = getColumnColorTextures(cols[3])
    T.assertTrue(tex3[1]:IsShown(), "positive cumulative day must show profit bar")
    T.assertFalse(tex3[2]:IsShown(), "positive cumulative day must hide loss bar")
    T.assertTrue(tex3[1]:GetHeight() >= 1)

    -- Tooltip shows Day Net and Cumulative Profit
    local tooltip = mock.env.GameTooltip
    cols[1]:GetScript("OnEnter")(cols[1])
    T.assertTrue(tooltip.shown)
    T.assertTrue(tooltipContains(tooltip, "Day Net"))
    T.assertTrue(tooltipContains(tooltip, "Cumulative Profit"))
    T.assertTrue(tooltipContains(tooltip, NS.Money.FormatSignedColored(-80000)))
    cols[1]:GetScript("OnLeave")(cols[1])
    T.assertFalse(tooltip.shown)
  end)
end)

T.describe("UI/OverviewTab", function()
  T.test("registers overview tab and renders formatted summary cards", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")

    local main = NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS)
    main.money = 250000
    main.assetsValue = 150000
    local alt = NS.Storage.EnsureCharacter(realmDB, "Bankalt", "MAGE", NOW_TS)
    alt.money = 50000
    alt.assetsValue = 100000

    NS.Ledger.RecordDelta(realmDB, "Mainchar", 120000, {
      cat = "ah_sale",
      itemID = 13468,
      itemName = "Black Lotus",
      qty = 2,
    }, NOW_TS - 120)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 80000, {
      cat = "ah_sale",
      itemID = 14047,
      itemName = "Runecloth",
      qty = 20,
    }, NOW_TS - 100)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 30000, {
      cat = "quest",
      itemName = "Wanted:Hogger",
    }, NOW_TS - 80)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -15000, {
      cat = "repair",
      counterparty = "Armorer",
    }, NOW_TS - 60)
    NS.Ledger.RecordMailSend(realmDB, "Mainchar", "Bankalt", 100000, 30, NOW_TS - 40)
    NS.Ledger.RecordMailReceive(realmDB, "Bankalt", "Mainchar", 100000, nil, NOW_TS - 30)

    attachCollectors(NS, db, realmDB)
    NS.MainFrame.Show()

    local panel = findVisibleOverviewPanel(mock)
    T.assertNotNil(panel)
    local texts = collectFontStrings(panel, true)

    T.assertNil(findTextIndex(texts, "Collecting character data...", true), "must not render placeholder")
    T.assertNotNil(findTextIndex(texts, "Liquid Gold", true))
    T.assertNotNil(findTextIndex(texts, "Sellable Assets", true))
    T.assertNotNil(findTextIndex(texts, "Total Net Worth", true))
    T.assertNotNil(findTextIndex(texts, "Period Net Cashflow", true))

    T.assertNotNil(findTextIndex(texts, NS.Money.FormatColored(300000), true))
    T.assertNotNil(findTextIndex(texts, NS.Money.FormatColored(250000), true))
    T.assertNotNil(findTextIndex(texts, NS.Money.FormatColored(550000), true))
    -- income = 230000, expense = 15030, netFlow = 214970
    T.assertNotNil(findTextIndex(texts, NS.Money.FormatSignedColored(214970), true))
    T.assertNil(
      findTextIndex(texts, " / -", true),
      "Period Net Cashflow card must show a single net value without income/expense subline"
    )
  end)

  T.test("auto-selects highest-impact category and breaks ties in favor of income", function()
    -- Case 1: Expense > Income auto-selects top Expense
    local NS1, mock1 = loadUIStack({ nowTs = NOW_TS })
    local db1 = NS1.Storage.Init({})
    local realm1 = NS1.Storage.GetRealmDB(db1, "Doomhowl", "Horde")
    NS1.Storage.EnsureCharacter(realm1, "Mainchar", "WARRIOR", NOW_TS).money = 500000
    NS1.Ledger.RecordDelta(realm1, "Mainchar", 200000, { cat = "quest", itemName = "Quest Gold" }, NOW_TS - 50)
    NS1.Ledger.RecordDelta(realm1, "Mainchar", -400000, { cat = "repair", counterparty = "Blacksmith" }, NOW_TS - 40)
    attachCollectors(NS1, db1, realm1)
    NS1.MainFrame.Show()

    local texts1 = collectFontStrings(findVisibleOverviewPanel(mock1), true)
    T.assertNotNil(findTextIndex(texts1, "Money Sinks: Repairs", true))
    T.assertNotNil(findTextIndex(texts1, "Blacksmith", true))

    -- Case 2: Tie (Income == Expense) breaks in favor of Income
    local NS2, mock2 = loadUIStack({ nowTs = NOW_TS })
    local db2 = NS2.Storage.Init({})
    local realm2 = NS2.Storage.GetRealmDB(db2, "Doomhowl", "Horde")
    NS2.Storage.EnsureCharacter(realm2, "Mainchar", "WARRIOR", NOW_TS).money = 500000
    NS2.Ledger.RecordDelta(realm2, "Mainchar", 200000, {
      cat = "ah_sale",
      itemID = 13468,
      itemName = "Black Lotus",
    }, NOW_TS - 50)
    NS2.Ledger.RecordDelta(realm2, "Mainchar", -200000, {
      cat = "ah_buy",
      itemID = 13512,
      itemName = "Flask of Supreme Power",
    }, NOW_TS - 40)
    attachCollectors(NS2, db2, realm2)
    NS2.MainFrame.Show()

    local texts2 = collectFontStrings(findVisibleOverviewPanel(mock2), true)
    T.assertNotNil(findTextIndex(texts2, "Gold Mines: AH Sales", true))
    T.assertNotNil(findTextIndex(texts2, "Black Lotus", true))
  end)

  T.test("clicking category bars updates item drill-down sorted by copper impact", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS).money = 900000

    NS.Ledger.RecordDelta(realmDB, "Mainchar", 80000, {
      cat = "ah_sale",
      itemID = 14047,
      itemName = "Runecloth",
      qty = 20,
    }, NOW_TS - 200)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 250000, {
      cat = "ah_sale",
      itemID = 13468,
      itemName = "Black Lotus",
      qty = 1,
    }, NOW_TS - 180)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -50000, {
      cat = "ah_buy",
      itemID = 13444,
      itemName = "Major Mana Potion",
      qty = 5,
    }, NOW_TS - 160)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -150000, {
      cat = "ah_buy",
      itemID = 13512,
      itemName = "Flask of Titans",
      qty = 1,
    }, NOW_TS - 140)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 40000, {
      cat = "quest",
      itemName = "Marshal Windsor",
    }, NOW_TS - 120)

    attachCollectors(NS, db, realmDB)
    NS.MainFrame.Show()

    local panel = findVisibleOverviewPanel(mock)
    local initialTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(initialTexts, "Gold Mines: AH Sales", true))

    local lotusIdx = findTextIndex(initialTexts, "Black Lotus", true)
    local clothIdx = findTextIndex(initialTexts, "Runecloth", true)
    T.assertNotNil(lotusIdx)
    T.assertNotNil(clothIdx)
    T.assertTrue(lotusIdx < clothIdx, "higher-impact item must appear before lower-impact item")

    -- Click Red (Spent) ratio bar to switch to Money Sinks, then verify auto-selected AH Purchases
    local spentRatioBtn = findClickableByText(panel, "-")
    T.assertNotNil(spentRatioBtn, "Spent ratio bar button must exist")
    spentRatioBtn:Click()

    local sinkTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(sinkTexts, "Money Sinks: AH Purchases", true))
    local flaskIdx = findTextIndex(sinkTexts, "Flask of Titans", true)
    local potionIdx = findTextIndex(sinkTexts, "Major Mana Potion", true)
    T.assertNotNil(flaskIdx)
    T.assertNotNil(potionIdx)
    T.assertTrue(flaskIdx < potionIdx, "Flask of Titans (15g) must precede Major Mana Potion (5g)")
    T.assertNotNil(findTextIndex(sinkTexts, NS.Money.FormatColored(150000), true))
    T.assertNotNil(findTextIndex(sinkTexts, NS.Money.FormatColored(50000), true))

    -- Click Green (Earned) ratio bar to switch back to Gold Mines, then click Quests
    local earnedRatioBtn = findClickableByText(panel, "+")
    T.assertNotNil(earnedRatioBtn, "Earned ratio bar button must exist")
    earnedRatioBtn:Click()

    local questBtn = findClickableByText(panel, "Quests")
    T.assertNotNil(questBtn, "Quests category button must exist")
    questBtn:Click()

    local questTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(questTexts, "Gold Mines: Quests", true))
    T.assertNotNil(findTextIndex(questTexts, "Marshal Windsor", true))
  end)

  T.test("handles nil realmDB, nil nowTs fallback, and empty period gracefully", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local db = NS.Storage.Init({})

    -- nil realmDB
    attachCollectors(NS, db, nil)
    NS.MainFrame.Show()
    local panel = findVisibleOverviewPanel(mock)
    T.assertNotNil(panel)
    local nilTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(nilTexts, NS.Money.FormatColored(0), true))
    T.assertNil(findTextIndex(nilTexts, " / -", true), "nil realmDB cashflow card must not render subline")

    -- valid realmDB with entries outside "today" period + nil nowTs fallback
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS - 3 * DAY).money = 75000
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 20000, { cat = "loot", itemName = "Old Loot" }, NOW_TS - 3 * DAY)
    attachCollectors(NS, db, realmDB)

    NS.MainFrame.SetPeriod("today")
    local emptyPeriodTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(emptyPeriodTexts, NS.Money.FormatColored(75000), true))
    T.assertNotNil(findTextIndex(emptyPeriodTexts, NS.Money.FormatSignedColored(0), true))

    -- Direct Refresh with nowTs = nil must fall back to time() without error
    T.assertNotNil(NS.OverviewTab)
    local directInstance = NS.OverviewTab.Build and NS.OverviewTab.Build(panel)
    if directInstance and type(directInstance.Refresh) == "function" then
      directInstance.Refresh({
        db = db,
        realmDB = realmDB,
        period = "7d",
        charFilter = nil,
        nowTs = nil,
      })
      local fallbackTexts = collectFontStrings(directInstance.frame, true)
      T.assertNotNil(findTextIndex(fallbackTexts, NS.Money.FormatSignedColored(20000), true))
    else
      -- Also verify MainFrame Refresh with GetState returning nowTs = nil works via OverviewTab's Refresh
      local origGetState = NS.MainFrame.GetState
      NS.MainFrame.GetState = function()
        return {
          db = db,
          realmDB = realmDB,
          charFilter = nil,
          period = "7d",
          activeTab = "overview",
          nowTs = nil,
        }
      end
      NS.MainFrame.Refresh()
      NS.MainFrame.GetState = origGetState
      local fallbackTexts = collectFontStrings(panel, true)
      T.assertNotNil(findTextIndex(fallbackTexts, NS.Money.FormatSignedColored(20000), true))
    end
  end)

  T.test("scales category bars on shared max and toggles bottom chart between Cashflow and Net Worth", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS).money = 500000

    NS.Ledger.RecordDelta(realmDB, "Mainchar", 260000, {
      cat = "ah_sale",
      itemID = 13468,
      itemName = "Black Lotus",
    }, NOW_TS - 120)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -120000, {
      cat = "ah_buy",
      itemID = 13512,
      itemName = "Flask of Titans",
    }, NOW_TS - 60)

    attachCollectors(NS, db, realmDB)
    NS.MainFrame.Show()

    local panel = findVisibleOverviewPanel(mock)
    local saleBtn = findClickableByText(panel, "AH Sales")
    T.assertNotNil(saleBtn, "AH Sales button must exist")
    local saleFillWidth = saleBtn._fill:GetWidth()

    local spentRatioBtn = findClickableByText(panel, "-")
    T.assertNotNil(spentRatioBtn, "Spent ratio bar button must exist")
    spentRatioBtn:Click()

    local buyBtn = findClickableByText(panel, "AH Purchases")
    T.assertNotNil(buyBtn, "AH Purchases button must exist after clicking Spent bar")
    T.assertTrue(
      saleFillWidth > buyBtn._fill:GetWidth() * 2,
      "26g AH Sales bar must be >2x wider than 12g AH Purchases bar on shared scale"
    )

    -- Default chart mode is Daily Cashflow
    local initialTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(initialTexts, "Daily Cashflow", true))

    -- Toggle to Profit
    local profitBtn = findClickableByText(panel, "Profit")
    T.assertNotNil(profitBtn, "Profit toggle button must exist")
    profitBtn:Click()

    local pfTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(pfTexts, "Cumulative Profit", true))

    -- Toggle to Net Worth
    local netWorthBtn = findClickableByText(panel, "Net Worth")
    T.assertNotNil(netWorthBtn, "Net Worth toggle button must exist")
    netWorthBtn:Click()

    local nwTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(nwTexts, "Net Worth History", true))

    -- Toggle back to Cashflow
    local cashflowBtn = findClickableByText(panel, "Cashflow")
    T.assertNotNil(cashflowBtn, "Cashflow toggle button must exist")
    cashflowBtn:Click()

    local cfTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(cfTexts, "Daily Cashflow", true))
  end)

  T.test("renders >3 categories with percent shares and scrolls both breakdown and drill-down", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS).money = 1000000

    -- 5 income categories + 6 expense categories = 11 categories (13 display rows with headers)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 100000, {
      cat = "ah_sale",
      itemID = 1,
      itemName = "Item1",
    }, NOW_TS - 110)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 50000, {
      cat = "vendor_sell",
      itemID = 2,
      itemName = "Item2",
    }, NOW_TS - 105)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 25000, { cat = "quest", note = "The Admiral's Orders" }, NOW_TS - 100)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 15000, { cat = "loot" }, NOW_TS - 95)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 10000, { cat = "mail_in", counterparty = "Friend" }, NOW_TS - 90)

    NS.Ledger.RecordDelta(realmDB, "Mainchar", -40000, { cat = "ah_buy", itemID = 10, itemName = "Buy1" }, NOW_TS - 80)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -30000, {
      cat = "vendor_buy",
      itemID = 11,
      itemName = "Buy2",
    }, NOW_TS - 75)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -15000, { cat = "repair", counterparty = "Armorer" }, NOW_TS - 70)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -8000, {
      cat = "ah_deposit",
      itemID = 12,
      itemName = "Dep1",
    }, NOW_TS - 65)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -5000, { cat = "service", note = "Whirlwind" }, NOW_TS - 60)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -2000, { cat = "mail_postage", counterparty = "Alt" }, NOW_TS - 55)

    -- Add 9 distinct AH sale items (>7 visible drill-down slots)
    for i = 2, 9 do
      NS.Ledger.RecordDelta(realmDB, "Mainchar", 1000 * i, {
        cat = "ah_sale",
        itemID = 200 + i,
        itemName = string.format("SaleItem%02d", i),
        qty = 1,
      }, NOW_TS - 50 + i)
    end

    attachCollectors(NS, db, realmDB)
    NS.MainFrame.Show()

    local panel = findVisibleOverviewPanel(mock)
    local initialTexts = collectFontStrings(panel, true)
    -- Percentage share appears on rows (e.g. "50%" or "%")
    T.assertNotNil(findTextIndex(initialTexts, "%", true), "category rows must display percentage shares")
    -- More than 3 income categories are visible dynamically without fixed 3-row cutoff
    T.assertNotNil(findTextIndex(initialTexts, "Loot", true), "4th income category must be visible")
    T.assertNotNil(findTextIndex(initialTexts, "Mail (In)", true), "5th income category must be visible")

    -- Switch to Money Sinks via red ratio bar to view all 6 expense categories
    local spentRatioBtn = findClickableByText(panel, "-")
    T.assertNotNil(spentRatioBtn, "Spent ratio bar button must exist")
    spentRatioBtn:Click()

    local expenseCatTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(expenseCatTexts, "Services", true), "5th expense category must be visible")
    T.assertNotNil(findTextIndex(expenseCatTexts, "Mail Postage", true), "6th expense category must be visible")

    -- Clicking Services shows note-based drill-down ("Whirlwind")
    local servicesBtn = findClickableByText(panel, "Services")
    T.assertNotNil(servicesBtn, "Services row must be clickable")
    servicesBtn:Click()
    local svcTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(svcTexts, "Money Sinks: Services", true))
    T.assertNotNil(findTextIndex(svcTexts, "Whirlwind", true), "service drill-down must display note label")

    -- Switch back to Gold Mines via green ratio bar, click AH Sales, and scroll drill-down to reach 9th item
    local earnedRatioBtn = findClickableByText(panel, "+")
    T.assertNotNil(earnedRatioBtn, "Earned ratio bar button must exist")
    earnedRatioBtn:Click()

    local ahSalesBtn = findClickableByText(panel, "AH Sales")
    T.assertNotNil(ahSalesBtn)
    ahSalesBtn:Click()

    local drillScroll = mock.state.byName.GoblinBankOverviewDrillScrollFrame
    T.assertNotNil(drillScroll, "drill-down scroll frame must exist")
    drillScroll:GetScript("OnVerticalScroll")(drillScroll, 23 * 2)
    local scrolledDrillTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(scrolledDrillTexts, "SaleItem02", true), "9th drill-down item must be reachable")
  end)

  T.test("drill-down replaces generic Other with readable source or category labels", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS).money = 50000

    NS.Ledger.RecordDelta(realmDB, "Mainchar", 1200, { cat = "loot", source = "loot" }, NOW_TS - 20)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 800, { cat = "loot", source = "loot" }, NOW_TS - 10)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -500, { cat = "repair" }, NOW_TS - 5)

    attachCollectors(NS, db, realmDB)
    NS.MainFrame.Show()

    local panel = findVisibleOverviewPanel(mock)
    local lootTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(lootTexts, "Coin Loot (2)", true), "loot drill-down must show readable Coin Loot")
    T.assertNil(findTextIndex(lootTexts, "Other", true), "drill-down must not display generic Other")

    local spentRatioBtn = findClickableByText(panel, "-")
    T.assertNotNil(spentRatioBtn)
    spentRatioBtn:Click()
    local repairTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(repairTexts, "Repairs", true))
    T.assertNil(findTextIndex(repairTexts, "Other", true), "repair drill-down must fall back to category label")
  end)

  T.test("uses flat bronze buttons, title coin icon, and item icons in drill-down rows", function()
    local NS, mock = loadUIStack({
      nowTs = NOW_TS,
      C_Item = {
        GetItemIconByID = function(itemID)
          if itemID == 13468 then
            return "Interface\\Icons\\INV_Misc_Herb_BlackLotus"
          end
          return nil
        end,
      },
    })
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS).money = 500000

    NS.Ledger.RecordDelta(realmDB, "Mainchar", 2100000, {
      cat = "ah_sale",
      itemID = 13468,
      itemName = "Black Lotus",
      qty = 3,
    }, NOW_TS - 30)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -5000, { cat = "repair", source = "repair_all" }, NOW_TS - 10)

    attachCollectors(NS, db, realmDB)
    NS.MainFrame.Show()

    T.assertEqual(type(NS.Theme.CreateFlatButton), "function", "Theme.CreateFlatButton must exist")
    T.assertEqual(type(NS.Theme.ResolveItemIcon), "function", "Theme.ResolveItemIcon must exist")

    local mainFrame = mock.state.byName.GoblinBankMainFrame
    local foundCoinIcon = false
    for i = 1, #mainFrame.textures do
      if mainFrame.textures[i]:GetTexture() == "Interface\\AddOns\\GoblinBank\\Media\\GoblinBankIcon" then
        foundCoinIcon = true
      end
    end
    T.assertTrue(foundCoinIcon, "MainFrame title bar must display GoblinBank coin icon")

    local panel = findVisibleOverviewPanel(mock)
    local foundLotusIcon = false
    local function scanTextures(frame)
      for i = 1, #frame.textures do
        local tex = frame.textures[i]
        if tex:IsShown() and tex:GetTexture() == "Interface\\Icons\\INV_Misc_Herb_BlackLotus" then
          foundLotusIcon = true
        end
      end
      for i = 1, #frame.children do
        if frame.children[i]:IsShown() then
          scanTextures(frame.children[i])
        end
      end
    end
    scanTextures(panel)
    T.assertTrue(foundLotusIcon, "Overview drill-down must display resolved item icon for Black Lotus")

    -- Switching to Money Sinks via red ratio bar auto-selects Repairs (no itemID) and hides the item icon
    local spentRatioBtn = findClickableByText(panel, "-")
    T.assertNotNil(spentRatioBtn)
    spentRatioBtn:Click()
    foundLotusIcon = false
    scanTextures(panel)
    T.assertFalse(foundLotusIcon, "Non-item drill-down rows must hide item icons")
  end)

  T.test("clickable ratio bar toggles Gold Mines vs Money Sinks exclusively with active glow indicator", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS).money = 500000

    NS.Ledger.RecordDelta(realmDB, "Mainchar", 300000, {
      cat = "ah_sale",
      itemID = 13468,
      itemName = "Black Lotus",
    }, NOW_TS - 120)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 50000, { cat = "quest", note = "Bounty" }, NOW_TS - 110)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -100000, {
      cat = "ah_buy",
      itemID = 13512,
      itemName = "Flask of Titans",
    }, NOW_TS - 100)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -20000, { cat = "repair", counterparty = "Blacksmith" }, NOW_TS - 90)

    attachCollectors(NS, db, realmDB)
    NS.MainFrame.Show()

    local panel = findVisibleOverviewPanel(mock)
    local earnedBtn = findClickableByText(panel, "+")
    local spentBtn = findClickableByText(panel, "-")
    T.assertNotNil(earnedBtn, "Earned (green) ratio button must be clickable")
    T.assertNotNil(spentBtn, "Spent (red) ratio button must be clickable")

    local initialTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(initialTexts, "Gold Mines", true))
    T.assertNotNil(findTextIndex(initialTexts, "AH Sales", true))
    T.assertNil(findTextIndex(initialTexts, "Money Sinks", true), "Money Sinks must be hidden when Gold Mines active")
    T.assertNil(findTextIndex(initialTexts, "AH Purchases", true))
    T.assertEqual(earnedBtn:GetAlpha(), 1)
    T.assertTrue(spentBtn:GetAlpha() < 1, "Inactive Spent bar must be dimmed")
    T.assertTrue(earnedBtn._glow:IsShown(), "Active Earned bar must show gold glow")
    T.assertFalse(spentBtn._glow:IsShown(), "Inactive Spent bar must hide gold glow")

    spentBtn:Click()

    local expenseTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(expenseTexts, "Money Sinks", true))
    T.assertNotNil(findTextIndex(expenseTexts, "AH Purchases", true))
    T.assertNotNil(findTextIndex(expenseTexts, "Money Sinks: AH Purchases", true))
    T.assertNotNil(findTextIndex(expenseTexts, "Flask of Titans", true))
    T.assertNil(findTextIndex(expenseTexts, "Gold Mines", true), "Gold Mines must be hidden when Money Sinks active")
    T.assertNil(findTextIndex(expenseTexts, "AH Sales", true))
    T.assertEqual(spentBtn:GetAlpha(), 1)
    T.assertTrue(earnedBtn:GetAlpha() < 1, "Inactive Earned bar must be dimmed")
    T.assertTrue(spentBtn._glow:IsShown(), "Active Spent bar must show gold glow")
    T.assertFalse(earnedBtn._glow:IsShown(), "Inactive Earned bar must hide gold glow")

    earnedBtn:Click()

    local backToIncomeTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(backToIncomeTexts, "Gold Mines: AH Sales", true))
    T.assertNotNil(findTextIndex(backToIncomeTexts, "Black Lotus", true))
    T.assertNil(findTextIndex(backToIncomeTexts, "AH Purchases", true))
  end)

  T.test("ratio bar enforces min clickable width on skewed totals and resets default on period change", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS).money = 500000

    -- Today: expense > income -> defaults to Money Sinks
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 1000, { cat = "loot", itemName = "Small Coin" }, NOW_TS - 60)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -500000, { cat = "ah_buy", itemName = "Expensive Epic" }, NOW_TS - 30)
    -- 3 days ago: huge income so 7d total has income > expense
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 1000000, { cat = "ah_sale", itemName = "Huge Sale" }, NOW_TS - 3 * DAY)

    attachCollectors(NS, db, realmDB)
    NS.MainFrame.Show()
    NS.MainFrame.SetPeriod("today")

    local panel = findVisibleOverviewPanel(mock)
    local todayTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(todayTexts, "Money Sinks: AH Purchases", true))
    T.assertNil(findTextIndex(todayTexts, "Gold Mines", true))

    local earnedBtn = findClickableByText(panel, "+")
    local spentBtn = findClickableByText(panel, "-")
    T.assertNotNil(earnedBtn)
    T.assertNotNil(spentBtn)
    T.assertTrue(earnedBtn:GetWidth() >= 56, "Tiny 0.2% Earned segment must keep minimum clickable width")
    assertNoNaNInTree(panel)

    -- Switching to 7d re-evaluates default side (income > expense -> Gold Mines)
    NS.MainFrame.SetPeriod("7d")
    local weekTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(weekTexts, "Gold Mines: AH Sales", true))
    T.assertNil(findTextIndex(weekTexts, "Money Sinks", true))
  end)

  T.test("single-sided period hides zero ratio segment and renders only the active side", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS).money = 500000

    NS.Ledger.RecordDelta(realmDB, "Mainchar", -25000, { cat = "repair", counterparty = "Smith" }, NOW_TS - 30)

    attachCollectors(NS, db, realmDB)
    NS.MainFrame.Show()

    local panel = findVisibleOverviewPanel(mock)
    T.assertNil(findClickableByText(panel, "+"), "Zero-income segment must be hidden")
    local spentBtn = findClickableByText(panel, "-")
    T.assertNotNil(spentBtn, "Non-zero expense segment must be visible")
    T.assertEqual(spentBtn:GetAlpha(), 1)
    T.assertTrue(spentBtn._glow:IsShown())

    local texts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(texts, "Money Sinks: Repairs", true))
    T.assertNil(findTextIndex(texts, "Gold Mines", true))
  end)
end)
