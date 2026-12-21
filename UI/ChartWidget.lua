local _, NS = ...

local ChartWidget = {}
NS.ChartWidget = ChartWidget

local DEFAULT_NETWORTH_EMPTY = "No balance history for this period."
local DEFAULT_CASHFLOW_EMPTY = "No cashflow activity for this period."
local DEFAULT_PROFIT_EMPTY = "No profit activity for this period."

local LEFT_PAD = 78
local RIGHT_PAD = 8
local TOP_PAD = 24
local BOTTOM_PAD = 20

local FALLBACK_COLORS = {
  SUBPANEL_BG = { 0.095, 0.085, 0.075, 0.88 },
  BORDER = { 0.58, 0.43, 0.25, 0.88 },
  BORDER_SUBTLE = { 0.36, 0.27, 0.17, 0.68 },
  GRID_LINE = { 0.36, 0.27, 0.17, 0.32 },
  HOVER_BG = { 0.94, 0.78, 0.36, 0.14 },
  ACCENT_GOLD = { 0.98, 0.82, 0.36, 1.0 },
  TEXT_MUTED = { 0.76, 0.68, 0.58, 1.0 },
  LIQUID_BAR = { 0.96, 0.78, 0.24, 0.95 },
  ASSETS_BAR = { 0.34, 0.70, 0.74, 0.95 },
  INCOME_BAR = { 0.22, 0.72, 0.38, 0.86 },
  EXPENSE_BAR = { 0.84, 0.28, 0.24, 0.86 },
}

local function getColor(key)
  if NS.Theme and NS.Theme.COLORS and NS.Theme.COLORS[key] then
    return NS.Theme.COLORS[key]
  end
  return FALLBACK_COLORS[key]
end

local function applyColor(tex, key)
  local c = getColor(key)
  tex:SetColorTexture(c[1], c[2], c[3], c[4] == nil and 1 or c[4])
end

local function applyTextColor(fs, key)
  local c = getColor(key)
  fs:SetTextColor(c[1], c[2], c[3], c[4] == nil and 1 or c[4])
end

local function hideOwnedTooltip(owner)
  if GameTooltip and GameTooltip:IsOwned(owner) then
    GameTooltip:Hide()
  end
end

local function formatColored(copper)
  if NS.Money and NS.Money.FormatColored then
    return NS.Money.FormatColored(copper)
  end
  return tostring(copper)
end

local function formatSignedColored(copper)
  if NS.Money and NS.Money.FormatSignedColored then
    return NS.Money.FormatSignedColored(copper)
  end
  return tostring(copper)
end

