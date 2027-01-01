local _, NS = ...

local MainFrame = {}
NS.MainFrame = MainFrame

local FRAME_NAME = "GoblinBankMainFrame"
local FRAME_WIDTH = 780
local FRAME_HEIGHT = 504
local PORTRAIT_ICON = "Interface\\AddOns\\GoblinBank\\Media\\GoblinBankIcon"

local TAB_ORDER = {
  { key = "overview", label = "Overview" },
  { key = "ledger", label = "Ledger" },
  { key = "assets", label = "Assets" },
  { key = "planner", label = "Planner" },
  { key = "settings", label = "Settings" },
}

local PERIOD_OPTIONS = {
  { key = "today", label = "Today" },
  { key = "7d", label = "7d" },
  { key = "30d", label = "30d" },
  { key = "60d", label = "60d" },
  { key = "all", label = "All" },
}

local mainFrame = nil
local contentFrame = nil
local periodButton = nil
local periodMenu = nil
local periodMenuButtons = {}
local tabButtons = {}
local tabIndexByKey = {}
local tabBuilders = {}
local tabInstances = {}
local placeholderPanels = {}
local footerMoneyText = nil
local footerScopeText = nil

local uiState = {
  activeTab = "overview",
  period = "7d",
}

local function getDB()
  if NS.moneyCollector and NS.moneyCollector:GetDB() then
    return NS.moneyCollector:GetDB()
  end
  if type(GoblinBankDB) == "table" then
    return GoblinBankDB
  end
  return nil
end

local function getRealmDB()
  if NS.moneyCollector and NS.moneyCollector:GetRealmDB() then
    return NS.moneyCollector:GetRealmDB()
  end
  if NS.assetCollector and NS.assetCollector:GetRealmDB() then
    return NS.assetCollector:GetRealmDB()
  end
  return nil
end

local function ensureExcludedChars(realmDB)
  if type(realmDB) ~= "table" then
    return nil
  end
  if type(realmDB.excludedChars) ~= "table" then
    realmDB.excludedChars = {}
  end
  return realmDB.excludedChars
end

local function computeCharFilter(realmDB)
  if type(realmDB) ~= "table" or type(realmDB.characters) ~= "table" then
    return nil
  end
  local excluded = type(realmDB.excludedChars) == "table" and realmDB.excludedChars or nil
  if not excluded then
    return nil
  end

  local anyExcluded = false
  for name in pairs(realmDB.characters) do
    if excluded[name] == true then
      anyExcluded = true
      break
    end
  end
  if not anyExcluded then
    return nil
  end

  local selected = {}
  for name in pairs(realmDB.characters) do
    if excluded[name] ~= true then
      selected[name] = true
    end
  end
  return selected
end

local function formatScopeLabel(charFilter)
  if charFilter == nil then
    return "All Characters"
  end
  if type(charFilter) == "string" then
    return charFilter
  end
  if type(charFilter) == "table" then
    local count = 0
    local onlyName = nil
    for name, included in pairs(charFilter) do
      if included == true then
        count = count + 1
        onlyName = name
      end
    end
    if count == 0 then
      return "No Characters"
    end
    if count == 1 then
      return onlyName
    end
    return string.format("%d Characters", count)
  end
  return "All Characters"
end

function MainFrame.GetState()
  local realmDB = getRealmDB()
  return {
    db = getDB(),
    realmDB = realmDB,
    charFilter = computeCharFilter(realmDB),
    period = uiState.period,
    activeTab = uiState.activeTab,
    nowTs = type(time) == "function" and time() or 0,
  }
end

