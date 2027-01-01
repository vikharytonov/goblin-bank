local _, NS = ...

local OverviewTab = {}
NS.OverviewTab = OverviewTab

local PANEL_WIDTH = 752
local CARD_HEIGHT = 56
local CARD_WIDTH = 182
local CARD_GAP = 8

local MIDDLE_Y = -64
local MIDDLE_HEIGHT = 196
local LEFT_PANE_WIDTH = 368
local RIGHT_PANE_WIDTH = 376
local RIGHT_PANE_X = 376

local RATIO_BAR_WIDTH = 352
local RATIO_BAR_HEIGHT = 18
local MIN_RATIO_SEG_W = 56
local RATIO_INACTIVE_ALPHA = 0.55
local RATIO_HOVER_ALPHA = 0.80
local CAT_LIST_TOP_Y = -42
local VISIBLE_CAT_ROWS = 8
local CAT_ROW_WIDTH = 332
local CAT_ROW_HEIGHT = 18

local MAX_DRILL_ROWS = 7
local DRILL_ROW_WIDTH = 338
local DRILL_ROW_HEIGHT = 20
local DRILL_ROW_STRIDE = 22

local CHART_Y = -284
local CHART_HEIGHT = 120

local FALLBACK_COLORS = {
  PANEL_BG = { 0.125, 0.125, 0.132, 0.92 },
  SUBPANEL_BG = { 0.095, 0.095, 0.100, 0.92 },
  TRACK_BG = { 0.145, 0.145, 0.152, 0.86 },
  DRILL_ROW_BG = { 0.120, 0.120, 0.126, 0.72 },
  SELECTED_BG = { 1.0, 0.82, 0.0, 0.20 },
  ACCENT_GOLD = { 1.0, 0.82, 0.0, 1.0 },
  GOLD_GLOW = { 1.0, 0.82, 0.0, 0.36 },
  HOVER_BG = { 1.0, 0.88, 0.40, 0.14 },
  TEXT_MUTED = { 0.68, 0.68, 0.68, 1.0 },
  INCOME_BAR = { 0.22, 0.74, 0.38, 0.88 },
  EXPENSE_BAR = { 0.84, 0.28, 0.24, 0.88 },
}

local function applyColor(tex, key)
  local c = (NS.Theme and NS.Theme.COLORS and NS.Theme.COLORS[key]) or FALLBACK_COLORS[key]
  tex:SetColorTexture(c[1], c[2], c[3], c[4] == nil and 1 or c[4])
end

local function applyTextColor(fs, key)
  local c = (NS.Theme and NS.Theme.COLORS and NS.Theme.COLORS[key]) or FALLBACK_COLORS[key]
  fs:SetTextColor(c[1], c[2], c[3], c[4] == nil and 1 or c[4])
end

local function applyBorder(frame)
  if NS.Theme then
    if NS.Theme.TintChrome then
      NS.Theme.TintChrome(frame)
    end
    if NS.Theme.ApplyBorder then
      NS.Theme.ApplyBorder(frame, NS.Theme.COLORS and NS.Theme.COLORS.BORDER_SUBTLE or nil)
    end
  end
end

local function formatColored(copper)
  if NS.Money and NS.Money.FormatColored then
    return NS.Money.FormatColored(copper)
  end
  return tostring(copper) .. "c"
end

local function formatSignedColored(copper)
  if NS.Money and NS.Money.FormatSignedColored then
    return NS.Money.FormatSignedColored(copper)
  end
  return tostring(copper) .. "c"
end

local function createCard(parent, titleText, xOffset)
  local card = CreateFrame("Frame", nil, parent, "InsetFrameTemplate")
  card:SetSize(CARD_WIDTH, CARD_HEIGHT)
  card:SetPoint("TOPLEFT", parent, "TOPLEFT", xOffset, 0)

  local bg = card:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(card)
  applyColor(bg, "PANEL_BG")
  applyBorder(card)

  local title = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  title:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -7)
  title:SetWidth(CARD_WIDTH - 16)
  title:SetJustifyH("LEFT")
  applyTextColor(title, "ACCENT_GOLD")
  title:SetText(titleText)

  local value = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  value:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -23)
  value:SetWidth(CARD_WIDTH - 16)
  value:SetJustifyH("LEFT")
  value:SetText(formatColored(0))

  return {
    frame = card,
    title = title,
    value = value,
  }
end

