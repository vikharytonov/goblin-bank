local _, NS = ...

local Theme = {}
NS.Theme = Theme

-- Native Blizzard Auction House palette (WoW: Forever / Dragonflight+):
-- Untinted native stone/gold frame chrome + deep charcoal recessed data canvases + Blizzard gold headers.
Theme.COLORS = {
  -- Dominant (recessed charcoal data canvases & quiet containers)
  WINDOW_BG = { 0.082, 0.082, 0.086, 0.95 },
  FRAME_WASH = { 0.06, 0.06, 0.065, 0.35 },
  SUBPANEL_BG = { 0.095, 0.095, 0.100, 0.92 },
  ROW_ODD = { 0.090, 0.090, 0.095, 0.48 },
  POPUP_BG = { 0.045, 0.045, 0.050, 0.96 },

  -- Secondary (native dark slate surfaces, beveled headers, & neutral borders)
  PANEL_BG = { 0.125, 0.125, 0.132, 0.92 },
  HEADER_BG = { 0.165, 0.162, 0.158, 0.96 },
  HEADER_TOP_HIGHLIGHT = { 0.34, 0.33, 0.31, 0.55 },
  FOOTER_BG = { 0.065, 0.065, 0.070, 0.96 },
  ROW_EVEN = { 0.135, 0.135, 0.142, 0.54 },
  TRACK_BG = { 0.145, 0.145, 0.152, 0.86 },
  DRILL_ROW_BG = { 0.120, 0.120, 0.126, 0.72 },
  DANGER_BG = { 0.180, 0.082, 0.082, 0.86 },
  BTN_BG = { 0.165, 0.165, 0.172, 0.95 },
  BTN_ACTIVE_BG = { 0.255, 0.215, 0.105, 0.98 },
  BTN_SIDEBAR_BG = { 0.145, 0.142, 0.140, 0.96 },
  BTN_SIDEBAR_SUB_BG = { 0.115, 0.115, 0.118, 0.94 },
  BTN_SIDEBAR_ACTIVE_BG = { 0.245, 0.210, 0.095, 0.98 },
  BTN_DANGER_BG = { 0.44, 0.09, 0.08, 0.96 },
  BTN_DANGER_BORDER = { 0.78, 0.26, 0.22, 0.92 },
  BORDER = { 0.52, 0.45, 0.34, 0.92 },
  BORDER_SUBTLE = { 0.30, 0.29, 0.27, 0.75 },
  BORDER_GOLD = { 0.96, 0.82, 0.28, 0.96 },
  GRID_LINE = { 0.32, 0.31, 0.29, 0.32 },
  CHROME_BORDER_TINT = { 1.0, 1.0, 1.0, 1.0 },
  CHROME_BG_TINT = { 1.0, 1.0, 1.0, 1.0 },
  TEXT_NORMAL = { 0.95, 0.95, 0.95, 1.0 },
  TEXT_MUTED = { 0.68, 0.68, 0.68, 1.0 },

  -- Accent (Blizzard gold focus & semantic data signals)
  ACCENT_GOLD = { 1.0, 0.82, 0.0, 1.0 },
  SELECTED_BG = { 1.0, 0.82, 0.0, 0.20 },
  HOVER_BG = { 1.0, 0.88, 0.40, 0.14 },
  INCOME_BAR = { 0.22, 0.74, 0.38, 0.88 },
  EXPENSE_BAR = { 0.84, 0.28, 0.24, 0.88 },
  LIQUID_BAR = { 0.98, 0.80, 0.22, 0.95 },
  ASSETS_BAR = { 0.34, 0.70, 0.76, 0.95 },
  SOURCE_AH = { 0.28, 0.88, 0.46, 1.0 },
  SOURCE_VENDOR = { 0.48, 0.78, 0.90, 1.0 },
  SOURCE_NONE = { 0.62, 0.62, 0.62, 1.0 },
}

function Theme.ApplyColor(tex, color)
  if not tex or type(color) ~= "table" then
    return
  end
  tex:SetColorTexture(color[1], color[2], color[3], color[4] == nil and 1 or color[4])
end

function Theme.ApplyTextColor(fs, color)
  if not fs or type(color) ~= "table" then
    return
  end
  fs:SetTextColor(color[1], color[2], color[3], color[4] == nil and 1 or color[4])
