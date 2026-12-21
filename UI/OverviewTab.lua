local _, NS = ...

local OverviewTab = {}
NS.OverviewTab = OverviewTab

local PANEL_WIDTH = 672
local CARD_HEIGHT = 56
local CARD_WIDTH = 162
local CARD_GAP = 8

local MIDDLE_Y = -62
local MIDDLE_HEIGHT = 203
local LEFT_PANE_WIDTH = 330
local RIGHT_PANE_WIDTH = 334
local RIGHT_PANE_X = 338

local RATIO_BAR_WIDTH = 314
local RATIO_BAR_HEIGHT = 14
local VISIBLE_CAT_ROWS = 8
local CAT_ROW_WIDTH = 294
local CAT_ROW_HEIGHT = 18

local MAX_DRILL_ROWS = 7
local DRILL_ROW_WIDTH = 298
local DRILL_ROW_HEIGHT = 21
local DRILL_ROW_STRIDE = 23

local CHART_Y = -273
local CHART_HEIGHT = 125

local FALLBACK_COLORS = {
  PANEL_BG = { 0.145, 0.115, 0.088, 0.88 },
  SUBPANEL_BG = { 0.095, 0.085, 0.075, 0.88 },
  TRACK_BG = { 0.155, 0.125, 0.095, 0.82 },
  DRILL_ROW_BG = { 0.135, 0.108, 0.082, 0.72 },
  SELECTED_BG = { 0.94, 0.74, 0.28, 0.22 },
  ACCENT_GOLD = { 0.98, 0.82, 0.36, 1.0 },
  TEXT_MUTED = { 0.76, 0.68, 0.58, 1.0 },
  INCOME_BAR = { 0.22, 0.72, 0.38, 0.86 },
  EXPENSE_BAR = { 0.84, 0.28, 0.24, 0.86 },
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
  labelFs:SetWidth(124)
  labelFs:SetJustifyH("LEFT")
  if labelFs.SetWordWrap then
    labelFs:SetWordWrap(false)
  end

  local amountFs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  amountFs:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
  amountFs:SetWidth(114)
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
  nameFs:SetWidth(176)
  nameFs:SetJustifyH("LEFT")
  if nameFs.SetWordWrap then
    nameFs:SetWordWrap(false)
  end

  local valueFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  valueFs:SetPoint("RIGHT", row, "RIGHT", -6, 0)
  valueFs:SetWidth(108)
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

  -- Earned vs. Spent ratio bar
  local ratioFrame = CreateFrame("Frame", nil, catPane)
  ratioFrame:SetSize(RATIO_BAR_WIDTH, RATIO_BAR_HEIGHT)
  ratioFrame:SetPoint("TOPLEFT", catPane, "TOPLEFT", 8, -20)

  local ratioTrack = ratioFrame:CreateTexture(nil, "BACKGROUND")
  ratioTrack:SetAllPoints(ratioFrame)
  applyColor(ratioTrack, "TRACK_BG")

  local ratioEarnedFill = ratioFrame:CreateTexture(nil, "BORDER")
  ratioEarnedFill:SetPoint("TOPLEFT", ratioFrame, "TOPLEFT", 1, -1)
  ratioEarnedFill:SetSize(1, RATIO_BAR_HEIGHT - 2)
  applyColor(ratioEarnedFill, "INCOME_BAR")
  ratioEarnedFill:Hide()

  local ratioSpentFill = ratioFrame:CreateTexture(nil, "BORDER")
  ratioSpentFill:SetPoint("TOPRIGHT", ratioFrame, "TOPRIGHT", -1, -1)
  ratioSpentFill:SetSize(1, RATIO_BAR_HEIGHT - 2)
  applyColor(ratioSpentFill, "EXPENSE_BAR")
  ratioSpentFill:Hide()

  local ratioEarnedFs = ratioFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ratioEarnedFs:SetPoint("LEFT", ratioFrame, "LEFT", 5, 0)
  ratioEarnedFs:SetWidth(150)
  ratioEarnedFs:SetJustifyH("LEFT")

  local ratioSpentFs = ratioFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ratioSpentFs:SetPoint("RIGHT", ratioFrame, "RIGHT", -5, 0)
  ratioSpentFs:SetWidth(150)
  ratioSpentFs:SetJustifyH("RIGHT")

  ratioFrame:Hide()

  local catScrollFrame = CreateFrame(
    "ScrollFrame",
    "GoblinBankOverviewCatScrollFrame",
    catPane,
    "FauxScrollFrameTemplate"
  )
  catScrollFrame:SetPoint("TOPLEFT", catPane, "TOPLEFT", 6, -38)
  catScrollFrame:SetPoint("BOTTOMRIGHT", catPane, "BOTTOMRIGHT", -24, 6)

  local catEmpty = catPane:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  catEmpty:SetPoint("CENTER", catPane, "CENTER", 0, -6)
  catEmpty:SetWidth(LEFT_PANE_WIDTH - 24)
  catEmpty:SetJustifyH("CENTER")
  catEmpty:SetText("No category activity for this period.")
  catEmpty:Hide()

  local catButtons = {}
  for i = 1, VISIBLE_CAT_ROWS do
    local btn = createCategoryRow(catPane, -38 - ((i - 1) * (CAT_ROW_HEIGHT + 1)))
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
  local cashflowModeBtn = nil
  local profitModeBtn = nil
  local netWorthModeBtn = nil

  local selectedCategory = nil
  local currentState = nil
  local currentSummary = nil
  local catDisplayList = {}
  local currentMaxCatAbs = 0
  local currentDrillItems = {}
  local currentDrillFallbackLabel = nil

  local function updateChartModeButtons()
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

    local function makeChartBtn(w, label)
      if NS.Theme and NS.Theme.CreateFlatButton then
        return NS.Theme.CreateFlatButton(chartWidget.frame, w, 18, label)
      end
      local b = CreateFrame("Button", nil, chartWidget.frame, "UIPanelButtonTemplate")
      b:SetSize(w, 18)
      b:SetText(label)
      return b
    end

    netWorthModeBtn = makeChartBtn(72, "Net Worth")
    netWorthModeBtn:SetPoint("TOPRIGHT", chartWidget.frame, "TOPRIGHT", -6, -3)
    netWorthModeBtn:SetScript("OnClick", function()
      chartMode = "networth"
      renderChart()
    end)

    profitModeBtn = makeChartBtn(54, "Profit")
    profitModeBtn:SetPoint("RIGHT", netWorthModeBtn, "LEFT", -4, 0)
    profitModeBtn:SetScript("OnClick", function()
      chartMode = "profit"
      renderChart()
    end)

    cashflowModeBtn = makeChartBtn(66, "Cashflow")
    cashflowModeBtn:SetPoint("RIGHT", profitModeBtn, "LEFT", -4, 0)
    cashflowModeBtn:SetScript("OnClick", function()
      chartMode = "cashflow"
      renderChart()
    end)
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
          r._nameFs:SetWidth(157)
        else
          if r._iconTex then
            r._iconTex:Hide()
          end
          r._nameFs:ClearAllPoints()
          r._nameFs:SetPoint("LEFT", r, "LEFT", 6, 0)
          r._nameFs:SetWidth(176)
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

  local function updateRatioBar(income, expense)
    local total = (income or 0) + (expense or 0)
    if total <= 0 then
      ratioFrame:Hide()
      return
    end

    local innerW = RATIO_BAR_WIDTH - 2
    local earnedW = income > 0 and math.max(2, math.floor((income / total) * innerW + 0.5)) or 0
    local spentW = expense > 0 and math.max(2, math.floor((expense / total) * innerW + 0.5)) or 0
    if earnedW + spentW > innerW then
      if earnedW >= spentW then
        earnedW = math.max(2, innerW - spentW)
      else
        spentW = math.max(2, innerW - earnedW)
      end
    end

    if earnedW > 0 then
      ratioEarnedFill:SetSize(earnedW, RATIO_BAR_HEIGHT - 2)
      ratioEarnedFill:Show()
    else
      ratioEarnedFill:Hide()
    end

    if spentW > 0 then
      ratioSpentFill:SetSize(spentW, RATIO_BAR_HEIGHT - 2)
      ratioSpentFill:Show()
    else
      ratioSpentFill:Hide()
    end

    ratioEarnedFs:SetText("+" .. formatColored(income))
    ratioSpentFs:SetText("-" .. formatColored(expense))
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

    if not selectedCategory or not (summary.byCategory and summary.byCategory[selectedCategory]) then
      local topInc = incList[1]
      local topExp = expList[1]
      if topInc and topExp then
        if topInc.absAmount >= topExp.absAmount then
          selectedCategory = topInc.cat
        else
          selectedCategory = topExp.cat
        end
      elseif topInc then
        selectedCategory = topInc.cat
      elseif topExp then
        selectedCategory = topExp.cat
      else
        selectedCategory = nil
      end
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

      local list = {}
      list[#list + 1] = { kind = "header", text = "Gold Mines" }
      if #incList > 0 then
        for i = 1, #incList do
          list[#list + 1] = { kind = "row", data = incList[i], isExpense = false }
        end
      else
        list[#list + 1] = { kind = "empty", text = "No income in this period." }
      end

      list[#list + 1] = { kind = "header", text = "Money Sinks" }
      if #expList > 0 then
        for i = 1, #expList do
          list[#list + 1] = { kind = "row", data = expList[i], isExpense = true }
        end
      else
        list[#list + 1] = { kind = "empty", text = "No expenses in this period." }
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