local function showPointTooltip(owner, point, mode)
  if not GameTooltip or not point then
    return
  end
  GameTooltip:SetOwner(owner, "ANCHOR_TOP")
  GameTooltip:SetText(tostring(point.date or ""), 1, 0.82, 0)
  if mode == "cashflow" then
    local income = type(point.income) == "number" and point.income or 0
    local expense = type(point.expense) == "number" and point.expense or 0
    local netFlow = type(point.netFlow) == "number" and point.netFlow or (income - expense)
    GameTooltip:AddDoubleLine("Earned", formatColored(income), 0.35, 0.85, 0.45, 1, 1, 1)
    GameTooltip:AddDoubleLine("Spent", formatColored(expense), 0.90, 0.38, 0.32, 1, 1, 1)
    GameTooltip:AddDoubleLine("Net Cashflow", formatSignedColored(netFlow), 1, 0.82, 0, 1, 1, 1)
  elseif mode == "profit" then
    local income = type(point.income) == "number" and point.income or 0
    local expense = type(point.expense) == "number" and point.expense or 0
    local dayNet = type(point.dayNet) == "number" and point.dayNet or (income - expense)
    local cumulative = type(point.cumulative) == "number" and point.cumulative or dayNet
    GameTooltip:AddDoubleLine("Day Net", formatSignedColored(dayNet), 0.9, 0.9, 0.9, 1, 1, 1)
    GameTooltip:AddDoubleLine("Cumulative Profit", formatSignedColored(cumulative), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine("Earned", formatColored(income), 0.35, 0.85, 0.45, 1, 1, 1)
    GameTooltip:AddDoubleLine("Spent", formatColored(expense), 0.90, 0.38, 0.32, 1, 1, 1)
  else
    GameTooltip:AddDoubleLine("Liquid Gold", formatColored(point.liquid or 0), 0.9, 0.9, 0.9, 1, 1, 1)
    GameTooltip:AddDoubleLine("Sellable Assets", formatColored(point.assets or 0), 0.9, 0.9, 0.9, 1, 1, 1)
    GameTooltip:AddDoubleLine("Total Net Worth", formatColored(point.netWorth or 0), 1, 0.82, 0, 1, 1, 1)
  end
  GameTooltip:Show()
end

local function formatAxisMoney(copper)
  if NS.Money and NS.Money.Format then
    return NS.Money.Format(copper)
  end
  return tostring(copper) .. "c"
end

local function createColumnSlot(plotFrame, plotHeight, hoverBand)
  local col = CreateFrame("Button", nil, plotFrame)
  col:SetHeight(plotHeight)

  local primaryTex = col:CreateTexture(nil, "ARTWORK")
  applyColor(primaryTex, "LIQUID_BAR")
  primaryTex:Hide()

  local secondaryTex = col:CreateTexture(nil, "ARTWORK")
  applyColor(secondaryTex, "ASSETS_BAR")
  secondaryTex:Hide()

  col._primaryTex = primaryTex
  col._secondaryTex = secondaryTex
  col._hoverBand = hoverBand
  col._point = nil
  col._mode = "networth"

  col:SetScript("OnEnter", function(self)
    if hoverBand then
      hoverBand._owner = self
      hoverBand:ClearAllPoints()
      hoverBand:SetAllPoints(self)
      hoverBand:Show()
    end
    showPointTooltip(self, self._point, self._mode)
  end)
  col:SetScript("OnLeave", function(self)
    if hoverBand and hoverBand._owner == self then
      hoverBand._owner = nil
      hoverBand:Hide()
    end
    hideOwnedTooltip(self)
  end)
  col:SetScript("OnHide", function(self)
    if hoverBand and hoverBand._owner == self then
      hoverBand._owner = nil
      hoverBand:Hide()
    end
    hideOwnedTooltip(self)
  end)

  col:Hide()
  return col
end

function ChartWidget.Create(parent, width, height)
  local w = math.max(120, width or 640)
  local h = math.max(60, height or 125)

  local container = CreateFrame("Frame", nil, parent)
  container:SetSize(w, h)

  local bg = container:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(container)
  applyColor(bg, "SUBPANEL_BG")
  if NS.Theme and NS.Theme.ApplyBorder then
    NS.Theme.ApplyBorder(container, NS.Theme.COLORS and NS.Theme.COLORS.BORDER_SUBTLE or nil)
  end

  local titleFs = container:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  titleFs:SetPoint("TOPLEFT", container, "TOPLEFT", 8, -5)
  titleFs:SetJustifyH("LEFT")
  applyTextColor(titleFs, "ACCENT_GOLD")
  titleFs:SetText("Net Worth History")

  local legend1Swatch = container:CreateTexture(nil, "ARTWORK")
  legend1Swatch:SetSize(8, 8)
  legend1Swatch:SetPoint("TOPLEFT", container, "TOPLEFT", 168, -7)
  applyColor(legend1Swatch, "LIQUID_BAR")

  local legend1Label = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  legend1Label:SetPoint("LEFT", legend1Swatch, "RIGHT", 4, 0)
  legend1Label:SetJustifyH("LEFT")
  applyTextColor(legend1Label, "TEXT_MUTED")
  legend1Label:SetText("Liquid")

  local legend2Swatch = container:CreateTexture(nil, "ARTWORK")
  legend2Swatch:SetSize(8, 8)
  legend2Swatch:SetPoint("LEFT", legend1Label, "RIGHT", 12, 0)
  applyColor(legend2Swatch, "ASSETS_BAR")

  local legend2Label = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  legend2Label:SetPoint("LEFT", legend2Swatch, "RIGHT", 4, 0)
  legend2Label:SetJustifyH("LEFT")
  applyTextColor(legend2Label, "TEXT_MUTED")
  legend2Label:SetText("Assets")

  local plotWidth = math.max(20, w - LEFT_PAD - RIGHT_PAD)
  local plotHeight = math.max(20, h - TOP_PAD - BOTTOM_PAD)

  local plotFrame = CreateFrame("Frame", nil, container)
  plotFrame:SetSize(plotWidth, plotHeight)
  plotFrame:SetPoint("TOPLEFT", container, "TOPLEFT", LEFT_PAD, -TOP_PAD)

  local baseline = plotFrame:CreateTexture(nil, "BORDER")
  applyColor(baseline, "BORDER_SUBTLE")
  baseline:SetSize(plotWidth, 1)
  baseline:SetPoint("BOTTOMLEFT", plotFrame, "BOTTOMLEFT", 0, 0)

  local midLine = plotFrame:CreateTexture(nil, "BACKGROUND")
  applyColor(midLine, "GRID_LINE")
  midLine:SetSize(plotWidth, 1)
  midLine:SetPoint("BOTTOMLEFT", plotFrame, "BOTTOMLEFT", 0, math.floor(plotHeight * 0.5))

  local hoverBand = plotFrame:CreateTexture(nil, "BACKGROUND")
  applyColor(hoverBand, "HOVER_BG")
  hoverBand:Hide()

  local yMaxLabel = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  yMaxLabel:SetPoint("TOPRIGHT", plotFrame, "TOPLEFT", -6, 0)
  yMaxLabel:SetWidth(LEFT_PAD - 10)
  yMaxLabel:SetJustifyH("RIGHT")
  applyTextColor(yMaxLabel, "TEXT_MUTED")
  yMaxLabel:Hide()

  local yZeroLabel = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  yZeroLabel:SetPoint("BOTTOMRIGHT", plotFrame, "BOTTOMLEFT", -6, 0)
  yZeroLabel:SetWidth(LEFT_PAD - 10)
  yZeroLabel:SetJustifyH("RIGHT")
  applyTextColor(yZeroLabel, "TEXT_MUTED")
  yZeroLabel:Hide()

  local xStartLabel = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  xStartLabel:SetPoint("TOPLEFT", plotFrame, "BOTTOMLEFT", 0, -4)
  xStartLabel:SetJustifyH("LEFT")
  applyTextColor(xStartLabel, "TEXT_MUTED")
  xStartLabel:Hide()

  local xMidLabel = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  xMidLabel:SetPoint("TOP", plotFrame, "BOTTOM", 0, -4)
  xMidLabel:SetJustifyH("CENTER")
  applyTextColor(xMidLabel, "TEXT_MUTED")
  xMidLabel:Hide()

  local xEndLabel = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  xEndLabel:SetPoint("TOPRIGHT", plotFrame, "BOTTOMRIGHT", 0, -4)
  xEndLabel:SetJustifyH("RIGHT")
  applyTextColor(xEndLabel, "TEXT_MUTED")
  xEndLabel:Hide()

  local emptyLabel = container:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  emptyLabel:SetPoint("CENTER", plotFrame, "CENTER", 0, 0)
  emptyLabel:SetWidth(plotWidth - 16)
  emptyLabel:SetJustifyH("CENTER")
  emptyLabel:Hide()

  local pool = {}

  local function updateHeaderForMode(mode)
    if mode == "cashflow" then
      titleFs:SetText("Daily Cashflow")
      applyColor(legend1Swatch, "INCOME_BAR")
      legend1Label:SetText("Earned")
      applyColor(legend2Swatch, "EXPENSE_BAR")
      legend2Label:SetText("Spent")
    elseif mode == "profit" then
      titleFs:SetText("Cumulative Profit")
      applyColor(legend1Swatch, "INCOME_BAR")
      legend1Label:SetText("Profit")
      applyColor(legend2Swatch, "EXPENSE_BAR")
      legend2Label:SetText("Loss")
    else
      titleFs:SetText("Net Worth History")
      applyColor(legend1Swatch, "LIQUID_BAR")
      legend1Label:SetText("Liquid")
      applyColor(legend2Swatch, "ASSETS_BAR")
      legend2Label:SetText("Assets")
    end
  end

  local function resetBaselineToBottom()
    baseline:ClearAllPoints()
    baseline:SetPoint("BOTTOMLEFT", plotFrame, "BOTTOMLEFT", 0, 0)
    midLine:Show()
  end

  local function renderEmpty(message)
    hoverBand:Hide()
    resetBaselineToBottom()
    for i = 1, #pool do
      pool[i]._point = nil
      pool[i]:Hide()
    end
    yMaxLabel:SetText("")
    yMaxLabel:Hide()
    yZeroLabel:SetText("")
    yZeroLabel:Hide()
    xStartLabel:SetText("")
    xStartLabel:Hide()
    xMidLabel:SetText("")
    xMidLabel:Hide()
    xEndLabel:SetText("")
    xEndLabel:Hide()
    emptyLabel:SetText(message)
    emptyLabel:Show()
  end

  local function updateXLabels(series, count)
    if count == 1 then
      xStartLabel:SetText(tostring(series[1].date or ""))
      xStartLabel:Show()
      xMidLabel:SetText("")
      xMidLabel:Hide()
      xEndLabel:SetText("")
      xEndLabel:Hide()
    elseif count == 2 then
      xStartLabel:SetText(tostring(series[1].date or ""))
      xStartLabel:Show()
      xMidLabel:SetText("")
      xMidLabel:Hide()
      xEndLabel:SetText(tostring(series[2].date or ""))
      xEndLabel:Show()
    else
      local midIdx = math.ceil(count / 2)
      xStartLabel:SetText(tostring(series[1].date or ""))
      xStartLabel:Show()
      xMidLabel:SetText(tostring(series[midIdx].date or ""))
      xMidLabel:Show()
      xEndLabel:SetText(tostring(series[count].date or ""))
      xEndLabel:Show()
    end
  end

  local function computeBarLayout(count)
    local slotWidth = plotWidth / count
    local barWidth
    if count == 1 then
      barWidth = math.min(36, math.max(1, math.floor(plotWidth * 0.35)))
    else
      barWidth = math.min(48, math.max(1, math.floor(slotWidth * 0.7)))
      if barWidth > slotWidth then
        barWidth = math.max(1, math.floor(slotWidth))
      end
    end
    return slotWidth, barWidth
  end

  local function positionColumn(col, i, count, slotWidth, barWidth)
    local x
    if count == 1 then
      x = math.floor((plotWidth - barWidth) * 0.5)
    else
      local slotLeft = (i - 1) * slotWidth
      x = slotLeft + math.max(0, (slotWidth - barWidth) * 0.5)
    end
    col:ClearAllPoints()
    col:SetPoint("BOTTOMLEFT", plotFrame, "BOTTOMLEFT", x, 0)
    col:SetSize(barWidth, plotHeight)
  end

  local function setData(series, emptyMessage)
    hoverBand:Hide()
    resetBaselineToBottom()
    updateHeaderForMode("networth")
    local count = type(series) == "table" and #series or 0
    if count == 0 then
      renderEmpty(emptyMessage or DEFAULT_NETWORTH_EMPTY)
      return
    end

    emptyLabel:Hide()

    local maxNetWorth = 0
    for i = 1, count do
      local pt = series[i]
      local liq = math.max(0, type(pt.liquid) == "number" and pt.liquid or 0)
      local ast = math.max(0, type(pt.assets) == "number" and pt.assets or 0)
      local nw = type(pt.netWorth) == "number" and pt.netWorth or (liq + ast)
      local peak = math.max(nw, liq + ast)
      if peak > maxNetWorth then
        maxNetWorth = peak
      end
    end

    local scaleMax = math.max(1, maxNetWorth)
    yMaxLabel:SetText(formatAxisMoney(maxNetWorth))
    yMaxLabel:Show()
    yZeroLabel:SetText(formatAxisMoney(0))
    yZeroLabel:Show()
    updateXLabels(series, count)

    local slotWidth, barWidth = computeBarLayout(count)

    for i = 1, count do
      local col = pool[i]
      if not col then
        col = createColumnSlot(plotFrame, plotHeight, hoverBand)
        pool[i] = col
      end

      local point = series[i]
      col._point = point
      col._mode = "networth"
      positionColumn(col, i, count, slotWidth, barWidth)

      applyColor(col._primaryTex, "LIQUID_BAR")
      applyColor(col._secondaryTex, "ASSETS_BAR")

      local clampedLiquid = math.max(0, type(point.liquid) == "number" and point.liquid or 0)
      local clampedAssets = math.max(0, type(point.assets) == "number" and point.assets or 0)

      local liquidPx = clampedLiquid > 0
        and math.max(1, math.floor((clampedLiquid / scaleMax) * plotHeight + 0.5))
        or 0
      local assetsPx = clampedAssets > 0
        and math.max(1, math.floor((clampedAssets / scaleMax) * plotHeight + 0.5))
        or 0

      if liquidPx + assetsPx > plotHeight then
        if assetsPx > 1 then
          assetsPx = math.max(1, plotHeight - liquidPx)
        elseif liquidPx > 1 then
          liquidPx = math.max(1, plotHeight - assetsPx)
        end
      end

      if liquidPx > 0 then
        col._primaryTex:ClearAllPoints()
        col._primaryTex:SetPoint("BOTTOMLEFT", col, "BOTTOMLEFT", 0, 0)
        col._primaryTex:SetSize(barWidth, liquidPx)
        col._primaryTex:Show()
      else
        col._primaryTex:Hide()
      end

      if assetsPx > 0 then
        col._secondaryTex:ClearAllPoints()
        col._secondaryTex:SetPoint("BOTTOMLEFT", col, "BOTTOMLEFT", 0, liquidPx)
        col._secondaryTex:SetSize(barWidth, assetsPx)
        col._secondaryTex:Show()
      else
        col._secondaryTex:Hide()
      end

      col:Show()
    end

    for i = count + 1, #pool do
      pool[i]._point = nil
      pool[i]:Hide()
    end
  end

  local function setCashflowData(series, emptyMessage)
    hoverBand:Hide()
    resetBaselineToBottom()
    updateHeaderForMode("cashflow")
    local count = type(series) == "table" and #series or 0
    if count == 0 then
      renderEmpty(emptyMessage or DEFAULT_CASHFLOW_EMPTY)
      return
    end

    emptyLabel:Hide()

    local maxVal = 0
    for i = 1, count do
      local pt = series[i]
      local inc = math.max(0, type(pt.income) == "number" and pt.income or 0)
      local exp = math.max(0, type(pt.expense) == "number" and pt.expense or 0)
      if inc > maxVal then
        maxVal = inc
      end
      if exp > maxVal then
        maxVal = exp
      end
    end

    local scaleMax = math.max(1, maxVal)
    yMaxLabel:SetText(formatAxisMoney(maxVal))
    yMaxLabel:Show()
    yZeroLabel:SetText(formatAxisMoney(0))
    yZeroLabel:Show()
    updateXLabels(series, count)

    local slotWidth, barWidth = computeBarLayout(count)
    local gap = barWidth >= 4 and 1 or 0
    local halfWidth = math.max(1, math.floor((barWidth - gap) * 0.5))

    for i = 1, count do
      local col = pool[i]
      if not col then
        col = createColumnSlot(plotFrame, plotHeight, hoverBand)
        pool[i] = col
      end

      local point = series[i]
      col._point = point
      col._mode = "cashflow"
      positionColumn(col, i, count, slotWidth, barWidth)

      applyColor(col._primaryTex, "INCOME_BAR")
      applyColor(col._secondaryTex, "EXPENSE_BAR")

      local inc = math.max(0, type(point.income) == "number" and point.income or 0)
      local exp = math.max(0, type(point.expense) == "number" and point.expense or 0)

      local incPx = inc > 0
        and math.min(plotHeight, math.max(1, math.floor((inc / scaleMax) * plotHeight + 0.5)))
        or 0
      local expPx = exp > 0
        and math.min(plotHeight, math.max(1, math.floor((exp / scaleMax) * plotHeight + 0.5)))
        or 0

      if incPx > 0 then
        col._primaryTex:ClearAllPoints()
        col._primaryTex:SetPoint("BOTTOMLEFT", col, "BOTTOMLEFT", 0, 0)
        col._primaryTex:SetSize(halfWidth, incPx)
        col._primaryTex:Show()
      else
        col._primaryTex:Hide()
      end

      if expPx > 0 then
        col._secondaryTex:ClearAllPoints()
        col._secondaryTex:SetPoint("BOTTOMRIGHT", col, "BOTTOMRIGHT", 0, 0)
        col._secondaryTex:SetSize(halfWidth, expPx)
        col._secondaryTex:Show()
      else
        col._secondaryTex:Hide()
      end

      col:Show()
    end

    for i = count + 1, #pool do
      pool[i]._point = nil
      pool[i]:Hide()
    end
  end

  local function setProfitData(series, emptyMessage)
    hoverBand:Hide()
    updateHeaderForMode("profit")
    local count = type(series) == "table" and #series or 0
    if count == 0 then
      renderEmpty(emptyMessage or DEFAULT_PROFIT_EMPTY)
      return
    end

    emptyLabel:Hide()

    local maxPos = 0
    local maxNeg = 0
    for i = 1, count do
      local pt = series[i]
      local val = type(pt.cumulative) == "number" and pt.cumulative or 0
      if val > maxPos then
        maxPos = val
      elseif val < 0 and -val > maxNeg then
        maxNeg = -val
      end
    end

    local zeroY, posHeight, negHeight
    if maxPos > 0 and maxNeg > 0 then
      local span = maxPos + maxNeg
      negHeight = math.max(8, math.min(plotHeight - 8, math.floor((maxNeg / span) * plotHeight + 0.5)))
      posHeight = plotHeight - negHeight
      zeroY = negHeight
      midLine:Hide()
      yMaxLabel:SetText("+" .. formatAxisMoney(maxPos))
      yZeroLabel:SetText("-" .. formatAxisMoney(maxNeg))
    elseif maxNeg > 0 then
      zeroY = plotHeight
      posHeight = 0
      negHeight = plotHeight
      midLine:Show()
      yMaxLabel:SetText(formatAxisMoney(0))
      yZeroLabel:SetText("-" .. formatAxisMoney(maxNeg))
    else
      zeroY = 0
      posHeight = plotHeight
      negHeight = 0
      midLine:Show()
      yMaxLabel:SetText(maxPos > 0 and ("+" .. formatAxisMoney(maxPos)) or formatAxisMoney(0))
      yZeroLabel:SetText(formatAxisMoney(0))
    end

    baseline:ClearAllPoints()
    baseline:SetPoint("BOTTOMLEFT", plotFrame, "BOTTOMLEFT", 0, zeroY)
    yMaxLabel:Show()
    yZeroLabel:Show()
    updateXLabels(series, count)

    local scalePos = math.max(1, maxPos)
    local scaleNeg = math.max(1, maxNeg)
    local slotWidth, barWidth = computeBarLayout(count)

    for i = 1, count do
      local col = pool[i]
      if not col then
        col = createColumnSlot(plotFrame, plotHeight, hoverBand)
        pool[i] = col
      end

      local point = series[i]
      col._point = point
      col._mode = "profit"
      positionColumn(col, i, count, slotWidth, barWidth)

      applyColor(col._primaryTex, "INCOME_BAR")
      applyColor(col._secondaryTex, "EXPENSE_BAR")

      local val = type(point.cumulative) == "number" and point.cumulative or 0
      if val > 0 and posHeight > 0 then
        local hPx = math.min(posHeight, math.max(1, math.floor((val / scalePos) * posHeight + 0.5)))
        col._primaryTex:ClearAllPoints()
        col._primaryTex:SetPoint("BOTTOMLEFT", col, "BOTTOMLEFT", 0, zeroY)
        col._primaryTex:SetSize(barWidth, hPx)
        col._primaryTex:Show()
        col._secondaryTex:Hide()
      elseif val < 0 and negHeight > 0 then
        local hPx = math.min(negHeight, math.max(1, math.floor((-val / scaleNeg) * negHeight + 0.5)))
        col._secondaryTex:ClearAllPoints()
        col._secondaryTex:SetPoint("BOTTOMLEFT", col, "BOTTOMLEFT", 0, math.max(0, zeroY - hPx))
        col._secondaryTex:SetSize(barWidth, hPx)
        col._secondaryTex:Show()
        col._primaryTex:Hide()
      else
        col._primaryTex:Hide()
        col._secondaryTex:Hide()
      end

      col:Show()
    end

    for i = count + 1, #pool do
      pool[i]._point = nil
      pool[i]:Hide()
    end
  end

  return {
    frame = container,
    SetData = setData,
    SetCashflowData = setCashflowData,
    SetProfitData = setProfitData,
  }
end