end

function Theme.ApplyBorder(frame, color)
  if not frame or type(frame.CreateTexture) ~= "function" then
    return
  end
  local c = type(color) == "table" and color or Theme.COLORS.BORDER

  local top = frame:CreateTexture(nil, "BORDER")
  top:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
  top:SetHeight(1)
  Theme.ApplyColor(top, c)

  local bottom = frame:CreateTexture(nil, "BORDER")
  bottom:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
  bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
  bottom:SetHeight(1)
  Theme.ApplyColor(bottom, c)

  local left = frame:CreateTexture(nil, "BORDER")
  left:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
  left:SetWidth(1)
  Theme.ApplyColor(left, c)

  local right = frame:CreateTexture(nil, "BORDER")
  right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
  right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
  right:SetWidth(1)
  Theme.ApplyColor(right, c)

  return { top, bottom, left, right }
end

function Theme.SetBorderColor(borders, color)
  if type(borders) ~= "table" or type(color) ~= "table" then
    return
  end
  for i = 1, #borders do
    Theme.ApplyColor(borders[i], color)
  end
end

local function buildStyledButton(parent, width, height, text, bgColor, borderColor, textColor, justifyH)
  local btn = CreateFrame("Button", nil, parent)
  btn:SetSize(width or 80, height or 22)

  local bg = btn:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(btn)
  Theme.ApplyColor(bg, bgColor)

  local topSheen = btn:CreateTexture(nil, "BORDER")
  topSheen:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
  topSheen:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -1, -1)
  topSheen:SetHeight(1)
  Theme.ApplyColor(topSheen, Theme.COLORS.HEADER_TOP_HIGHLIGHT)

  local hover = btn:CreateTexture(nil, "ARTWORK")
  hover:SetAllPoints(btn)
  Theme.ApplyColor(hover, Theme.COLORS.HOVER_BG)
  hover:Hide()

  local borders = Theme.ApplyBorder(btn, borderColor)

  local label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  label:SetPoint("LEFT", btn, "LEFT", justifyH == "LEFT" and 8 or 4, 0)
  label:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
  label:SetJustifyH(justifyH or "CENTER")
  if label.SetWordWrap then
    label:SetWordWrap(false)
  end
  Theme.ApplyTextColor(label, textColor)

  local origSetText = btn.SetText
  local origGetText = btn.GetText
  local origEnable = btn.Enable
  local origDisable = btn.Disable
  local origSetEnabled = btn.SetEnabled

  local function applyVisualState(enabled)
    if enabled then
      Theme.ApplyColor(bg, bgColor)
      Theme.SetBorderColor(borders, borderColor)
      Theme.ApplyTextColor(label, textColor)
    else
      Theme.ApplyColor(bg, Theme.COLORS.BTN_ACTIVE_BG)
      Theme.SetBorderColor(borders, Theme.COLORS.BORDER_GOLD)
      Theme.ApplyTextColor(label, Theme.COLORS.ACCENT_GOLD)
      hover:Hide()
    end
  end

  function btn:SetText(newText)
    local s = newText == nil and "" or tostring(newText)
    label:SetText(s)
    if origSetText then
      origSetText(self, s)
    end
  end

  function btn:GetText()
    local s = label:GetText()
    if s ~= nil and s ~= "" then
      return s
    end
    return origGetText and origGetText(self) or ""
  end

  function btn:Enable()
    if origEnable then
      origEnable(self)
    end
    applyVisualState(true)
  end

  function btn:Disable()
    if origDisable then
      origDisable(self)
    end
    applyVisualState(false)
  end

  function btn:SetEnabled(enabled)
    if origSetEnabled then
      origSetEnabled(self, enabled)
    end
    applyVisualState(enabled == true)
  end

  btn:SetScript("OnEnter", function(self)
    if not self.IsEnabled or self:IsEnabled() then
      hover:Show()
      Theme.SetBorderColor(borders, Theme.COLORS.BORDER)
    end
  end)

  btn:SetScript("OnLeave", function(self)
    hover:Hide()
    if not self.IsEnabled or self:IsEnabled() then
      Theme.SetBorderColor(borders, borderColor)
    end
  end)

  btn._bg = bg
  btn._hover = hover
  btn._borders = borders
  btn._label = label

  if text ~= nil then
    btn:SetText(text)
  end

  return btn
