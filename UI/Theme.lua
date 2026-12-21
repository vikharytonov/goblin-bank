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
  BORDER = { 0.58, 0.43, 0.25, 0.88 },
  BORDER_SUBTLE = { 0.36, 0.27, 0.17, 0.68 },
  GRID_LINE = { 0.36, 0.27, 0.17, 0.32 },
  CHROME_BORDER_TINT = { 0.84, 0.62, 0.35, 1.0 },
  CHROME_BG_TINT = { 0.38, 0.29, 0.20, 1.0 },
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
