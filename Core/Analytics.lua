local _, NS = ...

local Analytics = {}
NS.Analytics = Analytics

local SECONDS_PER_DAY = 86400

local VALID_PERIODS = {
  today = true,
  ["7d"] = true,
  ["30d"] = true,
  ["60d"] = true,
  all = true,
}

local function safeAdd(a, b)
  if NS.Money and NS.Money.Add then
    return NS.Money.Add(a, b)
  end
  return a + b
end

local function assertRealmDB(realmDB)
  if type(realmDB) ~= "table" then
    error("realmDB must be a table", 3)
  end
end

local function assertFiniteNumber(value, name)
  if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
    error(name .. " must be a finite number", 3)
  end
  return value
end

local function assertOptionalChar(charFilter)
  if charFilter == nil then
    return nil
  end
  if type(charFilter) == "string" then
    if charFilter == "" then
      error("opts.char must be a non-empty string, table, or nil", 3)
    end
    return charFilter
  end
  if type(charFilter) == "table" then
    return charFilter
  end
  error("opts.char must be a non-empty string, table, or nil", 3)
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

local function isInternalCategory(cat)
  if NS.IsInternalCategory then
    return NS.IsInternalCategory(cat)
  end
  return cat == "transfer_in" or cat == "transfer_out"
end

local function resolvePeriodWindow(period, nowTs)
  local resolved = period == nil and "all" or period
  if type(resolved) ~= "string" or not VALID_PERIODS[resolved] then
    error("period must be one of today, 7d, 30d, 60d, or all", 3)
  end

  if resolved ~= "all" or nowTs ~= nil then
    assertFiniteNumber(nowTs, "nowTs")
  end

  local endTs = nowTs
  local endDate = nowTs ~= nil and NS.FormatUTCDate(nowTs) or nil
  local startTs = nil
  local startDate = nil

  if resolved == "today" then
    startTs = math.floor(nowTs / SECONDS_PER_DAY) * SECONDS_PER_DAY
    startDate = endDate
  elseif resolved == "7d" then
    startTs = nowTs - (7 * SECONDS_PER_DAY)
    startDate = NS.FormatUTCDate(startTs)
  elseif resolved == "30d" then
    startTs = nowTs - (30 * SECONDS_PER_DAY)
    startDate = NS.FormatUTCDate(startTs)
  elseif resolved == "60d" then
    startTs = nowTs - (60 * SECONDS_PER_DAY)
    startDate = NS.FormatUTCDate(startTs)
  end

  return startTs, endTs, startDate, endDate
end

local function inTimestampWindow(ts, startTs, endTs)
  if type(ts) ~= "number" then
    return false
  end
  if startTs ~= nil and ts < startTs then
    return false
  end
  if endTs ~= nil and ts > endTs then
    return false
  end
  return true
end

local function inDateWindow(dateKey, startDate, endDate)
  if type(dateKey) ~= "string" then
    return false
  end
  if startDate ~= nil and dateKey < startDate then
    return false
  end
  if endDate ~= nil and dateKey > endDate then
    return false
  end
  return true
end

local function sumBalances(realmDB, charFilter)
  local liquid = 0
  local assets = 0
  local hasChars = false

  if type(realmDB.characters) ~= "table" then
    return 0, 0, false
  end

  if type(charFilter) == "string" then
    local charDB = realmDB.characters[charFilter]
    if type(charDB) == "table" then
      hasChars = true
      liquid = type(charDB.money) == "number" and charDB.money or 0
      assets = type(charDB.assetsValue) == "number" and charDB.assetsValue or 0
    end
    return liquid, assets, hasChars
  end

  for charName, charDB in pairs(realmDB.characters) do
    if type(charDB) == "table" and matchesCharFilter(charFilter, charName) then
      hasChars = true
      if type(charDB.money) == "number" then
        liquid = safeAdd(liquid, charDB.money)
      end
      if type(charDB.assetsValue) == "number" then
        assets = safeAdd(assets, charDB.assetsValue)
      end
    end
  end

  return liquid, assets, hasChars
