local _, NS = ...

local CraftPlanner = {}
NS.CraftPlanner = CraftPlanner

local AH_CUT_RATE = 0.05
local DEFAULT_WEIGHTS = {
  [1] = { 1.0 },
  [2] = { 0.60, 0.40 },
  [3] = { 0.40, 0.40, 0.20 },
}
local OWNED_BUCKETS = { "bags", "bank", "mail" }

local function isFiniteNumber(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function positiveInt(v)
  if not isFiniteNumber(v) or v <= 0 then
    return nil
  end
  local floored = math.floor(v)
  return floored > 0 and floored or nil
end

local function getHistory(priceDB, realmKey, fallbackRealm, itemID, windowDays, nowTs)
  if not NS.AuctionatorHistory then
    return { hasHistory = false, totalDays = 0, latestPrice = nil, weekdays = {} }
  end
  return NS.AuctionatorHistory.GetItemHistory(priceDB, realmKey, itemID, {
    fallbackRealm = fallbackRealm,
    windowDays = windowDays,
    nowTs = nowTs,
  })
end

local function overallMedianFromHistory(hist)
  if type(hist) ~= "table" or not hist.hasHistory then
    return nil
  end
  local values = {}
  for w = 1, 7 do
    local d = hist.weekdays[w]
    if d and d.median then
      values[#values + 1] = d.median
    end
  end
  if #values == 0 then
    return hist.latestPrice
  end
  table.sort(values)
  local mid = math.floor((#values + 1) / 2)
  if (#values % 2) == 1 then
    return values[mid]
  end
  return math.floor((values[mid] + values[mid + 1]) / 2)
end

local function avgPostedFromHistory(hist)
  if type(hist) ~= "table" or not hist.hasHistory then
    return nil
  end
  local sum, count = 0, 0
  for w = 1, 7 do
    local d = hist.weekdays[w]
    if d and d.avgPosted and d.avgPosted > 0 then
      sum = sum + d.avgPosted
      count = count + 1
    end
  end
  if count == 0 then
    return nil
  end
  return math.floor((sum / count) + 0.5)
end

local function findRecipeAcrossAlts(realmDB, itemID)
  if type(realmDB) ~= "table" or type(realmDB.recipes) ~= "table" then
    return nil, nil
  end
  local bestChar, bestRecipe = nil, nil
  for charName, charRecipes in pairs(realmDB.recipes) do
    if type(charRecipes) == "table" and type(charRecipes[itemID]) == "table" then
      if not bestChar or charName < bestChar then
        bestChar = charName
        bestRecipe = charRecipes[itemID]
      end
    end
  end
  return bestRecipe, bestChar
end

local function resolveConversions(realmDB, explicitConversions)
  if type(explicitConversions) == "table" then
    return explicitConversions
  end
  if NS.ProfessionCollector and type(NS.ProfessionCollector.GetConversions) == "function" then
    return NS.ProfessionCollector.GetConversions(realmDB)
  end
  return type(realmDB) == "table" and type(realmDB.conversions) == "table" and realmDB.conversions or {}
end

local function resolveVendorSellPrice(realmDB, itemID)
  if type(realmDB) ~= "table" or type(realmDB.characters) ~= "table" then
    return 0
  end
  for _, charData in pairs(realmDB.characters) do
    if type(charData) == "table" and type(charData.assets) == "table" then
      for b = 1, #OWNED_BUCKETS do
        local bucket = charData.assets[OWNED_BUCKETS[b]]
        local entry = type(bucket) == "table" and bucket[itemID] or nil
        if type(entry) == "table" and positiveInt(entry.vendorPrice) then
          return positiveInt(entry.vendorPrice)
        end
      end
    end
  end
  return 0
end

function CraftPlanner.CountOwned(realmDB, itemID)
  if type(realmDB) ~= "table" or type(realmDB.characters) ~= "table" or not positiveInt(itemID) then
    return 0
  end
  local total = 0
  for _, charData in pairs(realmDB.characters) do
    if type(charData) == "table" and type(charData.assets) == "table" then
      for b = 1, #OWNED_BUCKETS do
        local bucket = charData.assets[OWNED_BUCKETS[b]]
        local entry = type(bucket) == "table" and bucket[itemID] or nil
        if type(entry) == "table" and positiveInt(entry.count) then
          total = total + positiveInt(entry.count)
        end
      end
    end
  end
  return total
end

function CraftPlanner.ListAvailableItems(realmDB, explicitConversions)
  local byID = {}
  if type(realmDB) == "table" and type(realmDB.recipes) == "table" then
    for charName, charRecipes in pairs(realmDB.recipes) do
      if type(charRecipes) == "table" then
        for outID, rec in pairs(charRecipes) do
          if type(rec) == "table" and positiveInt(outID) then
            local existing = byID[outID]
            if not existing or charName < existing.crafter then
              byID[outID] = {
                itemID = outID,
                name = rec.name or ("Item #" .. tostring(outID)),
                profession = rec.profession or "Profession",
                crafter = charName,
                yield = positiveInt(rec.yield) or 1,
                conversion = nil,
              }
            end
          end
        end
      end
    end
  end

  local conversions = resolveConversions(realmDB, explicitConversions)
  for outID, conv in pairs(conversions) do
    if type(conv) == "table" and positiveInt(outID) and positiveInt(conv.sourceItemID) then
      local srcRecipe, srcCrafter = findRecipeAcrossAlts(realmDB, conv.sourceItemID)
      if srcRecipe then
        local ratio = (isFiniteNumber(conv.ratio) and conv.ratio > 0) and conv.ratio or 1
        local label = (type(conv.label) == "string" and conv.label ~= "")
          and conv.label
          or ("Item #" .. tostring(outID))
        byID[outID] = {
          itemID = outID,
          name = label,
          profession = srcRecipe.profession or "Conversion",
          crafter = srcCrafter,
          yield = math.max(1, math.floor((positiveInt(srcRecipe.yield) or 1) * ratio)),
          conversion = conv,
        }
      end
    end
  end

  local list = {}
  for _, entry in pairs(byID) do
    list[#list + 1] = entry
  end
  table.sort(list, function(a, b)
    if a.name ~= b.name then
      return a.name < b.name
    end
    return a.itemID < b.itemID
  end)
  return list
end

function CraftPlanner.ComputeRealizedStats(realmDB, itemID, nowTs, windowDays)
  local stats = {
    soldQty = 0,
    grossSaleCopper = 0,
    depositCopper = 0,
    buyQty = 0,
    buyCopper = 0,
    avgDailySold = 0,
    realizedWeeklySold = 0,
    lostDepositPerUnit = 0,
    realizedUnitNet = 0,
    hasHistory = false,
  }
  if type(realmDB) ~= "table" or type(realmDB.ledger) ~= "table" or not positiveInt(itemID) then
    return stats
  end

  local cutoff = nil
  if isFiniteNumber(nowTs) and isFiniteNumber(windowDays) and windowDays > 0 then
    cutoff = nowTs - (windowDays * 86400)
  end

  local saleDays = {}
  local saleDayCount = 0

  for i = 1, #realmDB.ledger do
    local entry = realmDB.ledger[i]
    if type(entry) == "table" and entry.itemID == itemID then
      local inWindow = (cutoff == nil) or (isFiniteNumber(entry.ts) and entry.ts >= cutoff)
      if inWindow then
        local qty = positiveInt(entry.qty) or 1
        local amt = isFiniteNumber(entry.amount) and entry.amount or 0
        if entry.cat == "ah_sale" and amt > 0 then
          stats.soldQty = stats.soldQty + qty
          stats.grossSaleCopper = stats.grossSaleCopper + amt
          if isFiniteNumber(entry.ts) then
            local dayBucket = math.floor(entry.ts / 86400)
            if not saleDays[dayBucket] then
              saleDays[dayBucket] = true
              saleDayCount = saleDayCount + 1
            end
          end
        elseif entry.cat == "ah_deposit" and amt < 0 then
          stats.depositCopper = stats.depositCopper + math.abs(amt)
        elseif entry.cat == "ah_buy" and amt < 0 then
          stats.buyQty = stats.buyQty + qty
          stats.buyCopper = stats.buyCopper + math.abs(amt)
        end
      end
    end
  end

  if stats.soldQty > 0 then
    stats.hasHistory = true
    stats.lostDepositPerUnit = math.floor(stats.depositCopper / stats.soldQty)
    stats.realizedUnitNet = math.floor((stats.grossSaleCopper - stats.depositCopper) / stats.soldQty)
    local denomDays = saleDayCount > 0 and saleDayCount or 1
    stats.avgDailySold = math.floor((stats.soldQty / denomDays) + 0.5)
    local spanWeeks = (isFiniteNumber(windowDays) and windowDays > 0) and (windowDays / 7) or math.max(1, denomDays / 7)
    stats.realizedWeeklySold = math.floor((stats.soldQty / math.max(1, spanWeeks)) + 0.5)
  end

  return stats
end

local function allocateAcrossDays(rankedDays, totalQty, roundStep)
  local k = #rankedDays
  if k == 0 or totalQty <= 0 then
    return {}
  end

  local weights = DEFAULT_WEIGHTS[k] or DEFAULT_WEIGHTS[3]
  local allHaveSupply = true
  local totalSupplyCap = 0
  for i = 1, k do
    local cap = rankedDays[i].avgPosted
    if not cap or cap <= 0 then
      allHaveSupply = false
      break
    end
    totalSupplyCap = totalSupplyCap + cap
  end
  local useSupplyCaps = allHaveSupply and (totalSupplyCap >= totalQty)

  local alloc = {}
  local assigned = 0
  for i = 1, k do
    local target = math.floor((totalQty * weights[i]) + 0.5)
    if roundStep and roundStep > 1 then
      target = math.floor((target / roundStep) + 0.5) * roundStep
    end
    if useSupplyCaps and target > rankedDays[i].avgPosted then
      target = rankedDays[i].avgPosted
    end
    alloc[i] = math.max(0, target)
    assigned = assigned + alloc[i]
  end

  local remainder = totalQty - assigned
  if remainder > 0 then
    for i = 1, k do
      if remainder <= 0 then
        break
      end
      local room = useSupplyCaps and math.max(0, rankedDays[i].avgPosted - alloc[i]) or remainder
      local add = math.min(remainder, room)
      alloc[i] = alloc[i] + add
      remainder = remainder - add
    end
    if remainder > 0 then
      alloc[1] = alloc[1] + remainder
    end
  elseif remainder < 0 then
    local excess = -remainder
    for i = k, 1, -1 do
      if excess <= 0 then
        break
      end
      local take = math.min(excess, alloc[i])
      alloc[i] = alloc[i] - take
      excess = excess - take
    end
  end

  local result = {}
  for i = 1, k do
    if alloc[i] > 0 then
      result[#result + 1] = {
        weekday = rankedDays[i].weekday,
        day = rankedDays[i].day,
        qty = alloc[i],
        median = rankedDays[i].median,
        lowest = rankedDays[i].lowest,
        highest = rankedDays[i].highest,
        avgPosted = rankedDays[i].avgPosted,
        lowConfidence = rankedDays[i].lowConfidence,
      }
    end
  end
  return result
end

local function computeDepositTiers(vendorSellPrice, batchSize)
  if not vendorSellPrice or vendorSellPrice <= 0 or not batchSize or batchSize <= 0 then
    return { h12 = 0, h24 = 0, h48 = 0 }
  end
  local base = vendorSellPrice * batchSize
  return {
    h12 = math.max(1, math.floor(base * 0.15)),
    h24 = math.max(1, math.floor(base * 0.30)),
    h48 = math.max(1, math.floor(base * 0.60)),
  }
end

function CraftPlanner.BuildPlan(opts)
  if type(opts) ~= "table" or type(opts.realmDB) ~= "table" then
    return { ok = false, error = "realmDB is required" }
  end
  local realmDB = opts.realmDB
  local outputItemID = positiveInt(opts.outputItemID)
  if not outputItemID then
    return { ok = false, error = "outputItemID must be a positive integer" }
  end

  local plannerDB = type(realmDB.planner) == "table" and realmDB.planner or {}
  local trackedEntry = type(plannerDB.tracked) == "table" and plannerDB.tracked[outputItemID] or {}
  local windowDays = opts.windowDays
  if windowDays == nil then
    windowDays = isFiniteNumber(plannerDB.historyWindow) and plannerDB.historyWindow or 60
  end
  local nowTs = opts.nowTs
  local priceDB = opts.priceDB
  local realmKey = opts.realmKey
  local fallbackRealm = opts.fallbackRealm
  local priceResolver = opts.priceResolver
  local reagentModes = type(opts.reagentModes) == "table" and opts.reagentModes
    or (type(trackedEntry) == "table" and type(trackedEntry.reagentModes) == "table" and trackedEntry.reagentModes)
    or {}
  local manualVendorPrices = type(opts.manualVendorPrices) == "table" and opts.manualVendorPrices
    or (type(trackedEntry) == "table"
      and type(trackedEntry.manualVendorPrices) == "table"
      and trackedEntry.manualVendorPrices)
    or {}

  local conversions = resolveConversions(realmDB, opts.conversions)
  local conversion = conversions[outputItemID]
  local sourceItemID = conversion and conversion.sourceItemID or outputItemID
  local ratio = (conversion and isFiniteNumber(conversion.ratio) and conversion.ratio > 0) and conversion.ratio or 1

  local rootRecipe, rootCrafter = findRecipeAcrossAlts(realmDB, sourceItemID)
  if not rootRecipe then
    return { ok = false, error = "No cached recipe found for item " .. tostring(outputItemID) }
  end

  local effectiveYield = math.max(1, math.floor((positiveInt(rootRecipe.yield) or 1) * ratio))
  local outputHistory = getHistory(priceDB, realmKey, fallbackRealm, outputItemID, windowDays, nowTs)
  local realized = CraftPlanner.ComputeRealizedStats(realmDB, outputItemID, nowTs, windowDays)

  local rawTarget = positiveInt(opts.weeklyTarget)
    or (type(trackedEntry) == "table" and positiveInt(trackedEntry.weeklyTarget))
  local suggestedTarget = effectiveYield
  if realized.realizedWeeklySold > 0 then
    suggestedTarget = math.max(effectiveYield, math.ceil(realized.realizedWeeklySold / effectiveYield) * effectiveYield)
  else
    local avgPosted = avgPostedFromHistory(outputHistory)
    if avgPosted and avgPosted > 0 then
      local share = math.max(effectiveYield, math.floor(avgPosted * 0.10))
      suggestedTarget = math.ceil(share / effectiveYield) * effectiveYield
    end
  end

  local requestedTarget = rawTarget or suggestedTarget
  local craftsNeeded = math.max(1, math.ceil(requestedTarget / effectiveYield))
  local actualOutputQty = craftsNeeded * effectiveYield

  local itemHistories = { [outputItemID] = outputHistory }
  local reagentOwned = {}
  local warnings = {}
  local ahLeaves = {}
  local vendorLeaves = {}

  local function resolveFallbackUnitPrice(itemID)
    if type(priceResolver) == "function" then
      local ok, res = pcall(priceResolver, itemID, 0)
      if ok and type(res) == "table" and positiveInt(res.unitPrice) then
        return positiveInt(res.unitPrice), res.source or "AH"
      end
    end
    return 0, "None"
  end

  local function getAHUnitEstimate(itemID)
    local hist = itemHistories[itemID]
    if not hist then
      hist = getHistory(priceDB, realmKey, fallbackRealm, itemID, windowDays, nowTs)
      itemHistories[itemID] = hist
    end
    local med = overallMedianFromHistory(hist)
    if med then
      return med, hist, false
    end
    local fb = resolveFallbackUnitPrice(itemID)
    return fb, hist, true
  end

  local function getUnlimitedVendorPrice(itemID)
    local manual = positiveInt(manualVendorPrices[itemID])
    if manual then
      return manual
    end
    local vp = type(realmDB.vendorPrices) == "table" and realmDB.vendorPrices[itemID] or nil
    if type(vp) == "table" and vp.unlimited == true and positiveInt(vp.buyPrice) then
      return positiveInt(vp.buyPrice)
    end
    return nil
  end

  local function expandReagent(itemID, name, totalQty, visited, depth)
    reagentOwned[itemID] = CraftPlanner.CountOwned(realmDB, itemID)
    local vendorPrice = getUnlimitedVendorPrice(itemID)
    local ahUnitPrice, hist, noWeekday = getAHUnitEstimate(itemID)
    local subRecipe, subCrafter = nil, nil
    if not visited[itemID] then
      subRecipe, subCrafter = findRecipeAcrossAlts(realmDB, itemID)
    end

    local craftUnitCost = nil
    local childNodes = nil
    if subRecipe then
      visited[itemID] = true
      local subYield = positiveInt(subRecipe.yield) or 1
      local subCrafts = math.max(1, math.ceil(totalQty / subYield))
      local totalChildCost = 0
      childNodes = {}
      for i = 1, #(subRecipe.reagents or {}) do
        local r = subRecipe.reagents[i]
        local child = expandReagent(r.itemID, r.name, r.qty * subCrafts, visited, depth + 1)
        childNodes[#childNodes + 1] = child
        totalChildCost = totalChildCost + (child.effectiveUnitCost * child.qty)
      end
      visited[itemID] = nil
      craftUnitCost = math.floor((totalChildCost / math.max(1, subCrafts * subYield)) + 0.5)
    end

    local override = reagentModes[itemID]
    local source
    if override == "vendor" and vendorPrice then
      source = "vendor"
    elseif override == "craft" and subRecipe then
      source = "craft"
    elseif override == "ah" then
      source = "ah"
    elseif vendorPrice then
      source = "vendor"
    elseif subRecipe and craftUnitCost and (ahUnitPrice == 0 or craftUnitCost <= ahUnitPrice) then
      source = "craft"
    else
      source = "ah"
    end

    if subRecipe and source == "ah" and craftUnitCost and craftUnitCost > 0 and ahUnitPrice > craftUnitCost then
      warnings[#warnings + 1] = {
        itemID = itemID,
        name = name or ("Item #" .. tostring(itemID)),
        craftUnitCost = craftUnitCost,
        ahUnitCost = ahUnitPrice,
        extraCopper = (ahUnitPrice - craftUnitCost) * totalQty,
        message = string.format(
          "Buying %s on AH costs more than crafting from raw mats",
          name or ("Item #" .. tostring(itemID))
        ),
      }
    end

    local effectiveUnitCost = ahUnitPrice
    if source == "vendor" then
      effectiveUnitCost = vendorPrice or 0
    elseif source == "craft" and craftUnitCost then
      effectiveUnitCost = craftUnitCost
    end

    return {
      itemID = itemID,
      name = name or (subRecipe and subRecipe.name) or ("Item #" .. tostring(itemID)),
      qty = totalQty,
      depth = depth,
      source = source,
      canCraft = subRecipe ~= nil,
      crafter = subCrafter,
      vendorPrice = vendorPrice,
      ahUnitPrice = ahUnitPrice,
      craftUnitCost = craftUnitCost,
      effectiveUnitCost = effectiveUnitCost,
      noWeekdayHistory = (source == "ah") and noWeekday or false,
      owned = reagentOwned[itemID],
      history = hist,
      children = (source == "craft") and childNodes or nil,
    }
  end

  local function collectLeaves(node)
    if node.source == "craft" and type(node.children) == "table" then
      for i = 1, #node.children do
        collectLeaves(node.children[i])
      end
      return
    end
    if node.source == "vendor" then
      local existing = vendorLeaves[node.itemID]
      if existing then
        existing.qty = existing.qty + node.qty
      else
        vendorLeaves[node.itemID] = {
          itemID = node.itemID,
          name = node.name,
          qty = node.qty,
          unitPrice = node.vendorPrice or 0,
          owned = node.owned,
        }
      end
    else
      local existing = ahLeaves[node.itemID]
      if existing then
        existing.qty = existing.qty + node.qty
      else
        ahLeaves[node.itemID] = {
          itemID = node.itemID,
          name = node.name,
          qty = node.qty,
          unitPrice = node.ahUnitPrice,
          noWeekdayHistory = node.noWeekdayHistory,
          owned = node.owned,
          history = node.history,
        }
      end
    end
  end

  local visited = { [sourceItemID] = true }
  local bom = {}
  for i = 1, #(rootRecipe.reagents or {}) do
    local r = rootRecipe.reagents[i]
    local node = expandReagent(r.itemID, r.name, r.qty * craftsNeeded, visited, 0)
    bom[#bom + 1] = node
    collectLeaves(node)
  end

  local schedule = {}
  local weekdayNames = NS.AuctionatorHistory and NS.AuctionatorHistory.WEEKDAYS
    or { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" }
  for w = 1, 7 do
    local outDay = outputHistory.weekdays and outputHistory.weekdays[w] or nil
    schedule[w] = {
      weekday = w,
      day = weekdayNames[w],
      buys = {},
      sell = nil,
      hold = false,
      lowConfidence = (not outDay) or (outDay.lowConfidence == true),
    }
  end

  local totalMatCost = 0
  local vendorBuys = {}
  for _, v in pairs(vendorLeaves) do
    v.totalCost = v.qty * v.unitPrice
    totalMatCost = totalMatCost + v.totalCost
    vendorBuys[#vendorBuys + 1] = v
  end
  table.sort(vendorBuys, function(a, b) return a.name < b.name end)

  local ahLeafList = {}
  for _, a in pairs(ahLeaves) do
    ahLeafList[#ahLeafList + 1] = a
  end
  table.sort(ahLeafList, function(a, b) return a.name < b.name end)

  local unscheduledBuys = {}
  for i = 1, #ahLeafList do
    local leaf = ahLeafList[i]
    local ranked = {}
    if leaf.history and leaf.history.hasHistory then
      for w = 1, 7 do
        local d = leaf.history.weekdays[w]
        if d and d.median then
          ranked[#ranked + 1] = d
        end
      end
    end
    table.sort(ranked, function(a, b)
      if a.median ~= b.median then
        return a.median < b.median
      end
      local pa, pb = a.avgPosted or 0, b.avgPosted or 0
      if pa ~= pb then
        return pa > pb
      end
      return a.weekday < b.weekday
    end)

    if #ranked > 0 then
      local top = {}
      for j = 1, math.min(3, #ranked) do
        top[j] = ranked[j]
      end
      local slices = allocateAcrossDays(top, leaf.qty, 1)
      for s = 1, #slices do
        local sl = slices[s]
        schedule[sl.weekday].buys[#schedule[sl.weekday].buys + 1] = {
          itemID = leaf.itemID,
          name = leaf.name,
          qty = sl.qty,
          maxPrice = sl.median,
          owned = leaf.owned,
          lowConfidence = sl.lowConfidence,
        }
        totalMatCost = totalMatCost + (sl.qty * sl.median)
      end
    else
      unscheduledBuys[#unscheduledBuys + 1] = {
        itemID = leaf.itemID,
        name = leaf.name,
        qty = leaf.qty,
        unitPrice = leaf.unitPrice,
        owned = leaf.owned,
        noWeekdayHistory = true,
      }
      totalMatCost = totalMatCost + (leaf.qty * leaf.unitPrice)
    end
  end

  local outputNoWeekdayHistory = not outputHistory.hasHistory
  local sellRanked = {}
  if outputHistory.hasHistory then
    for w = 1, 7 do
      local d = outputHistory.weekdays[w]
      if d and d.median then
        sellRanked[#sellRanked + 1] = d
      end
    end
  end
  table.sort(sellRanked, function(a, b)
    if a.median ~= b.median then
      return a.median > b.median
    end
    local pa, pb = a.avgPosted or 0, b.avgPosted or 0
    if pa ~= pb then
      return pa > pb
    end
    return a.weekday < b.weekday
  end)

  local outputVendorSell = resolveVendorSellPrice(realmDB, outputItemID)
  local grossRevenue = 0
  if #sellRanked > 0 then
    if #sellRanked >= 2 then
      local floorDay = sellRanked[#sellRanked]
      schedule[floorDay.weekday].hold = true
    end
    local sellCount = #sellRanked >= 2 and math.min(3, #sellRanked - 1) or 1
    local sellTop = {}
    for j = 1, sellCount do
      sellTop[j] = sellRanked[j]
    end
    local sellSlices = allocateAcrossDays(sellTop, actualOutputQty, effectiveYield)
    for s = 1, #sellSlices do
      local sl = sellSlices[s]
      local dailyVel = realized.avgDailySold > 0 and realized.avgDailySold or sl.qty
      local batchSize = math.min(sl.qty, math.max(effectiveYield, dailyVel))
      schedule[sl.weekday].sell = {
        itemID = outputItemID,
        qty = sl.qty,
        batchSize = batchSize,
        targetPrice = sl.median,
        lowPrice = sl.lowest,
        highPrice = sl.highest,
        lowConfidence = sl.lowConfidence,
        deposits = computeDepositTiers(outputVendorSell, batchSize),
      }
      grossRevenue = grossRevenue + (sl.qty * sl.median)
    end
  else
    local fbPrice = resolveFallbackUnitPrice(outputItemID)
    grossRevenue = actualOutputQty * fbPrice
  end

  local ahCut = math.floor((grossRevenue * AH_CUT_RATE) + 0.5)
  local expectedLostDeposits = realized.soldQty > 0 and (realized.lostDepositPerUnit * actualOutputQty) or 0
  local netRevenue = grossRevenue - ahCut - expectedLostDeposits
  local netProfit = netRevenue - totalMatCost
  local roiPercent = totalMatCost > 0 and ((netProfit / totalMatCost) * 100) or 0

  return {
    ok = true,
    outputItemID = outputItemID,
    outputName = (conversion and conversion.label and conversion.label ~= "") and conversion.label or rootRecipe.name,
    profession = rootRecipe.profession,
    crafter = rootCrafter,
    conversion = conversion,
    effectiveYield = effectiveYield,
    requestedTarget = requestedTarget,
    suggestedTarget = suggestedTarget,
    craftsNeeded = craftsNeeded,
    actualOutputQty = actualOutputQty,
    ownedOutput = CraftPlanner.CountOwned(realmDB, outputItemID),
    reagentOwned = reagentOwned,
    outputNoWeekdayHistory = outputNoWeekdayHistory,
    windowDays = windowDays,
    bom = bom,
    vendorBuys = vendorBuys,
    unscheduledBuys = unscheduledBuys,
    schedule = schedule,
    itemHistories = itemHistories,
    warnings = warnings,
    realized = realized,
    depositNote = realized.soldQty > 0 and "Realized ledger drag" or "Est. 1-cycle (0 lost deposit)",
    summary = {
      totalMatCost = totalMatCost,
      grossRevenue = grossRevenue,
      ahCut = ahCut,
      expectedLostDeposits = expectedLostDeposits,
      netRevenue = netRevenue,
      netProfit = netProfit,
      roiPercent = roiPercent,
    },
  }
end
