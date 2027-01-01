local _, NS = ...

local AssetsTab = {}
NS.AssetsTab = AssetsTab

local ASSET_BUCKETS = { "bags", "bank", "mail", "auctions" }
local ROW_HEIGHT = 22
local VISIBLE_ROWS = 13

local LOCATION_OPTIONS = {
  { key = "all", label = "All" },
  { key = "bags", label = "Bags" },
  { key = "bank", label = "Bank" },
  { key = "mail", label = "Mail" },
  { key = "auctions", label = "Auctions" },
}

local LOCATION_LABELS = {
  bags = "Bags",
  bank = "Bank",
  mail = "Mail",
  auctions = "Auctions",
}

local EMPTY_TEXT = "No sellable assets recorded. Visit your bank, mailbox, or auction house to snapshot assets."

local overridePriceEnv = nil

function AssetsTab.SetPriceEnv(env)
  overridePriceEnv = env
end

local function getDefaultPriceEnv()
  if overridePriceEnv ~= nil then
    return overridePriceEnv
  end
  return {
    Auctionator = Auctionator,
    aux = aux,
    TSM_API = TSM_API,
  }
end

local function formatColored(copper)
  if NS.Money and NS.Money.FormatColored then
    return NS.Money.FormatColored(copper or 0)
  end
  return tostring(copper or 0) .. "c"
end

local function resolveRowPrice(itemID, vendorPrice, resolverOrEnv)
  if type(resolverOrEnv) == "function" then
    local ok, res = pcall(resolverOrEnv, itemID, vendorPrice)
    if ok and type(res) == "table" then
      return type(res.unitPrice) == "number" and res.unitPrice or 0,
        type(res.source) == "string" and res.source or "None"
    end
    return 0, "None"
  end

  if NS.PriceAdapters and NS.PriceAdapters.ResolvePrice then
    local res = NS.PriceAdapters.ResolvePrice(itemID, vendorPrice, resolverOrEnv)
    return res.unitPrice or 0, res.source or "None"
  end

  return 0, "None"
end

local function sortAssetRowsDesc(a, b)
  if a.totalValue ~= b.totalValue then
    return a.totalValue > b.totalValue
  end
  if a.name ~= b.name then
    return a.name < b.name
  end
  if a.owner ~= b.owner then
    return a.owner < b.owner
  end
  return a.location < b.location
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

function AssetsTab.BuildRows(realmDB, opts, resolverOrEnv)
  if type(realmDB) ~= "table" or type(realmDB.characters) ~= "table" then
    return {}
  end

  local options = type(opts) == "table" and opts or {}
  local charFilter = normalizeCharFilter(options.char)
  local locFilter = type(options.location) == "string"
    and options.location ~= ""
    and options.location ~= "all"
    and options.location
    or nil
  local needle = type(options.search) == "string" and options.search ~= "" and string.lower(options.search) or nil
  local resolver = resolverOrEnv or options.resolver or getDefaultPriceEnv()

  local rows = {}
  for charName, charDB in pairs(realmDB.characters) do
    if matchesCharFilter(charFilter, charName)
      and type(charDB) == "table"
      and type(charDB.assets) == "table" then
      for b = 1, #ASSET_BUCKETS do
        local loc = ASSET_BUCKETS[b]
        if locFilter == nil or loc == locFilter then
          local bucket = charDB.assets[loc]
          if type(bucket) == "table" then
            for itemID, item in pairs(bucket) do
              local count = type(item) == "table" and type(item.count) == "number" and item.count or 0
              if count > 0 then
                local itemName = type(item.name) == "string" and item.name ~= ""
                  and item.name
                  or ("Item #" .. tostring(itemID))
                local matches = true
                if needle then
                  local matchName = string.find(string.lower(itemName), needle, 1, true) ~= nil
                  local matchOwner = string.find(string.lower(charName), needle, 1, true) ~= nil
                  matches = matchName or matchOwner
                end
                if matches then
                  local unitPrice, source = resolveRowPrice(itemID, item.vendorPrice, resolver)
                  rows[#rows + 1] = {
                    itemID = itemID,
                    name = itemName,
                    owner = charName,
                    location = loc,
                    count = count,
                    unitPrice = unitPrice,
                    source = source,
                    totalValue = unitPrice * count,
                  }
                end
              end
            end
          end
        end
      end
    end
  end

  table.sort(rows, sortAssetRowsDesc)
  return rows