end

function Theme.CreateFlatButton(parent, width, height, text)
  return buildStyledButton(
    parent,
    width,
    height,
    text,
    Theme.COLORS.BTN_BG,
    Theme.COLORS.BORDER_SUBTLE,
    Theme.COLORS.TEXT_NORMAL,
    "CENTER"
  )
end

-- Native Blizzard crimson beveled action button (matches "Search" in Auction House).
function Theme.CreatePrimaryButton(parent, width, height, text)
  local ok, btn = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
  if not ok or not btn then
    return Theme.CreateDangerButton(parent, width, height, text)
  end
  btn:SetSize(width or 96, height or 22)
  if text ~= nil then
    btn:SetText(tostring(text))
  end
  return btn
end

function Theme.CreateDangerButton(parent, width, height, text)
  return Theme.CreatePrimaryButton(parent, width, height, text)
end

-- Native Blizzard silver/stone filter dropdown button (matches "Filter >" in Auction House).
function Theme.CreateFilterButton(parent, width, height, text)
  local ok, btn = pcall(CreateFrame, "Button", nil, parent, "UIMenuButtonStretchTemplate")
  if not ok or not btn then
    return Theme.CreateFlatButton(parent, width, height, text)
  end
  btn:SetSize(width or 110, height or 22)
  if btn.Text then
    btn.Text:ClearAllPoints()
    btn.Text:SetPoint("LEFT", btn, "LEFT", 8, 0)
    btn.Text:SetPoint("RIGHT", btn, "RIGHT", -18, 0)
    btn.Text:SetJustifyH("CENTER")
    Theme.ApplyTextColor(btn.Text, Theme.COLORS.ACCENT_GOLD)
  end
  local arrow = btn:CreateTexture(nil, "ARTWORK")
  arrow:SetSize(10, 10)
  arrow:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
  arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
  btn._arrow = arrow

  if text ~= nil then
    btn:SetText(tostring(text))
  end
  return btn
end

-- Native Blizzard AH left-sidebar category pill button with golden active glow.
function Theme.CreateSidebarButton(parent, width, height, text, isSubItem)
  local bgCol = isSubItem and Theme.COLORS.BTN_SIDEBAR_SUB_BG or Theme.COLORS.BTN_SIDEBAR_BG
  local textCol = isSubItem and Theme.COLORS.TEXT_NORMAL or Theme.COLORS.ACCENT_GOLD
  return buildStyledButton(
    parent,
    width or 132,
    height or 21,
    text,
    bgCol,
    Theme.COLORS.BORDER_SUBTLE,
    textCol,
    "LEFT"
  )
end