local function createRatioSegment(parent, anchorPoint, xOffset, fillColorKey, textJustify)
  local btn = CreateFrame("Button", nil, parent)
  btn:SetPoint(anchorPoint, parent, anchorPoint, xOffset, -1)
  btn:SetSize(1, RATIO_BAR_HEIGHT - 2)

  local glow = btn:CreateTexture(nil, "BACKGROUND")
  glow:SetPoint("TOPLEFT", btn, "TOPLEFT", -2, 2)
  glow:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 2, -2)
  applyColor(glow, "GOLD_GLOW")
  glow:Hide()

  local fill = btn:CreateTexture(nil, "BORDER")
  fill:SetAllPoints(btn)
  applyColor(fill, fillColorKey)

  local activeWash = btn:CreateTexture(nil, "ARTWORK")
  activeWash:SetAllPoints(btn)
  applyColor(activeWash, "SELECTED_BG")
  activeWash:Hide()

  local hover = btn:CreateTexture(nil, "ARTWORK")
  hover:SetAllPoints(btn)
  applyColor(hover, "HOVER_BG")
  hover:Hide()

  local top = btn:CreateTexture(nil, "OVERLAY")
  top:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
  top:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
  top:SetHeight(1)
  applyColor(top, "ACCENT_GOLD")
  top:Hide()

  local bottom = btn:CreateTexture(nil, "OVERLAY")
  bottom:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
  bottom:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
  bottom:SetHeight(1)
  applyColor(bottom, "ACCENT_GOLD")
  bottom:Hide()

  local left = btn:CreateTexture(nil, "OVERLAY")
  left:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
  left:SetWidth(1)
  applyColor(left, "ACCENT_GOLD")
  left:Hide()

  local right = btn:CreateTexture(nil, "OVERLAY")
  right:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
  right:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
  right:SetWidth(1)
  applyColor(right, "ACCENT_GOLD")
  right:Hide()

  local labelFs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  labelFs:SetPoint("LEFT", btn, "LEFT", 4, 0)
  labelFs:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
  labelFs:SetJustifyH(textJustify)
  if labelFs.SetWordWrap then
    labelFs:SetWordWrap(false)
  end

  btn:SetScript("OnEnter", function(self)
    if not self._active then
      hover:Show()
      self:SetAlpha(RATIO_HOVER_ALPHA)
    end
  end)

  btn:SetScript("OnLeave", function(self)
    hover:Hide()
    if not self._active then
      self:SetAlpha(RATIO_INACTIVE_ALPHA)
    end
  end)

  btn._glow = glow
  btn._fill = fill
  btn._activeWash = activeWash
  btn._hover = hover
  btn._goldBorders = { top, bottom, left, right }
  btn._labelFs = labelFs
  btn._active = false
  btn:Hide()
  return btn
end

local function createCategoryRow(parent, yOffset)
  local btn = CreateFrame("Button", nil, parent)
  btn:SetSize(CAT_ROW_WIDTH, CAT_ROW_HEIGHT)
  btn:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, yOffset)
  btn:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

  local track = btn:CreateTexture(nil, "BACKGROUND")
  track:SetAllPoints(btn)
  applyColor(track, "TRACK_BG")

  local fill = btn:CreateTexture(nil, "BORDER")
  fill:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
  fill:SetSize(4, CAT_ROW_HEIGHT - 2)
  applyColor(fill, "INCOME_BAR")

  local selectedBg = btn:CreateTexture(nil, "ARTWORK")
  selectedBg:SetAllPoints(btn)
  applyColor(selectedBg, "SELECTED_BG")
  selectedBg:Hide()

  local headerFs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  headerFs:SetPoint("LEFT", btn, "LEFT", 2, 0)
  headerFs:SetWidth(CAT_ROW_WIDTH - 4)
  headerFs:SetJustifyH("LEFT")
  applyTextColor(headerFs, "TEXT_MUTED")
  headerFs:Hide()

  local labelFs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  labelFs:SetPoint("LEFT", btn, "LEFT", 6, 0)
  labelFs:SetWidth(156)
  labelFs:SetJustifyH("LEFT")
  if labelFs.SetWordWrap then
    labelFs:SetWordWrap(false)
  end

  local amountFs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  amountFs:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
  amountFs:SetWidth(120)
  amountFs:SetJustifyH("RIGHT")

  local shareFs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  shareFs:SetPoint("RIGHT", amountFs, "LEFT", -4, 0)
  shareFs:SetWidth(36)
  shareFs:SetJustifyH("RIGHT")
  applyTextColor(shareFs, "TEXT_MUTED")

  btn._track = track
  btn._fill = fill
  btn._selectedBg = selectedBg
  btn._headerFs = headerFs
  btn._labelFs = labelFs
  btn._shareFs = shareFs
  btn._amountFs = amountFs
  btn:Hide()
  return btn
end

