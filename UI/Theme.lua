local _, NS = ...

local Theme = {}
NS.Theme = Theme

-- 60-30-10 WoW: Forever Bronze palette:
-- 60% Dominant: deep smoky umber canvas for crisp contrast behind data.
-- 30% Secondary: burnished bronze surfaces, borders, headers, and muted parchment labels.
-- 10% Accent: Goblin gold focus + semantic emerald/crimson/patina data signals.
Theme.COLORS = {
  -- 60% Dominant (canvas & quiet containers)
  WINDOW_BG = { 0.075, 0.068, 0.062, 0.92 },
  FRAME_WASH = { 0.085, 0.074, 0.064, 0.72 },
  SUBPANEL_BG = { 0.095, 0.085, 0.075, 0.88 },
  ROW_ODD = { 0.085, 0.076, 0.068, 0.58 },
  POPUP_BG = { 0.085, 0.075, 0.066, 0.98 },

  -- 30% Secondary (WoW: Forever Bronze surfaces, chrome & structure)
  PANEL_BG = { 0.145, 0.115, 0.088, 0.88 },
  HEADER_BG = { 0.195, 0.150, 0.105, 0.94 },
  FOOTER_BG = { 0.165, 0.128, 0.092, 0.92 },
  ROW_EVEN = { 0.135, 0.110, 0.086, 0.56 },
  TRACK_BG = { 0.155, 0.125, 0.095, 0.82 },
  DRILL_ROW_BG = { 0.135, 0.108, 0.082, 0.72 },
  DANGER_BG = { 0.185, 0.095, 0.078, 0.86 },
  BTN_BG = { 0.155, 0.122, 0.092, 0.94 },
  BTN_ACTIVE_BG = { 0.285, 0.215, 0.120, 0.98 },
  BTN_DANGER_BG = { 0.260, 0.105, 0.085, 0.94 },
  BTN_DANGER_BORDER = { 0.78, 0.30, 0.24, 0.90 },
  BORDER = { 0.58, 0.43, 0.25, 0.88 },
  BORDER_SUBTLE = { 0.36, 0.27, 0.17, 0.68 },
  GRID_LINE = { 0.36, 0.27, 0.17, 0.32 },
  CHROME_BORDER_TINT = { 0.84, 0.62, 0.35, 1.0 },
  CHROME_BG_TINT = { 0.38, 0.29, 0.20, 1.0 },
  TEXT_NORMAL = { 0.92, 0.87, 0.79, 1.0 },
  TEXT_MUTED = { 0.76, 0.68, 0.58, 1.0 },

  -- 10% Accent (Goblin gold focus & semantic data signals)
  ACCENT_GOLD = { 0.98, 0.82, 0.36, 1.0 },
  SELECTED_BG = { 0.94, 0.74, 0.28, 0.22 },
  HOVER_BG = { 0.94, 0.78, 0.36, 0.14 },
  INCOME_BAR = { 0.22, 0.72, 0.38, 0.86 },
  EXPENSE_BAR = { 0.84, 0.28, 0.24, 0.86 },
  LIQUID_BAR = { 0.96, 0.78, 0.24, 0.95 },
  ASSETS_BAR = { 0.34, 0.70, 0.74, 0.95 },
  SOURCE_AH = { 0.28, 0.86, 0.46, 1.0 },
  SOURCE_VENDOR = { 0.48, 0.76, 0.86, 1.0 },
  SOURCE_NONE = { 0.66, 0.58, 0.50, 1.0 },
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

local function buildStyledButton(parent, width, height, text, bgColor, borderColor, textColor)
  local btn = CreateFrame("Button", nil, parent)
  btn:SetSize(width or 80, height or 22)

  local bg = btn:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(btn)
  Theme.ApplyColor(bg, bgColor)

  local hover = btn:CreateTexture(nil, "ARTWORK")
  hover:SetAllPoints(btn)
  Theme.ApplyColor(hover, Theme.COLORS.HOVER_BG)
  hover:Hide()

  local borders = Theme.ApplyBorder(btn, borderColor)

  local label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  label:SetPoint("LEFT", btn, "LEFT", 4, 0)
  label:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
  label:SetJustifyH("CENTER")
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
      Theme.SetBorderColor(borders, Theme.COLORS.ACCENT_GOLD)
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
    Theme.COLORS.TEXT_NORMAL
  )
end

function Theme.CreateDangerButton(parent, width, height, text)
  return buildStyledButton(
    parent,
    width,
    height,
    text,
    Theme.COLORS.BTN_DANGER_BG,
    Theme.COLORS.BTN_DANGER_BORDER,
    Theme.COLORS.TEXT_NORMAL
  )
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

local CHROME_BORDER_KEYS = {
  "TopLeftCorner",
  "TopRightCorner",
  "BottomLeftCorner",
  "BottomRightCorner",
  "TopEdge",
  "BottomEdge",
  "LeftEdge",
  "RightEdge",
  "TopBorder",
  "BottomBorder",
  "LeftBorder",
  "RightBorder",
  "TopTileStreaks",
  "TitleBg",
  "InsetBorderTop",
  "InsetBorderBottom",
  "InsetBorderLeft",
  "InsetBorderRight",
  "InsetBorderTopLeft",
  "InsetBorderTopRight",
  "InsetBorderBottomLeft",
  "InsetBorderBottomRight",
}

local function tintTexture(tex, color)
  if type(tex) == "table" and type(tex.SetVertexColor) == "function" then
    tex:SetVertexColor(color[1], color[2], color[3], color[4] == nil and 1 or color[4])
  end
end

local function tintNamedChrome(container, borderColor, bgColor)
  if type(container) ~= "table" then
    return
  end
  for i = 1, #CHROME_BORDER_KEYS do
    tintTexture(container[CHROME_BORDER_KEYS[i]], borderColor)
  end
  tintTexture(container.Bg, bgColor)
  tintTexture(container.Center, bgColor)
end

local function tintNineSlice(nineSlice, borderColor, bgColor)
  if type(nineSlice) ~= "table" then
    return
  end
  if type(nineSlice.GetRegions) == "function" then
    local regions = { nineSlice:GetRegions() }
    for i = 1, #regions do
      local region = regions[i]
      local isTex = type(region) == "table"
        and type(region.GetObjectType) == "function"
        and region:GetObjectType() == "Texture"
      if isTex then
        if region == nineSlice.Center or region == nineSlice.Bg then
          tintTexture(region, bgColor)
        else
          tintTexture(region, borderColor)
        end
      end
    end
  end
  tintNamedChrome(nineSlice, borderColor, bgColor)
end

function Theme.TintChrome(frame, borderColor, bgColor)
  if type(frame) ~= "table" then
    return
  end
  local bCol = type(borderColor) == "table" and borderColor or Theme.COLORS.CHROME_BORDER_TINT
  local bgCol = type(bgColor) == "table" and bgColor or Theme.COLORS.CHROME_BG_TINT

  tintNineSlice(frame.NineSlice, bCol, bgCol)
  tintNamedChrome(frame, bCol, bgCol)
end