local function createPlaceholderPanel(parent, label)
  local panel = CreateFrame("Frame", nil, parent)
  panel:SetAllPoints(parent)

  local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOP", panel, "TOP", 0, -40)
  title:SetText(label)

  local body = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  body:SetPoint("TOP", title, "BOTTOM", 0, -16)
  body:SetWidth(560)
  body:SetJustifyH("CENTER")

  return {
    frame = panel,
    Refresh = function(state)
      if not state.realmDB or not NS.Analytics or not NS.Money then
        body:SetText("Collecting character data...")
        return
      end
      local summary = NS.Analytics.Summarize(state.realmDB, {
        period = state.period,
        char = state.charFilter,
        nowTs = state.nowTs,
      })
      local scopeLabel = formatScopeLabel(state.charFilter)
      local ledgerCount = type(state.realmDB.ledger) == "table" and #state.realmDB.ledger or 0
      body:SetText(string.format(
        "Scope: %s (%s)\n\nLiquid Gold: %s\nSellable Assets: %s\nTotal Net Worth: %s\nLedger Entries: %d",
        scopeLabel,
        state.period,
        NS.Money.FormatColored(summary.liquid),
        NS.Money.FormatColored(summary.assets),
        NS.Money.FormatColored(summary.netWorth),
        ledgerCount
      ))
    end,
  }
end

local function getOrBuildTab(key)
  if tabInstances[key] then
    return tabInstances[key]
  end
  if not contentFrame then
    return nil
  end
  local builder = tabBuilders[key]
  if type(builder) == "function" then
    tabInstances[key] = builder(contentFrame)
    return tabInstances[key]
  end
  if not placeholderPanels[key] then
    local label = key
    for i = 1, #TAB_ORDER do
      if TAB_ORDER[i].key == key then
        label = TAB_ORDER[i].label
        break
      end
    end
    placeholderPanels[key] = createPlaceholderPanel(contentFrame, label)
  end
  return placeholderPanels[key]
end

local function getPeriodLabel(periodKey)
  for i = 1, #PERIOD_OPTIONS do
    if PERIOD_OPTIONS[i].key == periodKey then
      return PERIOD_OPTIONS[i].label
    end
  end
  return tostring(periodKey or "7d")
end

local function hidePeriodMenu()
  if periodMenu then
    periodMenu:Hide()
  end
end

local function updatePeriodButtonText()
  if not periodButton then
    return
  end
  periodButton:SetText(getPeriodLabel(uiState.period))
end

local function refreshPeriodMenuLabels()
  for i = 1, #PERIOD_OPTIONS do
    local btn = periodMenuButtons[i]
    if btn and btn._label then
      local opt = PERIOD_OPTIONS[i]
      local prefix = uiState.period == opt.key and "* " or "  "
      btn._label:SetText(prefix .. opt.label)
      if NS.Theme and NS.Theme.ApplyTextColor then
        NS.Theme.ApplyTextColor(
          btn._label,
          uiState.period == opt.key and NS.Theme.COLORS.ACCENT_GOLD or NS.Theme.COLORS.TEXT_NORMAL
        )
      end
    end
  end
end

local function togglePeriodMenu()
  if not periodMenu then
    return
  end
  if periodMenu:IsShown() then
    periodMenu:Hide()
    return
  end
  refreshPeriodMenuLabels()
  periodMenu:Show()
end

local function updateButtonHighlights()
  local activeIdx = tabIndexByKey[uiState.activeTab]
  if mainFrame and activeIdx and type(PanelTemplates_SetTab) == "function" then
    pcall(PanelTemplates_SetTab, mainFrame, activeIdx)
  end
  for key, btn in pairs(tabButtons) do
    if key == uiState.activeTab then
      btn:Disable()
    else
      btn:Enable()
    end
  end
end

local function updateFooterBar(state)
  if footerScopeText then
    footerScopeText:SetText("Scope: " .. formatScopeLabel(state.charFilter))
  end
  if not footerMoneyText then
    return
  end
  local liquid = 0
  if state.realmDB and NS.Analytics and NS.Analytics.Summarize then
    local summary = NS.Analytics.Summarize(state.realmDB, {
      period = state.period,
      char = state.charFilter,
      nowTs = state.nowTs,
    })
    liquid = summary and summary.liquid or 0
  end
  if NS.Money and NS.Money.FormatColored then
    footerMoneyText:SetText(NS.Money.FormatColored(liquid))
  else
    footerMoneyText:SetText(tostring(liquid) .. "c")
  end
