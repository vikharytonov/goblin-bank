local T = ...
local UIMock = dofile("tests/ui_mock.lua")

local DAY = 86400
-- Fixed UTC anchor: 2026-12-16 12:00:00 UTC
local NOW_TS = 1797422400

local function collectDescendants(root, out)
  local list = out or {}
  if type(root) ~= "table" or type(root.children) ~= "table" then
    return list
  end
  for i = 1, #root.children do
    local child = root.children[i]
    list[#list + 1] = child
    collectDescendants(child, list)
  end
  return list
end

local function collectFontStrings(root, onlyShown, out)
  local list = out or {}
  if type(root) ~= "table" then
    return list
  end
  if onlyShown and root.IsShown and not root:IsShown() then
    return list
  end
  if type(root.fontStrings) == "table" then
    for i = 1, #root.fontStrings do
      local fs = root.fontStrings[i]
      if not onlyShown or fs:IsShown() then
        list[#list + 1] = { fs = fs, text = fs:GetText() }
      end
    end
  end
  if type(root.children) == "table" then
    for i = 1, #root.children do
      collectFontStrings(root.children[i], onlyShown, list)
    end
  end
  return list
end

local function findTextIndex(entries, pattern, plain)
  for i = 1, #entries do
    if string.find(entries[i].text or "", pattern, 1, plain ~= false) then
      return i, entries[i]
    end
  end
  return nil, nil
end

local function findButtonByText(root, pattern, exact)
  local all = collectDescendants(root)
  for i = 1, #all do
    local frame = all[i]
    if frame._type == "Button" and frame:IsShown() and type(frame:GetScript("OnClick")) == "function" then
      local txt = frame:GetText() or ""
      if (exact and txt == pattern) or (not exact and string.find(txt, pattern, 1, true)) then
        return frame
      end
      if type(frame.fontStrings) == "table" then
        for j = 1, #frame.fontStrings do
          local fsText = frame.fontStrings[j]:GetText() or ""
          if (exact and fsText == pattern) or (not exact and string.find(fsText, pattern, 1, true)) then
            return frame
          end
        end
      end
    end
  end
  return nil
end

local function findPopupFrame(root)
  local all = collectDescendants(root)
  for i = 1, #all do
    local frame = all[i]
    if frame._template == "InsetFrameTemplate" and frame:IsShown() then
      return frame
    end
  end
  return nil
end

local function countRowsMatching(root, pattern)
  local all = collectDescendants(root)
  local count = 0
  for i = 1, #all do
    local frame = all[i]
    if frame:IsShown() and type(frame.fontStrings) == "table" and #frame.fontStrings >= 3 then
      for j = 1, #frame.fontStrings do
        local fs = frame.fontStrings[j]
        if fs:IsShown() and string.find(fs:GetText() or "", pattern, 1, true) then
          count = count + 1
          break
        end
      end
    end
  end
  return count
end

local function loadUIStack(opts)
  local mock = UIMock.New(opts)
  local NS = {}
  T.loadModule("Core/Namespace.lua", NS)
  T.loadModule("Core/Money.lua", NS)
  T.loadModule("Core/Storage.lua", NS)
  T.loadModule("Core/Ledger.lua", NS)
  T.loadModule("Core/Rollup.lua", NS)
  T.loadModule("Core/Analytics.lua", NS)
  T.loadModule("Core/PriceAdapters.lua", NS)
  mock:LoadUI("UI/Theme.lua", NS)
  mock:LoadUI("UI/MainFrame.lua", NS)
  mock:LoadUI("UI/LedgerTab.lua", NS)
  mock:LoadUI("UI/AssetsTab.lua", NS)
  return NS, mock
end

local function attachCollectors(NS, db, realmDB)
  NS.moneyCollector = {
    GetDB = function()
      return db
    end,
    GetRealmDB = function()
      return realmDB
    end,
  }
end

local function getMainContentFrame(mock)
  local main = mock.state.byName.GoblinBankMainFrame
  T.assertNotNil(main, "GoblinBankMainFrame must exist")
  for i = 1, #main.children do
    local child = main.children[i]
    if child._template == "InsetFrameTemplate" and #child.children > 0 then
      local content = child.children[1]
      if content and #content.children > 0 then
        return content
      end
    end
  end
  return nil
end

local function findVisiblePanel(mock)
  local content = getMainContentFrame(mock)
  T.assertNotNil(content)
  for i = 1, #content.children do
    if content.children[i]:IsShown() then
      return content.children[i]
    end
  end
  return nil
end

local function triggerSearchText(searchBox, text)
  searchBox:SetText(text)
  local handler = searchBox:GetScript("OnTextChanged")
  if type(handler) == "function" then
    handler(searchBox, true)
  end
end

local function scrollToRow(scrollFrame, rowOffset)
  local step = scrollFrame._valueStep or 20
  local onScroll = scrollFrame:GetScript("OnVerticalScroll")
  T.assertEqual(type(onScroll), "function", "scrollFrame must have OnVerticalScroll script")
  onScroll(scrollFrame, rowOffset * step)
end

T.describe("UI/LedgerTab", function()
  T.test("registers ledger tab and FilterEntries filters and sorts reverse-chronologically", function()
    local NS = loadUIStack({ nowTs = NOW_TS })
    T.assertNotNil(NS.LedgerTab)
    T.assertEqual(type(NS.LedgerTab.FilterEntries), "function")

    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS)
    NS.Storage.EnsureCharacter(realmDB, "Bankalt", "MAGE", NOW_TS)

    NS.Ledger.RecordDelta(realmDB, "Mainchar", 10000, {
      cat = "ah_sale",
      itemName = "[Silk] Cloth",
      note = "Auction #1",
      counterparty = "GoblinTrader",
    }, NOW_TS - 10)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 20000, {
      cat = "quest",
      itemName = "Dragon Slayer",
    }, NOW_TS - 10)
    NS.Ledger.RecordDelta(realmDB, "Bankalt", -5000, {
      cat = "repair",
      counterparty = "Armorer",
    }, NOW_TS - 2 * DAY)
    NS.Ledger.RecordMailSend(realmDB, "Mainchar", "Bankalt", 50000, 30, NOW_TS - 10 * DAY)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 90000, {
      cat = "loot",
      itemName = "Ancient Coin",
    }, NOW_TS - 40 * DAY)

    -- Reverse-chronological order with tie-break by id desc
    local all = NS.LedgerTab.FilterEntries(realmDB, { period = "all", nowTs = NOW_TS })
    T.assertEqual(#all, 6)
    T.assertEqual(all[1].cat, "quest")
    T.assertEqual(all[2].cat, "ah_sale")
    T.assertEqual(all[6].cat, "loot")

    -- Period filtering
    local today = NS.LedgerTab.FilterEntries(realmDB, { period = "today", nowTs = NOW_TS })
    T.assertEqual(#today, 2)
    local week = NS.LedgerTab.FilterEntries(realmDB, { period = "7d", nowTs = NOW_TS })
    T.assertEqual(#week, 3)
    local month = NS.LedgerTab.FilterEntries(realmDB, { period = "30d", nowTs = NOW_TS })
    T.assertEqual(#month, 5)

    -- Character and category filtering
    local altRows = NS.LedgerTab.FilterEntries(realmDB, {
      period = "all",
      char = "Bankalt",
      nowTs = NOW_TS,
    })
    T.assertEqual(#altRows, 1)
    T.assertEqual(altRows[1].cat, "repair")

    local postage = NS.LedgerTab.FilterEntries(realmDB, {
      period = "all",
      category = "mail_postage",
      nowTs = NOW_TS,
    })
    T.assertEqual(#postage, 1)
    T.assertEqual(postage[1].amount, -30)

    -- Plain-text search across itemName (with metacharacters), counterparty, note, category label
    local silkMatch = NS.LedgerTab.FilterEntries(realmDB, {
      period = "all",
      search = "[Silk]",
      nowTs = NOW_TS,
    })
    T.assertEqual(#silkMatch, 1)
    T.assertEqual(silkMatch[1].itemName, "[Silk] Cloth")

    local cpMatch = NS.LedgerTab.FilterEntries(realmDB, {
      period = "all",
      search = "goblin",
      nowTs = NOW_TS,
    })
    T.assertEqual(#cpMatch, 1)

    local noteMatch = NS.LedgerTab.FilterEntries(realmDB, {
      period = "all",
      search = "auction #1",
      nowTs = NOW_TS,
    })
    T.assertEqual(#noteMatch, 1)

    local labelMatch = NS.LedgerTab.FilterEntries(realmDB, {
      period = "all",
      search = "Mail Postage",
      nowTs = NOW_TS,
    })
    T.assertEqual(#labelMatch, 1)

    -- Nil realmDB safety
    T.assertEqual(#NS.LedgerTab.FilterEntries(nil, { period = "all", nowTs = NOW_TS }), 0)
  end)

  T.test("renders 1,250 entries with fixed reusable row pool and virtualized scrolling", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS)

    for i = 1, 1250 do
      NS.Ledger.RecordDelta(realmDB, "Mainchar", 1000 + i, {
        cat = "ah_sale",
        itemName = string.format("Item #%04d", i),
        qty = 1,
      }, NOW_TS - 2000 + i)
    end

    attachCollectors(NS, db, realmDB)
    NS.MainFrame.Show()
    NS.MainFrame.SelectTab("ledger")

    local panel = findVisiblePanel(mock)
    T.assertNotNil(panel)

    local scrollFrame = mock.state.byName.GoblinBankLedgerScrollFrame
    T.assertNotNil(scrollFrame, "GoblinBankLedgerScrollFrame must be created")

    local poolFrameCount = #collectDescendants(panel)
    local visibleRows = countRowsMatching(panel, "Item #")
    T.assertTrue(visibleRows >= 1 and visibleRows <= 15, "row pool must have <= 15 visible rows")

    local topTexts = collectFontStrings(panel, true)
    local idx1250 = findTextIndex(topTexts, "Item #1250", true)
    local idx1249 = findTextIndex(topTexts, "Item #1249", true)
    T.assertNotNil(idx1250)
    T.assertNotNil(idx1249)
    T.assertTrue(idx1250 < idx1249, "entries must render newest first")
    T.assertNil(findTextIndex(topTexts, "Item #0001", true))

    -- Scroll to offset 500 -> shows Item #0750 without allocating new frames
    scrollToRow(scrollFrame, 500)
    T.assertEqual(mock.env.FauxScrollFrame_GetOffset(scrollFrame), 500)
    T.assertEqual(#collectDescendants(panel), poolFrameCount, "scrolling must reuse row frames")

    local midTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(midTexts, "Item #0750", true))
    T.assertNil(findTextIndex(midTexts, "Item #1250", true))

    -- Scroll to bottom
    scrollToRow(scrollFrame, 1200)
    T.assertEqual(#collectDescendants(panel), poolFrameCount)
    local lowTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(lowTexts, "Item #0050", true))
  end)

  T.test("supports search, direction buttons, category popup, OnHide close, and scroll reset", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS)
    NS.Storage.EnsureCharacter(realmDB, "Bankalt", "MAGE", NOW_TS)

    for i = 1, 30 do
      NS.Ledger.RecordDelta(realmDB, "Mainchar", 10000, {
        cat = "ah_sale",
        itemName = "BulkSale " .. i,
      }, NOW_TS - 500 + i)
    end
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 25000, {
      cat = "loot",
      itemName = "[Silk] Sash",
    }, NOW_TS - 20)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -8000, {
      cat = "repair",
      counterparty = "Smithy",
    }, NOW_TS - 15)
    NS.Ledger.RecordMailSend(realmDB, "Mainchar", "Bankalt", 40000, 30, NOW_TS - 10)

    attachCollectors(NS, db, realmDB)
    NS.MainFrame.Show()
    NS.MainFrame.SelectTab("ledger")

    local panel = findVisiblePanel(mock)
    local scrollFrame = mock.state.byName.GoblinBankLedgerScrollFrame
    local searchBox = mock.state.byName.GoblinBankLedgerSearchBox
    T.assertNotNil(searchBox, "GoblinBankLedgerSearchBox must exist")
    T.assertFalse(searchBox:IsAutoFocus())

    -- Escape clears focus
    searchBox:SetFocus()
    T.assertTrue(searchBox:HasFocus())
    local onEsc = searchBox:GetScript("OnEscapePressed")
    T.assertEqual(type(onEsc), "function")
    onEsc(searchBox)
    T.assertFalse(searchBox:HasFocus())

    -- Search with regex metacharacters resets scroll offset from 10 to 0
    scrollToRow(scrollFrame, 10)
    T.assertEqual(mock.env.FauxScrollFrame_GetOffset(scrollFrame), 10)
    triggerSearchText(searchBox, "[Silk]")
    T.assertEqual(mock.env.FauxScrollFrame_GetOffset(scrollFrame), 0)

    local silkTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(silkTexts, "[Silk] Sash", true))
    T.assertNil(findTextIndex(silkTexts, "BulkSale", true))

    triggerSearchText(searchBox, "")

    -- Direction filter: Transfers
    scrollToRow(scrollFrame, 10)
    local xferBtn = findButtonByText(panel, "Transfers", true)
    T.assertNotNil(xferBtn, "Transfers direction button must exist")
    xferBtn:Click()
    T.assertEqual(mock.env.FauxScrollFrame_GetOffset(scrollFrame), 0)
    local xferTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(xferTexts, "Alt Transfer", true))
    T.assertNil(findTextIndex(xferTexts, "BulkSale", true))

    -- Direction filter: Expense
    local expBtn = findButtonByText(panel, "Expense", true)
    T.assertNotNil(expBtn)
    expBtn:Click()
    local expTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(expTexts, "Smithy", true))
    T.assertNotNil(findTextIndex(expTexts, "Mail Postage", true))
    T.assertNil(findTextIndex(expTexts, "Alt Transfer", true))

    -- Back to All
    local allBtn = findButtonByText(panel, "All", true)
    T.assertNotNil(allBtn)
    allBtn:Click()

    -- Category popup menu
    local catBtn = findButtonByText(panel, "All Categor", false)
      or findButtonByText(panel, "Category", false)
    T.assertNotNil(catBtn, "Category filter button must exist")
    catBtn:Click()

    local popup = findPopupFrame(panel)
    T.assertNotNil(popup, "Category popup menu must open on click")
    T.assertTrue(popup:GetHeight() <= 372, "Category popup must fit within 372px content height")

    local repairOption = findButtonByText(popup, "Repairs", false)
    T.assertNotNil(repairOption, "Repairs category option must exist in popup")
    repairOption:Click()
    T.assertFalse(popup:IsShown(), "Category popup must close on selection")

    local catFiltered = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(catFiltered, "Smithy", true))
    T.assertNil(findTextIndex(catFiltered, "BulkSale", true))

    -- Re-open popup and switch tab -> OnHide closes popup
    catBtn:Click()
    popup = findPopupFrame(panel)
    T.assertNotNil(popup)
    NS.MainFrame.SelectTab("overview")
    T.assertFalse(popup:IsShown(), "Category popup must close when panel hides")
  end)

  T.test("shows empty hint for nil realmDB and 0-match search", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local db = NS.Storage.Init({})
    attachCollectors(NS, db, nil)

    NS.MainFrame.Show()
    NS.MainFrame.SelectTab("ledger")
    local panel = findVisiblePanel(mock)
    local nilTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(nilTexts, "No transactions", true))

    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 5000, { cat = "loot", itemName = "Linen" }, NOW_TS - 10)
    attachCollectors(NS, db, realmDB)
    NS.MainFrame.Refresh()

    local searchBox = mock.state.byName.GoblinBankLedgerSearchBox
    triggerSearchText(searchBox, "NO_MATCH_999")
    local emptyTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(emptyTexts, "No transactions", true))
    T.assertNil(findTextIndex(emptyTexts, "Linen", true))
  end)