-- Native Blizzard top-docked tab bar using PanelTopTabButtonTemplate (same art as bottom tabs).
function Theme.CreateTopTabBar(parent, barName, items, onSelect)
  local bar = CreateFrame("Frame", barName, parent)
  bar:SetHeight(28)
  bar.Tabs = {}

  local buttonsByKey = {}
  local indexByKey = {}
  local prevBtn = nil

  for i = 1, #items do
    local item = items[i]
    local tabName = barName .. "Tab" .. tostring(i)
    local ok, btn = pcall(CreateFrame, "Button", tabName, bar, "PanelTopTabButtonTemplate")
    if not ok or not btn then
      ok, btn = pcall(CreateFrame, "Button", tabName, bar, "PanelTabButtonTemplate")
    end
    local isNative = ok and btn ~= nil
    if not isNative then
      btn = Theme.CreateTopTab(bar, item.width or 108, 24, item.label)
    else
      btn:SetText(item.label)
      if not btn.GetWidth or btn:GetWidth() == 0 then
        btn:SetSize(item.width or 108, 28)
      end
    end
    if btn.SetID then
      btn:SetID(i)
    end
    if prevBtn then
      btn:SetPoint("LEFT", prevBtn, "RIGHT", isNative and -6 or 3, 0)
    else
      btn:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
    end
    btn:SetScript("OnClick", function()
      if type(onSelect) == "function" then
        onSelect(item.key, i)
      end
    end)
    bar.Tabs[i] = btn
    buttonsByKey[item.key] = btn
    indexByKey[item.key] = i
    prevBtn = btn
  end

  if type(PanelTemplates_SetNumTabs) == "function" then
    pcall(PanelTemplates_SetNumTabs, bar, #items)
  end

  local function selectKey(activeKey)
    local activeIdx = indexByKey[activeKey]
    if activeIdx and type(PanelTemplates_SetTab) == "function" then
      pcall(PanelTemplates_SetTab, bar, activeIdx)
    end
    for key, btn in pairs(buttonsByKey) do
      if key == activeKey then
        btn:Disable()
      else
        btn:Enable()
      end
    end
  end

  return {
    frame = bar,
    buttons = buttonsByKey,
    list = bar.Tabs,
    Select = selectKey,
  }
end

-- Top-docked inner tab button fallback for view/mode switchers.
function Theme.CreateTopTab(parent, width, height, text)
  local btn = CreateFrame("Button", nil, parent)
  btn:SetSize(width or 104, height or 22)

  local bg = btn:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(btn)
  Theme.ApplyColor(bg, Theme.COLORS.BTN_SIDEBAR_SUB_BG)

  local hover = btn:CreateTexture(nil, "ARTWORK")
  hover:SetAllPoints(btn)
  Theme.ApplyColor(hover, Theme.COLORS.HOVER_BG)
  hover:Hide()

  local topBar = btn:CreateTexture(nil, "OVERLAY")
  topBar:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
  topBar:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
  topBar:SetHeight(2)
  Theme.ApplyColor(topBar, Theme.COLORS.BORDER_SUBTLE)

  local leftEdge = btn:CreateTexture(nil, "BORDER")
  leftEdge:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
  leftEdge:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
  leftEdge:SetWidth(1)
  Theme.ApplyColor(leftEdge, Theme.COLORS.BORDER_SUBTLE)

  local rightEdge = btn:CreateTexture(nil, "BORDER")
  rightEdge:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
  rightEdge:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
  rightEdge:SetWidth(1)
  Theme.ApplyColor(rightEdge, Theme.COLORS.BORDER_SUBTLE)

  local bottomEdge = btn:CreateTexture(nil, "BORDER")
  bottomEdge:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
  bottomEdge:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
  bottomEdge:SetHeight(1)
  Theme.ApplyColor(bottomEdge, Theme.COLORS.BORDER_SUBTLE)

  local label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  label:SetPoint("LEFT", btn, "LEFT", 6, 0)
  label:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
  label:SetJustifyH("CENTER")
  if label.SetWordWrap then
    label:SetWordWrap(false)
  end

  local origSetText = btn.SetText
  local origGetText = btn.GetText
  local origEnable = btn.Enable
  local origDisable = btn.Disable
  local origSetEnabled = btn.SetEnabled

  local function applyState(enabled)
    if enabled then
      Theme.ApplyColor(bg, Theme.COLORS.BTN_SIDEBAR_SUB_BG)
      Theme.ApplyColor(topBar, Theme.COLORS.BORDER_SUBTLE)
      Theme.ApplyColor(leftEdge, Theme.COLORS.BORDER_SUBTLE)
      Theme.ApplyColor(rightEdge, Theme.COLORS.BORDER_SUBTLE)
      bottomEdge:Show()
      Theme.ApplyTextColor(label, Theme.COLORS.TEXT_MUTED)
    else
      Theme.ApplyColor(bg, Theme.COLORS.SUBPANEL_BG)
      Theme.ApplyColor(topBar, Theme.COLORS.ACCENT_GOLD)
      Theme.ApplyColor(leftEdge, Theme.COLORS.BORDER)
      Theme.ApplyColor(rightEdge, Theme.COLORS.BORDER)
      bottomEdge:Hide()
      Theme.ApplyTextColor(label, Theme.COLORS.ACCENT_GOLD)
      hover:Hide()
    end
  end

  function btn:SetText(newText)
    local s = newText == nil and "" or tostring(newText)
    label:SetText(s)
    if origSetText then
      origSetText(self, s)
    end
  end

  function btn:GetText()
    local s = label:GetText()
    if s ~= nil and s ~= "" then
      return s
    end
    return origGetText and origGetText(self) or ""
  end

  function btn:Enable()
    if origEnable then
      origEnable(self)
    end
    applyState(true)
  end

  function btn:Disable()
    if origDisable then
      origDisable(self)
    end
    applyState(false)
  end

  function btn:SetEnabled(enabled)
    if origSetEnabled then
      origSetEnabled(self, enabled)
    end
    applyState(enabled == true)
  end

  btn:SetScript("OnEnter", function(self)
    if not self.IsEnabled or self:IsEnabled() then
      hover:Show()
      Theme.ApplyTextColor(label, Theme.COLORS.TEXT_NORMAL)
    end
  end)

  btn:SetScript("OnLeave", function(self)
    hover:Hide()
    if not self.IsEnabled or self:IsEnabled() then
      Theme.ApplyTextColor(label, Theme.COLORS.TEXT_MUTED)
    end
  end)

  btn._bg = bg
  btn._label = label
  applyState(true)
  if text ~= nil then
    btn:SetText(text)
  end
  return btn
end

-- Native Blizzard checkbox-style mutually exclusive option button (yellow checkmark when active).
function Theme.CreateRadioButton(parent, width, height, text)
  local btn = CreateFrame("Button", nil, parent)
  btn:SetSize(width or 84, height or 22)

  local box = btn:CreateTexture(nil, "ARTWORK")
  box:SetSize(20, 20)
  box:SetPoint("LEFT", btn, "LEFT", 0, 0)
  box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")

  local check = btn:CreateTexture(nil, "OVERLAY")
  check:SetSize(20, 20)
  check:SetPoint("CENTER", box, "CENTER", 0, 0)
  check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
  check:Hide()

  local highlight = btn:CreateTexture(nil, "HIGHLIGHT")
  highlight:SetSize(20, 20)
  highlight:SetPoint("CENTER", box, "CENTER", 0, 0)
  highlight:SetTexture("Interface\\Buttons\\UI-CheckBox-Highlight")
  highlight:SetBlendMode("ADD")

  local label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  label:SetPoint("LEFT", box, "RIGHT", 3, 0)
  label:SetPoint("RIGHT", btn, "RIGHT", -2, 0)
  label:SetJustifyH("LEFT")
  if label.SetWordWrap then
    label:SetWordWrap(false)
  end

  local origSetText = btn.SetText
  local origGetText = btn.GetText
  local origEnable = btn.Enable
  local origDisable = btn.Disable
  local origSetEnabled = btn.SetEnabled

  local function applyState(enabled)
    if enabled then
      check:Hide()
      Theme.ApplyTextColor(label, Theme.COLORS.TEXT_NORMAL)
    else
      check:Show()
      Theme.ApplyTextColor(label, Theme.COLORS.ACCENT_GOLD)
    end
  end

  function btn:SetText(newText)
    local s = newText == nil and "" or tostring(newText)
    label:SetText(s)
    if origSetText then
      origSetText(self, s)
    end
  end

  function btn:GetText()
    local s = label:GetText()
    if s ~= nil and s ~= "" then
      return s
    end
    return origGetText and origGetText(self) or ""
  end

  function btn:Enable()
    if origEnable then
      origEnable(self)
    end
    applyState(true)
  end

  function btn:Disable()
    if origDisable then
      origDisable(self)
    end
    applyState(false)
  end

  function btn:SetEnabled(enabled)
    if origSetEnabled then
      origSetEnabled(self, enabled)
    end
    applyState(enabled == true)
  end

  btn._box = box
  btn._check = check
  btn._label = label
  applyState(true)
  if text ~= nil then
    btn:SetText(text)
  end
  return btn
end

-- Native Blizzard SearchBoxTemplate (magnifying glass, placeholder, clear X) with InputBox fallback.
function Theme.CreateSearchBox(parent, name, width, height, placeholder)
  local ok, box = pcall(CreateFrame, "EditBox", name, parent, "SearchBoxTemplate")
  if not ok or not box then
    box = CreateFrame("EditBox", name, parent, "InputBoxTemplate")
  end
  box:SetSize(width or 180, height or 20)
  box:SetAutoFocus(false)
  if placeholder and box.Instructions and type(box.Instructions.SetText) == "function" then
    box.Instructions:SetText(placeholder)
  end
  return box
end

-- Beveled dark charcoal table header bar matching Blizzard AH column headers.
function Theme.CreateColumnHeader(parent, width, height)
  local bar = CreateFrame("Frame", nil, parent)
  bar:SetSize(width or 600, height or 20)

  local bg = bar:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(bar)
  Theme.ApplyColor(bg, Theme.COLORS.HEADER_BG)

  local sheen = bar:CreateTexture(nil, "BORDER")
  sheen:SetPoint("TOPLEFT", bar, "TOPLEFT", 1, -1)
  sheen:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -1, -1)
  sheen:SetHeight(1)
  Theme.ApplyColor(sheen, Theme.COLORS.HEADER_TOP_HIGHLIGHT)

  Theme.ApplyBorder(bar, Theme.COLORS.BORDER_SUBTLE)
  return bar