end

function MainFrame.Refresh()
  if not mainFrame then
    return
  end

  local state = MainFrame.GetState()
  updateButtonHighlights()
  updatePeriodButtonText()
  updateFooterBar(state)

  for key, inst in pairs(tabInstances) do
    if inst and inst.frame then
      if key == uiState.activeTab then
        inst.frame:Show()
      else
        inst.frame:Hide()
      end
    end
  end
  for key, inst in pairs(placeholderPanels) do
    if inst and inst.frame then
      if key == uiState.activeTab and not tabInstances[key] then
        inst.frame:Show()
      else
        inst.frame:Hide()
      end
    end
  end

  local active = getOrBuildTab(uiState.activeTab)
  if active then
    if active.frame then
      active.frame:Show()
    end
    if type(active.Refresh) == "function" then
      active.Refresh(state)
    end
  end
end

function MainFrame.SelectTab(key)
  hidePeriodMenu()
  uiState.activeTab = key
  MainFrame.Refresh()
end

function MainFrame.SetPeriod(period)
  hidePeriodMenu()
  uiState.period = period
  MainFrame.Refresh()
end

function MainFrame.IsCharacterIncluded(charName)
  if type(charName) ~= "string" or charName == "" then
    return false
  end
  local realmDB = getRealmDB()
  if not realmDB or type(realmDB.excludedChars) ~= "table" then
    return true
  end
  return realmDB.excludedChars[charName] ~= true
end

function MainFrame.IncludeCharacter(charName)
  local realmDB = getRealmDB()
  local excluded = ensureExcludedChars(realmDB)
  if excluded and type(charName) == "string" and charName ~= "" then
    excluded[charName] = nil
  end
  MainFrame.Refresh()
end

function MainFrame.ExcludeCharacter(charName)
  local realmDB = getRealmDB()
  local excluded = ensureExcludedChars(realmDB)
  if excluded and type(charName) == "string" and charName ~= "" then
    excluded[charName] = true
  end
  MainFrame.Refresh()
end

function MainFrame.SelectAllCharacters()
  local realmDB = getRealmDB()
  local excluded = ensureExcludedChars(realmDB)
  if excluded then
    for k in pairs(excluded) do
      excluded[k] = nil
    end
  end
  MainFrame.Refresh()
end

function MainFrame.ClearCharacterSelection()
  local realmDB = getRealmDB()
  local excluded = ensureExcludedChars(realmDB)
  if excluded and type(realmDB.characters) == "table" then
    for name in pairs(realmDB.characters) do
      excluded[name] = true
    end
  end
  MainFrame.Refresh()
end

function MainFrame.SetCharFilter(charName)
  if charName == nil then
    MainFrame.SelectAllCharacters()
    return
  end
  local realmDB = getRealmDB()
  local excluded = ensureExcludedChars(realmDB)
  if excluded and type(realmDB.characters) == "table" then
    for name in pairs(realmDB.characters) do
      if name == charName then
        excluded[name] = nil
      else
        excluded[name] = true
      end
    end
  end
  MainFrame.Refresh()
end

function MainFrame.RegisterTab(key, builderFn)
  if type(key) ~= "string" or type(builderFn) ~= "function" then
    error("RegisterTab requires key string and builder function", 2)
  end
  tabBuilders[key] = builderFn
  if placeholderPanels[key] and placeholderPanels[key].frame then
    placeholderPanels[key].frame:Hide()
    placeholderPanels[key] = nil
  end
  if tabInstances[key] and tabInstances[key].frame then
    tabInstances[key].frame:Hide()
  end
  tabInstances[key] = nil
  if mainFrame and mainFrame:IsShown() and uiState.activeTab == key then
    MainFrame.Refresh()
  end
end

