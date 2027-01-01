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
local CHAR_COLS = 3
local CHAR_VISIBLE_ROWS = 3
local CHAR_ROW_HEIGHT = 22
local CHAR_COL_WIDTH = 232
local CHAR_POOL_SIZE = CHAR_COLS * CHAR_VISIBLE_ROWS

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
  if type(realmDB.excludedChars) == "table" then
    wipeTable(realmDB.excludedChars)
  else
    realmDB.excludedChars = {}
  end
  realmDB.nextId = 0

  local nowTs = st.nowTs or (type(time) == "function" and time() or 0)
  local charName = NS.moneyCollector and NS.moneyCollector.GetCharName and NS.moneyCollector:GetCharName() or nil
  if (type(charName) ~= "string" or charName == "") and type(UnitName) == "function" then
    local first, second = UnitName("player")
    local liveRealm = type(GetRealmName) == "function" and GetRealmName() or nil
    if NS.CombineUnitName then
      local realmName = (type(liveRealm) == "string" and liveRealm ~= "") and liveRealm or nil
      charName = NS.CombineUnitName(first, second, realmName)
    else
      charName = first
    end
  end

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

local function styleSectionBox(box, bgColorKey, fallbackColor)
  local bg = box:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(box)
  if NS.Theme and NS.Theme.ApplyColor then
    if NS.Theme.TintChrome then
      NS.Theme.TintChrome(box)
    end
    NS.Theme.ApplyColor(bg, NS.Theme.COLORS[bgColorKey])
    NS.Theme.ApplyBorder(box, NS.Theme.COLORS.BORDER_SUBTLE)
  else
    bg:SetColorTexture(fallbackColor[1], fallbackColor[2], fallbackColor[3], fallbackColor[4])
  end
end

local function styleSectionTitle(fs)
  if NS.Theme and NS.Theme.ApplyTextColor and NS.Theme.COLORS then
    NS.Theme.ApplyTextColor(fs, NS.Theme.COLORS.ACCENT_GOLD)
  end
end

local function styleSectionDesc(fs)
  if NS.Theme and NS.Theme.ApplyTextColor and NS.Theme.COLORS then
    NS.Theme.ApplyTextColor(fs, NS.Theme.COLORS.TEXT_MUTED)
  end
end

