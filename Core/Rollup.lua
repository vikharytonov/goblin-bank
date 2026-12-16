local _, NS = ...

local Rollup = {}
NS.Rollup = Rollup

local SECONDS_PER_DAY = 86400
Rollup.SECONDS_PER_DAY = SECONDS_PER_DAY

local function assertRealmDB(realmDB)
  if type(realmDB) ~= "table" then
    error("realmDB must be a table", 3)
  end
  if type(realmDB.dailyRollups) ~= "table" then
    realmDB.dailyRollups = {}
  end
end

local function assertTimestamp(ts, name)
  if type(ts) ~= "number" or ts ~= ts or ts == math.huge or ts == -math.huge then
    error((name or "ts") .. " must be a finite number", 3)
  end
end

local function assertRetentionDays(retentionDays)
  if type(retentionDays) ~= "number"
      or retentionDays ~= retentionDays
      or retentionDays == math.huge
      or retentionDays == -math.huge
      or math.floor(retentionDays) ~= retentionDays then
    error("retentionDays must be a finite integer", 3)
  end
end

local function addCopper(a, b)
  if NS.Money and NS.Money.Add then
    return NS.Money.Add(a, b)
  end
  return a + b
end

local function ensureDay(realmDB, dateKey)
  local day = realmDB.dailyRollups[dateKey]
  if type(day) ~= "table" then
    day = { byChar = {} }
    realmDB.dailyRollups[dateKey] = day
  elseif type(day.byChar) ~= "table" then
    day.byChar = {}
  end
  return day
end

local function ensureCharBucket(day, charName)
  local bucket = day.byChar[charName]
  if type(bucket) ~= "table" then
    bucket = { income = 0, expense = 0, byCat = {} }
    day.byChar[charName] = bucket
  else
    if type(bucket.income) ~= "number" then
      bucket.income = 0
    end
    if type(bucket.expense) ~= "number" then
      bucket.expense = 0
    end
    if type(bucket.byCat) ~= "table" then
      bucket.byCat = {}
    end
  end
  return bucket
end

function Rollup.DateKey(ts)
  assertTimestamp(ts, "ts")
  return NS.FormatUTCDate(ts)
end

function Rollup.SnapshotDay(realmDB, nowTs)
  assertRealmDB(realmDB)
  assertTimestamp(nowTs, "nowTs")

  local endLiquid = 0
  local endAssets = 0
  if type(realmDB.characters) == "table" then
    for _, charData in pairs(realmDB.characters) do
      if type(charData) == "table" then
        if type(charData.money) == "number" then
          endLiquid = addCopper(endLiquid, charData.money)
        end
        if type(charData.assetsValue) == "number" then
          endAssets = addCopper(endAssets, charData.assetsValue)
        end
      end
    end
  end

  local dateKey = Rollup.DateKey(nowTs)
  local day = ensureDay(realmDB, dateKey)
  day.endLiquid = endLiquid
  day.endAssets = endAssets
  return day
end

local function foldEntry(realmDB, entry)
  local dateKey = Rollup.DateKey(entry.ts)
  local day = ensureDay(realmDB, dateKey)
  local bucket = ensureCharBucket(day, entry.char)

  local cat = entry.cat
  local amount = entry.amount
  bucket.byCat[cat] = addCopper(bucket.byCat[cat] or 0, amount)

  local isInternal
  if NS.IsInternalCategory then
    isInternal = NS.IsInternalCategory(cat)
  else
    isInternal = cat == "transfer_in" or cat == "transfer_out"
  end
  if not isInternal then
    if amount > 0 then
      bucket.income = addCopper(bucket.income, amount)
    elseif amount < 0 then
      bucket.expense = addCopper(bucket.expense, math.abs(amount))
    end
  end
end

function Rollup.Prune(realmDB, retentionDays, nowTs)
  assertRealmDB(realmDB)
  assertRetentionDays(retentionDays)
  assertTimestamp(nowTs, "nowTs")

  if retentionDays <= 0 then
    return 0
  end

  if type(realmDB.ledger) ~= "table" or #realmDB.ledger == 0 then
    return 0
  end

  local cutoffTs = nowTs - retentionDays * SECONDS_PER_DAY
  local kept = {}
  local prunedCount = 0

  for i = 1, #realmDB.ledger do
    local entry = realmDB.ledger[i]
    if entry.ts < cutoffTs then
      foldEntry(realmDB, entry)
      prunedCount = prunedCount + 1
    else
      kept[#kept + 1] = entry
    end
  end

  if prunedCount > 0 then
    realmDB.ledger = kept
  end

  return prunedCount
end
