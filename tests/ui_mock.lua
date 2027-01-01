-- Isolated WoW Classic / WoW: Forever UI & FrameXML mock harness for offline UI tests.
-- Uses loadfile + setfenv so tests never mutate _G.

local UIMock = {}

local function parsePointArgs(...)
  local n = select("#", ...)
  local point = select(1, ...)
  if n == 1 then
    return point, nil, point, 0, 0
  end
  local second = select(2, ...)
  if type(second) == "number" then
    local y = select(3, ...) or 0
    return point, nil, point, second, y
  end
  if n == 2 then
    return point, second, point, 0, 0
  end
  local third = select(3, ...)
  if type(third) == "number" then
    local y = select(4, ...) or 0
    return point, second, point, third, y
  end
  local x = select(4, ...) or 0
  local y = select(5, ...) or 0
  return point, second, third or point, x, y
end

local function addCommonRegionMethods(region)
  function region:SetSize(w, h)
    self._width = w or 0
    self._height = h or 0
  end

  function region:GetSize()
    return self._width, self._height
  end

  function region:SetWidth(w)
    self._width = w or 0
  end

  function region:GetWidth()
    return self._width
  end

  function region:SetHeight(h)
    self._height = h or 0
  end

  function region:GetHeight()
    return self._height
  end

  function region:ClearAllPoints()
    self._points = {}
  end

  function region:SetPoint(...)
    local point, relTo, relPoint, x, y = parsePointArgs(...)
    local target = relTo or self._parent
    self._points[#self._points + 1] = {
      point = point,
      relTo = target,
      relPoint = relPoint,
      x = x,
      y = y,
    }
  end

  function region:SetAllPoints(target)
    local rel = target or self._parent
    self._points = {
      { point = "TOPLEFT", relTo = rel, relPoint = "TOPLEFT", x = 0, y = 0 },
      { point = "BOTTOMRIGHT", relTo = rel, relPoint = "BOTTOMRIGHT", x = 0, y = 0 },
    }
  end

  function region:GetNumPoints()
    return #self._points
  end

  function region:GetPoint(index)
    local p = self._points[index or 1]
    if not p then
      return nil
    end
    return p.point, p.relTo, p.relPoint, p.x, p.y
  end

  function region:SetAlpha(alpha)
    self._alpha = alpha or 1
  end

  function region:GetAlpha()
    return self._alpha
  end

  function region:IsShown()
    return self._shown == true
  end

  function region:GetParent()
    return self._parent
  end
end

local function createMockTexture(parent, name, layer, inherits)
  local tex = {
    _kind = "Texture",
    _name = name,
    _layer = layer,
    _inherits = inherits,
    _parent = parent,
    _shown = true,
    _width = 0,
    _height = 0,
    _points = {},
    _alpha = 1,
    _color = nil,
    _vertexColor = nil,
    _texture = nil,
    _blendMode = nil,
    _texCoord = nil,
  }

  addCommonRegionMethods(tex)

  function tex:Show()
    self._shown = true
  end

  function tex:Hide()
    self._shown = false
  end

  function tex:SetColorTexture(r, g, b, a)
    self._color = { r, g, b, a == nil and 1 or a }
  end

  function tex:GetColorTexture()
    if not self._color then
      return nil
    end
    return self._color[1], self._color[2], self._color[3], self._color[4]
  end

  function tex:SetTexture(path)
    self._texture = path
  end

  function tex:GetTexture()
    return self._texture
  end

  function tex:SetVertexColor(r, g, b, a)
    self._vertexColor = { r, g, b, a == nil and 1 or a }
  end

  function tex:GetVertexColor()
    if not self._vertexColor then
      return 1, 1, 1, 1
    end
    return self._vertexColor[1], self._vertexColor[2], self._vertexColor[3], self._vertexColor[4]
  end

  function tex:SetBlendMode(mode)
    self._blendMode = mode
  end

  function tex:SetTexCoord(left, right, top, bottom)
    self._texCoord = { left, right, top, bottom }
  end

  return tex