end)

T.describe("UI/AssetsTab", function()
  T.test("BuildRows aggregates across buckets and characters with AH > Vendor > None valuation", function()
    local NS = loadUIStack({ nowTs = NOW_TS })
    T.assertNotNil(NS.AssetsTab)
    T.assertEqual(type(NS.AssetsTab.BuildRows), "function")

    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    local main = NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS)
    main.assets = {
      bags = {
        [1001] = { name = "Arcane Crystal", count = 3, vendorPrice = 5000 },
        [1004] = { name = "Vendor Trash", count = 5, vendorPrice = 1200 },
      },
      bank = {
        [1003] = { name = "Dark Rune", count = 2, vendorPrice = 1000 },
      },
      mail = {},
      auctions = {},
    }
    local alt = NS.Storage.EnsureCharacter(realmDB, "Bankalt", "MAGE", NOW_TS)
    alt.assets = {
      bags = {},
      bank = {},
      mail = {
        [1002] = { name = "Runecloth", count = 20, vendorPrice = 500 },
      },
      auctions = {
        [1005] = { name = "Priceless Token", count = 1, vendorPrice = 0 },
      },
    }

    local priceEnv = {
      Auctionator = {
        API = {
          v1 = {
            GetAuctionPriceByItemID = function(_, itemID)
              if itemID == 1001 then
                return 400000
              end
              return nil
            end,
          },
        },
      },
      aux = {
        get_market_value = function(itemID)
          if itemID == 1002 then
            return 2000
          end
          return nil
        end,
      },
      TSM_API = {
        GetCustomPriceValue = function(_, itemString)
          if itemString == "i:1003" then
            return 50000
          end
          return nil
        end,
      },
    }

    local rows = NS.AssetsTab.BuildRows(realmDB, {}, priceEnv)
    T.assertEqual(#rows, 5)
    -- Sorted descending by totalValue: 1,200,000 -> 100,000 -> 40,000 -> 6,000 -> 0
    T.assertEqual(rows[1].name, "Arcane Crystal")
    T.assertEqual(rows[1].owner, "Mainchar")
    T.assertEqual(rows[1].location, "bags")
    T.assertEqual(rows[1].count, 3)
    T.assertEqual(rows[1].unitPrice, 400000)
    T.assertEqual(rows[1].source, "AH")
    T.assertEqual(rows[1].totalValue, 1200000)

    T.assertEqual(rows[2].name, "Dark Rune")
    T.assertEqual(rows[2].location, "bank")
    T.assertEqual(rows[2].source, "AH")
    T.assertEqual(rows[2].totalValue, 100000)

    T.assertEqual(rows[3].name, "Runecloth")
    T.assertEqual(rows[3].owner, "Bankalt")
    T.assertEqual(rows[3].location, "mail")
    T.assertEqual(rows[3].source, "AH")
    T.assertEqual(rows[3].totalValue, 40000)

    T.assertEqual(rows[4].name, "Vendor Trash")
    T.assertEqual(rows[4].source, "Vendor")
    T.assertEqual(rows[4].totalValue, 6000)

    T.assertEqual(rows[5].name, "Priceless Token")
    T.assertEqual(rows[5].location, "auctions")
    T.assertEqual(rows[5].source, "None")
    T.assertEqual(rows[5].totalValue, 0)

    local altOnly = NS.AssetsTab.BuildRows(realmDB, { char = "Bankalt" }, priceEnv)
    T.assertEqual(#altOnly, 2)
    T.assertEqual(altOnly[1].owner, "Bankalt")

    T.assertEqual(#NS.AssetsTab.BuildRows(nil, {}, priceEnv), 0)
  end)

  T.test("renders assets table, AH/Vendor/None badges, location/char/search filters, and scrolling", function()
    local NS, mock = loadUIStack({
      nowTs = NOW_TS,
      Auctionator = {
        API = {
          v1 = {
            GetAuctionPriceByItemID = function(_, itemID)
              if itemID == 1001 then
                return 400000
              end
              return nil
            end,
          },
        },
      },
    })

    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    local main = NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS)
    main.assets = {
      bags = {
        [1001] = { name = "Arcane Crystal", count = 3, vendorPrice = 5000 },
        [1004] = { name = "[Vendor] Scrap", count = 2, vendorPrice = 1500 },
      },
      bank = {
        [1006] = { name = "Banked Ore", count = 10, vendorPrice = 100 },
      },
      mail = {},
      auctions = {},
    }
    local alt = NS.Storage.EnsureCharacter(realmDB, "Bankalt", "MAGE", NOW_TS)
    alt.assets = {
      bags = {},
      bank = {},
      mail = {
        [1007] = { name = "Mailed Herb", count = 4, vendorPrice = 200 },
      },
      auctions = {
        [1005] = { name = "Unpriced Relic", count = 1, vendorPrice = 0 },
      },
    }

    -- Add enough extra items to verify scroll + reset
    for i = 1, 30 do
      main.assets.bags[2000 + i] = {
        name = string.format("Extra Gem %02d", i),
        count = 1,
        vendorPrice = 100 + i,
      }
    end

    attachCollectors(NS, db, realmDB)
    NS.MainFrame.Show()
    NS.MainFrame.SelectTab("assets")

    local panel = findVisiblePanel(mock)
    T.assertNotNil(panel)

    local scrollFrame = mock.state.byName.GoblinBankAssetsScrollFrame
    T.assertNotNil(scrollFrame, "GoblinBankAssetsScrollFrame must exist")
    local searchBox = mock.state.byName.GoblinBankAssetsSearchBox
    T.assertNotNil(searchBox, "GoblinBankAssetsSearchBox must exist")
    T.assertFalse(searchBox:IsAutoFocus())

    searchBox:SetFocus()
    searchBox:GetScript("OnEscapePressed")(searchBox)
    T.assertFalse(searchBox:HasFocus())

    local texts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(texts, "Arcane Crystal", true))
    T.assertNotNil(findTextIndex(texts, "AH", true))
    T.assertNotNil(findTextIndex(texts, "Vendor", true))

    -- Scrolling to bottom reveals the lowest-value item ("Unpriced Relic" / "None") without leaking frames
    local poolFrameCount = #collectDescendants(panel)
    scrollToRow(scrollFrame, 25)
    T.assertEqual(#collectDescendants(panel), poolFrameCount)
    local bottomTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(bottomTexts, "Unpriced Relic", true))
    T.assertNotNil(findTextIndex(bottomTexts, "None", true))

    -- Location filters
    local bankBtn = findButtonByText(panel, "Bank", true)
    T.assertNotNil(bankBtn)
    scrollToRow(scrollFrame, 5)
    bankBtn:Click()
    T.assertEqual(mock.env.FauxScrollFrame_GetOffset(scrollFrame), 0)
    local bankTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(bankTexts, "Banked Ore", true))
    T.assertNil(findTextIndex(bankTexts, "Arcane Crystal", true))

    local mailBtn = findButtonByText(panel, "Mail", true)
    T.assertNotNil(mailBtn)
    mailBtn:Click()
    local mailTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(mailTexts, "Mailed Herb", true))
    T.assertNil(findTextIndex(mailTexts, "Banked Ore", true))

    local aucBtn = findButtonByText(panel, "Auctions", true)
    T.assertNotNil(aucBtn)
    aucBtn:Click()
    local aucTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(aucTexts, "Unpriced Relic", true))
    T.assertNotNil(findTextIndex(aucTexts, "None", true))

    local allBtn = findButtonByText(panel, "All", true)
    T.assertNotNil(allBtn)
    allBtn:Click()

    -- Plain-text search with metacharacters and owner filter
    scrollToRow(scrollFrame, 5)
    triggerSearchText(searchBox, "[Vendor]")
    T.assertEqual(mock.env.FauxScrollFrame_GetOffset(scrollFrame), 0)
    local searchTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(searchTexts, "[Vendor] Scrap", true))
    T.assertNil(findTextIndex(searchTexts, "Arcane Crystal", true))

    triggerSearchText(searchBox, "Bankalt")
    local ownerTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(ownerTexts, "Mailed Herb", true))
    T.assertNil(findTextIndex(ownerTexts, "[Vendor] Scrap", true))

    triggerSearchText(searchBox, "")

    -- MainFrame charFilter narrows assets
    NS.MainFrame.SetCharFilter("Bankalt")
    local charTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(charTexts, "Mailed Herb", true))
    T.assertNil(findTextIndex(charTexts, "Arcane Crystal", true))

    -- Multi-character set filter and empty filter work on both AssetsTab.BuildRows and LedgerTab.FilterEntries
    local third = NS.Storage.EnsureCharacter(realmDB, "Herbalt", "DRUID", NOW_TS)
    third.assets.bags[900] = { name = "Dreamfoil", count = 4, vendorPrice = 100 }
    local twoChars = NS.AssetsTab.BuildRows(realmDB, { char = { Bankalt = true, Herbalt = true } })
    local foundHerb, foundDream, foundCrystal = false, false, false
    for i = 1, #twoChars do
      if twoChars[i].name == "Mailed Herb" then foundHerb = true end
      if twoChars[i].name == "Dreamfoil" then foundDream = true end
      if twoChars[i].name == "Arcane Crystal" then foundCrystal = true end
    end
    T.assertTrue(foundHerb)
    T.assertTrue(foundDream)
    T.assertFalse(foundCrystal)
    T.assertEqual(#NS.AssetsTab.BuildRows(realmDB, { char = {} }), 0)

    NS.Ledger.RecordDelta(realmDB, "Mainchar", 1000, { cat = "loot" }, NOW_TS - 30)
    NS.Ledger.RecordDelta(realmDB, "Bankalt", 2000, { cat = "loot" }, NOW_TS - 20)
    NS.Ledger.RecordDelta(realmDB, "Herbalt", 3000, { cat = "loot" }, NOW_TS - 10)
    local subsetLedger = NS.LedgerTab.FilterEntries(realmDB, {
      period = "all",
      char = { Mainchar = true, Herbalt = true },
      nowTs = NOW_TS,
    })
    T.assertEqual(#subsetLedger, 2)
    T.assertEqual(subsetLedger[1].char, "Herbalt")
    T.assertEqual(subsetLedger[2].char, "Mainchar")
    T.assertEqual(#NS.LedgerTab.FilterEntries(realmDB, { period = "all", char = {}, nowTs = NOW_TS }), 0)
  end)

  T.test("displays helpful empty hint when realmDB is nil or has no sellable assets", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local db = NS.Storage.Init({})
    attachCollectors(NS, db, nil)

    NS.MainFrame.Show()
    NS.MainFrame.SelectTab("assets")
    local panel = findVisiblePanel(mock)
    local nilTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(nilTexts, "Visit your bank", true))

    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS)
    attachCollectors(NS, db, realmDB)
    NS.MainFrame.Refresh()

    local emptyTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(emptyTexts, "No sellable assets recorded", true))
  end)

  T.test("LedgerTab displays bottom Total footer matching filtered entries", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", 150000, { cat = "ah_sale", itemName = "Black Lotus" }, NOW_TS - 100)
    NS.Ledger.RecordDelta(realmDB, "Mainchar", -40000, { cat = "ah_buy", itemName = "Arcane Crystal" }, NOW_TS - 50)
    attachCollectors(NS, db, realmDB)

    NS.MainFrame.Show()
    NS.MainFrame.SelectTab("ledger")
    local panel = findVisiblePanel(mock)

    local allTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(allTexts, "Total (2 entries)", true))
    T.assertNotNil(findTextIndex(allTexts, NS.Money.FormatSignedColored(110000), true))

    -- Switching to Expense filter updates the footer total to -4g
    local expBtn = findButtonByText(panel, "Expense", true)
    T.assertNotNil(expBtn)
    expBtn:Click()

    local expTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(expTexts, "Total (1 entry)", true))
    T.assertNotNil(findTextIndex(expTexts, NS.Money.FormatSignedColored(-40000), true))
  end)

  T.test("AssetsTab displays Ledger-style bottom Total footer matching filtered rows", function()
    local NS, mock = loadUIStack({ nowTs = NOW_TS })
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    local main = NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS)
    main.assets.bags[101] = { name = "Black Lotus", count = 2, vendorPrice = 5000 }
    main.assets.bank[102] = { name = "Arcane Crystal", count = 1, vendorPrice = 25000 }
    NS.AssetsTab.SetPriceEnv({})
    attachCollectors(NS, db, realmDB)

    NS.MainFrame.Show()
    NS.MainFrame.SelectTab("assets")
    local panel = findVisiblePanel(mock)

    local allTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(allTexts, "Total (2 items)", true))
    T.assertNotNil(findTextIndex(allTexts, NS.Money.FormatColored(35000), true))
    T.assertNil(findTextIndex(allTexts, "Items:", true), "legacy top-right Items summary must be replaced by footer")

    local bankBtn = findButtonByText(panel, "Bank", true)
    T.assertNotNil(bankBtn)
    bankBtn:Click()

    local bankTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(bankTexts, "Total (1 item)", true))
    T.assertNotNil(findTextIndex(bankTexts, NS.Money.FormatColored(25000), true))

    -- Pending mail and AH sales in-transit status appear in footer and respect char filter
    main.hasPendingMail = true
    main.pendingSales = { ["Black Lotus"] = 2 }
    NS.MainFrame.Refresh()

    local statusTexts = collectFontStrings(panel, true)
    T.assertNotNil(findTextIndex(statusTexts, "New mail: Mainchar", true))
    T.assertNotNil(findTextIndex(statusTexts, "AH sold: 2", true))
  end)

  T.test("renders resolved item icons in Assets rows and falls back cleanly when icon is missing", function()
    local NS, mock = loadUIStack({
      nowTs = NOW_TS,
      C_Item = {
        GetItemIconByID = function(itemID)
          if itemID == 13468 then
            return "Interface\\Icons\\INV_Misc_Herb_BlackLotus"
          end
          return nil
        end,
      },
    })
    local db = NS.Storage.Init({})
    local realmDB = NS.Storage.GetRealmDB(db, "Doomhowl", "Horde")
    local main = NS.Storage.EnsureCharacter(realmDB, "Mainchar", "WARRIOR", NOW_TS)
    main.assets = {
      bags = {
        [13468] = { name = "Black Lotus", count = 2, vendorPrice = 10000 },
        [99999] = { name = "Mystery Scrap", count = 1, vendorPrice = 500 },
      },
      bank = {},
      mail = {},
      auctions = {},
    }

    attachCollectors(NS, db, realmDB)
    NS.MainFrame.Show()
    NS.MainFrame.SelectTab("assets")

    local panel = findVisiblePanel(mock)
    local foundLotusIcon = false
    local function scanTextures(frame)
      for i = 1, #frame.textures do
        local tex = frame.textures[i]
        if tex:IsShown() and tex:GetTexture() == "Interface\\Icons\\INV_Misc_Herb_BlackLotus" then
          foundLotusIcon = true
        end
      end
      for i = 1, #frame.children do
        if frame.children[i]:IsShown() then
          scanTextures(frame.children[i])
        end
      end
    end
    scanTextures(panel)
    T.assertTrue(foundLotusIcon, "Assets rows must render resolved item icon textures")
  end)
end)
