local _, NS = ...

local SettingsTab = {}
NS.SettingsTab = SettingsTab

local RETENTION_OPTIONS = {
  { days = 30, label = "30d" },
  { days = 90, label = "90d" },
  { days = 180, label = "180d" },
  { days = 365, label = "365d" },
  { days = 0, label = "Unlimited" },
}

local DEFAULT_RETENTION = NS.DEFAULT_SETTINGS and NS.DEFAULT_SETTINGS.retentionDays or 90
local RESET_POPUP_KEY = "GOBLINBANK_RESET_REALM"

local activeState = nil
local activeStatusLabel = nil

local function wipeTable(tbl)
  if type(wipe) == "function" then
    wipe(tbl)
    return
  end
  for k in pairs(tbl) do
    tbl[k] = nil
  end
end

local function performRealmReset()
  local st = (NS.MainFrame and NS.MainFrame.GetState and NS.MainFrame.GetState()) or activeState or {}
  local realmDB = st.realmDB or (activeState and activeState.realmDB) or nil
  if type(realmDB) ~= "table" then
    if activeStatusLabel then
      activeStatusLabel:SetText("No realm data available to reset.")
    end
    return
  end

  if type(realmDB.ledger) == "table" then
    wipeTable(realmDB.ledger)
  else
    realmDB.ledger = {}
  end
  if type(realmDB.dailyRollups) == "table" then
    wipeTable(realmDB.dailyRollups)
  else
    realmDB.dailyRollups = {}
  end
  if type(realmDB.characters) == "table" then
    wipeTable(realmDB.characters)
  else
    realmDB.characters = {}
  end
  realmDB.nextId = 0

  local nowTs = st.nowTs or (type(time) == "function" and time() or 0)
  local charName = (NS.moneyCollector and NS.moneyCollector.GetCharName and NS.moneyCollector:GetCharName())
    or (type(UnitName) == "function" and UnitName("player") or nil)

  if type(charName) == "string" and charName ~= "" and NS.Storage and NS.Storage.EnsureCharacter then
    local classToken = nil
    if type(UnitClass) == "function" then
      local _, token = UnitClass("player")
      classToken = token
    end
    local charDB = NS.Storage.EnsureCharacter(realmDB, charName, classToken, nowTs)
    charDB.money = type(GetMoney) == "function" and GetMoney() or 0
  end

  if NS.Rollup and NS.Rollup.SnapshotDay then
    NS.Rollup.SnapshotDay(realmDB, nowTs)
  end

  if activeStatusLabel then
    activeStatusLabel:SetText("Realm data has been reset.")
  end

  if NS.MainFrame and NS.MainFrame.Refresh then
    NS.MainFrame.Refresh()
  end
end

if type(StaticPopupDialogs) == "table" then
  StaticPopupDialogs[RESET_POPUP_KEY] = {
    text = "Reset all GoblinBank ledger history, daily rollups, and alt snapshots for this realm?",
    button1 = "Reset",
    button2 = "Cancel",
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
    OnAccept = performRealmReset,
  }
end

