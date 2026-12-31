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
  if NS.Money and type(NS.Money.Format) == "function" then
    return NS.Money.Format(copper or 0)
  end
  return tostring(copper or 0) .. "c"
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
  local realmKey = (type(realm) == "string" and realm ~= "" and type(faction) == "string" and faction ~= "")
    and (realm .. "-" .. faction)
    or realm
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

  -- Top control bar
  local activeBtn = makeButton(panel, 195, 22, "Select Tracked Recipe")
  activeBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -4)

  local addBtn = makeButton(panel, 68, 22, "+ Track")
  addBtn:SetPoint("LEFT", activeBtn, "RIGHT", 4, 0)

  local removeBtn = makeButton(panel, 24, 22, "x")
  removeBtn:SetPoint("LEFT", addBtn, "RIGHT", 3, 0)

  local targetLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  targetLabel:SetPoint("LEFT", removeBtn, "RIGHT", 8, 0)
  targetLabel:SetText("Target:")

  local targetBox = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
  targetBox:SetSize(72, 20)
  targetBox:SetPoint("LEFT", targetLabel, "RIGHT", 8, 0)
  targetBox:SetAutoFocus(false)
  targetBox:SetMaxLetters(9)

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

  -- Empty state message
  local emptyText = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  emptyText:SetPoint("CENTER", panel, "CENTER", 0, -20)
  emptyText:SetWidth(520)
  emptyText:SetJustifyH("CENTER")
  emptyText:SetText(
    "Open any Profession window to cache recipes, then click [+ Track] to build a weekly Mon-Sun plan."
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

  -- Sub-Tab 1: Schedule (7 weekday rows + vendor footer)
  local schedulePane = CreateFrame("Frame", nil, body)
  schedulePane:SetAllPoints(body)
  local schedHeader = schedulePane:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  schedHeader:SetPoint("TOPLEFT", schedulePane, "TOPLEFT", 8, -6)
  schedHeader:SetText("Day         Buy Mats (Gross, <= Median)                        Sell Output (Batch / Target)")

  local schedRows = {}
  for w = 1, 7 do
    local row = CreateFrame("Frame", nil, schedulePane)
    row:SetPoint("TOPLEFT", schedulePane, "TOPLEFT", 6, -22 - ((w - 1) * 30))
    row:SetPoint("TOPRIGHT", schedulePane, "TOPRIGHT", -6, -22 - ((w - 1) * 30))
    row:SetHeight(28)
    local rBg = row:CreateTexture(nil, "BACKGROUND")
    rBg:SetAllPoints(row)
    if NS.Theme then
      NS.Theme.ApplyColor(rBg, (w % 2 == 0) and NS.Theme.COLORS.ROW_EVEN or NS.Theme.COLORS.ROW_ODD)
    end
    local dayFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dayFS:SetPoint("LEFT", row, "LEFT", 6, 0)
    dayFS:SetWidth(54)
    dayFS:SetJustifyH("LEFT")

    local buyFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    buyFS:SetPoint("LEFT", dayFS, "RIGHT", 4, 0)
    buyFS:SetWidth(320)
    buyFS:SetJustifyH("LEFT")

    local sellFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sellFS:SetPoint("LEFT", buyFS, "RIGHT", 6, 0)
    sellFS:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    sellFS:SetJustifyH("LEFT")

    schedRows[w] = { frame = row, day = dayFS, buy = buyFS, sell = sellFS }
  end

  local vendorFooter = schedulePane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  vendorFooter:SetPoint("BOTTOMLEFT", schedulePane, "BOTTOMLEFT", 8, 6)
  vendorFooter:SetPoint("BOTTOMRIGHT", schedulePane, "BOTTOMRIGHT", -8, 6)
  vendorFooter:SetJustifyH("LEFT")

  -- Sub-Tab 2: Market Bands
  local bandsPane = CreateFrame("Frame", nil, body)
  bandsPane:SetAllPoints(body)
  local bandCycleBtn = makeButton(bandsPane, 220, 20, "Item: Output")
  bandCycleBtn:SetPoint("TOPLEFT", bandsPane, "TOPLEFT", 8, -6)

  local bandHeader = bandsPane:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  bandHeader:SetPoint("TOPLEFT", bandsPane, "TOPLEFT", 8, -30)
  bandHeader:SetText("Day        Lowest          Median          Highest         Avg Posted      Samples")

  local bandRows = {}
  for w = 1, 7 do
    local fs = bandsPane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", bandsPane, "TOPLEFT", 8, -48 - ((w - 1) * 26))
    fs:SetPoint("TOPRIGHT", bandsPane, "TOPRIGHT", -8, -48 - ((w - 1) * 26))
    fs:SetJustifyH("LEFT")
    bandRows[w] = fs
  end

  -- Sub-Tab 3: Reagents & Conversions
  local reagentsPane = CreateFrame("Frame", nil, body)
  reagentsPane:SetAllPoints(body)
  local reagentHeader = reagentsPane:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  reagentHeader:SetPoint("TOPLEFT", reagentsPane, "TOPLEFT", 8, -6)
  reagentHeader:SetText("Reagent Tree                                 Qty       Owned     Unit Cost      Source")

  local reagentRows = {}
  for i = 1, 7 do
    local row = CreateFrame("Frame", nil, reagentsPane)
    row:SetPoint("TOPLEFT", reagentsPane, "TOPLEFT", 6, -24 - ((i - 1) * 24))
    row:SetPoint("TOPRIGHT", reagentsPane, "TOPRIGHT", -6, -24 - ((i - 1) * 24))
    row:SetHeight(22)
    local nameFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nameFS:SetPoint("LEFT", row, "LEFT", 6, 0)
    nameFS:SetWidth(230)
    nameFS:SetJustifyH("LEFT")

    local qtyFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    qtyFS:SetPoint("LEFT", nameFS, "RIGHT", 4, 0)
    qtyFS:SetWidth(58)
    qtyFS:SetJustifyH("LEFT")

    local ownedFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ownedFS:SetPoint("LEFT", qtyFS, "RIGHT", 4, 0)
    ownedFS:SetWidth(58)
    ownedFS:SetJustifyH("LEFT")

    local costFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    costFS:SetPoint("LEFT", ownedFS, "RIGHT", 4, 0)
    costFS:SetWidth(86)
    costFS:SetJustifyH("LEFT")

    local srcBtn = makeButton(row, 84, 18, "AH")
    srcBtn:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    reagentRows[i] = { frame = row, name = nameFS, qty = qtyFS, owned = ownedFS, cost = costFS, srcBtn = srcBtn }
  end

  local convHint = reagentsPane:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  convHint:SetPoint("BOTTOMLEFT", reagentsPane, "BOTTOMLEFT", 8, 28)
  convHint:SetText("Custom Conversion (OutputID -> SourceID, Ratio):")

  local convOutBox = CreateFrame("EditBox", nil, reagentsPane, "InputBoxTemplate")
  convOutBox:SetSize(64, 18)
  convOutBox:SetPoint("BOTTOMLEFT", reagentsPane, "BOTTOMLEFT", 12, 6)
  convOutBox:SetAutoFocus(false)

  local convSrcBox = CreateFrame("EditBox", nil, reagentsPane, "InputBoxTemplate")
  convSrcBox:SetSize(64, 18)
  convSrcBox:SetPoint("LEFT", convOutBox, "RIGHT", 10, 0)
  convSrcBox:SetAutoFocus(false)

  local convRatioBox = CreateFrame("EditBox", nil, reagentsPane, "InputBoxTemplate")
  convRatioBox:SetSize(38, 18)
  convRatioBox:SetPoint("LEFT", convSrcBox, "RIGHT", 10, 0)
  convRatioBox:SetAutoFocus(false)
  convRatioBox:SetText("1")

  local convAddBtn = makeButton(reagentsPane, 76, 18, "+ Add Conv")
  convAddBtn:SetPoint("LEFT", convRatioBox, "RIGHT", 8, 0)
  convAddBtn:SetScript("OnClick", function()
    local realmDB = localState.lastRealmDB
    if not realmDB or not NS.ProfessionCollector then
      return
    end
    local outID = tonumber(convOutBox:GetText())
    local srcID = tonumber(convSrcBox:GetText())
    local ratio = tonumber(convRatioBox:GetText()) or 1
    if outID and outID > 0 and srcID and srcID > 0 and ratio > 0 then
      NS.ProfessionCollector.SetConversion(realmDB, outID, srcID, ratio, "Item #" .. tostring(math.floor(outID)))
      PlannerTab.TrackItem(realmDB, outID)
      convOutBox:SetText("")
      convSrcBox:SetText("")
      refreshSelf()
    end
  end)

  -- Picker popup (shared for switching tracked or adding available, with search)
  local pickerPopup = CreateFrame("Frame", nil, panel)
  pickerPopup:SetSize(280, 236)
  pickerPopup:SetPoint("TOPLEFT", activeBtn, "BOTTOMLEFT", 0, -2)
  pickerPopup:SetFrameStrata("DIALOG")
  pickerPopup:SetFrameLevel(panel:GetFrameLevel() + 25)
  pickerPopup:Hide()
  local popBg = pickerPopup:CreateTexture(nil, "BACKGROUND")
  popBg:SetAllPoints(pickerPopup)
  if NS.Theme then
    NS.Theme.ApplyColor(popBg, NS.Theme.COLORS.POPUP_BG)
    NS.Theme.ApplyBorder(pickerPopup)
  end

  local pickerSearch = CreateFrame("EditBox", nil, pickerPopup, "InputBoxTemplate")
  pickerSearch:SetSize(260, 20)
  pickerSearch:SetPoint("TOPLEFT", pickerPopup, "TOPLEFT", 12, -6)
  pickerSearch:SetAutoFocus(false)

  local pickerButtons = {}
  for i = 1, 9 do
    local pb = makeButton(pickerPopup, 268, 20, "")
    pb:SetPoint("TOPLEFT", pickerPopup, "TOPLEFT", 6, -30 - ((i - 1) * 22))
    pickerButtons[i] = pb
  end

  local pickerItems = {}
  local pickerSelectFn = nil

  local function renderPickerButtons()
    local q = string.lower(pickerSearch:GetText() or "")
    local shown = 0
    for i = 1, #pickerItems do
      if shown >= #pickerButtons then
        break
      end
      local item = pickerItems[i]
      if q == "" or string.find(string.lower(item.name or ""), q, 1, true) then
        shown = shown + 1
        local pb = pickerButtons[shown]
        pb:SetText(item.name)
        pb:SetScript("OnClick", function()
          pickerPopup:Hide()
          if pickerSelectFn then
            pickerSelectFn(item.itemID)
          end
          refreshSelf()
        end)
        pb:Show()
      end
    end
    for i = shown + 1, #pickerButtons do
      pickerButtons[i]:Hide()
    end
  end

  pickerSearch:SetScript("OnTextChanged", renderPickerButtons)

  local function openPicker(items, onSelect)
    if pickerPopup:IsShown() then
      pickerPopup:Hide()
      return
    end
    pickerItems = items or {}
    pickerSelectFn = onSelect
    pickerSearch:SetText("")
    renderPickerButtons()
    pickerPopup:Show()
  end

  activeBtn:SetScript("OnClick", function()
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
      openPicker(trackedList, function(id)
        PlannerTab.SetActiveItem(realmDB, id)
      end)
    end
  end)

  addBtn:SetScript("OnClick", function()
    local realmDB = localState.lastRealmDB
    if not realmDB or not NS.CraftPlanner then
      return
    end
    if NS.professionCollector and type(NS.professionCollector.ScanTradeSkill) == "function" then
      NS.professionCollector:ScanTradeSkill()
    end
    local avail = NS.CraftPlanner.ListAvailableItems(realmDB)
    if #avail > 0 then
      openPicker(avail, function(id)
        PlannerTab.TrackItem(realmDB, id)
      end)
    else
      noticeText:SetText("No recipes cached yet. Open a Profession window and click [+ Track] again.")
      emptyText:SetText("No recipes cached yet. Open a Profession window and click [+ Track] again.")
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

  local function commitTarget()
    local realmDB = localState.lastRealmDB
    if not realmDB then
      return
    end
    local p = PlannerTab.EnsurePlannerDB(realmDB)
    if p and p.activeItemID then
      local val = tonumber(targetBox:GetText())
      PlannerTab.SetWeeklyTarget(realmDB, p.activeItemID, val)
      refreshSelf()
    end
  end
  targetBox:SetScript("OnEnterPressed", function(self)
    if self.ClearFocus then
      self:ClearFocus()
    end
    commitTarget()
  end)
  targetBox:SetScript("OnEditFocusLost", commitTarget)

  bandCycleBtn:SetScript("OnClick", function()
    local plan = localState.lastPlan
    if not plan or type(plan.itemHistories) ~= "table" then
      return
    end
    local ids = {}
    for id in pairs(plan.itemHistories) do
      ids[#ids + 1] = id
    end
    table.sort(ids)
    if #ids == 0 then
      return
    end
    local nextID = ids[1]
    for i = 1, #ids do
      if ids[i] == localState.bandItemID then
        nextID = ids[(i % #ids) + 1]
        break
      end
    end
    localState.bandItemID = nextID
    refreshSelf()
  end)

  local function Refresh(state)
    pickerPopup:Hide()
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
    activeBtn:SetText(string.format("%s (Own:%d)", plan.outputName, plan.ownedOutput or 0))
    targetBox:SetText(tostring(plan.actualOutputQty))

    kpiCards[1].value:SetText(formatCopper(plan.summary.totalMatCost))
    kpiCards[2].value:SetText(formatCopper(plan.summary.netRevenue))
    kpiCards[3].value:SetText(string.format(
      "%s (%.0f%%)",
      formatCopper(plan.summary.netProfit),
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
        "Crafts: %d x %d = %d units/wk",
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
      for w = 1, 7 do
        local day = plan.schedule[w]
        local row = schedRows[w]
        row.day:SetText(day.lowConfidence and (day.day .. " (*)") or day.day)

        local buyParts = {}
        for i = 1, #day.buys do
          local b = day.buys[i]
          buyParts[#buyParts + 1] = string.format(
            "%s x%d <=%s (Own:%d)",
            b.name,
            b.qty,
            formatCopper(b.maxPrice),
            b.owned or 0
          )
        end
        row.buy:SetText(#buyParts > 0 and table.concat(buyParts, "; ") or "-")

        if day.hold then
          row.sell:SetText("HOLD (weekly floor)")
        elseif day.sell then
          row.sell:SetText(string.format(
            "Sell %d (batch %d) @ %s",
            day.sell.qty,
            day.sell.batchSize,
            formatCopper(day.sell.targetPrice)
          ))
        else
          row.sell:SetText("-")
        end
      end

      local footParts = {}
      for i = 1, #plan.vendorBuys do
        local vb = plan.vendorBuys[i]
        footParts[#footParts + 1] = string.format("Vendor: %s x%d @ %s", vb.name, vb.qty, formatCopper(vb.unitPrice))
      end
      for i = 1, #plan.unscheduledBuys do
        local ub = plan.unscheduledBuys[i]
        footParts[#footParts + 1] = string.format(
          "No history: %s x%d (~%s)",
          ub.name,
          ub.qty,
          formatCopper(ub.unitPrice)
        )
      end
      vendorFooter:SetText(
        #footParts > 0 and table.concat(footParts, " | ") or "All reagents scheduled via weekday AH history."
      )
    elseif localState.subTab == "bands" then
      bandsPane:Show()
      local itemID = localState.bandItemID
      if not itemID or not plan.itemHistories[itemID] then
        itemID = plan.outputItemID
        localState.bandItemID = itemID
      end
      bandCycleBtn:SetText(
        itemID == plan.outputItemID and ("Output: " .. plan.outputName) or ("Reagent #" .. tostring(itemID))
      )
      local hist = plan.itemHistories[itemID]
      for w = 1, 7 do
        local d = hist and hist.weekdays and hist.weekdays[w] or nil
        if d and d.median then
          bandRows[w]:SetText(string.format(
            "%-5s  %-14s  %-14s  %-14s  %-12s  n=%d%s",
            d.day,
            formatCopper(d.lowest),
            formatCopper(d.median),
            formatCopper(d.highest),
            d.avgPosted and tostring(d.avgPosted) or "-",
            d.n,
            d.lowConfidence and " (low)" or ""
          ))
        else
          local dayName = NS.AuctionatorHistory and NS.AuctionatorHistory.WEEKDAYS[w] or tostring(w)
          bandRows[w]:SetText(string.format("%-5s  No weekday data (n=0)", dayName))
        end
      end
    else
      reagentsPane:Show()
      local flat = flattenBOM(plan.bom)
      for i = 1, #reagentRows do
        local row = reagentRows[i]
        local node = flat[i]
        if node then
          local prefix = string.rep("  ", node.depth or 0)
          row.name:SetText(prefix .. node.name)
          row.qty:SetText("x" .. tostring(node.qty))
          row.owned:SetText("Own:" .. tostring(node.owned or 0))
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

if NS.MainFrame and type(NS.MainFrame.RegisterTab) == "function" then
  NS.MainFrame.RegisterTab("planner", PlannerTab.Build)
end