local function createDrillRow(parent, yOffset)
  local row = CreateFrame("Frame", nil, parent)
  row:SetSize(DRILL_ROW_WIDTH, DRILL_ROW_HEIGHT)
  row:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, yOffset)

  local bg = row:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(row)
  applyColor(bg, "DRILL_ROW_BG")

  local iconTex = row:CreateTexture(nil, "ARTWORK")
  iconTex:SetSize(16, 16)
  iconTex:SetPoint("LEFT", row, "LEFT", 5, 0)
  if NS.Theme and NS.Theme.ApplyIconTexCoord then
    NS.Theme.ApplyIconTexCoord(iconTex)
  end
  iconTex:Hide()

  local nameFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  nameFs:SetPoint("LEFT", row, "LEFT", 6, 0)
  nameFs:SetWidth(212)
  nameFs:SetJustifyH("LEFT")
  if nameFs.SetWordWrap then
    nameFs:SetWordWrap(false)
  end

  local valueFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  valueFs:SetPoint("RIGHT", row, "RIGHT", -6, 0)
  valueFs:SetWidth(112)
  valueFs:SetJustifyH("RIGHT")

  row._iconTex = iconTex
  row._nameFs = nameFs
  row._valueFs = valueFs
  row:Hide()
  return row
end

local function resolveDisplayItemName(itemID)
  if type(itemID) ~= "number" or itemID <= 0 then
    return nil
  end
  if type(C_Item) == "table" and type(C_Item.GetItemNameByID) == "function" then
    local name = C_Item.GetItemNameByID(itemID)
    if type(name) == "string" and name ~= "" then
      return name
    end
  end
  if type(GetItemInfo) == "function" then
    local name = GetItemInfo(itemID)
    if type(name) == "string" and name ~= "" then
      return name
    end
  end
  return "Item #" .. tostring(itemID)
end

local function formatDrillItemLabel(row, fallbackLabel)
  local base = row.itemName
  if type(base) ~= "string" or base == "" then
    base = resolveDisplayItemName(row.itemID)
  end
  if type(base) ~= "string" or base == "" then
    base = row.note
  end
  if type(base) ~= "string" or base == "" then
    base = row.counterparty
  end
  if type(base) ~= "string" or base == "" then
    base = (NS.GetSourceLabel and NS.GetSourceLabel(row.source)) or row.source
  end
  if type(base) ~= "string" or base == "" then
    base = (type(fallbackLabel) == "string" and fallbackLabel ~= "") and fallbackLabel or "Misc"
  end
  if type(row.qty) == "number" and row.qty > 0 then
    return string.format("%s x%d", base, row.qty)
  end
  if type(row.count) == "number" and row.count > 1 then
    return string.format("%s (%d)", base, row.count)
  end
  return base
end

