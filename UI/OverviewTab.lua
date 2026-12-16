local _, NS = ...

local OverviewTab = {}
NS.OverviewTab = OverviewTab

local PANEL_WIDTH = 672
local CARD_HEIGHT = 56
local CARD_WIDTH = 162
local CARD_GAP = 8

local MIDDLE_Y = -62
local MIDDLE_HEIGHT = 175
local LEFT_PANE_WIDTH = 330
local RIGHT_PANE_WIDTH = 334
local RIGHT_PANE_X = 338

local MAX_CAT_ROWS_PER_SIDE = 3
local CAT_ROW_WIDTH = 314
local CAT_ROW_HEIGHT = 18

local MAX_DRILL_ROWS = 6
local DRILL_ROW_WIDTH = 318
local DRILL_ROW_HEIGHT = 21

local CHART_Y = -245
local CHART_HEIGHT = 125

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
  bg:SetColorTexture(0.08, 0.08, 0.11, 0.78)

  local title = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  title:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -7)
  title:SetWidth(CARD_WIDTH - 16)
  title:SetJustifyH("LEFT")
  title:SetText(titleText)

  local value = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  value:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -23)
  value:SetWidth(CARD_WIDTH - 16)
  value:SetJustifyH("LEFT")
  value:SetText(formatColored(0))

  local sub = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  sub:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 8, 6)
  sub:SetWidth(CARD_WIDTH - 16)
  sub:SetJustifyH("LEFT")
  sub:SetText("")

  return {
    frame = card,
    title = title,
    value = value,
    sub = sub,
  }
end

local function createCategoryRow(parent, yOffset)
  local btn = CreateFrame("Button", nil, parent)
  btn:SetSize(CAT_ROW_WIDTH, CAT_ROW_HEIGHT)
  btn:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, yOffset)
  btn:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

  local track = btn:CreateTexture(nil, "BACKGROUND")
  track:SetAllPoints(btn)
  track:SetColorTexture(0.12, 0.12, 0.16, 0.75)

  local fill = btn:CreateTexture(nil, "BORDER")
  fill:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
  fill:SetSize(4, CAT_ROW_HEIGHT - 2)
  fill:SetColorTexture(0.25, 0.7, 0.35, 0.5)

  local selectedBg = btn:CreateTexture(nil, "ARTWORK")
  selectedBg:SetAllPoints(btn)
  selectedBg:SetColorTexture(1, 0.82, 0, 0.14)
  selectedBg:Hide()

  local labelFs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  labelFs:SetPoint("LEFT", btn, "LEFT", 6, 0)
  labelFs:SetWidth(165)
  labelFs:SetJustifyH("LEFT")

  local amountFs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  amountFs:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
  amountFs:SetWidth(135)
  amountFs:SetJustifyH("RIGHT")

  btn._fill = fill
  btn._selectedBg = selectedBg
  btn._labelFs = labelFs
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
  bg:SetColorTexture(0.1, 0.1, 0.14, 0.55)

  local nameFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  nameFs:SetPoint("LEFT", row, "LEFT", 6, 0)
  nameFs:SetWidth(190)
  nameFs:SetJustifyH("LEFT")

  local valueFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  valueFs:SetPoint("RIGHT", row, "RIGHT", -6, 0)
  valueFs:SetWidth(114)
  valueFs:SetJustifyH("RIGHT")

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