end

function Theme.AddHeaderDivider(headerBar, anchorRegion, xOffset)
  if not headerBar or not anchorRegion then
    return nil
  end
  local div = headerBar:CreateTexture(nil, "ARTWORK")
  div:SetSize(1, 12)
  div:SetPoint("LEFT", anchorRegion, "RIGHT", xOffset or 2, 0)
  Theme.ApplyColor(div, Theme.COLORS.BORDER_SUBTLE)
  return div
end

-- Dark translucent tooltip-style popup container matching Blizzard AH Filter menu.
function Theme.StylePopupFrame(frame)
  if not frame then
    return
  end
  local bg = frame:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(frame)
  Theme.ApplyColor(bg, Theme.COLORS.POPUP_BG)
  Theme.ApplyBorder(frame, Theme.COLORS.BORDER)
  return bg
end

function Theme.ApplyIconTexCoord(tex)
  if tex and type(tex.SetTexCoord) == "function" then
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  end
end

function Theme.FormatItemLabel(itemID, name, size)
  local label = name or ("Item #" .. tostring(itemID or "?"))
  local icon = Theme.ResolveItemIcon(itemID)
  if icon then
    local px = type(size) == "number" and size > 0 and math.floor(size) or 14
    return string.format("|T%s:%d:%d:0:0:64:64:5:59:5:59|t %s", tostring(icon), px, px, label)
  end
  return label