function OverviewTab.Build(parent)
  local panel = CreateFrame("Frame", nil, parent)
  panel:SetAllPoints(parent)

  -- Top summary cards
  local cardLiquid = createCard(panel, "Liquid Gold", 0)
  local cardAssets = createCard(panel, "Sellable Assets", CARD_WIDTH + CARD_GAP)
  local cardNetWorth = createCard(panel, "Total Net Worth", (CARD_WIDTH + CARD_GAP) * 2)
  local cardCashflow = createCard(panel, "Period Net Cashflow", (CARD_WIDTH + CARD_GAP) * 3)

  -- Middle-left: Category Breakdown
  local catPane = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
  catPane:SetSize(LEFT_PANE_WIDTH, MIDDLE_HEIGHT)
  catPane:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, MIDDLE_Y)

  local catBg = catPane:CreateTexture(nil, "BACKGROUND")
  catBg:SetAllPoints(catPane)
  applyColor(catBg, "SUBPANEL_BG")
  applyBorder(catPane)

  local catHeader = catPane:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  catHeader:SetPoint("TOPLEFT", catPane, "TOPLEFT", 8, -6)
  applyTextColor(catHeader, "ACCENT_GOLD")
  catHeader:SetText("Category Breakdown")

  -- Earned vs. Spent clickable ratio bar
  local ratioFrame = CreateFrame("Frame", nil, catPane)
  ratioFrame:SetSize(RATIO_BAR_WIDTH, RATIO_BAR_HEIGHT)
  ratioFrame:SetPoint("TOPLEFT", catPane, "TOPLEFT", 8, -20)

  local ratioTrack = ratioFrame:CreateTexture(nil, "BACKGROUND")
  ratioTrack:SetAllPoints(ratioFrame)
  applyColor(ratioTrack, "TRACK_BG")

  local ratioEarnedBtn = createRatioSegment(ratioFrame, "TOPLEFT", 1, "INCOME_BAR", "LEFT")
  local ratioSpentBtn = createRatioSegment(ratioFrame, "TOPRIGHT", -1, "EXPENSE_BAR", "RIGHT")

  ratioFrame:Hide()

  local catScrollFrame = CreateFrame(
    "ScrollFrame",
    "GoblinBankOverviewCatScrollFrame",
    catPane,
    "FauxScrollFrameTemplate"
  )
  catScrollFrame:SetPoint("TOPLEFT", catPane, "TOPLEFT", 6, CAT_LIST_TOP_Y)
  catScrollFrame:SetPoint("BOTTOMRIGHT", catPane, "BOTTOMRIGHT", -24, 6)

  local catEmpty = catPane:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  catEmpty:SetPoint("CENTER", catPane, "CENTER", 0, -6)
  catEmpty:SetWidth(LEFT_PANE_WIDTH - 24)
  catEmpty:SetJustifyH("CENTER")
  catEmpty:SetText("No category activity for this period.")
  catEmpty:Hide()

  local catButtons = {}
  for i = 1, VISIBLE_CAT_ROWS do
    local btn = createCategoryRow(catPane, CAT_LIST_TOP_Y - ((i - 1) * (CAT_ROW_HEIGHT + 1)))
    if btn.SetFrameLevel and catScrollFrame.GetFrameLevel then
      btn:SetFrameLevel(catScrollFrame:GetFrameLevel() + 2)
    end
    catButtons[i] = btn
  end

  -- Middle-right: Item Drill-Down
  local drillPane = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
  drillPane:SetSize(RIGHT_PANE_WIDTH, MIDDLE_HEIGHT)
  drillPane:SetPoint("TOPLEFT", panel, "TOPLEFT", RIGHT_PANE_X, MIDDLE_Y)

  local drillBg = drillPane:CreateTexture(nil, "BACKGROUND")
  drillBg:SetAllPoints(drillPane)
  applyColor(drillBg, "SUBPANEL_BG")
  applyBorder(drillPane)

  local drillTitle = drillPane:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  drillTitle:SetPoint("TOPLEFT", drillPane, "TOPLEFT", 8, -6)
  drillTitle:SetWidth(RIGHT_PANE_WIDTH - 16)
  drillTitle:SetJustifyH("LEFT")
  applyTextColor(drillTitle, "ACCENT_GOLD")
  drillTitle:SetText("Item Drill-Down")

  local drillScrollFrame = CreateFrame(
    "ScrollFrame",
    "GoblinBankOverviewDrillScrollFrame",
    drillPane,
    "FauxScrollFrameTemplate"
  )
  drillScrollFrame:SetPoint("TOPLEFT", drillPane, "TOPLEFT", 6, -24)
  drillScrollFrame:SetPoint("BOTTOMRIGHT", drillPane, "BOTTOMRIGHT", -24, 6)

  local drillEmpty = drillPane:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  drillEmpty:SetPoint("CENTER", drillPane, "CENTER", 0, -8)
  drillEmpty:SetWidth(RIGHT_PANE_WIDTH - 24)
  drillEmpty:SetJustifyH("CENTER")
  drillEmpty:SetText("Select a category to inspect items.")
  drillEmpty:Hide()

  local drillRows = {}
  for i = 1, MAX_DRILL_ROWS do
    local row = createDrillRow(drillPane, -25 - ((i - 1) * DRILL_ROW_STRIDE))
    if row.SetFrameLevel and drillScrollFrame.GetFrameLevel then
      row:SetFrameLevel(drillScrollFrame:GetFrameLevel() + 2)
    end
    drillRows[i] = row
  end

  -- Bottom: Toggleable Chart (Daily Cashflow | Cumulative Profit | Net Worth)
  local chartWidget = NS.ChartWidget and NS.ChartWidget.Create(panel, PANEL_WIDTH, CHART_HEIGHT) or nil
  local chartMode = "cashflow"
  local chartTabBar = nil
  local cashflowModeBtn = nil
  local profitModeBtn = nil
  local netWorthModeBtn = nil

  local selectedCategory = nil
  local selectedBreakdownSide = nil
  local lastPeriod = nil
  local currentState = nil
  local currentSummary = nil
  local currentIncList = {}
  local currentExpList = {}
  local catDisplayList = {}
  local currentMaxCatAbs = 0
  local currentDrillItems = {}
  local currentDrillFallbackLabel = nil

  local function updateChartModeButtons()
    if chartTabBar and chartTabBar.Select then
      chartTabBar.Select(chartMode)
      return
    end
    if cashflowModeBtn then
      if chartMode == "cashflow" then
        cashflowModeBtn:Disable()
      else
        cashflowModeBtn:Enable()
      end
    end
    if profitModeBtn then
      if chartMode == "profit" then
        profitModeBtn:Disable()
      else
        profitModeBtn:Enable()
      end
    end
    if netWorthModeBtn then
      if chartMode == "networth" then
        netWorthModeBtn:Disable()
      else
        netWorthModeBtn:Enable()
      end
    end
  end

  local function renderChart()
    updateChartModeButtons()
    if not chartWidget then
      return
    end
    if not currentState or not currentState.realmDB or not NS.Analytics then
      if chartMode == "cashflow" and chartWidget.SetCashflowData then
        chartWidget.SetCashflowData({})
      elseif chartMode == "profit" and chartWidget.SetProfitData then
        chartWidget.SetProfitData({})
      else
        chartWidget.SetData({})
      end
      return
    end

    if chartMode == "cashflow" and chartWidget.SetCashflowData and NS.Analytics.GetCashflowSeries then
      local cfSeries = NS.Analytics.GetCashflowSeries(currentState.realmDB, {
        period = currentState.period,
        char = currentState.charFilter,
        nowTs = currentState.nowTs,
      })
      chartWidget.SetCashflowData(cfSeries)
    elseif chartMode == "profit" and chartWidget.SetProfitData and NS.Analytics.GetCumulativeProfitSeries then
      local pfSeries = NS.Analytics.GetCumulativeProfitSeries(currentState.realmDB, {
        period = currentState.period,
        char = currentState.charFilter,
        nowTs = currentState.nowTs,
      })
      chartWidget.SetProfitData(pfSeries)
    else
      local nwSeries = NS.Analytics.GetChartSeries(currentState.realmDB, currentState.period, currentState.nowTs)
      chartWidget.SetData(nwSeries)
    end
  end

  if chartWidget and chartWidget.frame then
    chartWidget.frame:ClearAllPoints()
    chartWidget.frame:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, CHART_Y)

    if NS.Theme and NS.Theme.CreateTopTabBar then
      chartTabBar = NS.Theme.CreateTopTabBar(panel, "GoblinBankOverviewChartTabs", {
        { key = "cashflow", label = "Cashflow", width = 88 },
        { key = "profit", label = "Profit", width = 72 },
        { key = "networth", label = "Net Worth", width = 94 },
      }, function(key)
        chartMode = key
        renderChart()
      end)
      chartTabBar.frame:SetWidth(260)
      chartTabBar.frame:SetPoint("BOTTOMRIGHT", chartWidget.frame, "TOPRIGHT", -6, -2)
      cashflowModeBtn = chartTabBar.buttons.cashflow
      profitModeBtn = chartTabBar.buttons.profit
      netWorthModeBtn = chartTabBar.buttons.networth
    else
      local function makeChartBtn(w, label)
        local b = CreateFrame("Button", nil, chartWidget.frame, "UIPanelButtonTemplate")
        b:SetSize(w, 20)
        b:SetText(label)
        return b
      end
      netWorthModeBtn = makeChartBtn(78, "Net Worth")
      netWorthModeBtn:SetPoint("TOPRIGHT", chartWidget.frame, "TOPRIGHT", -6, -1)
      netWorthModeBtn:SetScript("OnClick", function()
        chartMode = "networth"
        renderChart()
      end)
      profitModeBtn = makeChartBtn(58, "Profit")
      profitModeBtn:SetPoint("RIGHT", netWorthModeBtn, "LEFT", -2, 0)
      profitModeBtn:SetScript("OnClick", function()
        chartMode = "profit"
        renderChart()
      end)
      cashflowModeBtn = makeChartBtn(72, "Cashflow")
      cashflowModeBtn:SetPoint("RIGHT", profitModeBtn, "LEFT", -2, 0)
      cashflowModeBtn:SetScript("OnClick", function()
        chartMode = "cashflow"
        renderChart()
      end)
    end
  end

  local function updateCategorySelectionVisuals()
    for i = 1, VISIBLE_CAT_ROWS do
      local btn = catButtons[i]
      if btn:IsShown() and btn._cat ~= nil and btn._cat == selectedCategory then
        btn._selectedBg:Show()
      else
        btn._selectedBg:Hide()
      end
    end
  end

  local function updateDrillRows()
    local total = #currentDrillItems
    if type(FauxScrollFrame_Update) == "function" then
      FauxScrollFrame_Update(drillScrollFrame, total, MAX_DRILL_ROWS, DRILL_ROW_STRIDE)
    end
    local offset = type(FauxScrollFrame_GetOffset) == "function"
      and (FauxScrollFrame_GetOffset(drillScrollFrame) or 0)
      or 0

    for i = 1, MAX_DRILL_ROWS do
      local item = currentDrillItems[offset + i]
      local r = drillRows[i]
      if item then
        local icon = NS.Theme and NS.Theme.ResolveItemIcon and NS.Theme.ResolveItemIcon(item.itemID) or nil
        if icon and r._iconTex then
          r._iconTex:SetTexture(icon)
          r._iconTex:Show()
          r._nameFs:ClearAllPoints()
          r._nameFs:SetPoint("LEFT", r, "LEFT", 25, 0)
          r._nameFs:SetWidth(193)
        else
          if r._iconTex then
            r._iconTex:Hide()
          end
          r._nameFs:ClearAllPoints()
          r._nameFs:SetPoint("LEFT", r, "LEFT", 6, 0)
          r._nameFs:SetWidth(212)
        end
        r._nameFs:SetText(formatDrillItemLabel(item, currentDrillFallbackLabel))
        r._valueFs:SetText(formatColored(item.absAmount or 0))
        r:Show()
      else
        if r._iconTex then
          r._iconTex:Hide()
        end
        r:Hide()
      end
    end
  end

  drillScrollFrame:SetScript("OnVerticalScroll", function(self, offset)
    if type(FauxScrollFrame_OnVerticalScroll) == "function" then
      FauxScrollFrame_OnVerticalScroll(self, offset, DRILL_ROW_STRIDE, updateDrillRows)
    end
  end)

  local function renderDrillDown()
    updateCategorySelectionVisuals()

    if not currentState or not currentState.realmDB or not currentSummary or not selectedCategory then
      drillTitle:SetText("Item Drill-Down")
      currentDrillItems = {}
      currentDrillFallbackLabel = nil
      updateDrillRows()
      drillEmpty:SetText("Select a category to inspect items.")
      drillEmpty:Show()
      return
    end

    local catRow = currentSummary.byCategory and currentSummary.byCategory[selectedCategory] or nil
    local label = catRow and catRow.label or selectedCategory
    currentDrillFallbackLabel = label
    local isExpense = catRow and (catRow.direction == "expense" or (catRow.amount or 0) < 0)
    local prefix = isExpense and "Money Sinks: " or "Gold Mines: "
    drillTitle:SetText(prefix .. tostring(label))

    currentDrillItems = NS.Analytics.DrillDownCategory(currentState.realmDB, selectedCategory, {
      period = currentState.period,
      char = currentState.charFilter,
      nowTs = currentState.nowTs,
    })

    if #currentDrillItems == 0 then
      updateDrillRows()
      drillEmpty:SetText("No item details in ledger (pruned or rolled up).")
      drillEmpty:Show()
      return
    end

    drillEmpty:Hide()
    if type(FauxScrollFrame_OnVerticalScroll) == "function" then
      FauxScrollFrame_OnVerticalScroll(drillScrollFrame, 0, DRILL_ROW_STRIDE, updateDrillRows)
    else
      drillScrollFrame:SetVerticalScroll(0)
      drillScrollFrame.offset = 0
      updateDrillRows()
    end
  end

  local function applyRatioSegmentState(btn, isActive)
    btn._active = isActive
    local baseLevel = ratioFrame.GetFrameLevel and ratioFrame:GetFrameLevel() or 0
    if isActive then
      btn:SetAlpha(1)
      btn._glow:Show()
      btn._activeWash:Show()
      btn._hover:Hide()
      for i = 1, #btn._goldBorders do
        btn._goldBorders[i]:Show()
      end
      if btn.SetFrameLevel then
        btn:SetFrameLevel(baseLevel + 3)
      end
    else
      btn:SetAlpha(RATIO_INACTIVE_ALPHA)
      btn._glow:Hide()
      btn._activeWash:Hide()
      for i = 1, #btn._goldBorders do
        btn._goldBorders[i]:Hide()
      end
      if btn.SetFrameLevel then
        btn:SetFrameLevel(baseLevel + 1)
      end
    end
  end

  local function updateRatioSelectionVisuals()
    applyRatioSegmentState(ratioEarnedBtn, selectedBreakdownSide == "income")
    applyRatioSegmentState(ratioSpentBtn, selectedBreakdownSide == "expense")
  end

  local function updateRatioBar(income, expense)
    local total = (income or 0) + (expense or 0)
    if total <= 0 then
      ratioFrame:Hide()
      return
    end

    local innerW = RATIO_BAR_WIDTH - 2
    local earnedW = 0
    local spentW = 0

    if income > 0 and expense > 0 then
      earnedW = math.floor((income / total) * innerW + 0.5)
      earnedW = math.max(MIN_RATIO_SEG_W, math.min(innerW - MIN_RATIO_SEG_W, earnedW))
      spentW = innerW - earnedW
    elseif income > 0 then
      earnedW = innerW
    else
      spentW = innerW
    end

    if earnedW > 0 then
      ratioEarnedBtn:SetSize(earnedW, RATIO_BAR_HEIGHT - 2)
      ratioEarnedBtn._labelFs:SetText("+" .. formatColored(income))
      ratioEarnedBtn:Show()
    else
      ratioEarnedBtn:Hide()
    end

    if spentW > 0 then
      ratioSpentBtn:SetSize(spentW, RATIO_BAR_HEIGHT - 2)
      ratioSpentBtn._labelFs:SetText("-" .. formatColored(expense))
      ratioSpentBtn:Show()
    else
      ratioSpentBtn:Hide()
    end

    updateRatioSelectionVisuals()
    ratioFrame:Show()
  end

  local function bindCategorySlot(btn, item)
    if item.kind ~= "row" then
      btn._cat = nil
      btn:EnableMouse(false)
      btn:SetScript("OnClick", nil)
      btn._track:Hide()
      btn._fill:Hide()
      btn._selectedBg:Hide()
      btn._labelFs:Hide()
      btn._shareFs:Hide()
      btn._amountFs:Hide()
      btn._headerFs:SetText(item.text or "")
      btn._headerFs:Show()
      btn:Show()
      return
    end

    local row = item.data
    btn._cat = row.cat
    btn:EnableMouse(true)
    btn._headerFs:Hide()
    btn._track:Show()
    btn._fill:Show()
    btn._labelFs:SetText(row.label or row.cat)
    btn._labelFs:Show()
    local pct = math.floor(((row.share or 0) * 100) + 0.5)
    btn._shareFs:SetText(string.format("%d%%", pct))
    btn._shareFs:Show()
    btn._amountFs:SetText(formatColored(row.absAmount or 0))
    btn._amountFs:Show()

    local ratio = 0
    if type(currentMaxCatAbs) == "number" and currentMaxCatAbs > 0 then
      ratio = math.max(0, math.min(1, (row.absAmount or 0) / currentMaxCatAbs))
    elseif type(row.share) == "number" then
      ratio = math.max(0, math.min(1, row.share))
    end
    local fillWidth = math.max(2, math.floor((CAT_ROW_WIDTH - 2) * ratio))
    btn._fill:SetSize(fillWidth, CAT_ROW_HEIGHT - 2)
    if item.isExpense then
      applyColor(btn._fill, "EXPENSE_BAR")
    else
      applyColor(btn._fill, "INCOME_BAR")
    end

    if row.cat == selectedCategory then
      btn._selectedBg:Show()
    else
      btn._selectedBg:Hide()
    end

    btn:SetScript("OnClick", function()
      selectedCategory = row.cat
      renderDrillDown()
    end)
    btn:Show()
  end

  local function updateCategoryRows()
    local total = #catDisplayList
    if type(FauxScrollFrame_Update) == "function" then
      FauxScrollFrame_Update(catScrollFrame, total, VISIBLE_CAT_ROWS, CAT_ROW_HEIGHT + 1)
    end
    local offset = type(FauxScrollFrame_GetOffset) == "function"
      and (FauxScrollFrame_GetOffset(catScrollFrame) or 0)
      or 0

    for i = 1, VISIBLE_CAT_ROWS do
      local item = catDisplayList[offset + i]
      local btn = catButtons[i]
      if item then
        bindCategorySlot(btn, item)
      else
        btn._cat = nil
        btn:SetScript("OnClick", nil)
        btn:Hide()
      end
    end
  end

  catScrollFrame:SetScript("OnVerticalScroll", function(self, offset)
    if type(FauxScrollFrame_OnVerticalScroll) == "function" then
      FauxScrollFrame_OnVerticalScroll(self, offset, CAT_ROW_HEIGHT + 1, updateCategoryRows)
    end
  end)

  local function rebuildCategoryDisplayList()
    local list = {}
    if selectedBreakdownSide == "expense" then
      list[#list + 1] = { kind = "header", text = "Money Sinks" }
      if #currentExpList > 0 then
        for i = 1, #currentExpList do
          list[#list + 1] = { kind = "row", data = currentExpList[i], isExpense = true }
        end
      else
        list[#list + 1] = { kind = "empty", text = "No expenses in this period." }
      end
    else
      list[#list + 1] = { kind = "header", text = "Gold Mines" }
      if #currentIncList > 0 then
        for i = 1, #currentIncList do
          list[#list + 1] = { kind = "row", data = currentIncList[i], isExpense = false }
        end
      else
        list[#list + 1] = { kind = "empty", text = "No income in this period." }
      end
    end
    catDisplayList = list

    if type(FauxScrollFrame_OnVerticalScroll) == "function" then
      FauxScrollFrame_OnVerticalScroll(catScrollFrame, 0, CAT_ROW_HEIGHT + 1, updateCategoryRows)
    else
      catScrollFrame:SetVerticalScroll(0)
      catScrollFrame.offset = 0
      updateCategoryRows()
    end
  end

  local function selectBreakdownSide(side)
    if side ~= "income" and side ~= "expense" then
      return
    end
    selectedBreakdownSide = side
    updateRatioSelectionVisuals()

    local activeList = side == "expense" and currentExpList or currentIncList
    selectedCategory = activeList[1] and activeList[1].cat or nil
    rebuildCategoryDisplayList()
    renderDrillDown()
  end

  ratioEarnedBtn:SetScript("OnClick", function()
    selectBreakdownSide("income")
  end)

  ratioSpentBtn:SetScript("OnClick", function()
    selectBreakdownSide("expense")
  end)

  local function listContainsCategory(list, cat)
    if not cat then
      return false
    end
    for i = 1, #list do
      if list[i].cat == cat then
        return true
      end
    end
    return false
  end

  local function refresh(state)
    local st = type(state) == "table" and state or {}
    local nowTs = st.nowTs or (type(time) == "function" and time() or 0)
    local period = st.period or "7d"

    currentState = {
      db = st.db,
      realmDB = st.realmDB,
      charFilter = st.charFilter,
      period = period,
      nowTs = nowTs,
    }

    if not st.realmDB or not NS.Analytics then
      currentSummary = nil
      selectedCategory = nil
      selectedBreakdownSide = nil
      lastPeriod = nil
      currentIncList = {}
      currentExpList = {}

      cardLiquid.value:SetText(formatColored(0))
      cardAssets.value:SetText(formatColored(0))
      cardNetWorth.value:SetText(formatColored(0))
      cardCashflow.value:SetText(formatSignedColored(0))

      ratioFrame:Hide()
      catDisplayList = {}
      currentMaxCatAbs = 0
      updateCategoryRows()
      catEmpty:Show()

      renderDrillDown()
      renderChart()
      return
    end

    local summary = NS.Analytics.Summarize(st.realmDB, {
      period = period,
      char = st.charFilter,
      nowTs = nowTs,
    })
    currentSummary = summary

    cardLiquid.value:SetText(formatColored(summary.liquid or 0))
    cardAssets.value:SetText(formatColored(summary.assets or 0))
    cardNetWorth.value:SetText(formatColored(summary.netWorth or 0))
    cardCashflow.value:SetText(formatSignedColored(summary.netFlow or 0))

    local incList = summary.incomeCategories or {}
    local expList = summary.expenseCategories or {}
    currentIncList = incList
    currentExpList = expList

    if period ~= lastPeriod or not selectedBreakdownSide then
      if (summary.income or 0) >= (summary.expense or 0) then
        selectedBreakdownSide = "income"
      else
        selectedBreakdownSide = "expense"
      end
    end
    if selectedBreakdownSide == "income" and #incList == 0 and #expList > 0 then
      selectedBreakdownSide = "expense"
    elseif selectedBreakdownSide == "expense" and #expList == 0 and #incList > 0 then
      selectedBreakdownSide = "income"
    end
    lastPeriod = period

    local activeList = selectedBreakdownSide == "expense" and expList or incList
    if not listContainsCategory(activeList, selectedCategory) then
      selectedCategory = activeList[1] and activeList[1].cat or nil
    end

    if #incList == 0 and #expList == 0 then
      ratioFrame:Hide()
      catDisplayList = {}
      currentMaxCatAbs = 0
      updateCategoryRows()
      catEmpty:Show()
    else
      catEmpty:Hide()
      updateRatioBar(summary.income or 0, summary.expense or 0)

      local maxCatAbs = 0
      if incList[1] and (incList[1].absAmount or 0) > maxCatAbs then
        maxCatAbs = incList[1].absAmount
      end
      if expList[1] and (expList[1].absAmount or 0) > maxCatAbs then
        maxCatAbs = expList[1].absAmount
      end
      currentMaxCatAbs = maxCatAbs

      rebuildCategoryDisplayList()
    end

    renderDrillDown()
    renderChart()
  end

  return {
    frame = panel,
    Refresh = refresh,
  }
end

if NS.MainFrame and NS.MainFrame.RegisterTab then
  NS.MainFrame.RegisterTab("overview", OverviewTab.Build)
end
