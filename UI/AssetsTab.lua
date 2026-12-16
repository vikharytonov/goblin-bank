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

function AssetsTab.BuildRows(realmDB, opts, resolverOrEnv)
  if type(realmDB) ~= "table" or type(realmDB.characters) ~= "table" then
    return {}
  end

  local options = type(opts) == "table" and opts or {}
  local charFilter = type(options.char) == "string" and options.char ~= "" and options.char or nil
  local locFilter = type(options.location) == "string"
    and options.location ~= ""
    and options.location ~= "all"
    and options.location
    or nil
  local needle = type(options.search) == "string" and options.search ~= "" and string.lower(options.search) or nil
  local resolver = resolverOrEnv or options.resolver or getDefaultPriceEnv()

  local rows = {}
  for charName, charDB in pairs(realmDB.characters) do
    if (charFilter == nil or charName == charFilter)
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

local function createAssetRow(parent, yOffset)
  local row = CreateFrame("Frame", nil, parent)
  row:SetSize(640, ROW_HEIGHT)
  row:SetPoint("TOPLEFT", parent, "TOPLEFT", 2, yOffset)

  local bg = row:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(row)
  bg:SetColorTexture(0.1, 0.1, 0.14, 0.45)

  local nameFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  nameFs:SetPoint("LEFT", row, "LEFT", 4, 0)
  nameFs:SetWidth(166)
  nameFs:SetJustifyH("LEFT")

  local ownerFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ownerFs:SetPoint("LEFT", nameFs, "RIGHT", 6, 0)
  ownerFs:SetWidth(82)
  ownerFs:SetJustifyH("LEFT")

  local locFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  locFs:SetPoint("LEFT", ownerFs, "RIGHT", 6, 0)
  locFs:SetWidth(58)
  locFs:SetJustifyH("LEFT")

  local qtyFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  qtyFs:SetPoint("LEFT", locFs, "RIGHT", 6, 0)
  qtyFs:SetWidth(36)
  qtyFs:SetJustifyH("RIGHT")

  local unitFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  unitFs:SetPoint("LEFT", qtyFs, "RIGHT", 6, 0)
  unitFs:SetWidth(94)
  unitFs:SetJustifyH("RIGHT")

  local sourceFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  sourceFs:SetPoint("LEFT", unitFs, "RIGHT", 6, 0)
  sourceFs:SetWidth(48)
  sourceFs:SetJustifyH("CENTER")

  local totalFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  totalFs:SetPoint("RIGHT", row, "RIGHT", -6, 0)
  totalFs:SetWidth(114)
  totalFs:SetJustifyH("RIGHT")

  row._bg = bg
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

  -- Toolbar row 1: Search + Location buttons
  local searchLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  searchLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", 2, -6)
  searchLabel:SetText("Search:")

  local searchBox = CreateFrame("EditBox", "GoblinBankAssetsSearchBox", panel, "InputBoxTemplate")
  searchBox:SetSize(110, 20)
  searchBox:SetPoint("LEFT", searchLabel, "RIGHT", 6, 0)
  searchBox:SetAutoFocus(false)

  local filterLocation = "all"
  local filterSearch = ""
  local currentState = nil
  local currentRows = {}
  local lastRealmDB = nil
  local lastChar = nil

  local locButtons = {}
  local prevLocBtn = nil
  for i = 1, #LOCATION_OPTIONS do
    local opt = LOCATION_OPTIONS[i]
    local btn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    local btnWidth = opt.key == "auctions" and 64 or ((opt.key == "bags" or opt.key == "bank") and 48 or 44)
    btn:SetSize(btnWidth, 22)
    btn:SetText(opt.label)
    if prevLocBtn then
      btn:SetPoint("LEFT", prevLocBtn, "RIGHT", 3, 0)
    else
      btn:SetPoint("LEFT", searchBox, "RIGHT", 8, 0)
    end
    locButtons[opt.key] = btn
    prevLocBtn = btn
  end

  local summaryLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  summaryLabel:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4, -6)
  summaryLabel:SetWidth(170)
  summaryLabel:SetJustifyH("RIGHT")
  summaryLabel:SetText("Items: 0 | " .. formatColored(0))

  -- Table header
  local headerBar = CreateFrame("Frame", nil, panel)
  headerBar:SetSize(668, 18)
  headerBar:SetPoint("TOPLEFT", panel, "TOPLEFT", 2, -32)
  local headerBg = headerBar:CreateTexture(nil, "BACKGROUND")
  headerBg:SetAllPoints(headerBar)
  headerBg:SetColorTexture(0.14, 0.14, 0.18, 0.9)

  local hItem = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hItem:SetPoint("LEFT", headerBar, "LEFT", 4, 0)
  hItem:SetWidth(166)
  hItem:SetJustifyH("LEFT")
  hItem:SetText("Item")

  local hOwner = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hOwner:SetPoint("LEFT", hItem, "RIGHT", 6, 0)
  hOwner:SetWidth(82)
  hOwner:SetJustifyH("LEFT")
  hOwner:SetText("Owner")

  local hLoc = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hLoc:SetPoint("LEFT", hOwner, "RIGHT", 6, 0)
  hLoc:SetWidth(58)
  hLoc:SetJustifyH("LEFT")
  hLoc:SetText("Location")

  local hQty = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hQty:SetPoint("LEFT", hLoc, "RIGHT", 6, 0)
  hQty:SetWidth(36)
  hQty:SetJustifyH("RIGHT")
  hQty:SetText("Qty")

  local hUnit = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hUnit:SetPoint("LEFT", hQty, "RIGHT", 6, 0)
  hUnit:SetWidth(94)
  hUnit:SetJustifyH("RIGHT")
  hUnit:SetText("Unit Price")

  local hSource = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hSource:SetPoint("LEFT", hUnit, "RIGHT", 6, 0)
  hSource:SetWidth(48)
  hSource:SetJustifyH("CENTER")
  hSource:SetText("Source")

  local hTotal = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hTotal:SetPoint("RIGHT", headerBar, "RIGHT", -30, 0)
  hTotal:SetWidth(114)
  hTotal:SetJustifyH("RIGHT")
  hTotal:SetText("Total")

  local tableArea = CreateFrame("Frame", nil, panel)
  tableArea:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -52)
  tableArea:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 4)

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
    local totalCopper = 0
    for i = 1, total do
      totalCopper = totalCopper + (currentRows[i].totalValue or 0)
    end
    summaryLabel:SetText(string.format("Items: %d | %s", total, formatColored(totalCopper)))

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
        row._nameFs:SetText(item.name)
        row._ownerFs:SetText(item.owner)
        row._locFs:SetText(LOCATION_LABELS[item.location] or item.location)
        row._qtyFs:SetText(tostring(item.count))
        row._unitFs:SetText(formatColored(item.unitPrice))
        row._sourceFs:SetText(item.source)
        if item.source == "AH" then
          row._sourceFs:SetTextColor(0.25, 0.9, 0.4)
        elseif item.source == "Vendor" then
          row._sourceFs:SetTextColor(0.4, 0.75, 1.0)
        else
          row._sourceFs:SetTextColor(0.6, 0.6, 0.6)
        end
        row._totalFs:SetText(formatColored(item.totalValue))
        if i % 2 == 0 then
          row._bg:SetColorTexture(0.12, 0.12, 0.16, 0.45)
        else
          row._bg:SetColorTexture(0.08, 0.08, 0.11, 0.45)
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
    local scopeChanged = (st.realmDB ~= lastRealmDB) or (st.charFilter ~= lastChar)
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
