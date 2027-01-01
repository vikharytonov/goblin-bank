local _, NS = ...

local LedgerTab = {}
NS.LedgerTab = LedgerTab

local SECONDS_PER_DAY = 86400
local ROW_HEIGHT = 22
local VISIBLE_ROWS = 13

local DIRECTION_OPTIONS = {
  { key = "all", label = "All" },
  { key = "income", label = "Income" },
  { key = "expense", label = "Expense" },
  { key = "transfers", label = "Transfers" },
}

local CATEGORY_ORDER = {
  "ah_sale",
  "vendor_sell",
  "loot",
  "quest",
  "mail_in",
  "trade_in",
  "other_in",
  "ah_buy",
  "ah_deposit",
  "vendor_buy",
  "repair",
  "mail_postage",
  "mail_out",
  "trade_out",
  "service",
  "other_out",
  "transfer_out",
  "transfer_in",
}

local function getCategoryLabel(cat)
  local meta = NS.GetCategoryMeta and NS.GetCategoryMeta(cat) or nil
  if meta and meta.label then
    return meta.label
  end
  return tostring(cat or "")
end

local function getEntryDirection(entry)
  local meta = NS.GetCategoryMeta and NS.GetCategoryMeta(entry.cat) or nil
  if meta and meta.direction then
    return meta.direction
  end
  if (entry.amount or 0) >= 0 then
    return "income"
  end
  return "expense"
end

local function matchesDirection(entry, directionFilter)
  if not directionFilter or directionFilter == "all" then
    return true
  end
  local dir = getEntryDirection(entry)
  if directionFilter == "transfers" or directionFilter == "internal" then
    return dir == "internal"
  end
  return dir == directionFilter
end

local function resolveDisplayItemName(itemID)
  if type(itemID) ~= "number" or itemID <= 0 then
    return nil
  end
  if type(C_Item) == "table" and type(C_Item.GetItemNameByID) == "function" then
    local name = C_Item.GetItemNameByID(itemID)
    if type(name) == "string" and name ~= "" then
      return name
    end
  end
  if type(GetItemInfo) == "function" then
    local name = GetItemInfo(itemID)
    if type(name) == "string" and name ~= "" then
      return name
    end
  end
  return "Item #" .. tostring(itemID)
end

