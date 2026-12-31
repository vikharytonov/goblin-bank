local _, NS = ...

local AuctionatorHistory = {}
NS.AuctionatorHistory = AuctionatorHistory

AuctionatorHistory.EPOCH_2020_01_01 = 1577836800
AuctionatorHistory.SECONDS_PER_DAY = 86400
AuctionatorHistory.WEEKDAYS = { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" }
AuctionatorHistory.MIN_CONFIDENT_SAMPLES = 2

local function isFiniteNumber(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function normalizePositiveInt(v)
  if not isFiniteNumber(v) or v <= 0 then
    return nil
  end
  local floored = math.floor(v)
  if floored <= 0 then
    return nil
  end
  return floored
end

local function normalizeNonNegativeInt(v)
  if not isFiniteNumber(v) or v < 0 then
    return nil
  end
  return math.floor(v)
end

local function parseDayKey(k)
  if type(k) == "number" and isFiniteNumber(k) then
    return math.floor(k)
  end
  if type(k) == "string" then
    local n = tonumber(k)
    if n and isFiniteNumber(n) and math.floor(n) == n then
      return n
    end
  end
  return nil
end

local function computeMedian(sorted)
  local count = #sorted
  if count == 0 then
    return nil
  end
  local mid = math.floor((count + 1) / 2)
  if (count % 2) == 1 then
    return sorted[mid]
  end
  return math.floor((sorted[mid] + sorted[mid + 1]) / 2)
end

function AuctionatorHistory.DayIndexToWeekday(dayIndex)
  if not isFiniteNumber(dayIndex) then
    error("dayIndex must be a finite number", 2)
  end
  local d = math.floor(dayIndex)
  -- 2020-01-01 (day 0) was Wednesday (index 3 in 1=Mon..7=Sun).
  return ((d + 2) % 7) + 1
end

function AuctionatorHistory.TimestampToDayIndex(ts)
  if not isFiniteNumber(ts) then
    error("ts must be a finite number", 2)
  end
  return math.floor((ts - AuctionatorHistory.EPOCH_2020_01_01) / AuctionatorHistory.SECONDS_PER_DAY)
end

local function normalizeRealmToken(s)
  if type(s) ~= "string" then
    return ""
  end
  return string.lower((string.gsub(s, "[%s%-_]+", "")))
end

local function findRealmBucket(priceDB, realmKey, fallbackRealm)
  if type(realmKey) == "string" and realmKey ~= "" and type(priceDB[realmKey]) == "table" then
    return priceDB[realmKey]
  end
  if type(fallbackRealm) == "string" and fallbackRealm ~= "" and type(priceDB[fallbackRealm]) == "table" then
    return priceDB[fallbackRealm]
  end

  local spaceKey = type(realmKey) == "string" and string.gsub(realmKey, "%-", " ") or nil
  if spaceKey and type(priceDB[spaceKey]) == "table" then
    return priceDB[spaceKey]
  end

  local targetKeyNorm = normalizeRealmToken(realmKey)
  local targetRealmNorm = normalizeRealmToken(fallbackRealm)
  local singleKey, singleCount = nil, 0
  local prefixMatch = nil

  for k, v in pairs(priceDB) do
    if type(k) == "string" and k ~= "__dbversion" and type(v) == "table" then
      singleKey = v
      singleCount = singleCount + 1
      local kNorm = normalizeRealmToken(k)
      if targetKeyNorm ~= "" and kNorm == targetKeyNorm then
        return v
      end
      if targetRealmNorm ~= "" and (kNorm == targetRealmNorm or string.find(kNorm, targetRealmNorm, 1, true) == 1) then
        prefixMatch = prefixMatch or v
      end
    end
  end

  if prefixMatch then
    return prefixMatch
  end
  if singleCount == 1 then
    return singleKey
  end
  return nil
end

function AuctionatorHistory.FindItemRecord(priceDB, realmKey, itemID, fallbackRealm)
  if type(priceDB) ~= "table" then
    return nil
  end
  local validID = normalizePositiveInt(itemID)
  if not validID then
    return nil
  end

  local realmBucket = findRealmBucket(priceDB, realmKey, fallbackRealm)
  if not realmBucket then
    return nil
  end

  local rec = realmBucket[tostring(validID)] or realmBucket[validID]
  if type(rec) ~= "table" then
    return nil
  end
  return rec
end

local function emptyWeekdays()
  local days = {}
  for w = 1, 7 do
    days[w] = {
      weekday = w,
      day = AuctionatorHistory.WEEKDAYS[w],
      n = 0,
      lowest = nil,
      median = nil,
      highest = nil,
      avgPosted = nil,
      lowConfidence = true,
    }
  end
  return days
end

local function collectDayKeys(record, minDay, maxDay)
  local daySet = {}
  local tables = { record.h, record.l, record.a }
  for t = 1, 3 do
    local tbl = tables[t]
    if type(tbl) == "table" then
      for k in pairs(tbl) do
        local day = parseDayKey(k)
        if day ~= nil then
          local inMin = (minDay == nil) or (day >= minDay)
          local inMax = (maxDay == nil) or (day <= maxDay)
          if inMin and inMax then
            daySet[day] = k
          end
        end
      end
    end
  end
  return daySet
end

local function lookupDayValue(tbl, day, origKey)
  if type(tbl) ~= "table" then
    return nil
  end
  local v = tbl[origKey]
  if v == nil then
    v = tbl[tostring(day)]
  end
  if v == nil then
    v = tbl[day]
  end
  return v
end

function AuctionatorHistory.AggregateWeekdays(record, opts)
  local cfg = type(opts) == "table" and opts or {}
  local windowDays = normalizeNonNegativeInt(cfg.windowDays) or 0
  local minDay = nil
  local maxDay = nil
  if windowDays > 0 and isFiniteNumber(cfg.nowTs) then
    maxDay = AuctionatorHistory.TimestampToDayIndex(cfg.nowTs)
    minDay = maxDay - windowDays + 1
  end

  if type(record) ~= "table" then
    return {
      hasHistory = false,
      totalDays = 0,
      latestPrice = nil,
      weekdays = emptyWeekdays(),
    }
  end

  local buckets = {}
  for w = 1, 7 do
    buckets[w] = { points = {}, postedSum = 0, postedCount = 0, n = 0 }
  end

  local daySet = collectDayKeys(record, minDay, maxDay)
  local totalDays = 0

  for day, origKey in pairs(daySet) do
    local w = AuctionatorHistory.DayIndexToWeekday(day)
    local b = buckets[w]
    local hVal = normalizePositiveInt(lookupDayValue(record.h, day, origKey))
    local lVal = normalizePositiveInt(lookupDayValue(record.l, day, origKey))
    local aVal = normalizeNonNegativeInt(lookupDayValue(record.a, day, origKey))

    local hasPrice = false
    if hVal then
      b.points[#b.points + 1] = hVal
      hasPrice = true
    end
    if lVal and lVal ~= hVal then
      b.points[#b.points + 1] = lVal
      hasPrice = true
    end
    if hasPrice then
      b.n = b.n + 1
      totalDays = totalDays + 1
    end
    if aVal then
      b.postedSum = b.postedSum + aVal
      b.postedCount = b.postedCount + 1
    end
  end

  local weekdays = {}
  for w = 1, 7 do
    local b = buckets[w]
    table.sort(b.points)
    local count = #b.points
    weekdays[w] = {
      weekday = w,
      day = AuctionatorHistory.WEEKDAYS[w],
      n = b.n,
      lowest = count > 0 and b.points[1] or nil,
      median = computeMedian(b.points),
      highest = count > 0 and b.points[count] or nil,
      avgPosted = b.postedCount > 0 and math.floor((b.postedSum / b.postedCount) + 0.5) or nil,
      lowConfidence = b.n < AuctionatorHistory.MIN_CONFIDENT_SAMPLES,
    }
  end

  return {
    hasHistory = totalDays > 0,
    totalDays = totalDays,
    latestPrice = normalizePositiveInt(record.m),
    weekdays = weekdays,
  }
end

function AuctionatorHistory.GetItemHistory(priceDB, realmKey, itemID, opts)
  local cfg = type(opts) == "table" and opts or {}
  local record = AuctionatorHistory.FindItemRecord(priceDB, realmKey, itemID, cfg.fallbackRealm)
  return AuctionatorHistory.AggregateWeekdays(record, cfg)
end
