local _, NS = ...

local PriceAdapters = {}
NS.PriceAdapters = PriceAdapters

local CALLER_ID = NS.ADDON_NAME or "GoblinBank"
local ASSET_BUCKETS = { "bags", "bank", "mail", "auctions" }

local function normalizePositiveInt(value)
  if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
    return nil
  end
  if value <= 0 then
    return nil
  end
  local floored = math.floor(value)
  if floored <= 0 then
    return nil
  end
  return floored
end

local function safeCall(fn, ...)
  if type(fn) ~= "function" then
    return nil
  end
  local ok, result = pcall(fn, ...)
  if not ok then
    return nil
  end
  return normalizePositiveInt(result)
end

local function lookupAuctionatorFn(env)
  if type(env.auctionator) == "function" then
    return env.auctionator, false
  end
  local a = env.Auctionator
  if type(a) ~= "table" or type(a.API) ~= "table" or type(a.API.v1) ~= "table" then
    return nil, false
  end
  return a.API.v1.GetAuctionPriceByItemID, true
end

local function queryAuctionator(env, itemID)
  local ok, fn, needsCaller = pcall(lookupAuctionatorFn, env)
  if not ok or type(fn) ~= "function" then
    return nil
  end
  if needsCaller then
    return safeCall(fn, CALLER_ID, itemID)
  end
  return safeCall(fn, itemID)
end

local function queryAuxTable(tbl, itemID)
  if type(tbl) ~= "table" then
    return nil
  end
  local historyPrice = nil
  if type(tbl.history) == "table" then
    historyPrice = safeCall(tbl.history.market_value, tostring(itemID) .. ":0")
  end
  return historyPrice
    or safeCall(tbl.get_market_value, itemID)
    or safeCall(tbl.GetMarketValue, itemID)
end

local function runAuxLookup(env, itemID)
  if type(env.aux) == "function" then
    return safeCall(env.aux, itemID)
  end
  return queryAuxTable(env.aux, itemID)
    or queryAuxTable(env.Aux, itemID)
    or queryAuxTable(env.aux_addon, itemID)
end

local function queryAux(env, itemID)
  local ok, price = pcall(runAuxLookup, env, itemID)
  if not ok then
    return nil
  end
  return price
end

local function lookupTSMFn(env)
  if type(env.tsm) == "function" then
    return env.tsm, false
  end
  local tsm = env.TSM_API
  if type(tsm) ~= "table" then
    return nil, false
  end
  return tsm.GetCustomPriceValue, true
end

local function queryTSM(env, itemID)
  local ok, fn, needsSource = pcall(lookupTSMFn, env)
  if not ok or type(fn) ~= "function" then
    return nil
  end
  if needsSource then
    return safeCall(fn, "DBMarket", "i:" .. tostring(itemID))
  end
  return safeCall(fn, itemID)
end

function PriceAdapters.ResolvePrice(itemID, vendorPrice, envOrAdapters)
  local validItemID = normalizePositiveInt(itemID)
  if validItemID and type(envOrAdapters) == "table" then
    local ahPrice = queryAuctionator(envOrAdapters, validItemID)
      or queryAux(envOrAdapters, validItemID)
      or queryTSM(envOrAdapters, validItemID)
    if ahPrice then
      return { unitPrice = ahPrice, source = "AH" }
    end
  end

  local vendorCopper = normalizePositiveInt(vendorPrice)
  if vendorCopper then
    return { unitPrice = vendorCopper, source = "Vendor" }
  end

  return { unitPrice = 0, source = "None" }
end

function PriceAdapters.CreateResolver(envOrAdapters)
  return function(itemID, vendorPrice)
    return PriceAdapters.ResolvePrice(itemID, vendorPrice, envOrAdapters)
  end
end

local function resolveUnitPrice(resolver, itemID, vendorPrice)
  if type(resolver) == "function" then
    local ok, result = pcall(resolver, itemID, vendorPrice)
    if not ok or type(result) ~= "table" then
      return 0
    end
    return normalizePositiveInt(result.unitPrice) or 0
  end

  local env = type(resolver) == "table" and resolver or nil
  local resolved = PriceAdapters.ResolvePrice(itemID, vendorPrice, env)
  return resolved.unitPrice
end

local function valueBucket(bucket, resolver)
  if type(bucket) ~= "table" then
    return 0
  end

  local bucketTotal = 0
  for itemID, item in pairs(bucket) do
    local count = type(item) == "table" and normalizePositiveInt(item.count) or nil
    if count then
      local unitPrice = resolveUnitPrice(resolver, itemID, item.vendorPrice)
      bucketTotal = bucketTotal + (count * unitPrice)
    end
  end
  return bucketTotal
end

function PriceAdapters.ValueAssetMap(assets, resolver)
  local breakdown = {
    bags = 0,
    bank = 0,
    mail = 0,
    auctions = 0,
  }
  if type(assets) ~= "table" then
    return 0, breakdown
  end

  local totalValue = 0
  for i = 1, #ASSET_BUCKETS do
    local bucketName = ASSET_BUCKETS[i]
    local bucketValue = valueBucket(assets[bucketName], resolver)
    breakdown[bucketName] = bucketValue
    totalValue = totalValue + bucketValue
  end

  return totalValue, breakdown
end