local function formatEntryDetails(entry)
  local parts = {}
  local displayName = (type(entry.itemName) == "string" and entry.itemName ~= "")
    and entry.itemName
    or resolveDisplayItemName(entry.itemID)
  if type(displayName) == "string" and displayName ~= "" then
    if type(entry.qty) == "number" and entry.qty > 1 then
      parts[#parts + 1] = string.format("%s x%d", displayName, entry.qty)
    else
      parts[#parts + 1] = displayName
    end
  end
  if type(entry.counterparty) == "string" and entry.counterparty ~= "" then
    parts[#parts + 1] = entry.counterparty
  end
  if type(entry.note) == "string" and entry.note ~= "" then
    parts[#parts + 1] = entry.note
  end
  if #parts == 0 then
    local srcLabel = NS.GetSourceLabel and NS.GetSourceLabel(entry.source) or nil
    return srcLabel or getCategoryLabel(entry.cat)
  end
  return table.concat(parts, " - ")
end

local function matchesSearch(entry, needleLower)
  if not needleLower or needleLower == "" then
    return true
  end
  local fields = {
    entry.itemName,
    entry.counterparty,
    entry.char,
    entry.note,
    entry.source,
    getCategoryLabel(entry.cat),
  }
  for i = 1, #fields do
    local val = fields[i]
    if type(val) == "string" and val ~= "" then
      if string.find(string.lower(val), needleLower, 1, true) then
        return true
      end
    end
  end
  return false
end

local function resolvePeriodBounds(period, nowTs)
  local resolved = period or "all"
  if resolved == "all" then
    return nil, nowTs
  end
  local anchor = nowTs or (type(time) == "function" and time() or 0)
  if resolved == "today" then
    return math.floor(anchor / SECONDS_PER_DAY) * SECONDS_PER_DAY, anchor
  elseif resolved == "7d" then
    return anchor - (7 * SECONDS_PER_DAY), anchor
  elseif resolved == "30d" then
    return anchor - (30 * SECONDS_PER_DAY), anchor
  elseif resolved == "60d" then
    return anchor - (60 * SECONDS_PER_DAY), anchor
  end
  return nil, anchor
end

local function sortEntriesReverseChron(a, b)
  local ta = type(a.ts) == "number" and a.ts or 0
  local tb = type(b.ts) == "number" and b.ts or 0
  if ta ~= tb then
    return ta > tb
  end
  return (a.id or 0) > (b.id or 0)
end

local function normalizeCharFilter(charOpt)
  if type(charOpt) == "string" and charOpt ~= "" then
    return charOpt
  end
  if type(charOpt) == "table" then
    return charOpt
  end
  return nil
end

local function matchesCharFilter(charFilter, charName)
  if charFilter == nil then
    return true
  end
  if type(charFilter) == "string" then
    return charName == charFilter
  end
  return charName ~= nil and charFilter[charName] == true
end

local function charFiltersEqual(a, b)
  if a == b then
    return true
  end
  if type(a) ~= "table" or type(b) ~= "table" then
    return false
  end
  for k, v in pairs(a) do
    if b[k] ~= v then
      return false
    end
  end
  for k, v in pairs(b) do
    if a[k] ~= v then
      return false
    end
  end
  return true
end

function LedgerTab.FilterEntries(realmDB, opts)
  if type(realmDB) ~= "table" or type(realmDB.ledger) ~= "table" then
    return {}
  end

  local options = type(opts) == "table" and opts or {}
  local startTs, endTs = resolvePeriodBounds(options.period, options.nowTs)
  local charFilter = normalizeCharFilter(options.char)
  local dirFilter = options.direction
  local catFilter = type(options.category) == "string" and options.category ~= "" and options.category or nil
  local needle = type(options.search) == "string" and options.search ~= "" and string.lower(options.search) or nil

  local out = {}
  local ledger = realmDB.ledger
  for i = 1, #ledger do
    local entry = ledger[i]
    if type(entry) == "table" then
      local ok = true
      if not matchesCharFilter(charFilter, entry.char) then
        ok = false
      end
      if ok and catFilter and entry.cat ~= catFilter then
        ok = false
      end
      if ok and not matchesDirection(entry, dirFilter) then
        ok = false
      end
      if ok and (startTs ~= nil or endTs ~= nil) then
        local ts = entry.ts
        if type(ts) ~= "number" then
          ok = false
        elseif startTs ~= nil and ts < startTs then
          ok = false
        elseif endTs ~= nil and ts > endTs then
          ok = false
        end
      end
      if ok and not matchesSearch(entry, needle) then
        ok = false
      end
      if ok then
        out[#out + 1] = entry
      end
    end
  end

  table.sort(out, sortEntriesReverseChron)
  return out
end

function LedgerTab.SumEntries(entries)
  if type(entries) ~= "table" then
    return 0
  end
  local total = 0
  for i = 1, #entries do
    local entry = entries[i]
    if type(entry) == "table" and type(entry.amount) == "number" then
      if NS.Money and NS.Money.Add then
        total = NS.Money.Add(total, entry.amount)
      else
        total = total + entry.amount
      end
    end
  end
  return total
end

local function formatLedgerDate(ts)
  if type(ts) ~= "number" then
    return "-"
  end
  if NS.FormatUTCDate then
    return NS.FormatUTCDate(ts)
  end
  return tostring(ts)
end

local function formatSignedMoney(amount)
  if NS.Money and NS.Money.FormatSignedColored then
    return NS.Money.FormatSignedColored(amount or 0)
  end
  return tostring(amount or 0) .. "c"
end

local function createLedgerRow(parent, yOffset)
  local row = CreateFrame("Frame", nil, parent)
  row:SetSize(578, ROW_HEIGHT)
  row:SetPoint("TOPLEFT", parent, "TOPLEFT", 2, yOffset)

  local bg = row:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(row)
  if NS.Theme and NS.Theme.ApplyColor then
    NS.Theme.ApplyColor(bg, NS.Theme.COLORS.ROW_ODD)
  else
    bg:SetColorTexture(0.09, 0.09, 0.095, 0.48)
  end

  local dateFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  dateFs:SetPoint("LEFT", row, "LEFT", 4, 0)
  dateFs:SetWidth(66)
  dateFs:SetJustifyH("LEFT")

  local charFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  charFs:SetPoint("LEFT", dateFs, "RIGHT", 6, 0)
  charFs:SetWidth(104)
  charFs:SetJustifyH("LEFT")
  if charFs.SetWordWrap then
    charFs:SetWordWrap(false)
  end

  local catFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  catFs:SetPoint("LEFT", charFs, "RIGHT", 6, 0)
  catFs:SetWidth(94)
  catFs:SetJustifyH("LEFT")

  local detailsFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  detailsFs:SetPoint("LEFT", catFs, "RIGHT", 6, 0)
  detailsFs:SetWidth(178)
  detailsFs:SetJustifyH("LEFT")
  if detailsFs.SetWordWrap then
    detailsFs:SetWordWrap(false)
  end

  local amountFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  amountFs:SetPoint("RIGHT", row, "RIGHT", -6, 0)
  amountFs:SetWidth(104)
  amountFs:SetJustifyH("RIGHT")

  row._bg = bg
  row._dateFs = dateFs
  row._charFs = charFs
  row._catFs = catFs
  row._detailsFs = detailsFs
  row._amountFs = amountFs
  row:Hide()
  return row
end

function LedgerTab.Build(parent)
  local panel = CreateFrame("Frame", nil, parent)
  panel:SetAllPoints(parent)

  -- Left AH-style sidebar for Direction filters
  local sidebar = CreateFrame("Frame", nil, panel)
  sidebar:SetWidth(138)
  sidebar:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -2)
  sidebar:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 26)
  local sidebarBg = sidebar:CreateTexture(nil, "BACKGROUND")
  sidebarBg:SetAllPoints(sidebar)
  if NS.Theme and NS.Theme.ApplyColor then
    NS.Theme.ApplyColor(sidebarBg, NS.Theme.COLORS.SUBPANEL_BG)
    NS.Theme.ApplyBorder(sidebar, NS.Theme.COLORS.BORDER_SUBTLE)
  else
    sidebarBg:SetColorTexture(0.095, 0.095, 0.10, 0.92)
  end

  local sideHeader = sidebar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  sideHeader:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 8, -7)
  sideHeader:SetText("Transactions")
  if NS.Theme and NS.Theme.ApplyTextColor then
    NS.Theme.ApplyTextColor(sideHeader, NS.Theme.COLORS.ACCENT_GOLD)
  end

  local filterDirection = "all"
  local filterCategory = nil
  local filterSearch = ""
  local currentState = nil
  local filteredEntries = {}
  local lastRealmDB = nil
  local lastPeriod = nil
  local lastChar = nil

  local dirButtons = {}
  for i = 1, #DIRECTION_OPTIONS do
    local opt = DIRECTION_OPTIONS[i]
    local btn
    if NS.Theme and NS.Theme.CreateSidebarButton then
      btn = NS.Theme.CreateSidebarButton(sidebar, 126, 22, opt.label, false)
    elseif NS.Theme and NS.Theme.CreateFlatButton then
      btn = NS.Theme.CreateFlatButton(sidebar, 126, 22, opt.label)
    else
      btn = CreateFrame("Button", nil, sidebar, "UIPanelButtonTemplate")
      btn:SetSize(126, 22)
      btn:SetText(opt.label)
    end
    btn:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 6, -26 - ((i - 1) * 25))
    dirButtons[opt.key] = btn
  end

  -- Right-side top toolbar: Native SearchBox + Silver Category Filter Dropdown
  local searchBox
  if NS.Theme and NS.Theme.CreateSearchBox then
    searchBox = NS.Theme.CreateSearchBox(panel, "GoblinBankLedgerSearchBox", 310, 20, "Search")
  else
    searchBox = CreateFrame("EditBox", "GoblinBankLedgerSearchBox", panel, "InputBoxTemplate")
    searchBox:SetSize(310, 20)
    searchBox:SetAutoFocus(false)
  end
  searchBox:SetPoint("TOPLEFT", panel, "TOPLEFT", 150, -3)

  local catButton
  if NS.Theme and NS.Theme.CreateFilterButton then
    catButton = NS.Theme.CreateFilterButton(panel, 174, 22, "All Categories")
  elseif NS.Theme and NS.Theme.CreateFlatButton then
    catButton = NS.Theme.CreateFlatButton(panel, 174, 22, "All Categories")
  else
    catButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    catButton:SetSize(174, 22)
    catButton:SetText("All Categories")
  end
  catButton:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -2, -2)

  local catPopup = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
  catPopup:SetPoint("TOPRIGHT", catButton, "BOTTOMRIGHT", 0, -2)
  catPopup:SetFrameStrata("DIALOG")
  catPopup:SetFrameLevel(panel:GetFrameLevel() + 20)
  catPopup:EnableMouse(true)
  catPopup:Hide()
  if NS.Theme and NS.Theme.StylePopupFrame then
    NS.Theme.StylePopupFrame(catPopup)
  else
    local popupBg = catPopup:CreateTexture(nil, "BACKGROUND")
    popupBg:SetAllPoints(catPopup)
    popupBg:SetColorTexture(0.05, 0.05, 0.05, 0.96)
  end

  local catPopupHeader = catPopup:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  catPopupHeader:SetPoint("TOPLEFT", catPopup, "TOPLEFT", 10, -7)
  catPopupHeader:SetText("Category")
  if NS.Theme and NS.Theme.ApplyTextColor then
    NS.Theme.ApplyTextColor(catPopupHeader, NS.Theme.COLORS.ACCENT_GOLD)
  end

  -- Table header & background container (matches AH column headers)
  local headerBar
  if NS.Theme and NS.Theme.CreateColumnHeader then
    headerBar = NS.Theme.CreateColumnHeader(panel, 606, 20)
  else
    headerBar = CreateFrame("Frame", nil, panel)
    headerBar:SetSize(606, 20)
    local headerBg = headerBar:CreateTexture(nil, "BACKGROUND")
    headerBg:SetAllPoints(headerBar)
    headerBg:SetColorTexture(0.165, 0.162, 0.158, 0.96)
  end
  headerBar:SetPoint("TOPLEFT", panel, "TOPLEFT", 146, -28)

  local hDate = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hDate:SetPoint("LEFT", headerBar, "LEFT", 6, 0)
  hDate:SetWidth(66)
  hDate:SetJustifyH("LEFT")
  hDate:SetText("Date")

  local hChar = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hChar:SetPoint("LEFT", hDate, "RIGHT", 6, 0)
  hChar:SetWidth(104)
  hChar:SetJustifyH("LEFT")
  hChar:SetText("Char")

  local hCat = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hCat:SetPoint("LEFT", hChar, "RIGHT", 6, 0)
  hCat:SetWidth(94)
  hCat:SetJustifyH("LEFT")
  hCat:SetText("Category")

  local hDetails = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hDetails:SetPoint("LEFT", hCat, "RIGHT", 6, 0)
  hDetails:SetWidth(178)
  hDetails:SetJustifyH("LEFT")
  hDetails:SetText("Details")

  local hAmount = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hAmount:SetPoint("RIGHT", headerBar, "RIGHT", -30, 0)
  hAmount:SetWidth(104)
  hAmount:SetJustifyH("RIGHT")
  hAmount:SetText("Amount")

  if NS.Theme and NS.Theme.AddHeaderDivider then
    NS.Theme.AddHeaderDivider(headerBar, hDate, 2)
    NS.Theme.AddHeaderDivider(headerBar, hChar, 2)
    NS.Theme.AddHeaderDivider(headerBar, hCat, 2)
    NS.Theme.AddHeaderDivider(headerBar, hDetails, 2)
  end

  local tableArea = CreateFrame("Frame", nil, panel)
  tableArea:SetPoint("TOPLEFT", panel, "TOPLEFT", 146, -50)
  tableArea:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 26)
  local tableBg = tableArea:CreateTexture(nil, "BACKGROUND")
  tableBg:SetAllPoints(tableArea)
  if NS.Theme and NS.Theme.ApplyColor then
    NS.Theme.ApplyColor(tableBg, NS.Theme.COLORS.SUBPANEL_BG)
    NS.Theme.ApplyBorder(tableArea, NS.Theme.COLORS.BORDER_SUBTLE)
  end

  local footerBar = CreateFrame("Frame", nil, panel)
  footerBar:SetHeight(22)
  footerBar:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 2)
  footerBar:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 2)

  local footerBg = footerBar:CreateTexture(nil, "BACKGROUND")
  footerBg:SetAllPoints(footerBar)
  if NS.Theme and NS.Theme.ApplyColor then
    NS.Theme.ApplyColor(footerBg, NS.Theme.COLORS.FOOTER_BG)
    if NS.Theme.ApplyBorder then
      NS.Theme.ApplyBorder(footerBar, NS.Theme.COLORS.BORDER_SUBTLE)
    end
  else
    footerBg:SetColorTexture(0.18, 0.13, 0.085, 0.88)
  end

  local footerLabelFs = footerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  footerLabelFs:SetPoint("LEFT", footerBar, "LEFT", 6, 0)
  footerLabelFs:SetJustifyH("LEFT")

  local footerAmountFs = footerBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  footerAmountFs:SetPoint("RIGHT", footerBar, "RIGHT", -30, 0)
  footerAmountFs:SetWidth(140)
  footerAmountFs:SetJustifyH("RIGHT")

  local scrollFrame = CreateFrame("ScrollFrame", "GoblinBankLedgerScrollFrame", tableArea, "FauxScrollFrameTemplate")
  scrollFrame:SetPoint("TOPLEFT", tableArea, "TOPLEFT", 0, 0)
  scrollFrame:SetPoint("BOTTOMRIGHT", tableArea, "BOTTOMRIGHT", -24, 0)

  local emptyLabel = tableArea:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  emptyLabel:SetPoint("CENTER", tableArea, "CENTER", 0, 0)
  emptyLabel:SetWidth(520)
  emptyLabel:SetJustifyH("CENTER")
  emptyLabel:SetText("No transactions match the current filters.")
  emptyLabel:Hide()

  local rowPool = {}
  for i = 1, VISIBLE_ROWS do
    rowPool[i] = createLedgerRow(tableArea, -((i - 1) * ROW_HEIGHT))
  end

  local function updateDirectionButtons()
    for key, btn in pairs(dirButtons) do
      if key == filterDirection then
        btn:Disable()
      else
        btn:Enable()
      end
    end
  end

  local function updateCategoryButtonText()
    local label = filterCategory and getCategoryLabel(filterCategory) or "All Categories"
    catButton:SetText(label)
  end

  local function updateRows()
    local total = #filteredEntries
    local netCopper = LedgerTab.SumEntries(filteredEntries)
    local unitWord = total == 1 and "entry" or "entries"
    footerLabelFs:SetText(string.format("Total (%d %s)", total, unitWord))
    footerAmountFs:SetText(formatSignedMoney(netCopper))

    if type(FauxScrollFrame_Update) == "function" then
      FauxScrollFrame_Update(scrollFrame, total, VISIBLE_ROWS, ROW_HEIGHT)
    end
    local offset = type(FauxScrollFrame_GetOffset) == "function" and FauxScrollFrame_GetOffset(scrollFrame) or 0

    if total == 0 then
      for i = 1, VISIBLE_ROWS do
        rowPool[i]:Hide()
      end
      emptyLabel:Show()
      return
    end

    emptyLabel:Hide()
    for i = 1, VISIBLE_ROWS do
      local row = rowPool[i]
      local entry = filteredEntries[offset + i]
      if entry then
        row._dateFs:SetText(formatLedgerDate(entry.ts))
        row._charFs:SetText(tostring(entry.char or ""))
        row._catFs:SetText(getCategoryLabel(entry.cat))
        row._detailsFs:SetText(formatEntryDetails(entry))
        row._amountFs:SetText(formatSignedMoney(entry.amount))
        if i % 2 == 0 then
          if NS.Theme and NS.Theme.ApplyColor then
            NS.Theme.ApplyColor(row._bg, NS.Theme.COLORS.ROW_EVEN)
          else
            row._bg:SetColorTexture(0.16, 0.115, 0.078, 0.52)
          end
        else
          if NS.Theme and NS.Theme.ApplyColor then
            NS.Theme.ApplyColor(row._bg, NS.Theme.COLORS.ROW_ODD)
          else
            row._bg:SetColorTexture(0.11, 0.08, 0.055, 0.52)
          end
        end
        row:Show()
      else
        row:Hide()
      end
    end
  end

  local function resetScrollAndApplyFilters()
    if not currentState or not currentState.realmDB then
      filteredEntries = {}
    else
      filteredEntries = LedgerTab.FilterEntries(currentState.realmDB, {
        period = currentState.period,
        char = currentState.charFilter,
        nowTs = currentState.nowTs,
        direction = filterDirection,
        category = filterCategory,
        search = filterSearch,
      })
    end
    if type(FauxScrollFrame_OnVerticalScroll) == "function" then
      FauxScrollFrame_OnVerticalScroll(scrollFrame, 0, ROW_HEIGHT, updateRows)
    else
      scrollFrame:SetVerticalScroll(0)
      scrollFrame.offset = 0
      updateRows()
    end
  end

  scrollFrame:SetScript("OnVerticalScroll", function(self, offset)
    if type(FauxScrollFrame_OnVerticalScroll) == "function" then
      FauxScrollFrame_OnVerticalScroll(self, offset, ROW_HEIGHT, updateRows)
    end
  end)

  searchBox:SetScript("OnEscapePressed", function(self)
    self:ClearFocus()
  end)
  searchBox:SetScript("OnTextChanged", function(self)
    filterSearch = self:GetText() or ""
    resetScrollAndApplyFilters()
  end)

  for key, btn in pairs(dirButtons) do
    btn:SetScript("OnClick", function()
      filterDirection = key
      updateDirectionButtons()
      resetScrollAndApplyFilters()
    end)
  end

  -- Build 2-column bounded category popup menu
  local catOptions = {
    { key = nil, label = "All Categories" },
  }
  for i = 1, #CATEGORY_ORDER do
    local cat = CATEGORY_ORDER[i]
    catOptions[#catOptions + 1] = { key = cat, label = getCategoryLabel(cat) }
  end

  local popupCols = 2
  local popupRows = math.ceil(#catOptions / popupCols)
  local popupItemW = 152
  local popupItemH = 20
  catPopup:SetSize((popupCols * popupItemW) + 16, (popupRows * popupItemH) + 28)

  local catPopupButtons = {}
  for i = 1, #catOptions do
    local opt = catOptions[i]
    local colIdx = (i - 1) % popupCols
    local rowIdx = math.floor((i - 1) / popupCols)
    local pBtn = CreateFrame("Button", nil, catPopup)
    pBtn:SetSize(popupItemW, popupItemH)
    pBtn:SetPoint("TOPLEFT", catPopup, "TOPLEFT", 8 + (colIdx * popupItemW), -22 - (rowIdx * popupItemH))
    pBtn:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    local fs = pBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", pBtn, "LEFT", 4, 0)
    fs:SetWidth(popupItemW - 8)
    fs:SetJustifyH("LEFT")
    pBtn._labelFs = fs
    pBtn:SetScript("OnClick", function()
      filterCategory = opt.key
      catPopup:Hide()
      updateCategoryButtonText()
      resetScrollAndApplyFilters()
    end)
    catPopupButtons[i] = { btn = pBtn, opt = opt }
  end

  local function refreshPopupLabels()
    for i = 1, #catPopupButtons do
      local item = catPopupButtons[i]
      local prefix = filterCategory == item.opt.key and "* " or "  "
      item.btn._labelFs:SetText(prefix .. item.opt.label)
    end
  end

  catButton:SetScript("OnClick", function()
    if catPopup:IsShown() then
      catPopup:Hide()
    else
      refreshPopupLabels()
      catPopup:Show()
    end
  end)

  panel:SetScript("OnHide", function()
    catPopup:Hide()
  end)

  updateDirectionButtons()
  updateCategoryButtonText()

  local function refresh(state)
    local st = type(state) == "table" and state or {}
    local nowTs = st.nowTs or (type(time) == "function" and time() or 0)
    local period = st.period or "7d"

    local scopeChanged = (st.realmDB ~= lastRealmDB)
      or (period ~= lastPeriod)
      or not charFiltersEqual(st.charFilter, lastChar)
    lastRealmDB = st.realmDB
    lastPeriod = period
    lastChar = st.charFilter

    currentState = {
      db = st.db,
      realmDB = st.realmDB,
      charFilter = st.charFilter,
      period = period,
      nowTs = nowTs,
    }

    if scopeChanged then
      resetScrollAndApplyFilters()
    elseif not st.realmDB then
      filteredEntries = {}
      updateRows()
    else
      filteredEntries = LedgerTab.FilterEntries(st.realmDB, {
        period = period,
        char = st.charFilter,
        nowTs = nowTs,
        direction = filterDirection,
        category = filterCategory,
        search = filterSearch,
      })
      updateRows()
    end
  end

  return {
    frame = panel,
    Refresh = refresh,
  }
end

if NS.MainFrame and NS.MainFrame.RegisterTab then
  NS.MainFrame.RegisterTab("ledger", LedgerTab.Build)
end
