local _, NS = ...

local MinimapButton = {}
NS.MinimapButton = MinimapButton

local BUTTON_NAME = "GoblinBankMinimapButton"
local BUTTON_SIZE = 31
local MINIMAP_RADIUS = 80
local DEFAULT_ANGLE = NS.DEFAULT_SETTINGS and NS.DEFAULT_SETTINGS.minimapAngle or 220

local button = nil

local function getDB()
  if NS.moneyCollector and NS.moneyCollector:GetDB() then
    return NS.moneyCollector:GetDB()
  end
  if NS.Storage then
    GoblinBankDB = NS.Storage.Init(GoblinBankDB)
    return GoblinBankDB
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

function MinimapButton.UpdatePosition(angle)
  if not button or not Minimap then
    return
  end
  local deg = type(angle) == "number" and angle or DEFAULT_ANGLE
  local rad = math.rad(deg)
  local x = math.cos(rad) * MINIMAP_RADIUS
  local y = math.sin(rad) * MINIMAP_RADIUS
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

function MinimapButton.SetVisible(show)
  local db = getDB()
  if db and type(db.settings) == "table" then
    db.settings.showMinimap = show == true
  end
  if not button then
    return
  end
  if show then
    button:Show()
  else
    button:Hide()
  end
end

function MinimapButton.Show()
  MinimapButton.SetVisible(true)
end

function MinimapButton.Hide()
  MinimapButton.SetVisible(false)
end

local function computeAngleFromCursor()
  if not Minimap or type(GetCursorPosition) ~= "function" then
    return DEFAULT_ANGLE
  end
  local mx, my = Minimap:GetCenter()
  if type(mx) ~= "number" or type(my) ~= "number" then
    return DEFAULT_ANGLE
  end
  local cx, cy = GetCursorPosition()
  local scale = Minimap:GetEffectiveScale()
  if type(scale) ~= "number" or scale <= 0 then
    scale = 1
  end
  cx = cx / scale
  cy = cy / scale
  local deg = math.deg(math.atan2(cy - my, cx - mx))
  if deg < 0 then
    deg = deg + 360
  end
  return math.floor(deg + 0.5)
end

local function hideOwnedTooltip(owner)
  if GameTooltip and GameTooltip:IsOwned(owner) then
    GameTooltip:Hide()
  end
end

local function showTooltip(owner)
  if not GameTooltip then
    return
  end
  GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
  GameTooltip:SetText("GoblinBank", 1, 0.82, 0)

  local realmDB = getRealmDB()
  if realmDB and NS.Analytics and NS.Money then
    local nowTs = type(time) == "function" and time() or 0
    local summary = NS.Analytics.Summarize(realmDB, { period = "today", nowTs = nowTs })
    GameTooltip:AddDoubleLine("Liquid Gold:", NS.Money.FormatColored(summary.liquid), 0.9, 0.9, 0.9, 1, 1, 1)
    GameTooltip:AddDoubleLine("Sellable Assets:", NS.Money.FormatColored(summary.assets), 0.9, 0.9, 0.9, 1, 1, 1)
    GameTooltip:AddDoubleLine("Net Worth:", NS.Money.FormatColored(summary.netWorth), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddLine(" ")
  end

  GameTooltip:AddLine("Click: Toggle window", 0.7, 0.7, 0.7)
  GameTooltip:AddLine("Drag: Move button", 0.7, 0.7, 0.7)
  GameTooltip:Show()
end

local function syncFromSettings()
  if not button then
    return
  end
  local db = getDB()
  local angle = db and db.settings and db.settings.minimapAngle or DEFAULT_ANGLE
  local show = not (db and db.settings and db.settings.showMinimap == false)
  MinimapButton.UpdatePosition(angle)
  if show then
    button:Show()
  else
    button:Hide()
  end
end

function MinimapButton.Init()
  if button or type(CreateFrame) ~= "function" or not Minimap then
    syncFromSettings()
    return button
  end

  local btn = CreateFrame("Button", BUTTON_NAME, Minimap)
  btn:SetSize(BUTTON_SIZE, BUTTON_SIZE)
  btn:SetFrameStrata("MEDIUM")
  btn:SetFrameLevel(8)
  btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  btn:RegisterForDrag("LeftButton")

  local bg = btn:CreateTexture(nil, "BACKGROUND")
  bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  bg:SetSize(20, 20)
  bg:SetPoint("CENTER", 0, 0)

  local icon = btn:CreateTexture(nil, "ARTWORK")
  icon:SetTexture("Interface\\AddOns\\GoblinBank\\Media\\GoblinBankIcon")
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  icon:SetSize(20, 20)
  icon:SetPoint("CENTER", 0, 0)
  icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)

  local border = btn:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT", 0, 0)

  local highlight = btn:CreateTexture(nil, "HIGHLIGHT")
  highlight:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  highlight:SetBlendMode("ADD")
  highlight:SetAllPoints(btn)

  local currentAngle = DEFAULT_ANGLE
  local function onDragUpdate()
    currentAngle = computeAngleFromCursor()
    MinimapButton.UpdatePosition(currentAngle)
  end

  btn:SetScript("OnDragStart", function(self)
    hideOwnedTooltip(self)
    self:SetScript("OnUpdate", onDragUpdate)
  end)

  btn:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
    currentAngle = computeAngleFromCursor()
    MinimapButton.UpdatePosition(currentAngle)
    local db = getDB()
    if db and type(db.settings) == "table" then
      db.settings.minimapAngle = currentAngle
    end
  end)

  btn:SetScript("OnHide", function(self)
    self:SetScript("OnUpdate", nil)
    hideOwnedTooltip(self)
  end)

  btn:SetScript("OnClick", function()
    if NS.MainFrame and NS.MainFrame.Toggle then
      NS.MainFrame.Toggle()
    end
  end)

  btn:SetScript("OnEnter", function(self)
    showTooltip(self)
  end)

  btn:SetScript("OnLeave", function(self)
    hideOwnedTooltip(self)
  end)

  button = btn
  syncFromSettings()
  return btn
end

if NS.bus then
  NS.bus:Register("PLAYER_LOGIN", function()
    MinimapButton.Init()
  end)
  NS.bus:Register("PLAYER_ENTERING_WORLD", function()
    MinimapButton.Init()
  end)
end