end

local function createMockFontString(parent, name, layer, inherits)
  local fs = {
    _kind = "FontString",
    _name = name,
    _layer = layer,
    _inherits = inherits,
    _parent = parent,
    _shown = true,
    _width = 0,
    _height = 0,
    _points = {},
    _alpha = 1,
    _text = "",
    _justifyH = "CENTER",
    _justifyV = "MIDDLE",
    _textColor = nil,
    _wordWrap = true,
  }

  addCommonRegionMethods(fs)

  function fs:Show()
    self._shown = true
  end

  function fs:Hide()
    self._shown = false
  end

  function fs:SetText(text)
    self._text = text == nil and "" or tostring(text)
  end

  function fs:GetText()
    return self._text
  end

  function fs:SetJustifyH(justify)
    self._justifyH = justify
  end

  function fs:SetJustifyV(justify)
    self._justifyV = justify
  end

  function fs:SetTextColor(r, g, b, a)
    self._textColor = { r, g, b, a == nil and 1 or a }
  end

  function fs:GetTextColor()
    if not self._textColor then
      return 1, 1, 1, 1
    end
    return self._textColor[1], self._textColor[2], self._textColor[3], self._textColor[4]
  end

  function fs:SetWordWrap(wrap)
    self._wordWrap = wrap == true
  end

  function fs.SetNonSpaceWrap()
  end

  function fs.SetFontObject()
  end

  return fs
end

