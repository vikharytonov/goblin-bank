local _, NS = ...

local PlannerTab = {}
NS.PlannerTab = PlannerTab

local SUB_TABS = {
  { key = "schedule", label = "Schedule" },
  { key = "bands", label = "Market Bands" },
  { key = "reagents", label = "Reagents" },
}

local WINDOW_OPTIONS = {
  { days = 30, label = "30d" },
  { days = 60, label = "60d" },
  { days = 0, label = "All" },
}

local function formatCopper(copper)
  local rounded = type(copper) == "number" and math.floor(copper + 0.5) or 0
  if NS.Money and type(NS.Money.FormatColored) == "function" then
    return NS.Money.FormatColored(rounded)
  end
  return tostring(rounded) .. "c"
end

local function formatSignedCopper(copper)
  local rounded = type(copper) == "number" and math.floor(copper + 0.5) or 0
  if NS.Money and type(NS.Money.FormatSignedColored) == "function" then
    return NS.Money.FormatSignedColored(rounded)
  end
  return formatCopper(rounded)
end

local function formatCompactQty(qty)
  if type(qty) ~= "number" then
    return "0"
  end
  if qty >= 10000 then
    return string.format("%.1fk", qty / 1000)
  end
  if qty >= 1000 and (qty % 1000 == 0) then
    return string.format("%dk", qty / 1000)
  end
  return tostring(qty)
end

local function formatItemIconOnly(itemID)
  local icon = NS.Theme and NS.Theme.ResolveItemIcon and NS.Theme.ResolveItemIcon(itemID) or nil
  if icon then
    return "|T" .. tostring(icon) .. ":14:14:0:0:64:64:5:59:5:59|t"
  end
  return ""
end

local function formatItemLabel(itemID, name)
  if NS.Theme and type(NS.Theme.FormatItemLabel) == "function" then
    return NS.Theme.FormatItemLabel(itemID, name, 14)
  end
  local label = name or ("Item #" .. tostring(itemID or "?"))
  local icon = formatItemIconOnly(itemID)
  if icon ~= "" then
    return icon .. " " .. label
  end
  return label
end

function PlannerTab.ParseItemInput(text)
  if type(text) ~= "string" or text == "" then
    return nil, nil
  end
  local linkID = string.match(text, "item:(%d+)")
  if linkID then
    local id = tonumber(linkID)
    local label = string.match(text, "%[(.-)%]")
    if id and id > 0 then
      return math.floor(id), (label and label ~= "") and label or nil
    end
  end
  local raw = tonumber(text)
  if raw and raw > 0 then
    return math.floor(raw), nil
  end
  return nil, nil
end

function PlannerTab.EnsurePlannerDB(realmDB)
  if type(realmDB) ~= "table" then
    return nil
  end
  if type(realmDB.planner) ~= "table" then
    realmDB.planner = { activeItemID = nil, historyWindow = 60, tracked = {} }
  end
  if type(realmDB.planner.tracked) ~= "table" then
    realmDB.planner.tracked = {}
  end
  if realmDB.planner.historyWindow == nil then
    realmDB.planner.historyWindow = 60
  end
  return realmDB.planner
end

function PlannerTab.TrackItem(realmDB, itemID)
  local p = PlannerTab.EnsurePlannerDB(realmDB)
  if not p or type(itemID) ~= "number" or itemID <= 0 then
    return
  end
  local id = math.floor(itemID)
  if type(p.tracked[id]) ~= "table" then
    p.tracked[id] = { weeklyTarget = nil, reagentModes = {}, manualVendorPrices = {} }
  end
  p.activeItemID = id
end

function PlannerTab.UntrackItem(realmDB, itemID)
  local p = PlannerTab.EnsurePlannerDB(realmDB)
  if not p or type(itemID) ~= "number" then
    return
  end
  local id = math.floor(itemID)
  p.tracked[id] = nil
  if p.activeItemID == id then
    local nextID = nil
    for k in pairs(p.tracked) do
      if not nextID or k < nextID then
        nextID = k
      end
    end
    p.activeItemID = nextID
  end
end

function PlannerTab.SetActiveItem(realmDB, itemID)
  local p = PlannerTab.EnsurePlannerDB(realmDB)
  if not p or type(itemID) ~= "number" or itemID <= 0 then
    return
  end
  local id = math.floor(itemID)
  if type(p.tracked[id]) ~= "table" then
    p.tracked[id] = { weeklyTarget = nil, reagentModes = {}, manualVendorPrices = {} }
  end
  p.activeItemID = id
end

function PlannerTab.SetWeeklyTarget(realmDB, itemID, qty)
  local p = PlannerTab.EnsurePlannerDB(realmDB)
  if not p or type(itemID) ~= "number" or itemID <= 0 then
    return
  end
  local id = math.floor(itemID)
  if type(p.tracked[id]) ~= "table" then
    p.tracked[id] = { weeklyTarget = nil, reagentModes = {}, manualVendorPrices = {} }
  end
  if type(qty) == "number" and qty > 0 then
    p.tracked[id].weeklyTarget = math.floor(qty)
  else
    p.tracked[id].weeklyTarget = nil
  end
end

function PlannerTab.SetHistoryWindow(realmDB, windowDays)
  local p = PlannerTab.EnsurePlannerDB(realmDB)
  if not p then
    return
  end
  if windowDays == 30 or windowDays == 60 or windowDays == 0 then
    p.historyWindow = windowDays
  end
end