end

function AssetsTab.SumRows(rows)
  local total = 0
  if type(rows) ~= "table" then
    return 0
  end
  for i = 1, #rows do
    local row = rows[i]
    if type(row) == "table" and type(row.totalValue) == "number" then
      total = total + row.totalValue
    end
  end
  return total
end

function AssetsTab.BuildStatusText(realmDB, opts)
  if type(realmDB) ~= "table" or type(realmDB.characters) ~= "table" then
    return ""
  end
  local options = type(opts) == "table" and opts or {}
  local charFilter = normalizeCharFilter(options.char)

  local mailChars = {}
  local soldCount = 0
  for charName, charDB in pairs(realmDB.characters) do
    if matchesCharFilter(charFilter, charName) and type(charDB) == "table" then
      if charDB.hasPendingMail then
        mailChars[#mailChars + 1] = charName
      end
      if type(charDB.pendingSales) == "table" then
        for _, count in pairs(charDB.pendingSales) do
          if type(count) == "number" and count > 0 then
            soldCount = soldCount + count
          end
        end
      end
    end
  end

  local parts = {}
  if #mailChars == 1 then
    parts[#parts + 1] = "New mail: " .. mailChars[1]
  elseif #mailChars > 1 then
    parts[#parts + 1] = string.format("New mail: %d alts", #mailChars)
  end
  if soldCount > 0 then
    parts[#parts + 1] = string.format("AH sold: %d", soldCount)
  end
  return table.concat(parts, " | ")
end

local function createAssetRow(parent, yOffset)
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

  local iconTex = row:CreateTexture(nil, "ARTWORK")
  iconTex:SetSize(16, 16)
  iconTex:SetPoint("LEFT", row, "LEFT", 4, 0)
  if NS.Theme and NS.Theme.ApplyIconTexCoord then
    NS.Theme.ApplyIconTexCoord(iconTex)
  end
  iconTex:Hide()

  local nameFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  nameFs:SetPoint("LEFT", row, "LEFT", 24, 0)
  nameFs:SetWidth(120)
  nameFs:SetJustifyH("LEFT")
  if nameFs.SetWordWrap then
    nameFs:SetWordWrap(false)
  end

  local ownerFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ownerFs:SetPoint("LEFT", nameFs, "RIGHT", 6, 0)
  ownerFs:SetWidth(92)
  ownerFs:SetJustifyH("LEFT")
  if ownerFs.SetWordWrap then
    ownerFs:SetWordWrap(false)
  end

  local locFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  locFs:SetPoint("LEFT", ownerFs, "RIGHT", 6, 0)
  locFs:SetWidth(50)
  locFs:SetJustifyH("LEFT")

  local qtyFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  qtyFs:SetPoint("LEFT", locFs, "RIGHT", 6, 0)
  qtyFs:SetWidth(32)
  qtyFs:SetJustifyH("RIGHT")

  local unitFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  unitFs:SetPoint("LEFT", qtyFs, "RIGHT", 6, 0)
  unitFs:SetWidth(84)
  unitFs:SetJustifyH("RIGHT")

  local sourceFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  sourceFs:SetPoint("LEFT", unitFs, "RIGHT", 6, 0)
  sourceFs:SetWidth(44)
  sourceFs:SetJustifyH("CENTER")

  local totalFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  totalFs:SetPoint("RIGHT", row, "RIGHT", -6, 0)
  totalFs:SetWidth(94)
  totalFs:SetJustifyH("RIGHT")

  row._bg = bg
  row._iconTex = iconTex
  row._nameFs = nameFs
  row._ownerFs = ownerFs
  row._locFs = locFs
  row._qtyFs = qtyFs
  row._unitFs = unitFs
  row._sourceFs = sourceFs
  row._totalFs = totalFs
  row:Hide()
  return row
end

function AssetsTab.Build(parent)
  local panel = CreateFrame("Frame", nil, parent)
  panel:SetAllPoints(parent)

  -- Left AH-style sidebar for Location filters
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
  sideHeader:SetText("Location")
  if NS.Theme and NS.Theme.ApplyTextColor then
    NS.Theme.ApplyTextColor(sideHeader, NS.Theme.COLORS.ACCENT_GOLD)
  end

  local filterLocation = "all"
  local filterSearch = ""
  local currentState = nil
  local currentRows = {}
  local lastRealmDB = nil
  local lastChar = nil

  local locButtons = {}
  for i = 1, #LOCATION_OPTIONS do
    local opt = LOCATION_OPTIONS[i]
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
    locButtons[opt.key] = btn
  end

  -- Right-side top toolbar: Native SearchBox
  local searchBox
  if NS.Theme and NS.Theme.CreateSearchBox then
    searchBox = NS.Theme.CreateSearchBox(panel, "GoblinBankAssetsSearchBox", 320, 20, "Search")
  else
    searchBox = CreateFrame("EditBox", "GoblinBankAssetsSearchBox", panel, "InputBoxTemplate")
    searchBox:SetSize(320, 20)
    searchBox:SetAutoFocus(false)
  end
  searchBox:SetPoint("TOPLEFT", panel, "TOPLEFT", 150, -3)

  -- Table header (matches AH column headers)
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

  local hItem = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hItem:SetPoint("LEFT", headerBar, "LEFT", 6, 0)
  hItem:SetWidth(140)
  hItem:SetJustifyH("LEFT")
  hItem:SetText("Item")

  local hOwner = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hOwner:SetPoint("LEFT", hItem, "RIGHT", 6, 0)
  hOwner:SetWidth(92)
  hOwner:SetJustifyH("LEFT")
  hOwner:SetText("Owner")

  local hLoc = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hLoc:SetPoint("LEFT", hOwner, "RIGHT", 6, 0)
  hLoc:SetWidth(50)
  hLoc:SetJustifyH("LEFT")
  hLoc:SetText("Location")

  local hQty = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hQty:SetPoint("LEFT", hLoc, "RIGHT", 6, 0)
  hQty:SetWidth(32)
  hQty:SetJustifyH("RIGHT")
  hQty:SetText("Qty")

  local hUnit = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hUnit:SetPoint("LEFT", hQty, "RIGHT", 6, 0)
  hUnit:SetWidth(84)
  hUnit:SetJustifyH("RIGHT")
  hUnit:SetText("Unit Price")

  local hSource = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hSource:SetPoint("LEFT", hUnit, "RIGHT", 6, 0)
  hSource:SetWidth(44)
  hSource:SetJustifyH("CENTER")
  hSource:SetText("Source")

  local hTotal = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hTotal:SetPoint("RIGHT", headerBar, "RIGHT", -30, 0)
  hTotal:SetWidth(94)
  hTotal:SetJustifyH("RIGHT")
  hTotal:SetText("Total")

  if NS.Theme and NS.Theme.AddHeaderDivider then
    NS.Theme.AddHeaderDivider(headerBar, hItem, 2)
    NS.Theme.AddHeaderDivider(headerBar, hOwner, 2)
    NS.Theme.AddHeaderDivider(headerBar, hLoc, 2)
    NS.Theme.AddHeaderDivider(headerBar, hQty, 2)
    NS.Theme.AddHeaderDivider(headerBar, hUnit, 2)
    NS.Theme.AddHeaderDivider(headerBar, hSource, 2)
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
    footerBg:SetColorTexture(0.165, 0.128, 0.092, 0.92)
  end

  local footerLabelFs = footerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  footerLabelFs:SetPoint("LEFT", footerBar, "LEFT", 6, 0)
  footerLabelFs:SetJustifyH("LEFT")

  local footerStatusFs = footerBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  footerStatusFs:SetPoint("CENTER", footerBar, "CENTER", 0, 0)
  footerStatusFs:SetWidth(320)
  footerStatusFs:SetJustifyH("CENTER")
  if NS.Theme and NS.Theme.ApplyTextColor and NS.Theme.COLORS then
    NS.Theme.ApplyTextColor(footerStatusFs, NS.Theme.COLORS.ACCENT_GOLD)
  end

  local footerAmountFs = footerBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  footerAmountFs:SetPoint("RIGHT", footerBar, "RIGHT", -30, 0)
  footerAmountFs:SetWidth(140)
  footerAmountFs:SetJustifyH("RIGHT")

  local scrollFrame = CreateFrame("ScrollFrame", "GoblinBankAssetsScrollFrame", tableArea, "FauxScrollFrameTemplate")
  scrollFrame:SetPoint("TOPLEFT", tableArea, "TOPLEFT", 0, 0)
  scrollFrame:SetPoint("BOTTOMRIGHT", tableArea, "BOTTOMRIGHT", -24, 0)

  local emptyLabel = tableArea:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  emptyLabel:SetPoint("CENTER", tableArea, "CENTER", 0, 0)
  emptyLabel:SetWidth(520)
  emptyLabel:SetJustifyH("CENTER")
  emptyLabel:SetText(EMPTY_TEXT)
  emptyLabel:Hide()

  local rowPool = {}
  for i = 1, VISIBLE_ROWS do
    rowPool[i] = createAssetRow(tableArea, -((i - 1) * ROW_HEIGHT))
  end

  local function updateLocationButtons()
    for key, btn in pairs(locButtons) do
      if key == filterLocation then
        btn:Disable()
      else
        btn:Enable()
      end
    end
  end

  local function updateRows()
    local total = #currentRows
    local totalCopper = AssetsTab.SumRows(currentRows)
    local unitWord = total == 1 and "item" or "items"
    footerLabelFs:SetText(string.format("Total (%d %s)", total, unitWord))
    footerStatusFs:SetText(
      currentState and AssetsTab.BuildStatusText(currentState.realmDB, { char = currentState.charFilter }) or ""
    )
    footerAmountFs:SetText(formatColored(totalCopper))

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
      local item = currentRows[offset + i]
      if item then
        local icon = NS.Theme and NS.Theme.ResolveItemIcon and NS.Theme.ResolveItemIcon(item.itemID) or nil
        if icon and row._iconTex then
          row._iconTex:SetTexture(icon)
          row._iconTex:Show()
          row._nameFs:ClearAllPoints()
          row._nameFs:SetPoint("LEFT", row, "LEFT", 24, 0)
          row._nameFs:SetWidth(120)
        else
          if row._iconTex then
            row._iconTex:Hide()
          end
          row._nameFs:ClearAllPoints()
          row._nameFs:SetPoint("LEFT", row, "LEFT", 4, 0)
          row._nameFs:SetWidth(140)
        end
        row._nameFs:SetText(item.name)
        row._ownerFs:SetText(item.owner)
        row._locFs:SetText(LOCATION_LABELS[item.location] or item.location)
        row._qtyFs:SetText(tostring(item.count))
        row._unitFs:SetText(formatColored(item.unitPrice))
        row._sourceFs:SetText(item.source)
        if NS.Theme and NS.Theme.ApplyTextColor and NS.Theme.COLORS then
          if item.source == "AH" then
            NS.Theme.ApplyTextColor(row._sourceFs, NS.Theme.COLORS.SOURCE_AH)
          elseif item.source == "Vendor" then
            NS.Theme.ApplyTextColor(row._sourceFs, NS.Theme.COLORS.SOURCE_VENDOR)
          else
            NS.Theme.ApplyTextColor(row._sourceFs, NS.Theme.COLORS.SOURCE_NONE)
          end
        elseif item.source == "AH" then
          row._sourceFs:SetTextColor(0.28, 0.86, 0.46)
        elseif item.source == "Vendor" then
          row._sourceFs:SetTextColor(0.48, 0.76, 0.86)
        else
          row._sourceFs:SetTextColor(0.66, 0.58, 0.50)
        end
        row._totalFs:SetText(formatColored(item.totalValue))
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

  local function rebuildAndResetScroll()
    if not currentState or not currentState.realmDB then
      currentRows = {}
    else
      currentRows = AssetsTab.BuildRows(currentState.realmDB, {
        char = currentState.charFilter,
        location = filterLocation,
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
    rebuildAndResetScroll()
  end)

  for key, btn in pairs(locButtons) do
    btn:SetScript("OnClick", function()
      filterLocation = key
      updateLocationButtons()
      rebuildAndResetScroll()
    end)
  end

  updateLocationButtons()

  local function refresh(state)
    local st = type(state) == "table" and state or {}
    local scopeChanged = (st.realmDB ~= lastRealmDB) or not charFiltersEqual(st.charFilter, lastChar)
    lastRealmDB = st.realmDB
    lastChar = st.charFilter

    currentState = {
      db = st.db,
      realmDB = st.realmDB,
      charFilter = st.charFilter,
    }

    if scopeChanged then
      rebuildAndResetScroll()
    elseif not st.realmDB then
      currentRows = {}
      updateRows()
    else
      currentRows = AssetsTab.BuildRows(st.realmDB, {
        char = st.charFilter,
        location = filterLocation,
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
  NS.MainFrame.RegisterTab("assets", AssetsTab.Build)
end