local function createMockFrame(state, env, frameType, name, parent, template)
  local frame = {
    _kind = "Frame",
    _type = frameType or "Frame",
    _name = name,
    _parent = parent,
    _template = template,
    _shown = true,
    _enabled = true,
    _checked = false,
    _width = 0,
    _height = 0,
    _points = {},
    _alpha = 1,
    _strata = "MEDIUM",
    _level = 1,
    _text = "",
    _autoFocus = true,
    _focused = false,
    _value = 0,
    _minValue = 0,
    _maxValue = 1,
    _verticalScroll = 0,
    offset = 0,
    children = {},
    textures = {},
    fontStrings = {},
    scripts = {},
    _events = {},
    _mouseEnabled = false,
    _movable = false,
    _clampedToScreen = false,
    _highlightTexture = nil,
  }

  addCommonRegionMethods(frame)

  function frame:Show()
    local wasShown = self._shown
    self._shown = true
    if not wasShown and type(self.scripts.OnShow) == "function" then
      self.scripts.OnShow(self)
    end
  end

  function frame:Hide()
    local wasShown = self._shown
    self._shown = false
    if wasShown and type(self.scripts.OnHide) == "function" then
      self.scripts.OnHide(self)
    end
  end

  function frame:IsVisible()
    local cur = self
    while cur do
      if not cur:IsShown() then
        return false
      end
      cur = cur._parent
    end
    return true
  end

  function frame:Enable()
    self._enabled = true
  end

  function frame:Disable()
    self._enabled = false
  end

  function frame:SetEnabled(enabled)
    self._enabled = enabled == true
  end

  function frame:IsEnabled()
    return self._enabled == true
  end

  function frame:SetChecked(checked)
    self._checked = (checked == true or checked == 1)
  end

  function frame:GetChecked()
    return self._checked == true
  end

  function frame:SetText(text)
    self._text = text == nil and "" or tostring(text)
  end

  function frame:GetText()
    return self._text
  end

  function frame:SetAutoFocus(autoFocus)
    self._autoFocus = autoFocus == true
  end

  function frame:IsAutoFocus()
    return self._autoFocus == true
  end

  function frame:SetFocus()
    self._focused = true
  end

  function frame:ClearFocus()
    self._focused = false
  end

  function frame:HasFocus()
    return self._focused == true
  end

  function frame:SetMaxLetters(n)
    self._maxLetters = n
  end

  function frame:SetCursorPosition(pos)
    self._cursorPos = pos
  end

  function frame.SetFontObject()
  end

  function frame.SetNormalFontObject()
  end

  function frame.SetHighlightFontObject()
  end

  function frame.SetDisabledFontObject()
  end

  function frame.SetTextColor()
  end

  function frame.SetJustifyH()
  end

  function frame.SetTextInsets()
  end

  function frame.HighlightText()
  end

  function frame:SetClipsChildren(clips)
    self._clipsChildren = clips == true
  end

  function frame:SetFrameStrata(strata)
    self._strata = strata
  end

  function frame:GetFrameStrata()
    return self._strata
  end

  function frame:SetFrameLevel(level)
    self._level = level
  end

  function frame:GetFrameLevel()
    return self._level
  end

  function frame:SetID(id)
    self._id = id
  end

  function frame:GetID()
    return self._id or 0
  end

  function frame:SetMovable(movable)
    self._movable = movable == true
  end

  function frame:EnableMouse(enabled)
    self._mouseEnabled = enabled == true
  end

  function frame:RegisterForDrag(...)
    self._dragButtons = { ... }
  end

  function frame:RegisterForClicks(...)
    self._clickButtons = { ... }
  end

  function frame:SetClampedToScreen(clamped)
    self._clampedToScreen = clamped == true
  end

  function frame.StartMoving()
  end

  function frame.StopMovingOrSizing()
  end

  function frame:SetHighlightTexture(tex, mode)
    self._highlightTexture = { tex = tex, mode = mode }
  end

  function frame:SetNormalTexture(tex)
    self._normalTexture = tex
  end

  function frame:SetPushedTexture(tex)
    self._pushedTexture = tex
  end

  function frame:SetBackdrop(backdrop)
    self._backdrop = backdrop
  end

  function frame:SetBackdropColor(r, g, b, a)
    self._backdropColor = { r, g, b, a }
  end

  function frame:SetBackdropBorderColor(r, g, b, a)
    self._backdropBorderColor = { r, g, b, a }
  end

  function frame:SetValue(value)
    self._value = value
  end

  function frame:GetValue()
    return self._value
  end

  function frame:SetMinMaxValues(minVal, maxVal)
    self._minValue = minVal
    self._maxValue = maxVal
  end

  function frame:SetVerticalScroll(offset)
    self._verticalScroll = offset or 0
  end

  function frame:GetVerticalScroll()
    return self._verticalScroll
  end

  function frame:SetScrollChild(child)
    self._scrollChild = child
  end

  function frame:SetScript(scriptName, handler)
    self.scripts[scriptName] = handler
  end

  function frame:GetScript(scriptName)
    return self.scripts[scriptName]
  end

  function frame.HasScript()
    return true
  end

  function frame:Click(buttonName, down)
    if not self._enabled then
      return
    end
    if self._type == "CheckButton" then
      self._checked = not self._checked
    end
    if type(self.scripts.OnClick) == "function" then
      self.scripts.OnClick(self, buttonName or "LeftButton", down)
    end
  end

  function frame:RegisterEvent(event)
    self._events[event] = true
  end

  function frame:UnregisterEvent(event)
    self._events[event] = nil
  end

  function frame:IsEventRegistered(event)
    return self._events[event] == true
  end

  function frame:FireEvent(event, ...)
    if self._events[event] and type(self.scripts.OnEvent) == "function" then
      self.scripts.OnEvent(self, event, ...)
    end
  end

  function frame:GetChildren()
    return unpack(self.children)
  end

  function frame:CreateTexture(texName, layer, inherits)
    local tex = createMockTexture(self, texName, layer, inherits)
    self.textures[#self.textures + 1] = tex
    if type(texName) == "string" and texName ~= "" then
      state.byName[texName] = tex
      env[texName] = tex
    end
    return tex
  end

  function frame:CreateFontString(fsName, layer, inherits)
    local fs = createMockFontString(self, fsName, layer, inherits)
    self.fontStrings[#self.fontStrings + 1] = fs
    if type(fsName) == "string" and fsName ~= "" then
      state.byName[fsName] = fs
      env[fsName] = fs
    end
    return fs
  end

  if template == "UICheckButtonTemplate" then
    local labelFs = frame:CreateFontString(name and (name .. "Text") or nil, "OVERLAY", "GameFontNormal")
    frame.text = labelFs
    frame.Text = labelFs
  end

  if type(parent) == "table" and type(parent.children) == "table" then
    parent.children[#parent.children + 1] = frame
  end

  state.frames[#state.frames + 1] = frame
  if type(name) == "string" and name ~= "" then
    state.byName[name] = frame
    env[name] = frame
  end

  return frame
end

local function createMockTooltip()
  local tooltip = {
    owner = nil,
    anchor = nil,
    lines = {},
    shown = false,
  }

  function tooltip:SetOwner(owner, anchor)
    self.owner = owner
    self.anchor = anchor
    self.lines = {}
  end

  function tooltip:IsOwned(owner)
    return self.owner == owner
  end

  function tooltip:ClearLines()
    self.lines = {}
  end

  function tooltip:SetText(text, r, g, b, a, wrap)
    self.lines = {
      { left = text, r = r, g = g, b = b, a = a, wrap = wrap },
    }
  end

  function tooltip:AddLine(text, r, g, b, wrap)
    self.lines[#self.lines + 1] = {
      left = text,
      r = r,
      g = g,
      b = b,
      wrap = wrap,
    }
  end

  function tooltip:AddDoubleLine(left, right, lr, lg, lb, rr, rg, rb)
    self.lines[#self.lines + 1] = {
      left = left,
      right = right,
      lr = lr,
      lg = lg,
      lb = lb,
      rr = rr,
      rg = rg,
      rb = rb,
    }
  end

  function tooltip:Show()
    self.shown = true
  end

  function tooltip:Hide()
    self.shown = false
  end

  function tooltip:IsShown()
    return self.shown == true
  end

  return tooltip
end

function UIMock.New(opts)
  local cfg = type(opts) == "table" and opts or {}

  local state = {
    nowTs = cfg.nowTs or 1797422400,
    charName = cfg.charName or "Mainchar",
    class = cfg.class or "WARRIOR",
    faction = cfg.faction or "Horde",
    realm = cfg.realm or "Doomhowl",
    money = cfg.money or 0,
    cursorX = cfg.cursorX or 1800,
    cursorY = cfg.cursorY or 980,
    frames = {},
    byName = {},
    activePopup = nil,
    shownPopups = {},
  }

  local env = {}
  setmetatable(env, { __index = _G })

  local uiParent = createMockFrame(state, env, "Frame", "UIParent", nil, nil)
  uiParent:SetSize(1920, 1080)

  local minimap = createMockFrame(state, env, "Frame", "Minimap", uiParent, nil)
  minimap:SetSize(140, 140)
  function minimap.GetCenter()
    return 1800, 980
  end
  function minimap.GetEffectiveScale()
    return 1
  end

  local tooltip = createMockTooltip()

  env.UIParent = uiParent
  env.Minimap = minimap
  env.GameTooltip = tooltip
  env.UISpecialFrames = {}
  env.SlashCmdList = {}
  env.StaticPopupDialogs = {}
  env.GoblinBankDB = cfg.db
  env.Auctionator = cfg.Auctionator
  env.aux = cfg.aux
  env.TSM_API = cfg.TSM_API
  env.C_Item = cfg.C_Item
  env.GetItemInfoInstant = cfg.GetItemInfoInstant
  env.GetItemInfo = cfg.GetItemInfo

  function env.CreateFrame(frameType, name, parent, template)
    return createMockFrame(state, env, frameType, name, parent, template)
  end

  function env.StaticPopup_Show(which, textArg1, textArg2, data)
    state.activePopup = which
    state.shownPopups[#state.shownPopups + 1] = {
      which = which,
      textArg1 = textArg1,
      textArg2 = textArg2,
      data = data,
    }
    return { which = which }
  end

  function env.FauxScrollFrame_Update(scrollFrame, numItems, numToDisplay, valueStep)
    if not scrollFrame then
      return false
    end
    scrollFrame._numItems = numItems or 0
    scrollFrame._numToDisplay = numToDisplay or 0
    scrollFrame._valueStep = valueStep or 1
    local maxOffset = math.max(0, scrollFrame._numItems - scrollFrame._numToDisplay)
    if (scrollFrame.offset or 0) > maxOffset then
      scrollFrame.offset = maxOffset
    elseif (scrollFrame.offset or 0) < 0 then
      scrollFrame.offset = 0
    end
    return scrollFrame._numItems > scrollFrame._numToDisplay
  end

  function env.FauxScrollFrame_GetOffset(scrollFrame)
    return scrollFrame and (scrollFrame.offset or 0) or 0
  end

  function env.FauxScrollFrame_OnVerticalScroll(scrollFrame, value, itemHeight, updateFn)
    if not scrollFrame then
      return
    end
    local scrollVal = value or 0
    local step = itemHeight or scrollFrame._valueStep or 1
    scrollFrame._verticalScroll = scrollVal
    scrollFrame.offset = math.max(0, math.floor((scrollVal / step) + 0.5))
    if type(updateFn) == "function" then
      updateFn(scrollFrame)
    end
  end

  function env.UnitName(unit)
    if unit == "player" then
      return state.charName
    end
    return nil
  end

  function env.UnitClass(unit)
    if unit == "player" then
      return state.class, state.class
    end
    return nil, nil
  end

  function env.UnitFactionGroup(unit)
    if unit == "player" then
      return state.faction, state.faction
    end
    return nil, nil
  end

  function env.GetRealmName()
    return state.realm
  end

  function env.GetMoney()
    return state.money
  end

  function env.GetCursorPosition()
    return state.cursorX, state.cursorY
  end

  function env.time()
    return state.nowTs
  end

  function env.wipe(tbl)
    if type(tbl) ~= "table" then
      return tbl
    end
    for k in pairs(tbl) do
      tbl[k] = nil
    end
    return tbl
  end

  env.tinsert = table.insert
  env.tremove = table.remove

  local mock = {
    state = state,
    env = env,
  }

  function mock:LoadUI(path, ns)
    local addonNS = ns or {}
    local chunk, loadErr = loadfile(path)
    if not chunk then
      error("failed to load UI module " .. path .. ": " .. tostring(loadErr), 2)
    end
    setfenv(chunk, self.env)
    chunk("GoblinBank", addonNS)
    return addonNS
  end

  function mock:ConfirmPopup(which)
    local key = which or self.state.activePopup
    local dialog = key and self.env.StaticPopupDialogs[key] or nil
    if not dialog then
      error("no StaticPopupDialogs entry for " .. tostring(key), 2)
    end
    self.state.activePopup = nil
    if type(dialog.OnAccept) == "function" then
      dialog.OnAccept(dialog)
    end
  end

  function mock:CancelPopup(which)
    local key = which or self.state.activePopup
    local dialog = key and self.env.StaticPopupDialogs[key] or nil
    self.state.activePopup = nil
    if dialog and type(dialog.OnCancel) == "function" then
      dialog.OnCancel(dialog)
    end
  end

  function mock:SetTime(ts)
    self.state.nowTs = ts
  end

  function mock:AdvanceTime(seconds)
    self.state.nowTs = self.state.nowTs + seconds
  end

  function mock:SetMoney(copper)
    self.state.money = copper
  end

  return mock
end

return UIMock