local function setFrameTitle(frame, titleText)
  if frame.SetTitle then
    frame:SetTitle(titleText)
    return
  end
  if frame.TitleContainer and frame.TitleContainer.TitleText then
    frame.TitleContainer.TitleText:SetText(titleText)
    return
  end
  if frame.TitleText then
    frame.TitleText:SetText(titleText)
    return
  end
  local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  if frame.TitleBg then
    title:SetPoint("CENTER", frame.TitleBg, "CENTER", 0, 0)
  else
    title:SetPoint("TOP", frame, "TOP", 0, -6)
  end
  title:SetText(titleText)
end

local function configurePortrait(frame)
  if type(frame.SetPortraitToAsset) == "function" then
    pcall(frame.SetPortraitToAsset, frame, PORTRAIT_ICON)
    return
  end
  if frame.PortraitContainer and frame.PortraitContainer.portrait then
    frame.PortraitContainer.portrait:SetTexture(PORTRAIT_ICON)
    return
  end
  if frame.portrait and type(frame.portrait.SetTexture) == "function" then
    frame.portrait:SetTexture(PORTRAIT_ICON)
    return
  end
  local titleIcon = frame:CreateTexture(nil, "OVERLAY")
  titleIcon:SetSize(44, 44)
  titleIcon:SetPoint("TOPLEFT", frame, "TOPLEFT", -4, 6)
  titleIcon:SetTexture(PORTRAIT_ICON)
  if NS.Theme and NS.Theme.ApplyIconTexCoord then
    NS.Theme.ApplyIconTexCoord(titleIcon)
  end
end

local function createBottomTabButton(frame, index, label)
  local tabName = FRAME_NAME .. "Tab" .. tostring(index)
  local ok, btn = pcall(CreateFrame, "Button", tabName, frame, "PanelTabButtonTemplate")
  if not ok or not btn then
    ok, btn = pcall(CreateFrame, "Button", tabName, frame, "CharacterFrameTabButtonTemplate")
  end
  local isNative = ok and btn ~= nil
  if not isNative then
    if NS.Theme and NS.Theme.CreateFlatButton then
      btn = NS.Theme.CreateFlatButton(frame, 108, 26, label)
    else
      btn = CreateFrame("Button", tabName, frame, "UIPanelButtonTemplate")
      btn:SetSize(108, 26)
    end
  end
  btn:SetID(index)
  btn:SetText(label)
  if not btn.GetWidth or btn:GetWidth() == 0 then
    btn:SetSize(108, 30)
  end
  return btn, isNative
end