end

local function sortCategoriesDesc(a, b)
  if a.absAmount ~= b.absAmount then
    return a.absAmount > b.absAmount
  end
  return a.cat < b.cat
end

local function sortDrillDownDesc(a, b)
  if a.absAmount ~= b.absAmount then
    return a.absAmount > b.absAmount
  end
  return a.key < b.key
end

local function sortSeriesAsc(a, b)
  return a.date < b.date
end

local function resolveDrillDownKey(entry)
  if entry.itemID ~= nil then
    return "item:" .. tostring(entry.itemID)
  end
  if type(entry.itemName) == "string" and entry.itemName ~= "" then
    return "name:" .. entry.itemName
  end
  if type(entry.note) == "string" and entry.note ~= "" then
    return "note:" .. entry.note
  end
  if type(entry.counterparty) == "string" and entry.counterparty ~= "" then
    return "counterparty:" .. entry.counterparty
  end
  if type(entry.source) == "string" and entry.source ~= "" then
    return "source:" .. entry.source
  end
  return "Other"
end

function Analytics.Summarize(realmDB, opts)
  assertRealmDB(realmDB)
  if opts ~= nil and type(opts) ~= "table" then
    error("opts must be a table or nil", 2)
  end

  local options = opts or {}
  local charFilter = assertOptionalChar(options.char)
  local startTs, endTs, startDate, endDate = resolvePeriodWindow(options.period, options.nowTs)
  local includeTransfers = (charFilter ~= nil) and (options.includeTransfers == true)

  local catTotals = {}
  local income = 0
  local expense = 0

  local function accumulate(cat, amount)
    if type(cat) ~= "string" or type(amount) ~= "number" or amount == 0 then
      return
    end
    if isInternalCategory(cat) and not includeTransfers then
      return
    end
    catTotals[cat] = safeAdd(catTotals[cat] or 0, amount)
    if amount > 0 then
      income = safeAdd(income, amount)
    else
      expense = safeAdd(expense, -amount)
    end
  end

  if type(realmDB.ledger) == "table" then
    for i = 1, #realmDB.ledger do
      local entry = realmDB.ledger[i]
      if type(entry) == "table" and matchesCharFilter(charFilter, entry.char) then
        if inTimestampWindow(entry.ts, startTs, endTs) then
          accumulate(entry.cat, entry.amount)
        end
      end
    end
  end

  local function accumulateCharRollup(charRollup)
    if type(charRollup) ~= "table" or type(charRollup.byCat) ~= "table" then
      return
    end
    for cat, catSum in pairs(charRollup.byCat) do
      accumulate(cat, catSum)
    end
  end

  if type(realmDB.dailyRollups) == "table" then
    for dateKey, rollup in pairs(realmDB.dailyRollups) do
      if inDateWindow(dateKey, startDate, endDate) and type(rollup) == "table" and type(rollup.byChar) == "table" then
        if type(charFilter) == "string" then
          accumulateCharRollup(rollup.byChar[charFilter])
        else
          for charName, charRollup in pairs(rollup.byChar) do
            if matchesCharFilter(charFilter, charName) then
              accumulateCharRollup(charRollup)
            end
          end
        end
      end
    end
  end

  local byCategory = {}
  local incomeCategories = {}
  local expenseCategories = {}

  for cat, amount in pairs(catTotals) do
    if amount ~= 0 then
      local absAmount = math.abs(amount)
      local isIncome = amount > 0
      local meta = NS.GetCategoryMeta and NS.GetCategoryMeta(cat) or nil
      local direction = meta and meta.direction or (isIncome and "income" or "expense")
      local label = meta and meta.label or cat
      local denom = isIncome and income or expense
      local share = denom > 0 and (absAmount / denom) or 0

      local row = {
        cat = cat,
        amount = amount,
        absAmount = absAmount,
        share = share,
        direction = direction,
        label = label,
      }
      byCategory[cat] = row
      if isIncome then
        incomeCategories[#incomeCategories + 1] = row
      else
        expenseCategories[#expenseCategories + 1] = row
      end
    end
  end

  table.sort(incomeCategories, sortCategoriesDesc)
  table.sort(expenseCategories, sortCategoriesDesc)

  local liquid, assets = sumBalances(realmDB, charFilter)
  local netWorth = safeAdd(liquid, assets)
  local netFlow = safeAdd(income, -expense)

  return {
    income = income,
    expense = expense,
    netFlow = netFlow,
    liquid = liquid,
    assets = assets,
    netWorth = netWorth,
    byCategory = byCategory,
    incomeCategories = incomeCategories,
    expenseCategories = expenseCategories,
  }
end

function Analytics.DrillDownCategory(realmDB, category, opts)
  assertRealmDB(realmDB)
  if type(category) ~= "string" or category == "" then
    error("category must be a non-empty string", 2)
  end
  if opts ~= nil and type(opts) ~= "table" then
    error("opts must be a table or nil", 2)
  end

  local options = opts or {}
  local charFilter = assertOptionalChar(options.char)
  local startTs, endTs = resolvePeriodWindow(options.period, options.nowTs)

  local groups = {}
  local rows = {}

  if type(realmDB.ledger) == "table" then
    for i = 1, #realmDB.ledger do
      local entry = realmDB.ledger[i]
      if type(entry) == "table" and entry.cat == category then
        if matchesCharFilter(charFilter, entry.char) and inTimestampWindow(entry.ts, startTs, endTs) then
          local key = resolveDrillDownKey(entry)
          local bucket = groups[key]
          if not bucket then
            bucket = {
              key = key,
              itemID = entry.itemID,
              itemName = entry.itemName,
              counterparty = entry.counterparty,
              note = entry.note,
              source = entry.source,
              amount = 0,
              absAmount = 0,
              qty = 0,
              count = 0,
            }
            groups[key] = bucket
            rows[#rows + 1] = bucket
          else
            if bucket.itemName == nil and entry.itemName ~= nil then
              bucket.itemName = entry.itemName
            end
            if bucket.counterparty == nil and entry.counterparty ~= nil then
              bucket.counterparty = entry.counterparty
            end
            if bucket.note == nil and entry.note ~= nil then
              bucket.note = entry.note
            end
            if bucket.source == nil and entry.source ~= nil then
              bucket.source = entry.source
            end
          end

          if type(entry.amount) == "number" then
            bucket.amount = safeAdd(bucket.amount, entry.amount)
            bucket.absAmount = math.abs(bucket.amount)
          end
          if type(entry.qty) == "number" then
            bucket.qty = bucket.qty + entry.qty
          end
          bucket.count = bucket.count + 1
        end
      end
    end
  end

  table.sort(rows, sortDrillDownDesc)
  return rows
end

function Analytics.GetChartSeries(realmDB, period, nowTs)
  assertRealmDB(realmDB)
  local _, _, startDate, endDate = resolvePeriodWindow(period, nowTs)

  local byDate = {}

  if type(realmDB.dailyRollups) == "table" then
    for dateKey, rollup in pairs(realmDB.dailyRollups) do
      if inDateWindow(dateKey, startDate, endDate) and type(rollup) == "table" then
        local hasLiquid = type(rollup.endLiquid) == "number"
        local hasAssets = type(rollup.endAssets) == "number"
        if hasLiquid or hasAssets then
          local liquid = hasLiquid and rollup.endLiquid or 0
          local assets = hasAssets and rollup.endAssets or 0
          byDate[dateKey] = {
            date = dateKey,
            liquid = liquid,
            assets = assets,
            netWorth = safeAdd(liquid, assets),
          }
        end
      end
    end
  end

  if endDate ~= nil then
    local liveLiquid, liveAssets, hasChars = sumBalances(realmDB, nil)
    if hasChars then
      byDate[endDate] = {
        date = endDate,
        liquid = liveLiquid,
        assets = liveAssets,
        netWorth = safeAdd(liveLiquid, liveAssets),
      }
    end
  end

  local series = {}
  for _, point in pairs(byDate) do
    series[#series + 1] = point
  end
  table.sort(series, sortSeriesAsc)
  return series
end

function Analytics.GetCashflowSeries(realmDB, opts)
  assertRealmDB(realmDB)
  if opts ~= nil and type(opts) ~= "table" then
    error("opts must be a table or nil", 2)
  end

  local options = opts or {}
  local charFilter = assertOptionalChar(options.char)
  local startTs, endTs, startDate, endDate = resolvePeriodWindow(options.period, options.nowTs)
  local includeTransfers = (charFilter ~= nil) and (options.includeTransfers == true)

  local byDate = {}

  local function ensureDay(dateKey)
    local bucket = byDate[dateKey]
    if not bucket then
      bucket = {
        date = dateKey,
        income = 0,
        expense = 0,
        netFlow = 0,
      }
      byDate[dateKey] = bucket
    end
    return bucket
  end

  local function accumulateDay(dateKey, cat, amount)
    if type(dateKey) ~= "string" or type(cat) ~= "string" or type(amount) ~= "number" or amount == 0 then
      return
    end
    if isInternalCategory(cat) and not includeTransfers then
      return
    end
    local bucket = ensureDay(dateKey)
    if amount > 0 then
      bucket.income = safeAdd(bucket.income, amount)
    else
      bucket.expense = safeAdd(bucket.expense, -amount)
    end
  end

  if type(realmDB.ledger) == "table" then
    for i = 1, #realmDB.ledger do
      local entry = realmDB.ledger[i]
      if type(entry) == "table" and matchesCharFilter(charFilter, entry.char) then
        if inTimestampWindow(entry.ts, startTs, endTs) then
          accumulateDay(NS.FormatUTCDate(entry.ts), entry.cat, entry.amount)
        end
      end
    end
  end

  local function accumulateCharRollup(dateKey, charRollup)
    if type(charRollup) ~= "table" or type(charRollup.byCat) ~= "table" then
      return
    end
    for cat, catSum in pairs(charRollup.byCat) do
      accumulateDay(dateKey, cat, catSum)
    end
  end

  if type(realmDB.dailyRollups) == "table" then
    for dateKey, rollup in pairs(realmDB.dailyRollups) do
      if inDateWindow(dateKey, startDate, endDate) and type(rollup) == "table" and type(rollup.byChar) == "table" then
        if type(charFilter) == "string" then
          accumulateCharRollup(dateKey, rollup.byChar[charFilter])
        else
          for charName, charRollup in pairs(rollup.byChar) do
            if matchesCharFilter(charFilter, charName) then
              accumulateCharRollup(dateKey, charRollup)
            end
          end
        end
      end
    end
  end

  local series = {}
  for _, point in pairs(byDate) do
    if point.income > 0 or point.expense > 0 then
      point.netFlow = safeAdd(point.income, -point.expense)
      series[#series + 1] = point
    end
  end
  table.sort(series, sortSeriesAsc)
  return series
end

function Analytics.GetCumulativeProfitSeries(realmDB, opts)
  local daily = Analytics.GetCashflowSeries(realmDB, opts)
  local running = 0
  local series = {}
  for i = 1, #daily do
    local pt = daily[i]
    running = safeAdd(running, pt.netFlow or 0)
    series[i] = {
      date = pt.date,
      income = pt.income or 0,
      expense = pt.expense or 0,
      dayNet = pt.netFlow or 0,
      cumulative = running,
    }
  end
  return series
end