local function formatDrillItemLabel(row)
  local base = row.itemName
  if type(base) ~= "string" or base == "" then
    base = resolveDisplayItemName(row.itemID)
  end
  if type(base) ~= "string" or base == "" then
    base = row.counterparty
  end
  if type(base) ~= "string" or base == "" then
    base = "Other"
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
  catBg:SetColorTexture(0.06, 0.06, 0.08, 0.7)

  local catHeader = catPane:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  catHeader:SetPoint("TOPLEFT", catPane, "TOPLEFT", 8, -6)
  catHeader:SetText("Category Breakdown")

  local incomeHeader = catPane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  incomeHeader:SetPoint("TOPLEFT", catPane, "TOPLEFT", 8, -22)
  incomeHeader:SetText("Gold Mines")

  local expenseHeader = catPane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  expenseHeader:SetPoint("TOPLEFT", catPane, "TOPLEFT", 8, -96)
  expenseHeader:SetText("Money Sinks")

  local catEmpty = catPane:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  catEmpty:SetPoint("CENTER", catPane, "CENTER", 0, -6)
  catEmpty:SetWidth(LEFT_PANE_WIDTH - 24)
  catEmpty:SetJustifyH("CENTER")
  catEmpty:SetText("No category activity for this period.")
  catEmpty:Hide()

  local incomeButtons = {}
  for i = 1, MAX_CAT_ROWS_PER_SIDE do
    incomeButtons[i] = createCategoryRow(catPane, -36 - ((i - 1) * (CAT_ROW_HEIGHT + 1)))
  end

  local expenseButtons = {}
  for i = 1, MAX_CAT_ROWS_PER_SIDE do
    expenseButtons[i] = createCategoryRow(catPane, -110 - ((i - 1) * (CAT_ROW_HEIGHT + 1)))
  end

  -- Middle-right: Item Drill-Down
  local drillPane = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
  drillPane:SetSize(RIGHT_PANE_WIDTH, MIDDLE_HEIGHT)
  drillPane:SetPoint("TOPLEFT", panel, "TOPLEFT", RIGHT_PANE_X, MIDDLE_Y)

  local drillBg = drillPane:CreateTexture(nil, "BACKGROUND")
  drillBg:SetAllPoints(drillPane)
  drillBg:SetColorTexture(0.06, 0.06, 0.08, 0.7)

  local drillTitle = drillPane:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  drillTitle:SetPoint("TOPLEFT", drillPane, "TOPLEFT", 8, -6)
  drillTitle:SetWidth(RIGHT_PANE_WIDTH - 16)
  drillTitle:SetJustifyH("LEFT")
  drillTitle:SetText("Item Drill-Down")

  local drillEmpty = drillPane:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  drillEmpty:SetPoint("CENTER", drillPane, "CENTER", 0, -8)
  drillEmpty:SetWidth(RIGHT_PANE_WIDTH - 24)
  drillEmpty:SetJustifyH("CENTER")
  drillEmpty:SetText("Select a category to inspect items.")
  drillEmpty:Hide()

  local drillRows = {}
  for i = 1, MAX_DRILL_ROWS do
    drillRows[i] = createDrillRow(drillPane, -26 - ((i - 1) * (DRILL_ROW_HEIGHT + 2)))
  end

  -- Bottom: Progress Chart
  local chartWidget = NS.ChartWidget and NS.ChartWidget.Create(panel, PANEL_WIDTH, CHART_HEIGHT) or nil
  if chartWidget and chartWidget.frame then
    chartWidget.frame:ClearAllPoints()
    chartWidget.frame:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, CHART_Y)
  end

  local selectedCategory = nil
  local currentState = nil
  local currentSummary = nil

  local function updateCategorySelectionVisuals()
    for i = 1, MAX_CAT_ROWS_PER_SIDE do
      local incBtn = incomeButtons[i]
      if incBtn:IsShown() and incBtn._cat == selectedCategory then
        incBtn._selectedBg:Show()
      else
        incBtn._selectedBg:Hide()
      end
      local expBtn = expenseButtons[i]
      if expBtn:IsShown() and expBtn._cat == selectedCategory then
        expBtn._selectedBg:Show()
      else
        expBtn._selectedBg:Hide()
      end
    end
  end

  local function renderDrillDown()
    updateCategorySelectionVisuals()

    if not currentState or not currentState.realmDB or not currentSummary or not selectedCategory then
      drillTitle:SetText("Item Drill-Down")
      for i = 1, MAX_DRILL_ROWS do
        drillRows[i]:Hide()
      end
      drillEmpty:SetText("Select a category to inspect items.")
      drillEmpty:Show()
      return
    end

    local catRow = currentSummary.byCategory and currentSummary.byCategory[selectedCategory] or nil
    local label = catRow and catRow.label or selectedCategory
    local isExpense = catRow and (catRow.direction == "expense" or (catRow.amount or 0) < 0)
    local prefix = isExpense and "Money Sinks: " or "Gold Mines: "
    drillTitle:SetText(prefix .. tostring(label))

    local items = NS.Analytics.DrillDownCategory(currentState.realmDB, selectedCategory, {
      period = currentState.period,
      char = currentState.charFilter,
      nowTs = currentState.nowTs,
    })

    if #items == 0 then
      for i = 1, MAX_DRILL_ROWS do
        drillRows[i]:Hide()
      end
      drillEmpty:SetText("No item details in ledger (pruned or rolled up).")
      drillEmpty:Show()
      return
    end

    drillEmpty:Hide()
    local shownCount = math.min(MAX_DRILL_ROWS, #items)
    for i = 1, shownCount do
      local item = items[i]
      local r = drillRows[i]
      r._nameFs:SetText(formatDrillItemLabel(item))
      r._valueFs:SetText(formatColored(item.absAmount or 0))
      r:Show()
    end
    for i = shownCount + 1, MAX_DRILL_ROWS do
      drillRows[i]:Hide()
    end
  end

  local function bindCategoryButton(btn, row, isExpense)
    btn._cat = row.cat
    btn._labelFs:SetText(row.label or row.cat)
    btn._amountFs:SetText(formatColored(row.absAmount or 0))

    local share = math.max(0, math.min(1, type(row.share) == "number" and row.share or 0))
    local fillWidth = math.max(2, math.floor((CAT_ROW_WIDTH - 2) * share))
    btn._fill:SetSize(fillWidth, CAT_ROW_HEIGHT - 2)
    if isExpense then
      btn._fill:SetColorTexture(0.78, 0.24, 0.22, 0.5)
    else
      btn._fill:SetColorTexture(0.22, 0.68, 0.32, 0.5)
    end

    btn:SetScript("OnClick", function()
      selectedCategory = row.cat
      renderDrillDown()
    end)
    btn:Show()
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

      cardLiquid.value:SetText(formatColored(0))
      cardAssets.value:SetText(formatColored(0))
      cardNetWorth.value:SetText(formatColored(0))
      cardCashflow.value:SetText(formatSignedColored(0))
      cardCashflow.sub:SetText("+" .. formatColored(0) .. " / -" .. formatColored(0))

      incomeHeader:Hide()
      expenseHeader:Hide()
      for i = 1, MAX_CAT_ROWS_PER_SIDE do
        incomeButtons[i]:Hide()
        expenseButtons[i]:Hide()
      end
      catEmpty:Show()

      renderDrillDown()
      if chartWidget then
        chartWidget.SetData({})
      end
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
    cardCashflow.sub:SetText(
      "+" .. formatColored(summary.income or 0) .. " / -" .. formatColored(summary.expense or 0)
    )

    local incList = summary.incomeCategories or {}
    local expList = summary.expenseCategories or {}

    if #incList == 0 and #expList == 0 then
      incomeHeader:Hide()
      expenseHeader:Hide()
      for i = 1, MAX_CAT_ROWS_PER_SIDE do
        incomeButtons[i]:Hide()
        expenseButtons[i]:Hide()
      end
      catEmpty:Show()
    else
      catEmpty:Hide()
      incomeHeader:Show()
      expenseHeader:Show()

      local incCount = math.min(MAX_CAT_ROWS_PER_SIDE, #incList)
      for i = 1, incCount do
        bindCategoryButton(incomeButtons[i], incList[i], false)
      end
      for i = incCount + 1, MAX_CAT_ROWS_PER_SIDE do
        incomeButtons[i]._cat = nil
        incomeButtons[i]:Hide()
      end

      local expCount = math.min(MAX_CAT_ROWS_PER_SIDE, #expList)
      for i = 1, expCount do
        bindCategoryButton(expenseButtons[i], expList[i], true)
      end
      for i = expCount + 1, MAX_CAT_ROWS_PER_SIDE do
        expenseButtons[i]._cat = nil
        expenseButtons[i]:Hide()
      end
    end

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

    renderDrillDown()

    if chartWidget then
      local series = NS.Analytics.GetChartSeries(st.realmDB, period, nowTs)
      chartWidget.SetData(series)
    end
  end

  return {
    frame = panel,
    Refresh = refresh,
  }
end

if NS.MainFrame and NS.MainFrame.RegisterTab then
  NS.MainFrame.RegisterTab("overview", OverviewTab.Build)
end