local function buildMainFrame()
  if mainFrame or type(CreateFrame) ~= "function" or not UIParent then
    return mainFrame
  end

  local ok, frame = pcall(CreateFrame, "Frame", FRAME_NAME, UIParent, "PortraitFrameTemplate")
  if not ok or not frame then
    frame = CreateFrame("Frame", FRAME_NAME, UIParent, "BasicFrameTemplate")
  end
  frame:SetSize(FRAME_WIDTH, FRAME_HEIGHT)
  frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetClampedToScreen(true)
  frame:SetFrameStrata("HIGH")
  frame:SetScript("OnDragStart", function(self)
    hidePeriodMenu()
    self:StartMoving()
  end)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
  end)
  frame:SetScript("OnHide", function(self)
    hidePeriodMenu()
    self:StopMovingOrSizing()
  end)
  frame:Hide()

  setFrameTitle(frame, "GoblinBank")
  configurePortrait(frame)

  if NS.Theme then
    local titleFs = (frame.TitleContainer and frame.TitleContainer.TitleText) or frame.TitleText
    if titleFs and NS.Theme.ApplyTextColor then
      NS.Theme.ApplyTextColor(titleFs, NS.Theme.COLORS.ACCENT_GOLD)
    end
  end

  if type(UISpecialFrames) == "table" and type(tinsert) == "function" then
    tinsert(UISpecialFrames, FRAME_NAME)
  end

  -- Top utility strip: Period filter dropdown (right), leaving space for Portrait (left).
  local periodLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  periodLabel:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -132, -35)
  periodLabel:SetText("Period:")
  if NS.Theme and NS.Theme.ApplyTextColor then
    NS.Theme.ApplyTextColor(periodLabel, NS.Theme.COLORS.TEXT_MUTED)
  end

  local menuWidth = 114
  local pBtn
  if NS.Theme and NS.Theme.CreateFilterButton then
    pBtn = NS.Theme.CreateFilterButton(frame, menuWidth, 22, "")
  elseif NS.Theme and NS.Theme.CreateFlatButton then
    pBtn = NS.Theme.CreateFlatButton(frame, menuWidth, 22, "")
  else
    pBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    pBtn:SetSize(menuWidth, 22)
  end
  pBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -30)
  pBtn:SetScript("OnClick", togglePeriodMenu)
  periodButton = pBtn

  -- Dark translucent tooltip-style period popup menu (matches AH Filter popup).
  local rowHeight = 20
  local btnWidth = menuWidth - 12
  local menu = CreateFrame("Frame", nil, frame, "InsetFrameTemplate")
  menu:SetSize(menuWidth, (#PERIOD_OPTIONS * rowHeight) + 26)
  menu:SetPoint("TOPRIGHT", pBtn, "BOTTOMRIGHT", 0, -2)
  menu:SetFrameStrata("DIALOG")
  menu:SetFrameLevel(frame:GetFrameLevel() + 20)
  menu:EnableMouse(true)
  menu:Hide()
  if NS.Theme and NS.Theme.StylePopupFrame then
    NS.Theme.StylePopupFrame(menu)
  else
    local menuBg = menu:CreateTexture(nil, "BACKGROUND")
    menuBg:SetAllPoints(menu)
    menuBg:SetColorTexture(0.05, 0.05, 0.05, 0.96)
  end

  local menuHeader = menu:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  menuHeader:SetPoint("TOPLEFT", menu, "TOPLEFT", 8, -6)
  menuHeader:SetText("Time Window")
  if NS.Theme and NS.Theme.ApplyTextColor then
    NS.Theme.ApplyTextColor(menuHeader, NS.Theme.COLORS.ACCENT_GOLD)
  end

  periodMenuButtons = {}
  for i = 1, #PERIOD_OPTIONS do
    local opt = PERIOD_OPTIONS[i]
    local itemBtn = CreateFrame("Button", nil, menu)
    itemBtn:SetSize(btnWidth, rowHeight)
    itemBtn:SetPoint("TOPLEFT", menu, "TOPLEFT", 6, -20 - ((i - 1) * rowHeight))
    itemBtn:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    local fs = itemBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", itemBtn, "LEFT", 6, 0)
    fs:SetWidth(btnWidth - 12)
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then
      fs:SetWordWrap(false)
    end
    itemBtn._label = fs
    itemBtn:SetScript("OnClick", function()
      MainFrame.SetPeriod(opt.key)
    end)
    periodMenuButtons[i] = itemBtn
  end
  periodMenu = menu

  -- Recessed dark charcoal main content inset.
  local inset = CreateFrame("Frame", nil, frame, "InsetFrameTemplate")
  inset:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -58)
  inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 28)
  local insetBg = inset:CreateTexture(nil, "BACKGROUND")
  insetBg:SetAllPoints(inset)
  if NS.Theme and NS.Theme.ApplyColor then
    NS.Theme.ApplyColor(insetBg, NS.Theme.COLORS.WINDOW_BG)
  else
    insetBg:SetColorTexture(0.082, 0.082, 0.086, 0.95)
  end

  local content = CreateFrame("Frame", nil, inset)
  content:SetPoint("TOPLEFT", inset, "TOPLEFT", 6, -6)
  content:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -6, 6)
  contentFrame = content

  -- Bottom-left recessed money display strip (matches AH footer gold box).
  local moneyBox = CreateFrame("Frame", nil, frame)
  moneyBox:SetSize(196, 19)
  moneyBox:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 10, 5)
  local moneyBg = moneyBox:CreateTexture(nil, "BACKGROUND")
  moneyBg:SetAllPoints(moneyBox)
  if NS.Theme and NS.Theme.ApplyColor then
    NS.Theme.ApplyColor(moneyBg, NS.Theme.COLORS.FOOTER_BG)
    NS.Theme.ApplyBorder(moneyBox, NS.Theme.COLORS.BORDER_SUBTLE)
  else
    moneyBg:SetColorTexture(0.05, 0.05, 0.05, 0.95)
  end

  local mText = moneyBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  mText:SetPoint("RIGHT", moneyBox, "RIGHT", -8, 0)
  mText:SetPoint("LEFT", moneyBox, "LEFT", 8, 0)
  mText:SetJustifyH("RIGHT")
  footerMoneyText = mText

  local sText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  sText:SetPoint("LEFT", moneyBox, "RIGHT", 12, 0)
  sText:SetJustifyH("LEFT")
  if NS.Theme and NS.Theme.ApplyTextColor then
    NS.Theme.ApplyTextColor(sText, NS.Theme.COLORS.TEXT_MUTED)
  end
  footerScopeText = sText

  -- Bottom-docked native Blizzard panel tabs hanging below frame bottom border.
  local prevTabBtn = nil
  for i = 1, #TAB_ORDER do
    local tab = TAB_ORDER[i]
    local tBtn, isNative = createBottomTabButton(frame, i, tab.label)
    if prevTabBtn then
      tBtn:SetPoint("LEFT", prevTabBtn, "RIGHT", isNative and -6 or 4, 0)
    else
      tBtn:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 14, 2)
    end
    tBtn:SetScript("OnClick", function()
      MainFrame.SelectTab(tab.key)
    end)
    tabButtons[tab.key] = tBtn
    tabIndexByKey[tab.key] = i
    prevTabBtn = tBtn
  end

  if type(PanelTemplates_SetNumTabs) == "function" then
    pcall(PanelTemplates_SetNumTabs, frame, #TAB_ORDER)
  end

  frame:SetScript("OnShow", function()
    MainFrame.Refresh()
  end)

  mainFrame = frame
  return frame
end

function MainFrame.Show()
  local frame = buildMainFrame()
  if frame then
    frame:Show()
  end
end

function MainFrame.Hide()
  if mainFrame then
    mainFrame:Hide()
  end
end

function MainFrame.Toggle()
  local frame = buildMainFrame()
  if not frame then
    return
  end
  if frame:IsShown() then
    frame:Hide()
  else
    frame:Show()
  end
end

if type(CreateFrame) == "function" and type(SlashCmdList) == "table" then
  SLASH_GOBLINBANK1 = "/gbank"
  SLASH_GOBLINBANK2 = "/goblinbank"
  SlashCmdList["GOBLINBANK"] = function(msg)
    if type(msg) == "string" and string.lower(msg) == "debug" then
      local pc = NS.professionCollector
      local rdb = getRealmDB()
      local scanned = pc and pc:ScanTradeSkill() or -1
      local avail = (rdb and NS.CraftPlanner) and #NS.CraftPlanner.ListAvailableItems(rdb) or -1
      if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage(string.format(
          "GoblinBank debug: pc=%s rdb=%s scanned=%d avail=%d PF=%s TSF=%s",
          tostring(pc ~= nil),
          tostring(rdb ~= nil),
          scanned,
          avail,
          tostring(ProfessionsFrame ~= nil),
          tostring(TradeSkillFrame ~= nil)
        ))
      end
      return
    end
    MainFrame.Toggle()
  end
end

if NS.bus then
  NS.bus:On("LEDGER_UPDATED", function()
    if mainFrame and mainFrame:IsShown() then
      MainFrame.Refresh()
    end
  end)
  NS.bus:On("ASSETS_UPDATED", function()
    if mainFrame and mainFrame:IsShown() then
      MainFrame.Refresh()
    end
  end)
  NS.bus:On("RECIPES_UPDATED", function()
    if mainFrame and mainFrame:IsShown() then
      MainFrame.Refresh()
    end
  end)
end