local function collectSortedCharNames(realmDB)
  local names = {}
  if type(realmDB) ~= "table" or type(realmDB.characters) ~= "table" then
    return names
  end
  for name in pairs(realmDB.characters) do
    names[#names + 1] = name
  end
  table.sort(names)
  return names
end

function SettingsTab.Build(parent)
  local panel = CreateFrame("Frame", nil, parent)
  panel:SetAllPoints(parent)

  -- Section 1: Tracked Characters
  local charsBox = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
  charsBox:SetSize(748, 124)
  charsBox:SetPoint("TOPLEFT", panel, "TOPLEFT", 2, -4)
  styleSectionBox(charsBox, "PANEL_BG", { 0.125, 0.125, 0.132, 0.92 })

  local charsTitle = charsBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  charsTitle:SetPoint("TOPLEFT", charsBox, "TOPLEFT", 12, -8)
  charsTitle:SetText("Tracked Characters")
  styleSectionTitle(charsTitle)

  local function makeButton(parentFrame, w, h, label)
    if NS.Theme and NS.Theme.CreatePrimaryButton then
      return NS.Theme.CreatePrimaryButton(parentFrame, w, h, label)
    end
    local b = CreateFrame("Button", nil, parentFrame, "UIPanelButtonTemplate")
    b:SetSize(w, h)
    b:SetText(label)
    return b
  end

  local noneCharsBtn = makeButton(charsBox, 56, 20, "None")
  noneCharsBtn:SetPoint("TOPRIGHT", charsBox, "TOPRIGHT", -10, -7)

  local allCharsBtn = makeButton(charsBox, 48, 20, "All")
  allCharsBtn:SetPoint("RIGHT", noneCharsBtn, "LEFT", -4, 0)

  local charsDesc = charsBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  charsDesc:SetPoint("TOPLEFT", charsTitle, "BOTTOMLEFT", 0, -3)
  charsDesc:SetText("Choose which characters are included in Overview, Ledger, and Assets.")
  styleSectionDesc(charsDesc)

  local charsScrollFrame = CreateFrame(
    "ScrollFrame",
    "GoblinBankSettingsCharsScrollFrame",
    charsBox,
    "FauxScrollFrameTemplate"
  )
  charsScrollFrame:SetPoint("TOPLEFT", charsBox, "TOPLEFT", 10, -44)
  charsScrollFrame:SetPoint("BOTTOMRIGHT", charsBox, "BOTTOMRIGHT", -28, 8)

  local charsEmpty = charsBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  charsEmpty:SetPoint("CENTER", charsScrollFrame, "CENTER", 0, 0)
  charsEmpty:SetText("No characters recorded on this realm yet.")
  charsEmpty:Hide()

  local charCheckPool = {}
  for i = 1, CHAR_POOL_SIZE do
    local colIdx = (i - 1) % CHAR_COLS
    local rowIdx = math.floor((i - 1) / CHAR_COLS)
    local cb = CreateFrame("CheckButton", nil, charsBox, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    if cb.SetFrameLevel and charsScrollFrame.GetFrameLevel then
      cb:SetFrameLevel(charsScrollFrame:GetFrameLevel() + 2)
    end
    if cb.SetHitRectInsets then
      cb:SetHitRectInsets(0, -(CHAR_COL_WIDTH - 28), 0, 0)
    end
    cb:SetPoint(
      "TOPLEFT",
      charsBox,
      "TOPLEFT",
      12 + (colIdx * CHAR_COL_WIDTH),
      -44 - (rowIdx * CHAR_ROW_HEIGHT)
    )
    local fs = cb.Text or cb.text
    if fs then
      fs:ClearAllPoints()
      fs:SetPoint("LEFT", cb, "RIGHT", 2, 0)
      fs:SetWidth(CHAR_COL_WIDTH - 28)
      fs:SetJustifyH("LEFT")
      if fs.SetWordWrap then
        fs:SetWordWrap(false)
      end
    end
    cb:Hide()
    charCheckPool[i] = cb
  end

  -- Section 2: Retention & Pruning
  local retentionBox = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
  retentionBox:SetSize(748, 88)
  retentionBox:SetPoint("TOPLEFT", charsBox, "BOTTOMLEFT", 0, -6)
  styleSectionBox(retentionBox, "PANEL_BG", { 0.125, 0.125, 0.132, 0.92 })

  local retentionTitle = retentionBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  retentionTitle:SetPoint("TOPLEFT", retentionBox, "TOPLEFT", 12, -8)
  retentionTitle:SetText("Ledger History Retention")
  styleSectionTitle(retentionTitle)

  local retentionDesc = retentionBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  retentionDesc:SetPoint("TOPLEFT", retentionTitle, "BOTTOMLEFT", 0, -4)
  retentionDesc:SetText("Entries older than the retention window are folded into permanent daily rollups.")
  styleSectionDesc(retentionDesc)

  local retentionButtons = {}
  local prevRetBtn = nil
  for i = 1, #RETENTION_OPTIONS do
    local opt = RETENTION_OPTIONS[i]
    local optWidth = opt.days == 0 and 92 or 66
    local btn
    if NS.Theme and NS.Theme.CreateRadioButton then
      btn = NS.Theme.CreateRadioButton(retentionBox, optWidth, 22, opt.label)
    else
      btn = makeButton(retentionBox, optWidth, 22, opt.label)
    end
    if prevRetBtn then
      btn:SetPoint("LEFT", prevRetBtn, "RIGHT", 10, 0)
    else
      btn:SetPoint("TOPLEFT", retentionDesc, "BOTTOMLEFT", 0, -10)
    end
    retentionButtons[opt.days] = btn
    prevRetBtn = btn
  end

  local pruneBtn
  if NS.Theme and NS.Theme.CreatePrimaryButton then
    pruneBtn = NS.Theme.CreatePrimaryButton(retentionBox, 114, 24, "Prune Now")
  else
    pruneBtn = makeButton(retentionBox, 114, 24, "Prune Now")
  end
  pruneBtn:SetPoint("TOPRIGHT", retentionBox, "TOPRIGHT", -12, -48)

  -- Section 3: Interface Options
  local uiBox = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
  uiBox:SetSize(748, 62)
  uiBox:SetPoint("TOPLEFT", retentionBox, "BOTTOMLEFT", 0, -6)
  styleSectionBox(uiBox, "PANEL_BG", { 0.125, 0.125, 0.132, 0.92 })

  local uiTitle = uiBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  uiTitle:SetPoint("TOPLEFT", uiBox, "TOPLEFT", 12, -8)
  uiTitle:SetText("Interface Options")
  styleSectionTitle(uiTitle)

  local minimapCheck = CreateFrame("CheckButton", "GoblinBankSettingsMinimapCheck", uiBox, "UICheckButtonTemplate")
  minimapCheck:SetPoint("TOPLEFT", uiTitle, "BOTTOMLEFT", -2, -4)
  local checkText = minimapCheck.Text or minimapCheck.text
  if checkText then
    checkText:SetText("Show Minimap Button")
  end

  local syncRecipesCheck = CreateFrame(
    "CheckButton",
    "GoblinBankSettingsSyncRecipesCheck",
    uiBox,
    "UICheckButtonTemplate"
  )
  syncRecipesCheck:SetPoint("LEFT", minimapCheck, "RIGHT", 180, 0)
  local syncText = syncRecipesCheck.Text or syncRecipesCheck.text
  if syncText then
    syncText:SetText("Sync Blizzard 'Track Recipe' to Planner")
  end

  -- Section 4: Maintenance / Reset
  local dangerBox = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
  dangerBox:SetSize(748, 80)
  dangerBox:SetPoint("TOPLEFT", uiBox, "BOTTOMLEFT", 0, -6)
  styleSectionBox(dangerBox, "DANGER_BG", { 0.18, 0.082, 0.082, 0.86 })

  local dangerTitle = dangerBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  dangerTitle:SetPoint("TOPLEFT", dangerBox, "TOPLEFT", 12, -8)
  dangerTitle:SetText("Realm Data Management")
  styleSectionTitle(dangerTitle)

  local dangerDesc = dangerBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  dangerDesc:SetPoint("TOPLEFT", dangerTitle, "BOTTOMLEFT", 0, -4)
  dangerDesc:SetText("Clears all ledger transactions, daily rollups, and alt asset snapshots on this realm.")
  styleSectionDesc(dangerDesc)

  local resetBtn
  if NS.Theme and NS.Theme.CreateDangerButton then
    resetBtn = NS.Theme.CreateDangerButton(dangerBox, 150, 24, "Reset Realm Data")
  else
    resetBtn = CreateFrame("Button", nil, dangerBox, "UIPanelButtonTemplate")
    resetBtn:SetSize(150, 24)
    resetBtn:SetText("Reset Realm Data")
  end
  resetBtn:SetPoint("TOPLEFT", dangerDesc, "BOTTOMLEFT", 0, -8)

  local statusLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  statusLabel:SetPoint("TOPLEFT", dangerBox, "BOTTOMLEFT", 8, -6)
  statusLabel:SetWidth(732)
  statusLabel:SetJustifyH("LEFT")
  statusLabel:SetText("")
  activeStatusLabel = statusLabel

  local currentState = nil
  local sortedCharNames = {}
  local lastRealmDB = nil

  local function isCharIncluded(charName)
    if not currentState or not currentState.realmDB then
      return true
    end
    local excluded = currentState.realmDB.excludedChars
    return not (type(excluded) == "table" and excluded[charName] == true)
  end

  local function updateCharGrid()
    local totalChars = #sortedCharNames
    local totalRows = math.ceil(totalChars / CHAR_COLS)
    if type(FauxScrollFrame_Update) == "function" then
      FauxScrollFrame_Update(charsScrollFrame, totalRows, CHAR_VISIBLE_ROWS, CHAR_ROW_HEIGHT)
    end

    local rowOffset = 0
    if type(FauxScrollFrame_GetOffset) == "function" then
      rowOffset = FauxScrollFrame_GetOffset(charsScrollFrame) or 0
    end

    if totalChars == 0 then
      charsEmpty:Show()
    else
      charsEmpty:Hide()
    end

    local startIdx = (rowOffset * CHAR_COLS) + 1
    for i = 1, CHAR_POOL_SIZE do
      local cb = charCheckPool[i]
      local name = sortedCharNames[startIdx + i - 1]
      if name then
        cb._charName = name
        local fs = cb.Text or cb.text
        if fs then
          fs:SetText(name)
        end
        cb:SetChecked(isCharIncluded(name))
        cb:Show()
      else
        cb._charName = nil
        cb:Hide()
      end
    end
  end

  charsScrollFrame:SetScript("OnVerticalScroll", function(self, offset)
    if type(FauxScrollFrame_OnVerticalScroll) == "function" then
      FauxScrollFrame_OnVerticalScroll(self, offset, CHAR_ROW_HEIGHT, updateCharGrid)
    end
  end)

  for i = 1, CHAR_POOL_SIZE do
    charCheckPool[i]:SetScript("OnClick", function(self)
      local charName = self._charName
      if not charName then
        return
      end
      local raw = self:GetChecked()
      local checked = (raw == true or raw == 1)
      self:SetChecked(checked)
      if checked then
        if NS.MainFrame and NS.MainFrame.IncludeCharacter then
          NS.MainFrame.IncludeCharacter(charName)
        elseif currentState and currentState.realmDB and type(currentState.realmDB.excludedChars) == "table" then
          currentState.realmDB.excludedChars[charName] = nil
        end
      else
        if NS.MainFrame and NS.MainFrame.ExcludeCharacter then
          NS.MainFrame.ExcludeCharacter(charName)
        elseif currentState and currentState.realmDB then
          if type(currentState.realmDB.excludedChars) ~= "table" then
            currentState.realmDB.excludedChars = {}
          end
          currentState.realmDB.excludedChars[charName] = true
        end
      end
    end)
  end

  allCharsBtn:SetScript("OnClick", function()
    if NS.MainFrame and NS.MainFrame.SelectAllCharacters then
      NS.MainFrame.SelectAllCharacters()
    elseif currentState and currentState.realmDB and type(currentState.realmDB.excludedChars) == "table" then
      wipeTable(currentState.realmDB.excludedChars)
      updateCharGrid()
    end
  end)

  noneCharsBtn:SetScript("OnClick", function()
    if NS.MainFrame and NS.MainFrame.ClearCharacterSelection then
      NS.MainFrame.ClearCharacterSelection()
    elseif currentState and currentState.realmDB and type(currentState.realmDB.characters) == "table" then
      if type(currentState.realmDB.excludedChars) ~= "table" then
        currentState.realmDB.excludedChars = {}
      end
      for name in pairs(currentState.realmDB.characters) do
        currentState.realmDB.excludedChars[name] = true
      end
      updateCharGrid()
    end
  end)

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

  syncRecipesCheck:SetScript("OnClick", function(self)
    local raw = self:GetChecked()
    local enabled = raw == true or raw == 1
    if currentState and currentState.db then
      if type(currentState.db.settings) ~= "table" then
        currentState.db.settings = {}
      end
      currentState.db.settings.syncTrackedRecipes = enabled
    end
    statusLabel:SetText(enabled and "Blizzard Track Recipe sync enabled." or "Blizzard Track Recipe sync disabled.")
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

    local syncRecipes = st.db and type(st.db.settings) == "table" and st.db.settings.syncTrackedRecipes == true
    syncRecipesCheck:SetChecked(syncRecipes == true)

    sortedCharNames = collectSortedCharNames(st.realmDB)
    local realmChanged = (st.realmDB ~= lastRealmDB)
    lastRealmDB = st.realmDB
    if realmChanged or #sortedCharNames <= CHAR_POOL_SIZE then
      if type(FauxScrollFrame_OnVerticalScroll) == "function" then
        FauxScrollFrame_OnVerticalScroll(charsScrollFrame, 0, CHAR_ROW_HEIGHT, updateCharGrid)
      else
        charsScrollFrame:SetVerticalScroll(0)
        charsScrollFrame.offset = 0
        updateCharGrid()
      end
    else
      updateCharGrid()
    end
  end

  return {
    frame = panel,
    Refresh = refresh,
  }
end

if NS.MainFrame and NS.MainFrame.RegisterTab then
  NS.MainFrame.RegisterTab("settings", SettingsTab.Build)
end