function SettingsTab.Build(parent)
  local panel = CreateFrame("Frame", nil, parent)
  panel:SetAllPoints(parent)

  -- Section 1: Retention & Pruning
  local retentionBox = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
  retentionBox:SetSize(668, 120)
  retentionBox:SetPoint("TOPLEFT", panel, "TOPLEFT", 2, -4)
  local retentionBg = retentionBox:CreateTexture(nil, "BACKGROUND")
  retentionBg:SetAllPoints(retentionBox)
  retentionBg:SetColorTexture(0.07, 0.07, 0.1, 0.72)

  local retentionTitle = retentionBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  retentionTitle:SetPoint("TOPLEFT", retentionBox, "TOPLEFT", 12, -10)
  retentionTitle:SetText("Ledger History Retention")

  local retentionDesc = retentionBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  retentionDesc:SetPoint("TOPLEFT", retentionTitle, "BOTTOMLEFT", 0, -4)
  retentionDesc:SetText("Entries older than the retention window are folded into permanent daily rollups.")

  local retentionButtons = {}
  local prevRetBtn = nil
  for i = 1, #RETENTION_OPTIONS do
    local opt = RETENTION_OPTIONS[i]
    local btn = CreateFrame("Button", nil, retentionBox, "UIPanelButtonTemplate")
    btn:SetSize(opt.days == 0 and 86 or 62, 24)
    btn:SetText(opt.label)
    if prevRetBtn then
      btn:SetPoint("LEFT", prevRetBtn, "RIGHT", 6, 0)
    else
      btn:SetPoint("TOPLEFT", retentionDesc, "BOTTOMLEFT", 0, -10)
    end
    retentionButtons[opt.days] = btn
    prevRetBtn = btn
  end

  local pruneBtn = CreateFrame("Button", nil, retentionBox, "UIPanelButtonTemplate")
  pruneBtn:SetSize(110, 24)
  pruneBtn:SetPoint("TOPLEFT", retentionButtons[30], "BOTTOMLEFT", 0, -10)
  pruneBtn:SetText("Prune Now")

  -- Section 2: Interface Options
  local uiBox = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
  uiBox:SetSize(668, 76)
  uiBox:SetPoint("TOPLEFT", retentionBox, "BOTTOMLEFT", 0, -10)
  local uiBg = uiBox:CreateTexture(nil, "BACKGROUND")
  uiBg:SetAllPoints(uiBox)
  uiBg:SetColorTexture(0.07, 0.07, 0.1, 0.72)

  local uiTitle = uiBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  uiTitle:SetPoint("TOPLEFT", uiBox, "TOPLEFT", 12, -10)
  uiTitle:SetText("Interface Options")

  local minimapCheck = CreateFrame("CheckButton", "GoblinBankSettingsMinimapCheck", uiBox, "UICheckButtonTemplate")
  minimapCheck:SetPoint("TOPLEFT", uiTitle, "BOTTOMLEFT", -2, -6)
  local checkText = minimapCheck.Text or minimapCheck.text
  if checkText then
    checkText:SetText("Show Minimap Button")
  end

  -- Section 3: Maintenance / Reset
  local dangerBox = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
  dangerBox:SetSize(668, 96)
  dangerBox:SetPoint("TOPLEFT", uiBox, "BOTTOMLEFT", 0, -10)
  local dangerBg = dangerBox:CreateTexture(nil, "BACKGROUND")
  dangerBg:SetAllPoints(dangerBox)
  dangerBg:SetColorTexture(0.1, 0.06, 0.06, 0.72)

  local dangerTitle = dangerBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  dangerTitle:SetPoint("TOPLEFT", dangerBox, "TOPLEFT", 12, -10)
  dangerTitle:SetText("Realm Data Management")

  local dangerDesc = dangerBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  dangerDesc:SetPoint("TOPLEFT", dangerTitle, "BOTTOMLEFT", 0, -4)
  dangerDesc:SetText("Clears all ledger transactions, daily rollups, and alt asset snapshots on this realm.")

  local resetBtn = CreateFrame("Button", nil, dangerBox, "UIPanelButtonTemplate")
  resetBtn:SetSize(150, 24)
  resetBtn:SetPoint("TOPLEFT", dangerDesc, "BOTTOMLEFT", 0, -10)
  resetBtn:SetText("Reset Realm Data")

  local statusLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  statusLabel:SetPoint("TOPLEFT", dangerBox, "BOTTOMLEFT", 8, -12)
  statusLabel:SetWidth(650)
  statusLabel:SetJustifyH("LEFT")
  statusLabel:SetText("")
  activeStatusLabel = statusLabel

  local currentState = nil

  local function getActiveRetention()
    if currentState and currentState.db and type(currentState.db.settings) == "table" then
      local val = currentState.db.settings.retentionDays
      if type(val) == "number" then
        return val
      end
    end
    return DEFAULT_RETENTION
  end

  local function updateRetentionButtons()
    local selectedDays = getActiveRetention()
    for days, btn in pairs(retentionButtons) do
      if days == selectedDays then
        btn:Disable()
      else
        btn:Enable()
      end
    end
  end

  for days, btn in pairs(retentionButtons) do
    btn:SetScript("OnClick", function()
      if currentState and currentState.db and type(currentState.db.settings) == "table" then
        currentState.db.settings.retentionDays = days
        statusLabel:SetText(days == 0
          and "Retention window set to Unlimited."
          or string.format("Retention window set to %d days.", days))
      else
        statusLabel:SetText("Database unavailable; retention setting not saved.")
      end
      updateRetentionButtons()
    end)
  end

  minimapCheck:SetScript("OnClick", function(self)
    local raw = self:GetChecked()
    local checked = (raw == true or raw == 1)
    self:SetChecked(checked)
    if NS.MinimapButton and NS.MinimapButton.SetVisible then
      NS.MinimapButton.SetVisible(checked)
    elseif currentState and currentState.db and type(currentState.db.settings) == "table" then
      currentState.db.settings.showMinimap = checked
    end
  end)

  pruneBtn:SetScript("OnClick", function()
    if not currentState or not currentState.realmDB or not NS.Rollup then
      statusLabel:SetText("No realm data available to prune.")
      return
    end
    local nowTs = currentState.nowTs or (type(time) == "function" and time() or 0)
    local days = getActiveRetention()
    local pruned = NS.Rollup.Prune(currentState.realmDB, days, nowTs)
    NS.Rollup.SnapshotDay(currentState.realmDB, nowTs)
    statusLabel:SetText(string.format("Pruned %d ledger entries.", pruned))
    if NS.MainFrame and NS.MainFrame.Refresh then
      NS.MainFrame.Refresh()
    end
  end)

  resetBtn:SetScript("OnClick", function()
    if not currentState or not currentState.realmDB then
      statusLabel:SetText("No realm data available to reset.")
      return
    end
    if type(StaticPopup_Show) == "function" then
      StaticPopup_Show(RESET_POPUP_KEY)
    end
  end)

  local function refresh(state)
    local st = type(state) == "table" and state or {}
    local nowTs = st.nowTs or (type(time) == "function" and time() or 0)
    currentState = {
      db = st.db,
      realmDB = st.realmDB,
      nowTs = nowTs,
    }
    activeState = currentState

    updateRetentionButtons()

    local showMinimap = true
    if st.db and type(st.db.settings) == "table" and st.db.settings.showMinimap == false then
      showMinimap = false
    end
    minimapCheck:SetChecked(showMinimap)
  end

  return {
    frame = panel,
    Refresh = refresh,
  }
end

if NS.MainFrame and NS.MainFrame.RegisterTab then
  NS.MainFrame.RegisterTab("settings", SettingsTab.Build)
end
