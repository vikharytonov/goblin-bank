local _, NS = ...

local ChartWidget = {}
NS.ChartWidget = ChartWidget

local DEFAULT_EMPTY_MESSAGE = "No balance history for this period."

local LEFT_PAD = 78
local RIGHT_PAD = 8
local TOP_PAD = 10
local BOTTOM_PAD = 20

local LIQUID_COLOR = { 0.95, 0.78, 0.15, 0.95 }
local ASSETS_COLOR = { 0.25, 0.65, 0.95, 0.95 }

local function hideOwnedTooltip(owner)
  if GameTooltip and GameTooltip:IsOwned(owner) then
    GameTooltip:Hide()
  end
end

local function showPointTooltip(owner, point)
  if not GameTooltip or not point then
    return
  end
  GameTooltip:SetOwner(owner, "ANCHOR_TOP")
  GameTooltip:SetText(tostring(point.date or ""), 1, 0.82, 0)
  if NS.Money and NS.Money.FormatColored then
    GameTooltip:AddDoubleLine("Liquid Gold", NS.Money.FormatColored(point.liquid or 0), 0.9, 0.9, 0.9, 1, 1, 1)
    GameTooltip:AddDoubleLine("Sellable Assets", NS.Money.FormatColored(point.assets or 0), 0.9, 0.9, 0.9, 1, 1, 1)
    GameTooltip:AddDoubleLine("Total Net Worth", NS.Money.FormatColored(point.netWorth or 0), 1, 0.82, 0, 1, 1, 1)
  else
    GameTooltip:AddDoubleLine("Liquid Gold", tostring(point.liquid or 0), 0.9, 0.9, 0.9, 1, 1, 1)
    GameTooltip:AddDoubleLine("Sellable Assets", tostring(point.assets or 0), 0.9, 0.9, 0.9, 1, 1, 1)
    GameTooltip:AddDoubleLine("Total Net Worth", tostring(point.netWorth or 0), 1, 0.82, 0, 1, 1, 1)
  end
  GameTooltip:Show()
end

local function formatAxisMoney(copper)
  if NS.Money and NS.Money.Format then
    return NS.Money.Format(copper)
  end
  return tostring(copper) .. "c"
end

local function createColumnSlot(plotFrame, plotHeight)
  local col = CreateFrame("Button", nil, plotFrame)
  col:SetHeight(plotHeight)
  col:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")

  local liquidTex = col:CreateTexture(nil, "ARTWORK")
  liquidTex:SetColorTexture(LIQUID_COLOR[1], LIQUID_COLOR[2], LIQUID_COLOR[3], LIQUID_COLOR[4])
  liquidTex:Hide()

  local assetsTex = col:CreateTexture(nil, "ARTWORK")
  assetsTex:SetColorTexture(ASSETS_COLOR[1], ASSETS_COLOR[2], ASSETS_COLOR[3], ASSETS_COLOR[4])
  assetsTex:Hide()

  col._liquidTex = liquidTex
  col._assetsTex = assetsTex
  col._point = nil

  col:SetScript("OnEnter", function(self)
    showPointTooltip(self, self._point)
  end)
  col:SetScript("OnLeave", function(self)
    hideOwnedTooltip(self)
  end)
  col:SetScript("OnHide", function(self)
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
  bg:SetColorTexture(0.05, 0.05, 0.07, 0.65)

  local plotWidth = math.max(20, w - LEFT_PAD - RIGHT_PAD)
  local plotHeight = math.max(20, h - TOP_PAD - BOTTOM_PAD)

  local plotFrame = CreateFrame("Frame", nil, container)
  plotFrame:SetSize(plotWidth, plotHeight)
  plotFrame:SetPoint("TOPLEFT", container, "TOPLEFT", LEFT_PAD, -TOP_PAD)

  local baseline = plotFrame:CreateTexture(nil, "BORDER")
  baseline:SetColorTexture(0.35, 0.35, 0.4, 0.8)
  baseline:SetSize(plotWidth, 1)
  baseline:SetPoint("BOTTOMLEFT", plotFrame, "BOTTOMLEFT", 0, 0)

  local yMaxLabel = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  yMaxLabel:SetPoint("TOPRIGHT", plotFrame, "TOPLEFT", -6, 0)
  yMaxLabel:SetWidth(LEFT_PAD - 10)
  yMaxLabel:SetJustifyH("RIGHT")
  yMaxLabel:Hide()

  local yZeroLabel = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  yZeroLabel:SetPoint("BOTTOMRIGHT", plotFrame, "BOTTOMLEFT", -6, 0)
  yZeroLabel:SetWidth(LEFT_PAD - 10)
  yZeroLabel:SetJustifyH("RIGHT")
  yZeroLabel:Hide()

  local xStartLabel = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  xStartLabel:SetPoint("TOPLEFT", plotFrame, "BOTTOMLEFT", 0, -4)
  xStartLabel:SetJustifyH("LEFT")
  xStartLabel:Hide()

  local xMidLabel = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  xMidLabel:SetPoint("TOP", plotFrame, "BOTTOM", 0, -4)
  xMidLabel:SetJustifyH("CENTER")
  xMidLabel:Hide()

  local xEndLabel = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  xEndLabel:SetPoint("TOPRIGHT", plotFrame, "BOTTOMRIGHT", 0, -4)
  xEndLabel:SetJustifyH("RIGHT")
  xEndLabel:Hide()

  local emptyLabel = container:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  emptyLabel:SetPoint("CENTER", plotFrame, "CENTER", 0, 0)
  emptyLabel:SetWidth(plotWidth - 16)
  emptyLabel:SetJustifyH("CENTER")
  emptyLabel:Hide()

  local pool = {}

  local function setData(series, emptyMessage)
    local count = type(series) == "table" and #series or 0
    if count == 0 then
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
      emptyLabel:SetText(emptyMessage or DEFAULT_EMPTY_MESSAGE)
      emptyLabel:Show()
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

    local slotWidth = plotWidth / count
    local barWidth
    if count == 1 then
      barWidth = math.min(28, math.max(1, math.floor(plotWidth * 0.35)))
    else
      barWidth = math.max(1, math.floor(slotWidth * 0.7))
      if barWidth > slotWidth then
        barWidth = math.max(1, math.floor(slotWidth))
      end
    end

    for i = 1, count do
      local col = pool[i]
      if not col then
        col = createColumnSlot(plotFrame, plotHeight)
        pool[i] = col
      end

      local point = series[i]
      col._point = point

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
        col._liquidTex:ClearAllPoints()
        col._liquidTex:SetPoint("BOTTOMLEFT", col, "BOTTOMLEFT", 0, 0)
        col._liquidTex:SetSize(barWidth, liquidPx)
        col._liquidTex:Show()
      else
        col._liquidTex:Hide()
      end

      if assetsPx > 0 then
        col._assetsTex:ClearAllPoints()
        col._assetsTex:SetPoint("BOTTOMLEFT", col, "BOTTOMLEFT", 0, liquidPx)
        col._assetsTex:SetSize(barWidth, assetsPx)
        col._assetsTex:Show()
      else
        col._assetsTex:Hide()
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
  }
end
