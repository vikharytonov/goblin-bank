local _, NS = ...

local MainFrame = {}
NS.MainFrame = MainFrame

local FRAME_NAME = "GoblinBankMainFrame"
local FRAME_WIDTH = 700
local FRAME_HEIGHT = 480

local TAB_ORDER = {
  { key = "overview", label = "Overview" },
  { key = "ledger", label = "Ledger" },
  { key = "assets", label = "Assets" },
  { key = "settings", label = "Settings" },
}

local PERIOD_OPTIONS = {
  { key = "today", label = "Today" },
  { key = "7d", label = "7d" },
  { key = "30d", label = "30d" },
  { key = "all", label = "All" },
}

local mainFrame = nil
local contentFrame = nil
local charButton = nil
local charMenu = nil
local charMenuButtons = {}
local tabButtons = {}
local periodButtons = {}
local tabBuilders = {}
local tabInstances = {}
local placeholderPanels = {}

local uiState = {
  activeTab = "overview",
  charFilter = nil,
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

function MainFrame.GetState()
  return {
    db = getDB(),
    realmDB = getRealmDB(),
    charFilter = uiState.charFilter,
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
  body:SetWidth(520)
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
      local scopeLabel = state.charFilter or "All Characters"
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

local function hideCharMenu()
  if charMenu then
    charMenu:Hide()
  end
end

local function updateCharButtonText()
  if not charButton then
    return
  end
  local label = uiState.charFilter or "All Characters"
  charButton:SetText(label .. " v")
end

local function buildCharMenuOptions()
  local options = {
    { label = "All Characters", value = nil },
  }
  local realmDB = getRealmDB()
  if realmDB and type(realmDB.characters) == "table" then
    local names = {}
    for name in pairs(realmDB.characters) do
      names[#names + 1] = name
    end
    table.sort(names)
    for i = 1, #names do
      options[#options + 1] = { label = names[i], value = names[i] }
    end
  end
  return options
end

local function toggleCharMenu()
  if not charMenu or not charButton then
    return
  end
  if charMenu:IsShown() then
    charMenu:Hide()
    return
  end

  local options = buildCharMenuOptions()
  local rowHeight = 20
  charMenu:SetSize(164, (#options * rowHeight) + 12)

  for i = 1, #options do
    local opt = options[i]
    local btn = charMenuButtons[i]
    if not btn then
      btn = CreateFrame("Button", nil, charMenu)
      btn:SetSize(152, rowHeight)
      btn:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
      local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      fs:SetPoint("LEFT", btn, "LEFT", 6, 0)
      fs:SetJustifyH("LEFT")
      btn._label = fs
      charMenuButtons[i] = btn
    end
    btn:ClearAllPoints()
    btn:SetPoint("TOPLEFT", charMenu, "TOPLEFT", 6, -6 - ((i - 1) * rowHeight))
    local prefix = uiState.charFilter == opt.value and "* " or "  "
    btn._label:SetText(prefix .. opt.label)
    btn:SetScript("OnClick", function()
      hideCharMenu()
      MainFrame.SetCharFilter(opt.value)
    end)
    btn:Show()
  end

  for i = #options + 1, #charMenuButtons do
    charMenuButtons[i]:Hide()
  end

  charMenu:Show()
end

local function updateButtonHighlights()
  for key, btn in pairs(tabButtons) do
    if key == uiState.activeTab then
      btn:Disable()
    else
      btn:Enable()
    end
  end
  for key, btn in pairs(periodButtons) do
    if key == uiState.period then
      btn:Disable()
    else
      btn:Enable()
    end
  end
end

function MainFrame.Refresh()
  if not mainFrame then
    return
  end

  -- Clear stale character filter if realm data was reset.
  local realmDB = getRealmDB()
  if uiState.charFilter ~= nil then
    if not realmDB or type(realmDB.characters) ~= "table" or not realmDB.characters[uiState.charFilter] then
      uiState.charFilter = nil
    end
  end

  updateButtonHighlights()
  updateCharButtonText()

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
      active.Refresh(MainFrame.GetState())
    end
  end
end

function MainFrame.SelectTab(key)
  hideCharMenu()
  uiState.activeTab = key
  MainFrame.Refresh()
end

function MainFrame.SetPeriod(period)
  hideCharMenu()
  uiState.period = period
  MainFrame.Refresh()
end

function MainFrame.SetCharFilter(charName)
  uiState.charFilter = charName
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
  if frame.TitleContainer and frame.TitleContainer.TitleText then
    frame.TitleContainer.TitleText:SetText(titleText)
    return
  end
  if frame.TitleText then
    frame.TitleText:SetText(titleText)
    return
  end
  local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  if frame.TitleBg then
    title:SetPoint("CENTER", frame.TitleBg, "CENTER", 0, 0)
  else
    title:SetPoint("TOP", frame, "TOP", 0, -6)
  end
  title:SetText(titleText)
end

local function buildMainFrame()
  if mainFrame or type(CreateFrame) ~= "function" or not UIParent then
    return mainFrame
  end

  local frame = CreateFrame("Frame", FRAME_NAME, UIParent, "BasicFrameTemplate")
  frame:SetSize(FRAME_WIDTH, FRAME_HEIGHT)
  frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetClampedToScreen(true)
  frame:SetFrameStrata("HIGH")
  frame:SetScript("OnDragStart", function(self)
    hideCharMenu()
    self:StartMoving()
  end)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
  end)
  frame:SetScript("OnHide", function(self)
    hideCharMenu()
    self:StopMovingOrSizing()
  end)
  frame:Hide()

  setFrameTitle(frame, "GoblinBank")

  if type(UISpecialFrames) == "table" and type(tinsert) == "function" then
    tinsert(UISpecialFrames, FRAME_NAME)
  end

  -- Zero-taint native character filter selector + popup menu (avoids UIDropDownMenu global taint).
  local cBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  cBtn:SetSize(164, 22)
  cBtn:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -30)
  cBtn:SetScript("OnClick", toggleCharMenu)
  charButton = cBtn

  local menu = CreateFrame("Frame", nil, frame, "InsetFrameTemplate")
  menu:SetPoint("TOPLEFT", cBtn, "BOTTOMLEFT", 0, -2)
  menu:SetFrameStrata("DIALOG")
  menu:SetFrameLevel(frame:GetFrameLevel() + 20)
  menu:EnableMouse(true)
  menu:Hide()
  local menuBg = menu:CreateTexture(nil, "BACKGROUND")
  menuBg:SetAllPoints(menu)
  menuBg:SetColorTexture(0.08, 0.08, 0.1, 0.96)
  charMenu = menu

  -- Period selector buttons (right)
  local prevPeriodBtn = nil
  for i = #PERIOD_OPTIONS, 1, -1 do
    local opt = PERIOD_OPTIONS[i]
    local pBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    pBtn:SetSize(56, 22)
    pBtn:SetText(opt.label)
    if prevPeriodBtn then
      pBtn:SetPoint("RIGHT", prevPeriodBtn, "LEFT", -4, 0)
    else
      pBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -30)
    end
    pBtn:SetScript("OnClick", function()
      MainFrame.SetPeriod(opt.key)
    end)
    periodButtons[opt.key] = pBtn
    prevPeriodBtn = pBtn
  end

  -- Tab bar below top filters
  local prevTabBtn = nil
  for i = 1, #TAB_ORDER do
    local tab = TAB_ORDER[i]
    local tBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    tBtn:SetSize(96, 24)
    tBtn:SetText(tab.label)
    if prevTabBtn then
      tBtn:SetPoint("LEFT", prevTabBtn, "RIGHT", 6, 0)
    else
      tBtn:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -58)
    end
    tBtn:SetScript("OnClick", function()
      MainFrame.SelectTab(tab.key)
    end)
    tabButtons[tab.key] = tBtn
    prevTabBtn = tBtn
  end

  -- Sunken inset below header controls so tabs/filters never overlap the inset border.
  local inset = CreateFrame("Frame", nil, frame, "InsetFrameTemplate")
  inset:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -88)
  inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 8)

  local content = CreateFrame("Frame", nil, inset)
  content:SetPoint("TOPLEFT", inset, "TOPLEFT", 6, -6)
  content:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -6, 6)
  contentFrame = content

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
  SlashCmdList["GOBLINBANK"] = function()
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
end