end

function Theme.ResolveItemIcon(itemID)
  if type(itemID) ~= "number" or itemID <= 0 then
    return nil
  end
  if type(C_Item) == "table" and type(C_Item.GetItemIconByID) == "function" then
    local ok, icon = pcall(C_Item.GetItemIconByID, itemID)
    if ok and icon and icon ~= "" and icon ~= 0 then
      return icon
    end
  end
  if type(GetItemInfoInstant) == "function" then
    local ok, _, _, _, _, icon = pcall(GetItemInfoInstant, itemID)
    if ok and icon and icon ~= "" and icon ~= 0 then
      return icon
    end
  end
  if type(GetItemInfo) == "function" then
    local ok, _, _, _, _, _, _, _, _, _, icon = pcall(GetItemInfo, itemID)
    if ok and icon and icon ~= "" and icon ~= 0 then
      return icon
    end
  end
  return nil
end

-- Keep native Blizzard chrome untinted unless explicit custom colors are requested.
function Theme.TintChrome(frame, borderColor, bgColor)
  if type(frame) ~= "table" then
    return
  end
  if type(borderColor) ~= "table" and type(bgColor) ~= "table" then
    return
  end
  local bCol = type(borderColor) == "table" and borderColor or Theme.COLORS.CHROME_BORDER_TINT
  local bgCol = type(bgColor) == "table" and bgColor or Theme.COLORS.CHROME_BG_TINT
  if type(frame.Bg) == "table" and type(frame.Bg.SetVertexColor) == "function" then
    frame.Bg:SetVertexColor(bgCol[1], bgCol[2], bgCol[3], bgCol[4] == nil and 1 or bgCol[4])
  end
  if type(frame.TitleBg) == "table" and type(frame.TitleBg.SetVertexColor) == "function" then
    frame.TitleBg:SetVertexColor(bCol[1], bCol[2], bCol[3], bCol[4] == nil and 1 or bCol[4])
  end
end