function PlannerTab.ToggleReagentMode(realmDB, outputItemID, reagentItemID, canCraft, hasVendor)
  local p = PlannerTab.EnsurePlannerDB(realmDB)
  if not p or not outputItemID or not reagentItemID then
    return
  end
  local entry = p.tracked[outputItemID]
  if type(entry) ~= "table" then
    entry = { weeklyTarget = nil, reagentModes = {}, manualVendorPrices = {} }
    p.tracked[outputItemID] = entry
  end
  if type(entry.reagentModes) ~= "table" then
    entry.reagentModes = {}
  end

  local order = {}
  if canCraft then
    order[#order + 1] = "craft"
  end
  order[#order + 1] = "ah"
  if hasVendor then
    order[#order + 1] = "vendor"
  end

  local current = entry.reagentModes[reagentItemID]
  if not current then
    current = order[1]
  end
  local nextMode = order[1]
  for i = 1, #order do
    if order[i] == current then
      nextMode = order[(i % #order) + 1]
      break
    end
  end
  entry.reagentModes[reagentItemID] = nextMode
end

local function makeButton(parent, width, height, text)
  if NS.Theme and NS.Theme.CreateFlatButton then
    return NS.Theme.CreateFlatButton(parent, width, height, text)
  end
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, height)
  b:SetText(text or "")
  return b
end

local function makeCard(parent, width, height)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(width, height)
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(f)
  if NS.Theme then
    NS.Theme.ApplyColor(bg, NS.Theme.COLORS.PANEL_BG)
    NS.Theme.ApplyBorder(f, NS.Theme.COLORS.BORDER_SUBTLE)
  end
  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  title:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -5)
  local value = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  value:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 6, 6)
  value:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 6)
  value:SetJustifyH("LEFT")
  return { frame = f, title = title, value = value }
end

local function getLivePriceContext()
  local realm = type(GetRealmName) == "function" and GetRealmName() or nil
  local faction = type(UnitFactionGroup) == "function" and UnitFactionGroup("player") or nil
  local realmKey = nil
  if type(Auctionator) == "table"
    and type(Auctionator.Variables) == "table"
    and type(Auctionator.Variables.GetConnectedRealmRoot) == "function"
  then
    local ok, root = pcall(Auctionator.Variables.GetConnectedRealmRoot)
    if ok and type(root) == "string" and root ~= "" then
      realmKey = root
    end
  end
  if not realmKey then
    realmKey = (type(realm) == "string" and realm ~= "" and type(faction) == "string" and faction ~= "")
      and (realm .. "-" .. faction)
      or realm
  end
  local priceDB = type(AUCTIONATOR_PRICE_DATABASE) == "table" and AUCTIONATOR_PRICE_DATABASE or nil
  local resolver = NS.PriceAdapters and NS.PriceAdapters.CreateResolver({
    Auctionator = Auctionator,
    aux = aux,
    TSM_API = TSM_API,
  }) or nil
  return priceDB, realmKey, realm, resolver
end

local function flattenBOM(nodes, out)
  local list = out or {}
  for i = 1, #(nodes or {}) do
    local n = nodes[i]
    list[#list + 1] = n
    if type(n.children) == "table" then
      flattenBOM(n.children, list)
    end
  end
  return list
end

function PlannerTab.Build(parent)
  local panel = CreateFrame("Frame", nil, parent)
  panel:SetAllPoints(parent)

  local localState = {
    subTab = "schedule",
    bandItemID = nil,
    lastRealmDB = nil,
    lastPlan = nil,
  }

  local function refreshSelf()
    if NS.MainFrame and type(NS.MainFrame.Refresh) == "function" then
      NS.MainFrame.Refresh()
    end
  end

  -- Top control bar: [Active Tracked] [x] [Autocomplete Add Input] [30d][60d][All]
  local activeBtn = makeButton(panel, 240, 22, "Tracked Recipes")
  activeBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -4)

  local removeBtn = makeButton(panel, 22, 22, "x")
  removeBtn:SetPoint("LEFT", activeBtn, "RIGHT", 4, 0)

  local addInput = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
  addInput:SetSize(220, 20)
  addInput:SetPoint("LEFT", removeBtn, "RIGHT", 10, 0)
  addInput:SetAutoFocus(false)

  local addPlaceholder = addInput:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  addPlaceholder:SetPoint("LEFT", addInput, "LEFT", 4, 0)
  addPlaceholder:SetText("Type recipe to add...")

  local windowButtons = {}
  local prevWin = nil
  for i = #WINDOW_OPTIONS, 1, -1 do
    local opt = WINDOW_OPTIONS[i]
    local wb = makeButton(panel, 36, 22, opt.label)
    if prevWin then
      wb:SetPoint("RIGHT", prevWin, "LEFT", -3, 0)
    else
      wb:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -6, -4)
    end
    wb:SetScript("OnClick", function()
      if localState.lastRealmDB then
        PlannerTab.SetHistoryWindow(localState.lastRealmDB, opt.days)
        refreshSelf()
      end
    end)
    windowButtons[opt.days] = wb
    prevWin = wb
  end

  -- KPI Strip (4 cards)
  local kpiTitles = { "Mat Cost", "Est. Net Revenue", "Est. Profit / ROI", "Realized / Deposit" }
  local kpiCards = {}
  for i = 1, 4 do
    local card = makeCard(panel, 160, 42)
    if i == 1 then
      card.frame:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -32)
    else
      card.frame:SetPoint("LEFT", kpiCards[i - 1].frame, "RIGHT", 6, 0)
    end
    card.title:SetText(kpiTitles[i])
    kpiCards[i] = card
  end

  -- Warning / notice line
  local noticeText = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  noticeText:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -78)
  noticeText:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -8, -78)
  noticeText:SetJustifyH("LEFT")

  -- 3 inner sub-tab buttons
  local subTabBtns = {}
  local prevSub = nil
  for i = 1, #SUB_TABS do
    local st = SUB_TABS[i]
    local sb = makeButton(panel, 108, 20, st.label)
    if prevSub then
      sb:SetPoint("LEFT", prevSub, "RIGHT", 6, 0)
    else
      sb:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -96)
    end
    sb:SetScript("OnClick", function()
      localState.subTab = st.key
      refreshSelf()
    end)
    subTabBtns[st.key] = sb
    prevSub = sb
  end

  local convBtn = makeButton(panel, 118, 20, "+ Quest Conv")
  convBtn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -6, -96)

  -- Empty state message
  local emptyText = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  emptyText:SetPoint("CENTER", panel, "CENTER", 0, -20)
  emptyText:SetWidth(520)
  emptyText:SetJustifyH("CENTER")
  emptyText:SetText(
    "Open any Profession window to cache recipes, then type in 'Type recipe to add...' above."
  )

  -- Main body container
  local body = CreateFrame("Frame", nil, panel)
  body:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -120)
  body:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -6, 6)
  local bodyBg = body:CreateTexture(nil, "BACKGROUND")
  bodyBg:SetAllPoints(body)
  if NS.Theme then
    NS.Theme.ApplyColor(bodyBg, NS.Theme.COLORS.SUBPANEL_BG)
    NS.Theme.ApplyBorder(body, NS.Theme.COLORS.BORDER_SUBTLE)
  end

  -- Sub-Tab 1: Schedule (7-column Mon-Sun Weekly Calendar View)
  local schedulePane = CreateFrame("Frame", nil, body)
  schedulePane:SetAllPoints(body)

  local CAL_COL_W = 88
  local CAL_GAP = 4
  local schedCols = {}
  for w = 1, 7 do
    local col = CreateFrame("Frame", nil, schedulePane)
    col:SetSize(CAL_COL_W, 224)
    col:SetPoint("TOPLEFT", schedulePane, "TOPLEFT", 10 + ((w - 1) * (CAL_COL_W + CAL_GAP)), -8)
    col:EnableMouse(true)

    local cBg = col:CreateTexture(nil, "BACKGROUND")
    cBg:SetAllPoints(col)
    local borders = nil
    if NS.Theme then
      NS.Theme.ApplyColor(cBg, NS.Theme.COLORS.PANEL_BG)
      borders = NS.Theme.ApplyBorder(col, NS.Theme.COLORS.BORDER_SUBTLE)
    end

    local hdr = CreateFrame("Frame", nil, col)
    hdr:SetPoint("TOPLEFT", col, "TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", col, "TOPRIGHT", -1, -1)
    hdr:SetHeight(22)
    local hdrBg = hdr:CreateTexture(nil, "BACKGROUND")
    hdrBg:SetAllPoints(hdr)
    if NS.Theme then
      NS.Theme.ApplyColor(hdrBg, NS.Theme.COLORS.HEADER_BG)
    end
    local dayFS = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dayFS:SetPoint("CENTER", hdr, "CENTER", 0, 0)

    local buyHdr = col:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    buyHdr:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 4, -5)
    buyHdr:SetText("BUY MATS")

    local buyFS = col:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    buyFS:SetPoint("TOPLEFT", buyHdr, "BOTTOMLEFT", 0, -3)
    buyFS:SetPoint("TOPRIGHT", col, "TOPRIGHT", -4, -38)
    buyFS:SetHeight(104)
    buyFS:SetJustifyH("LEFT")
    buyFS:SetJustifyV("TOP")

    local sellBox = CreateFrame("Frame", nil, col)
    sellBox:SetPoint("BOTTOMLEFT", col, "BOTTOMLEFT", 3, 4)
    sellBox:SetPoint("BOTTOMRIGHT", col, "BOTTOMRIGHT", -3, 4)
    sellBox:SetHeight(68)
    local sellBg = sellBox:CreateTexture(nil, "BACKGROUND")
    sellBg:SetAllPoints(sellBox)
    if NS.Theme then
      NS.Theme.ApplyColor(sellBg, NS.Theme.COLORS.SUBPANEL_BG)
      NS.Theme.ApplyBorder(sellBox, NS.Theme.COLORS.BORDER_SUBTLE)
    end

    local sellHdr = sellBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sellHdr:SetPoint("TOPLEFT", sellBox, "TOPLEFT", 4, -4)
    sellHdr:SetText("SELL")

    local sellFS = sellBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sellFS:SetPoint("TOPLEFT", sellHdr, "BOTTOMLEFT", 0, -2)
    sellFS:SetPoint("BOTTOMRIGHT", sellBox, "BOTTOMRIGHT", -3, 3)
    sellFS:SetJustifyH("LEFT")
    sellFS:SetJustifyV("TOP")

    col:SetScript("OnEnter", function(self)
      if not GameTooltip or not self._dayData or not localState.lastPlan then
        return
      end
      local d = self._dayData
      local pl = localState.lastPlan
      GameTooltip:SetOwner(self, w >= 5 and "ANCHOR_LEFT" or "ANCHOR_RIGHT")
      GameTooltip:AddLine(d.day .. (d.lowConfidence and " (Low data: n<2)" or " — Daily Plan"), 1, 0.82, 0)
      if #d.buys > 0 then
        GameTooltip:AddLine("Buy on AH:", 0.48, 0.76, 0.86)
        for i = 1, #d.buys do
          local b = d.buys[i]
          GameTooltip:AddLine(
            string.format(
              "  Buy %s x%d (up to %s each)  [Owned: %d]",
              formatItemLabel(b.itemID, b.name),
              b.qty,
              formatCopper(b.maxPrice),
              b.owned or 0
            ),
            1, 1, 1
          )
        end
      else
        GameTooltip:AddLine("Buy on AH: Nothing to buy today", 0.66, 0.58, 0.50)
      end

      local craftSteps = {}
      local flatNodes = flattenBOM(pl.bom)
      for i = 1, #flatNodes do
        local n = flatNodes[i]
        if n.source == "craft" then
          local who = n.crafter and (" on " .. n.crafter) or ""
          craftSteps[#craftSteps + 1] = string.format(
            "  Craft %s x%d%s",
            formatItemLabel(n.itemID, n.name),
            n.qty,
            who
          )
        end
      end
      if pl.conversion then
        craftSteps[#craftSteps + 1] = string.format(
          "  Convert to %s x%d",
          formatItemLabel(pl.outputItemID, pl.outputName),
          pl.actualOutputQty
        )
      end
      if #craftSteps > 0 and (d.sell or (#d.buys == 0 and not d.hold)) then
        GameTooltip:AddLine("Craft / Convert:", 0.98, 0.82, 0.36)
        for i = 1, #craftSteps do
          GameTooltip:AddLine(craftSteps[i], 1, 1, 1)
        end
      end

      if d.hold then
        GameTooltip:AddLine("Sell: HOLD — lowest price day of the week", 0.90, 0.34, 0.30)
      elseif d.sell then
        GameTooltip:AddLine("Sell on AH:", 0.28, 0.86, 0.46)
        GameTooltip:AddLine(
          string.format(
            "  Sell %s x%d for %s each (batch %d)",
            formatItemLabel(pl.outputItemID, pl.outputName),
            d.sell.qty,
            formatCopper(d.sell.targetPrice),
            d.sell.batchSize
          ),
          1, 1, 1
        )
        if d.sell.deposits and d.sell.deposits.h24 > 0 then
          GameTooltip:AddLine(
            string.format(
              "  Batch deposit: 12h %s | 24h %s | 48h %s",
              formatCopper(d.sell.deposits.h12),
              formatCopper(d.sell.deposits.h24),
              formatCopper(d.sell.deposits.h48)
            ),
            0.76, 0.68, 0.58
          )
        end
      else
        GameTooltip:AddLine("Sell: Prepare & craft stock for peak days", 0.66, 0.58, 0.50)
      end
      GameTooltip:Show()
    end)
    col:SetScript("OnLeave", function()
      if GameTooltip then
        GameTooltip:Hide()
      end
    end)

    schedCols[w] = {
      frame = col,
      borders = borders,
      hdrBg = hdrBg,
      day = dayFS,
      buy = buyFS,
      sellBg = sellBg,
      sellHdr = sellHdr,
      sell = sellFS,
    }
  end

  local vendorFooter = schedulePane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  vendorFooter:SetPoint("BOTTOMLEFT", schedulePane, "BOTTOMLEFT", 10, 6)
  vendorFooter:SetPoint("BOTTOMRIGHT", schedulePane, "BOTTOMRIGHT", -10, 6)
  vendorFooter:SetJustifyH("LEFT")

  -- Sub-Tab 2: Market Bands (Visual Mon-Sun Price-Range Bar Graph)
  local BAND_TRACK_WIDTH = 236
  local bandsPane = CreateFrame("Frame", nil, body)
  bandsPane:SetAllPoints(body)

  local bandItemButtons = {}
  for i = 1, 5 do
    local b = makeButton(bandsPane, 122, 20, "")
    if i == 1 then
      b:SetPoint("TOPLEFT", bandsPane, "TOPLEFT", 8, -6)
    else
      b:SetPoint("LEFT", bandItemButtons[i - 1], "RIGHT", 4, 0)
    end
    b:Hide()
    bandItemButtons[i] = b
  end

  local bandHdrRow = CreateFrame("Frame", nil, bandsPane)
  bandHdrRow:SetPoint("TOPLEFT", bandsPane, "TOPLEFT", 6, -30)
  bandHdrRow:SetPoint("TOPRIGHT", bandsPane, "TOPRIGHT", -6, -30)
  bandHdrRow:SetHeight(16)

  local hDay = bandHdrRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hDay:SetPoint("LEFT", bandHdrRow, "LEFT", 6, 0)
  hDay:SetWidth(40)
  hDay:SetJustifyH("LEFT")
  hDay:SetText("Day")

  local hRange = bandHdrRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hRange:SetPoint("LEFT", hDay, "RIGHT", 6, 0)
  hRange:SetWidth(BAND_TRACK_WIDTH)
  hRange:SetJustifyH("LEFT")
  hRange:SetText("Price Range (Gold tick = Median)")

  local hLow = bandHdrRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hLow:SetPoint("LEFT", hRange, "RIGHT", 12, 0)
  hLow:SetWidth(104)
  hLow:SetJustifyH("RIGHT")
  hLow:SetText("Lowest")

  local hMed = bandHdrRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hMed:SetPoint("LEFT", hLow, "RIGHT", 8, 0)
  hMed:SetWidth(104)
  hMed:SetJustifyH("RIGHT")
  hMed:SetText("Median")

  local hHigh = bandHdrRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hHigh:SetPoint("LEFT", hMed, "RIGHT", 8, 0)
  hHigh:SetWidth(104)
  hHigh:SetJustifyH("RIGHT")
  hHigh:SetText("Highest")

  local bandRows = {}
  for w = 1, 7 do
    local row = CreateFrame("Frame", nil, bandsPane)
    row:SetPoint("TOPLEFT", bandsPane, "TOPLEFT", 6, -48 - ((w - 1) * 28))
    row:SetPoint("TOPRIGHT", bandsPane, "TOPRIGHT", -6, -48 - ((w - 1) * 28))
    row:SetHeight(26)
    row:EnableMouse(true)
    local rBg = row:CreateTexture(nil, "BACKGROUND")
    rBg:SetAllPoints(row)
    if NS.Theme then
      NS.Theme.ApplyColor(rBg, (w % 2 == 0) and NS.Theme.COLORS.ROW_EVEN or NS.Theme.COLORS.ROW_ODD)
    end

    local dayFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dayFS:SetPoint("LEFT", row, "LEFT", 6, 0)
    dayFS:SetWidth(40)
    dayFS:SetJustifyH("LEFT")

    local track = CreateFrame("Frame", nil, row)
    track:SetSize(BAND_TRACK_WIDTH, 14)
    track:SetPoint("LEFT", dayFS, "RIGHT", 6, 0)
    local trackBg = track:CreateTexture(nil, "BACKGROUND")
    trackBg:SetAllPoints(track)
    if NS.Theme then
      NS.Theme.ApplyColor(trackBg, NS.Theme.COLORS.TRACK_BG)
      NS.Theme.ApplyBorder(track, NS.Theme.COLORS.BORDER_SUBTLE)
    end

    local spanBar = track:CreateTexture(nil, "ARTWORK")
    spanBar:SetHeight(12)
    spanBar:Hide()

    local medTick = track:CreateTexture(nil, "OVERLAY")
    medTick:SetSize(3, 14)
    if NS.Theme then
      NS.Theme.ApplyColor(medTick, NS.Theme.COLORS.ACCENT_GOLD)
    end
    medTick:Hide()

    local lowFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lowFS:SetPoint("LEFT", track, "RIGHT", 12, 0)
    lowFS:SetWidth(104)
    lowFS:SetJustifyH("RIGHT")

    local medFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    medFS:SetPoint("LEFT", lowFS, "RIGHT", 8, 0)
    medFS:SetWidth(104)
    medFS:SetJustifyH("RIGHT")

    local highFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    highFS:SetPoint("LEFT", medFS, "RIGHT", 8, 0)
    highFS:SetWidth(104)
    highFS:SetJustifyH("RIGHT")

    row:SetScript("OnEnter", function(self)
      if not GameTooltip or not self._bandDay then
        return
      end
      local d = self._bandDay
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(d.day .. " Market Details", 1, 0.82, 0)
      if d.median then
        GameTooltip:AddLine("Lowest: " .. formatCopper(d.lowest), 1, 1, 1)
        GameTooltip:AddLine("Median: " .. formatCopper(d.median), 1, 0.82, 0)
        GameTooltip:AddLine("Highest: " .. formatCopper(d.highest), 1, 1, 1)
        if d.avgPosted then
          GameTooltip:AddLine("Avg AH Supply: " .. tostring(d.avgPosted) .. " posted", 0.76, 0.68, 0.58)
        end
        GameTooltip:AddLine(
          string.format("Observed scan days: %d%s", d.n or 0, d.lowConfidence and " (low data)" or ""),
          0.76, 0.68, 0.58
        )
      else
        GameTooltip:AddLine("No Auctionator scans recorded for this weekday.", 0.76, 0.68, 0.58)
      end
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
      if GameTooltip then
        GameTooltip:Hide()
      end
    end)

    bandRows[w] = {
      frame = row,
      day = dayFS,
      track = track,
      spanBar = spanBar,
      medTick = medTick,
      low = lowFS,
      med = medFS,
      high = highFS,
    }
  end

  -- Sub-Tab 3: Reagents & Conversions
  local reagentsPane = CreateFrame("Frame", nil, body)
  reagentsPane:SetAllPoints(body)

  local rHdrRow = CreateFrame("Frame", nil, reagentsPane)
  rHdrRow:SetPoint("TOPLEFT", reagentsPane, "TOPLEFT", 6, -6)
  rHdrRow:SetPoint("TOPRIGHT", reagentsPane, "TOPRIGHT", -6, -6)
  rHdrRow:SetHeight(16)

  local rhName = rHdrRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  rhName:SetPoint("LEFT", rHdrRow, "LEFT", 6, 0)
  rhName:SetWidth(246)
  rhName:SetJustifyH("LEFT")
  rhName:SetText("Reagent Tree")

  local rhQty = rHdrRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  rhQty:SetPoint("LEFT", rHdrRow, "LEFT", 260, 0)
  rhQty:SetWidth(64)
  rhQty:SetJustifyH("RIGHT")
  rhQty:SetText("Qty")

  local rhOwned = rHdrRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  rhOwned:SetPoint("LEFT", rHdrRow, "LEFT", 332, 0)
  rhOwned:SetWidth(68)
  rhOwned:SetJustifyH("RIGHT")
  rhOwned:SetText("Owned")

  local rhCost = rHdrRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  rhCost:SetPoint("LEFT", rHdrRow, "LEFT", 412, 0)
  rhCost:SetWidth(110)
  rhCost:SetJustifyH("RIGHT")
  rhCost:SetText("Unit Cost")

  local rhSrc = rHdrRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  rhSrc:SetPoint("RIGHT", rHdrRow, "RIGHT", -6, 0)
  rhSrc:SetWidth(84)
  rhSrc:SetJustifyH("CENTER")
  rhSrc:SetText("Source")

  local reagentRows = {}
  for i = 1, 7 do
    local row = CreateFrame("Frame", nil, reagentsPane)
    row:SetPoint("TOPLEFT", reagentsPane, "TOPLEFT", 6, -26 - ((i - 1) * 26))
    row:SetPoint("TOPRIGHT", reagentsPane, "TOPRIGHT", -6, -26 - ((i - 1) * 26))
    row:SetHeight(24)
    local rBg = row:CreateTexture(nil, "BACKGROUND")
    rBg:SetAllPoints(row)
    if NS.Theme then
      NS.Theme.ApplyColor(rBg, (i % 2 == 0) and NS.Theme.COLORS.ROW_EVEN or NS.Theme.COLORS.ROW_ODD)
    end

    local iconTex = row:CreateTexture(nil, "ARTWORK")
    iconTex:SetSize(16, 16)
    iconTex:SetPoint("LEFT", row, "LEFT", 6, 0)
    if NS.Theme and NS.Theme.ApplyIconTexCoord then
      NS.Theme.ApplyIconTexCoord(iconTex)
    end
    iconTex:Hide()

    local nameFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nameFS:SetPoint("LEFT", iconTex, "RIGHT", 6, 0)
    nameFS:SetPoint("RIGHT", row, "LEFT", 254, 0)
    nameFS:SetJustifyH("LEFT")
    if nameFS.SetWordWrap then
      nameFS:SetWordWrap(false)
    end

    local qtyFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    qtyFS:SetPoint("LEFT", row, "LEFT", 260, 0)
    qtyFS:SetWidth(64)
    qtyFS:SetJustifyH("RIGHT")

    local ownedFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ownedFS:SetPoint("LEFT", row, "LEFT", 332, 0)
    ownedFS:SetWidth(68)
    ownedFS:SetJustifyH("RIGHT")

    local costFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    costFS:SetPoint("LEFT", row, "LEFT", 412, 0)
    costFS:SetWidth(110)
    costFS:SetJustifyH("RIGHT")

    local srcBtn = makeButton(row, 84, 18, "AH")
    srcBtn:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    reagentRows[i] = {
      frame = row,
      icon = iconTex,
      name = nameFS,
      qty = qtyFS,
      owned = ownedFS,
      cost = costFS,
      srcBtn = srcBtn,
    }
  end

  local convHint = reagentsPane:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  convHint:SetPoint("BOTTOMLEFT", reagentsPane, "BOTTOMLEFT", 8, 8)
  convHint:SetText("Tip: Click [+ Quest Conv] to map quest/vendor outputs (e.g. Shells -> Arrows).")

  -- Autocomplete dropdown anchored directly beneath addInput (and reused for switching tracked)
  local autoDropdown = CreateFrame("Frame", nil, panel)
  autoDropdown:SetSize(260, 190)
  autoDropdown:SetPoint("TOPLEFT", addInput, "BOTTOMLEFT", -6, -2)
  autoDropdown:SetFrameStrata("DIALOG")
  autoDropdown:SetFrameLevel(panel:GetFrameLevel() + 30)
  autoDropdown:EnableMouse(true)
  autoDropdown:Hide()
  local autoBg = autoDropdown:CreateTexture(nil, "BACKGROUND")
  autoBg:SetAllPoints(autoDropdown)
  if NS.Theme then
    NS.Theme.ApplyColor(autoBg, NS.Theme.COLORS.POPUP_BG)
    NS.Theme.ApplyBorder(autoDropdown)
  end

  local autoEmpty = autoDropdown:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  autoEmpty:SetPoint("CENTER", autoDropdown, "CENTER", 0, 0)
  autoEmpty:SetWidth(240)
  autoEmpty:SetJustifyH("CENTER")
  autoEmpty:SetText("No matching cached recipes.")

  local autoButtons = {}
  for i = 1, 8 do
    local pb = CreateFrame("Button", nil, autoDropdown)
    pb:SetSize(228, 20)
    pb:SetPoint("TOPLEFT", autoDropdown, "TOPLEFT", 6, -5 - ((i - 1) * 20))
    local hover = pb:CreateTexture(nil, "BACKGROUND")
    hover:SetAllPoints(pb)
    if NS.Theme then
      NS.Theme.ApplyColor(hover, NS.Theme.COLORS.HOVER_BG)
    end
    hover:Hide()
    local fs = pb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", pb, "LEFT", 6, 0)
    fs:SetPoint("RIGHT", pb, "RIGHT", -6, 0)
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then
      fs:SetWordWrap(false)
    end
    pb:SetScript("OnEnter", function() hover:Show() end)
    pb:SetScript("OnLeave", function() hover:Hide() end)
    pb._label = fs
    pb.SetText = function(_, txt)
      fs:SetText(txt or "")
    end
    pb.GetText = function()
      return fs:GetText() or ""
    end
    autoButtons[i] = pb
  end

  local autoMatches = {}
  local autoSelectFn = nil

  local function showAutocomplete(items, query, onSelect, anchorTo)
    local target = anchorTo or addInput
    local dropW = (target and type(target.GetWidth) == "function" and target:GetWidth()) or 240
    if dropW < 220 then
      dropW = 240
    end
    autoDropdown:ClearAllPoints()
    autoDropdown:SetPoint("TOPLEFT", target, "BOTTOMLEFT", 0, -2)
    autoDropdown:SetWidth(dropW)
    autoMatches = {}
    autoSelectFn = onSelect
    local q = string.lower(query or "")
    for i = 1, #(items or {}) do
      local item = items[i]
      if q == "" or string.find(string.lower(item.name or ""), q, 1, true) then
        autoMatches[#autoMatches + 1] = item
      end
    end
    local shown = math.min(#autoButtons, #autoMatches)
    for i = 1, shown do
      local item = autoMatches[i]
      local pb = autoButtons[i]
      pb:SetWidth(dropW - 12)
      pb:SetText(formatItemLabel(item.itemID, item.name))
      pb:SetScript("OnClick", function()
        autoDropdown:Hide()
        addInput:SetText("")
        if addInput.ClearFocus then
          addInput:ClearFocus()
        end
        if autoSelectFn then
          autoSelectFn(item.itemID)
        end
        refreshSelf()
      end)
      pb:Show()
    end
    for i = shown + 1, #autoButtons do
      autoButtons[i]:Hide()
    end
    if shown == 0 then
      autoDropdown:SetHeight(36)
      autoEmpty:Show()
    else
      autoDropdown:SetHeight((shown * 20) + 10)
      autoEmpty:Hide()
    end
    autoDropdown:Show()
  end

  local function updateAddAutocomplete()
    local text = addInput:GetText() or ""
    if text == "" then
      addPlaceholder:Show()
    else
      addPlaceholder:Hide()
    end
    local realmDB = localState.lastRealmDB
    if not realmDB or not NS.CraftPlanner then
      autoDropdown:Hide()
      return
    end
    if NS.professionCollector and type(NS.professionCollector.ScanTradeSkill) == "function" then
      NS.professionCollector:ScanTradeSkill()
    end
    local avail = NS.CraftPlanner.ListAvailableItems(realmDB)
    showAutocomplete(avail, text, function(id)
      PlannerTab.TrackItem(realmDB, id)
    end, addInput)
  end

  addInput:SetScript("OnEditFocusGained", updateAddAutocomplete)
  addInput:SetScript("OnTextChanged", function()
    local text = addInput:GetText() or ""
    if text == "" then
      addPlaceholder:Show()
    else
      addPlaceholder:Hide()
    end
    if autoDropdown:IsShown() or text ~= "" then
      updateAddAutocomplete()
    end
  end)
  addInput:SetScript("OnEnterPressed", function(self)
    if #autoMatches > 0 and autoSelectFn then
      local firstID = autoMatches[1].itemID
      autoDropdown:Hide()
      self:SetText("")
      if self.ClearFocus then
        self:ClearFocus()
      end
      autoSelectFn(firstID)
      refreshSelf()
    end
  end)
  addInput:SetScript("OnEscapePressed", function(self)
    autoDropdown:Hide()
    if self.ClearFocus then
      self:ClearFocus()
    end
  end)

  -- Compact Quest / Conversion dialog (opened only via [+ Quest Conv])
  local convDialog = CreateFrame("Frame", nil, panel)
  convDialog:SetSize(330, 224)
  convDialog:SetPoint("CENTER", panel, "CENTER", 0, 0)
  convDialog:SetFrameStrata("DIALOG")
  convDialog:SetFrameLevel(panel:GetFrameLevel() + 35)
  convDialog:EnableMouse(true)
  convDialog:Hide()
  local cBg = convDialog:CreateTexture(nil, "BACKGROUND")
  cBg:SetAllPoints(convDialog)
  if NS.Theme then
    NS.Theme.ApplyColor(cBg, NS.Theme.COLORS.POPUP_BG)
    NS.Theme.ApplyBorder(convDialog)
  end

  local cTitle = convDialog:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  cTitle:SetPoint("TOPLEFT", convDialog, "TOPLEFT", 10, -8)
  cTitle:SetText("Add Quest / Vendor Conversion")

  local cClose = makeButton(convDialog, 20, 20, "x")
  cClose:SetPoint("TOPRIGHT", convDialog, "TOPRIGHT", -6, -6)
  cClose:SetScript("OnClick", function()
    convDialog:Hide()
  end)

  local cOutLbl = convDialog:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  cOutLbl:SetPoint("TOPLEFT", convDialog, "TOPLEFT", 10, -32)
  cOutLbl:SetText("Output Item (ID or Shift-Click Link):")
  local convOutBox = CreateFrame("EditBox", nil, convDialog, "InputBoxTemplate")
  convOutBox:SetSize(296, 20)
  convOutBox:SetPoint("TOPLEFT", cOutLbl, "BOTTOMLEFT", 6, -4)
  convOutBox:SetAutoFocus(false)

  local cSrcLbl = convDialog:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  cSrcLbl:SetPoint("TOPLEFT", convOutBox, "BOTTOMLEFT", -6, -8)
  cSrcLbl:SetText("Crafted Source Item (ID or Link, e.g. 15997):")
  local convSrcBox = CreateFrame("EditBox", nil, convDialog, "InputBoxTemplate")
  convSrcBox:SetSize(296, 20)
  convSrcBox:SetPoint("TOPLEFT", cSrcLbl, "BOTTOMLEFT", 6, -4)
  convSrcBox:SetAutoFocus(false)

  local cRatioLbl = convDialog:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  cRatioLbl:SetPoint("TOPLEFT", convSrcBox, "BOTTOMLEFT", -6, -8)
  cRatioLbl:SetText("Ratio (Output per 1 Source):")
  local convRatioBox = CreateFrame("EditBox", nil, convDialog, "InputBoxTemplate")
  convRatioBox:SetSize(64, 20)
  convRatioBox:SetPoint("LEFT", cRatioLbl, "RIGHT", 10, 0)
  convRatioBox:SetAutoFocus(false)
  convRatioBox:SetText("1")

  local convStatus = convDialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  convStatus:SetPoint("BOTTOMLEFT", convDialog, "BOTTOMLEFT", 10, 10)
  convStatus:SetWidth(200)
  convStatus:SetJustifyH("LEFT")

  local convSaveBtn = makeButton(convDialog, 104, 22, "Save & Track")
  convSaveBtn:SetPoint("BOTTOMRIGHT", convDialog, "BOTTOMRIGHT", -10, 8)
  convSaveBtn:SetScript("OnClick", function()
    local realmDB = localState.lastRealmDB
    if not realmDB or not NS.ProfessionCollector then
      return
    end
    local outID, outLabel = PlannerTab.ParseItemInput(convOutBox:GetText())
    local srcID = PlannerTab.ParseItemInput(convSrcBox:GetText())
    local ratio = tonumber(convRatioBox:GetText()) or 1
    if not outID or not srcID or ratio <= 0 then
      convStatus:SetText("Enter valid item IDs/links.")
      return
    end
    NS.ProfessionCollector.SetConversion(realmDB, outID, srcID, ratio, outLabel or ("Item #" .. tostring(outID)))
    PlannerTab.TrackItem(realmDB, outID)
    convOutBox:SetText("")
    convSrcBox:SetText("")
    convStatus:SetText("")
    convDialog:Hide()
    refreshSelf()
  end)

  convBtn:SetScript("OnClick", function()
    autoDropdown:Hide()
    if convDialog:IsShown() then
      convDialog:Hide()
    else
      convDialog:Show()
    end
  end)

  activeBtn:SetScript("OnClick", function()
    if autoDropdown:IsShown() then
      autoDropdown:Hide()
      return
    end
    local realmDB = localState.lastRealmDB
    if not realmDB then
      return
    end
    local p = PlannerTab.EnsurePlannerDB(realmDB)
    local avail = NS.CraftPlanner and NS.CraftPlanner.ListAvailableItems(realmDB) or {}
    local nameByID = {}
    for i = 1, #avail do
      nameByID[avail[i].itemID] = avail[i].name
    end
    local trackedList = {}
    for id in pairs(p.tracked) do
      trackedList[#trackedList + 1] = { itemID = id, name = nameByID[id] or ("Item #" .. tostring(id)) }
    end
    table.sort(trackedList, function(a, b) return a.name < b.name end)
    if #trackedList > 0 then
      showAutocomplete(trackedList, "", function(id)
        PlannerTab.SetActiveItem(realmDB, id)
      end, activeBtn)
    end
  end)

  removeBtn:SetScript("OnClick", function()
    local realmDB = localState.lastRealmDB
    if not realmDB then
      return
    end
    local p = PlannerTab.EnsurePlannerDB(realmDB)
    if p and p.activeItemID then
      PlannerTab.UntrackItem(realmDB, p.activeItemID)
      refreshSelf()
    end
  end)

  local function Refresh(state)
    autoDropdown:Hide()
    convDialog:Hide()
    local realmDB = type(state) == "table" and state.realmDB or nil
    localState.lastRealmDB = realmDB
    local p = PlannerTab.EnsurePlannerDB(realmDB)

    for days, wb in pairs(windowButtons) do
      if wb.SetEnabled then
        wb:SetEnabled(not p or p.historyWindow ~= days)
      end
    end
    for key, sb in pairs(subTabBtns) do
      if sb.SetEnabled then
        sb:SetEnabled(localState.subTab ~= key)
      end
    end

    if not realmDB or not NS.CraftPlanner or not p then
      body:Hide()
      emptyText:Show()
      return
    end

    local avail = NS.CraftPlanner.ListAvailableItems(realmDB)
    if #avail == 0 and NS.professionCollector and type(NS.professionCollector.ScanTradeSkill) == "function" then
      NS.professionCollector:ScanTradeSkill()
      avail = NS.CraftPlanner.ListAvailableItems(realmDB)
    end
    if not p.activeItemID and #avail > 0 then
      PlannerTab.TrackItem(realmDB, avail[1].itemID)
    end

    if not p.activeItemID then
      activeBtn:SetText("No Tracked Recipes")
      body:Hide()
      emptyText:Show()
      noticeText:SetText("")
      for i = 1, 4 do
        kpiCards[i].value:SetText("-")
      end
      return
    end

    local priceDB, realmKey, fallbackRealm, resolver = getLivePriceContext()
    local plan = NS.CraftPlanner.BuildPlan({
      realmDB = realmDB,
      outputItemID = p.activeItemID,
      windowDays = p.historyWindow,
      nowTs = state.nowTs,
      priceDB = priceDB,
      realmKey = realmKey,
      fallbackRealm = fallbackRealm,
      priceResolver = resolver,
    })
    localState.lastPlan = plan

    if not plan.ok then
      body:Hide()
      emptyText:Show()
      emptyText:SetText(plan.error or "Unable to build plan.")
      return
    end

    emptyText:Hide()
    body:Show()
    activeBtn:SetText(string.format(
      "%s (Own:%d)",
      formatItemLabel(plan.outputItemID, plan.outputName),
      plan.ownedOutput or 0
    ))

    kpiCards[1].value:SetText(formatCopper(plan.summary.totalMatCost))
    kpiCards[2].value:SetText(formatCopper(plan.summary.netRevenue))
    kpiCards[3].value:SetText(string.format(
      "%s (%.0f%%)",
      formatSignedCopper(plan.summary.netProfit),
      plan.summary.roiPercent
    ))
    if plan.realized.hasHistory then
      kpiCards[4].value:SetText(string.format("Drag: %s/u", formatCopper(plan.realized.lostDepositPerUnit)))
    else
      kpiCards[4].value:SetText("Est. 1-cycle (0 drag)")
    end

    if #plan.warnings > 0 then
      noticeText:SetText("Warning: " .. plan.warnings[1].message)
    elseif plan.outputNoWeekdayHistory then
      noticeText:SetText("No weekday history — using fallback price")
    else
      noticeText:SetText(string.format(
        "Recommended weekly plan: %d crafts x %d = %d units/wk",
        plan.craftsNeeded,
        plan.effectiveYield,
        plan.actualOutputQty
      ))
    end

    schedulePane:Hide()
    bandsPane:Hide()
    reagentsPane:Hide()

    if localState.subTab == "schedule" then
      schedulePane:Show()
      local todayW = nil
      if state.nowTs and NS.AuctionatorHistory then
        local okT, dIdx = pcall(NS.AuctionatorHistory.TimestampToDayIndex, state.nowTs)
        if okT and dIdx then
          todayW = NS.AuctionatorHistory.DayIndexToWeekday(dIdx)
        end
      end

      for w = 1, 7 do
        local day = plan.schedule[w]
        local col = schedCols[w]
        col.frame._dayData = day

        local isToday = (todayW == w)
        col.day:SetText(day.day .. (day.lowConfidence and " *" or ""))
        if NS.Theme and col.borders then
          NS.Theme.SetBorderColor(
            col.borders,
            isToday and NS.Theme.COLORS.ACCENT_GOLD or NS.Theme.COLORS.BORDER_SUBTLE
          )
          NS.Theme.ApplyColor(
            col.hdrBg,
            isToday and NS.Theme.COLORS.BTN_ACTIVE_BG or NS.Theme.COLORS.HEADER_BG
          )
        end

        local buyLines = {}
        for i = 1, #day.buys do
          local b = day.buys[i]
          local icon = formatItemIconOnly(b.itemID)
          local head = icon ~= "" and (icon .. " x" .. formatCompactQty(b.qty)) or ("x" .. formatCompactQty(b.qty))
          buyLines[#buyLines + 1] = head .. "\nmax " .. formatCopper(b.maxPrice)
        end
        col.buy:SetText(#buyLines > 0 and table.concat(buyLines, "\n") or "-")

        if day.hold then
          col.sellHdr:SetText("HOLD")
          col.sell:SetText("Lowest day\nKeep stock")
          if NS.Theme then
            NS.Theme.ApplyColor(col.sellBg, NS.Theme.COLORS.DANGER_BG)
          end
        elseif day.sell then
          col.sellHdr:SetText("SELL")
          local outIcon = formatItemIconOnly(plan.outputItemID)
          local qtyStr = outIcon ~= ""
            and (outIcon .. " " .. formatCompactQty(day.sell.qty))
            or formatCompactQty(day.sell.qty)
          col.sell:SetText(string.format("%s\nfor %s", qtyStr, formatCopper(day.sell.targetPrice)))
          if NS.Theme then
            NS.Theme.ApplyColor(col.sellBg, { 0.10, 0.24, 0.14, 0.86 })
          end
        else
          col.sellHdr:SetText(plan.conversion and "CRAFT / CONV" or "CRAFT")
          col.sell:SetText("Prep stock")
          if NS.Theme then
            NS.Theme.ApplyColor(col.sellBg, NS.Theme.COLORS.SUBPANEL_BG)
          end
        end
      end

      local footParts = {}
      for i = 1, #plan.vendorBuys do
        local vb = plan.vendorBuys[i]
        footParts[#footParts + 1] = string.format(
          "Buy from Vendor: %s x%d for %s",
          formatItemLabel(vb.itemID, vb.name),
          vb.qty,
          formatCopper(vb.unitPrice)
        )
      end
      for i = 1, #plan.unscheduledBuys do
        local ub = plan.unscheduledBuys[i]
        footParts[#footParts + 1] = string.format(
          "No history: %s x%d (~%s)",
          formatItemLabel(ub.itemID, ub.name),
          ub.qty,
          formatCopper(ub.unitPrice)
        )
      end
      vendorFooter:SetText(
        #footParts > 0
          and table.concat(footParts, " | ")
          or "Hover any day for Buy/Craft/Convert/Sell steps. Open alts' professions to expand smelting."
      )
    elseif localState.subTab == "bands" then
      bandsPane:Show()
      local bandItems = {
        { itemID = plan.outputItemID, name = plan.outputName },
      }
      local seenBand = { [plan.outputItemID] = true }
      local flatNodes = flattenBOM(plan.bom)
      for i = 1, #flatNodes do
        local n = flatNodes[i]
        if n.source == "ah" and not seenBand[n.itemID] and plan.itemHistories[n.itemID] then
          seenBand[n.itemID] = true
          bandItems[#bandItems + 1] = { itemID = n.itemID, name = n.name }
        end
      end

      local itemID = localState.bandItemID
      if not itemID or not seenBand[itemID] then
        itemID = plan.outputItemID
        localState.bandItemID = itemID
      end

      local count = math.min(#bandItemButtons, #bandItems)
      local pillW = count > 0 and math.min(200, math.floor((640 - ((count - 1) * 4)) / count)) or 160
      for i = 1, #bandItemButtons do
        local btn = bandItemButtons[i]
        local entry = bandItems[i]
        if entry then
          btn:SetWidth(pillW)
          btn:SetText(formatItemLabel(entry.itemID, entry.name))
          if btn.SetEnabled then
            btn:SetEnabled(entry.itemID ~= itemID)
          end
          btn:SetScript("OnClick", function()
            localState.bandItemID = entry.itemID
            refreshSelf()
          end)
          btn:Show()
        else
          btn:Hide()
        end
      end

      local hist = plan.itemHistories[itemID]
      local globalMin, globalMax = nil, nil
      for w = 1, 7 do
        local d = hist and hist.weekdays and hist.weekdays[w] or nil
        if d and d.lowest and d.highest then
          if not globalMin or d.lowest < globalMin then
            globalMin = d.lowest
          end
          if not globalMax or d.highest > globalMax then
            globalMax = d.highest
          end
        end
      end
      local span = (globalMin and globalMax and globalMax > globalMin) and (globalMax - globalMin) or 1

      for w = 1, 7 do
        local row = bandRows[w]
        local d = hist and hist.weekdays and hist.weekdays[w] or nil
        local dayName = (d and d.day)
          or (NS.AuctionatorHistory and NS.AuctionatorHistory.WEEKDAYS[w])
          or tostring(w)
        row.frame._bandDay = d or { day = dayName, n = 0 }
        row.day:SetText(dayName .. ((d and d.lowConfidence and d.median) and " *" or ""))

        if d and d.median then
          local loPct = (d.lowest - (globalMin or d.lowest)) / span
          local hiPct = (d.highest - (globalMin or d.lowest)) / span
          local medPct = (d.median - (globalMin or d.lowest)) / span
          local usable = BAND_TRACK_WIDTH - 4
          local leftPx = 2 + math.floor(loPct * usable)
          local barW = math.max(6, math.floor((hiPct - loPct) * usable))
          if leftPx + barW > BAND_TRACK_WIDTH - 2 then
            barW = math.max(4, (BAND_TRACK_WIDTH - 2) - leftPx)
          end
          local medPx = 2 + math.floor(medPct * usable)

          row.spanBar:ClearAllPoints()
          row.spanBar:SetPoint("LEFT", row.track, "LEFT", leftPx, 0)
          row.spanBar:SetWidth(barW)
          if NS.Theme then
            local schedDay = plan.schedule[w]
            local barColor = NS.Theme.COLORS.ASSETS_BAR
            if itemID == plan.outputItemID and schedDay and schedDay.hold then
              barColor = NS.Theme.COLORS.EXPENSE_BAR
            elseif itemID == plan.outputItemID and schedDay and schedDay.sell then
              barColor = NS.Theme.COLORS.INCOME_BAR
            end
            NS.Theme.ApplyColor(row.spanBar, barColor)
          end
          row.spanBar:Show()

          row.medTick:ClearAllPoints()
          row.medTick:SetPoint("LEFT", row.track, "LEFT", math.min(BAND_TRACK_WIDTH - 5, medPx), 0)
          row.medTick:Show()

          row.low:SetText(formatCopper(d.lowest))
          row.med:SetText(formatCopper(d.median))
          row.high:SetText(formatCopper(d.highest))
        else
          row.spanBar:Hide()
          row.medTick:Hide()
          row.low:SetText("-")
          row.med:SetText("No data")
          row.high:SetText("-")
        end
      end
    else
      reagentsPane:Show()
      local flat = flattenBOM(plan.bom)
      for i = 1, #reagentRows do
        local row = reagentRows[i]
        local node = flat[i]
        if node then
          local indentPx = 6 + ((node.depth or 0) * 14)
          local icon = NS.Theme and NS.Theme.ResolveItemIcon and NS.Theme.ResolveItemIcon(node.itemID) or nil
          row.icon:ClearAllPoints()
          row.icon:SetPoint("LEFT", row.frame, "LEFT", indentPx, 0)
          if icon then
            row.icon:SetTexture(icon)
            row.icon:Show()
          else
            row.icon:Hide()
          end
          row.name:SetText(node.name)
          row.qty:SetText("x" .. tostring(node.qty))
          row.owned:SetText(tostring(node.owned or 0))
          row.cost:SetText(formatCopper(node.effectiveUnitCost))
          row.srcBtn:SetText(string.upper(node.source))
          row.srcBtn:SetScript("OnClick", function()
            PlannerTab.ToggleReagentMode(
              realmDB,
              plan.outputItemID,
              node.itemID,
              node.canCraft,
              node.vendorPrice ~= nil
            )
            refreshSelf()
          end)
          row.frame:Show()
        else
          row.frame:Hide()
        end
      end
    end
  end

  return { frame = panel, Refresh = Refresh }
end

local craftWindowBtn = nil

local function getSelectedCraftOutputID()
  if type(GetTradeSkillSelectionIndex) == "function" and type(GetTradeSkillItemLink) == "function" then
    local idx = GetTradeSkillSelectionIndex()
    if type(idx) == "number" and idx > 0 then
      local id = PlannerTab.ParseItemInput(GetTradeSkillItemLink(idx))
      if id then
        return id
      end
    end
  end
  if type(ProfessionsFrame) == "table"
    and type(ProfessionsFrame.CraftingPage) == "table"
    and type(ProfessionsFrame.CraftingPage.SchematicForm) == "table"
    and type(ProfessionsFrame.CraftingPage.SchematicForm.GetRecipeInfo) == "function"
  then
    local ok, info = pcall(ProfessionsFrame.CraftingPage.SchematicForm.GetRecipeInfo,
      ProfessionsFrame.CraftingPage.SchematicForm)
    if ok and type(info) == "table" and type(info.recipeID) == "number" and type(C_TradeSkillUI) == "table" then
      if type(C_TradeSkillUI.GetRecipeSchematic) == "function" then
        local okS, schem = pcall(C_TradeSkillUI.GetRecipeSchematic, info.recipeID, false)
        if okS and type(schem) == "table" and type(schem.outputItemID) == "number" and schem.outputItemID > 0 then
          return math.floor(schem.outputItemID)
        end
      end
      if type(C_TradeSkillUI.GetRecipeItemLink) == "function" then
        local okL, link = pcall(C_TradeSkillUI.GetRecipeItemLink, info.recipeID)
        if okL then
          return PlannerTab.ParseItemInput(link)
        end
      end
    end
  end
  return nil
end

function PlannerTab.AttachCraftWindowButton()
  if craftWindowBtn then
    return craftWindowBtn
  end
  local host = (type(ProfessionsFrame) == "table" and ProfessionsFrame)
    or (type(TradeSkillFrame) == "table" and TradeSkillFrame)
    or nil
  if not host or type(CreateFrame) ~= "function" then
    return nil
  end
  local btn = makeButton(host, 96, 20, "+ Planner")
  btn:SetPoint("TOPRIGHT", host, "TOPRIGHT", -34, -26)
  btn:SetScript("OnClick", function()
    if NS.professionCollector and type(NS.professionCollector.ScanTradeSkill) == "function" then
      NS.professionCollector:ScanTradeSkill()
    end
    local realmDB = NS.moneyCollector and NS.moneyCollector:GetRealmDB()
      or (NS.professionCollector and NS.professionCollector:GetRealmDB())
      or nil
    local outID = getSelectedCraftOutputID()
    if realmDB and outID then
      PlannerTab.TrackItem(realmDB, outID)
      if NS.MainFrame and type(NS.MainFrame.Refresh) == "function" then
        NS.MainFrame.Refresh()
      end
      if DEFAULT_CHAT_FRAME and type(DEFAULT_CHAT_FRAME.AddMessage) == "function" then
        DEFAULT_CHAT_FRAME:AddMessage("GoblinBank: Added recipe item #" .. tostring(outID) .. " to Planner.")
      end
    end
  end)
  craftWindowBtn = btn
  return btn
end

function PlannerTab.HandleTrackedRecipeUpdate(recipeID, isTracked, db, realmDB)
  if type(db) ~= "table" or type(db.settings) ~= "table" or db.settings.syncTrackedRecipes ~= true then
    return false
  end
  if type(realmDB) ~= "table" or type(recipeID) ~= "number" or recipeID <= 0 then
    return false
  end
  local outID = nil
  if type(C_TradeSkillUI) == "table" then
    if type(C_TradeSkillUI.GetRecipeSchematic) == "function" then
      local ok, schem = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
      if ok and type(schem) == "table" and type(schem.outputItemID) == "number" and schem.outputItemID > 0 then
        outID = math.floor(schem.outputItemID)
      end
    end
    if not outID and type(C_TradeSkillUI.GetRecipeItemLink) == "function" then
      local ok, link = pcall(C_TradeSkillUI.GetRecipeItemLink, recipeID)
      if ok then
        outID = PlannerTab.ParseItemInput(link)
      end
    end
  end
  if not outID then
    return false
  end
  if isTracked == true then
    if NS.professionCollector and type(NS.professionCollector.ScanTradeSkill) == "function" then
      NS.professionCollector:ScanTradeSkill()
    end
    PlannerTab.TrackItem(realmDB, outID)
  else
    PlannerTab.UntrackItem(realmDB, outID)
  end
  if NS.MainFrame and type(NS.MainFrame.Refresh) == "function" then
    NS.MainFrame.Refresh()
  end
  return true
end

if NS.MainFrame and type(NS.MainFrame.RegisterTab) == "function" then
  NS.MainFrame.RegisterTab("planner", PlannerTab.Build)
end

if NS.bus then
  local function tryAttach()
    pcall(PlannerTab.AttachCraftWindowButton)
  end
  NS.bus:Register("TRADE_SKILL_SHOW", tryAttach)
  NS.bus:Register("TRADE_SKILL_DATA_SOURCE_CHANGED", tryAttach)
  NS.bus:Register("TRACKED_RECIPE_UPDATE", function(_, recipeID, isTracked)
    local db = NS.moneyCollector and NS.moneyCollector:GetDB() or GoblinBankDB
    local realmDB = NS.moneyCollector and NS.moneyCollector:GetRealmDB()
      or (NS.professionCollector and NS.professionCollector:GetRealmDB())
      or nil
    pcall(PlannerTab.HandleTrackedRecipeUpdate, recipeID, isTracked, db, realmDB)
  end)
end
