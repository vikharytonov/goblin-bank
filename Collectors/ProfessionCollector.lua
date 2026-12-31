local _, NS = ...

local ProfessionCollector = {}
NS.ProfessionCollector = ProfessionCollector

ProfessionCollector.DEFAULT_CONVERSIONS = {
  [18042] = {
    sourceItemID = 15997,
    ratio = 1,
    label = "Quest: Thorium Shells -> Thorium Headed Arrows",
    builtIn = true,
  },
}

local function isSecret(api, value)
  if type(NS.IsSecretValue) == "function" and NS.IsSecretValue(value, api) then
    return true
  end
  return type(api) == "table" and type(api.issecretvalue) == "function" and api.issecretvalue(value) == true
end

local function safeString(api, value)
  if isSecret(api, value) or type(value) ~= "string" or value == "" then
    return nil
  end
  return value
end

local function safeNumber(api, value)
  if isSecret(api, value) or type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
    return nil
  end
  return value
end

local function parseItemID(api, link)
  local text = safeString(api, link)
  if not text then
    return nil
  end
  local idStr = string.match(text, "item:(%d+)")
  local id = idStr and tonumber(idStr) or nil
  if id and id > 0 then
    return math.floor(id)
  end
  return nil
end

local function getCharIdentity(api)
  local realm = safeString(api, type(api.GetRealmName) == "function" and api.GetRealmName() or nil)
  local faction = safeString(api, type(api.UnitFactionGroup) == "function" and api.UnitFactionGroup("player") or nil)
  local charName = nil
  if type(NS.GetNormalizedPlayerName) == "function" then
    charName = NS.GetNormalizedPlayerName(api)
  elseif type(api.UnitName) == "function" then
    local n1, n2 = api.UnitName("player")
    local s1 = safeString(api, n1)
    local s2 = safeString(api, n2)
    charName = (s1 and s2) and (s1 .. " " .. s2) or s1
  end
  return charName, realm, faction
end

function ProfessionCollector.GetConversions(realmDB)
  local merged = {}
  for outputID, def in pairs(ProfessionCollector.DEFAULT_CONVERSIONS) do
    merged[outputID] = {
      sourceItemID = def.sourceItemID,
      ratio = def.ratio,
      label = def.label,
      builtIn = true,
    }
  end
  if type(realmDB) == "table" and type(realmDB.conversions) == "table" then
    for outputID, custom in pairs(realmDB.conversions) do
      if type(custom) == "table" and type(custom.sourceItemID) == "number" and custom.sourceItemID > 0 then
        merged[outputID] = {
          sourceItemID = math.floor(custom.sourceItemID),
          ratio = (type(custom.ratio) == "number" and custom.ratio > 0) and custom.ratio or 1,
          label = type(custom.label) == "string" and custom.label or "",
          builtIn = false,
        }
      end
    end
  end
  return merged
end

function ProfessionCollector.SetConversion(realmDB, outputItemID, sourceItemID, ratio, label)
  if type(realmDB) ~= "table" then
    error("realmDB must be a table", 2)
  end
  local outID = safeNumber(nil, outputItemID)
  local srcID = safeNumber(nil, sourceItemID)
  local r = safeNumber(nil, ratio) or 1
  if not outID or outID <= 0 or not srcID or srcID <= 0 or r <= 0 then
    error("conversion requires positive outputItemID, sourceItemID, and ratio", 2)
  end
  if type(realmDB.conversions) ~= "table" then
    realmDB.conversions = {}
  end
  realmDB.conversions[math.floor(outID)] = {
    sourceItemID = math.floor(srcID),
    ratio = r,
    label = type(label) == "string" and label or "",
  }
end

function ProfessionCollector.RemoveConversion(realmDB, outputItemID)
  if type(realmDB) ~= "table" or type(realmDB.conversions) ~= "table" then
    return
  end
  local outID = safeNumber(nil, outputItemID)
  if outID and outID > 0 then
    realmDB.conversions[math.floor(outID)] = nil
  end
end

local function getEnvField(api, name)
  if type(api) ~= "table" then
    return nil
  end
  if api[name] ~= nil then
    return api[name]
  end
  if type(api._env) == "table" then
    return api._env[name]
  end
  return nil
end

local function resolveItemName(api, itemID)
  local cItem = getEnvField(api, "C_Item")
  if type(cItem) == "table" and type(cItem.GetItemNameByID) == "function" then
    local ok, raw = pcall(cItem.GetItemNameByID, itemID)
    local name = ok and safeString(api, raw) or nil
    if name then
      return name
    end
  end
  local getInfo = getEnvField(api, "GetItemInfo")
  if type(getInfo) == "function" then
    local ok, raw = pcall(getInfo, itemID)
    local name = ok and safeString(api, raw) or nil
    if name then
      return name
    end
  end
  return "Item #" .. tostring(itemID)
end

local function scanClassicTradeSkill(api, charRecipes, nowTs)
  local getNum = getEnvField(api, "GetNumTradeSkills")
  local getInfo = getEnvField(api, "GetTradeSkillInfo")
  if type(getNum) ~= "function" or type(getInfo) ~= "function" then
    return 0
  end
  local getLine = getEnvField(api, "GetTradeSkillLine")
  local getLink = getEnvField(api, "GetTradeSkillItemLink")
  local getNumMade = getEnvField(api, "GetTradeSkillNumMade")
  local getNumReagents = getEnvField(api, "GetTradeSkillNumReagents")
  local getReagentInfo = getEnvField(api, "GetTradeSkillReagentInfo")
  local getReagentLink = getEnvField(api, "GetTradeSkillReagentItemLink")

  local profession = nil
  if type(getLine) == "function" then
    local profName = getLine()
    profession = safeString(api, profName)
  end
  local total = safeNumber(api, getNum()) or 0
  local scanned = 0

  for i = 1, total do
    local skillName, skillType = getInfo(i)
    local safeName = safeString(api, skillName)
    local safeType = safeString(api, skillType)
    if safeName and safeType and safeType ~= "header" and safeType ~= "subheader" then
      local itemLink = type(getLink) == "function" and getLink(i) or nil
      local outputItemID = parseItemID(api, itemLink)
      if outputItemID then
        local minMade, maxMade = 1, 1
        if type(getNumMade) == "function" then
          local lo, hi = getNumMade(i)
          minMade = safeNumber(api, lo) or 1
          maxMade = safeNumber(api, hi) or minMade
        end
        local yield = math.max(1, math.floor((minMade + maxMade) / 2))

        local reagents = {}
        local numReagents = type(getNumReagents) == "function"
          and (safeNumber(api, getNumReagents(i)) or 0)
          or 0
        for r = 1, numReagents do
          local rName, _, rCount = nil, nil, nil
          if type(getReagentInfo) == "function" then
            rName, _, rCount = getReagentInfo(i, r)
          end
          local rLink = type(getReagentLink) == "function" and getReagentLink(i, r) or nil
          local rItemID = parseItemID(api, rLink)
          local rQty = safeNumber(api, rCount)
          if rItemID and rQty and rQty > 0 then
            reagents[#reagents + 1] = {
              itemID = rItemID,
              name = safeString(api, rName) or resolveItemName(api, rItemID),
              qty = math.floor(rQty),
            }
          end
        end

        if #reagents > 0 then
          charRecipes[outputItemID] = {
            itemID = outputItemID,
            name = safeName,
            profession = profession or "Profession",
            yield = yield,
            reagents = reagents,
            scannedAt = nowTs,
          }
          scanned = scanned + 1
        end
      end
    end
  end

  return scanned
end

local function extractModernReagents(api, ts, recipeID)
  if type(ts.GetRecipeSchematic) == "function" then
    local okS, schematic = pcall(ts.GetRecipeSchematic, recipeID, false)
    if okS and type(schematic) == "table" then
      local outID = safeNumber(api, schematic.outputItemID)
      if not outID and type(ts.GetRecipeItemLink) == "function" then
        local okL, link = pcall(ts.GetRecipeItemLink, recipeID)
        outID = okL and parseItemID(api, link) or nil
      end
      local lo = safeNumber(api, schematic.quantityMin) or 1
      local hi = safeNumber(api, schematic.quantityMax) or lo
      local yield = math.max(1, math.floor((lo + hi) / 2))
      local reagents = {}
      if type(schematic.reagentSlotSchematics) == "table" then
        for s = 1, #schematic.reagentSlotSchematics do
          local slot = schematic.reagentSlotSchematics[s]
          if type(slot) == "table" and slot.required ~= false and type(slot.reagents) == "table" then
            local first = slot.reagents[1]
            local rID = type(first) == "table" and safeNumber(api, first.itemID) or nil
            local qty = safeNumber(api, slot.quantityRequired)
            if rID and rID > 0 and qty and qty > 0 then
              local cleanID = math.floor(rID)
              reagents[#reagents + 1] = {
                itemID = cleanID,
                name = resolveItemName(api, cleanID),
                qty = math.floor(qty),
              }
            end
          end
        end
      end
      return outID, yield, reagents
    end
  end

  if type(ts.GetRecipeNumReagents) == "function" then
    local outID = nil
    if type(ts.GetRecipeItemLink) == "function" then
      local okL, link = pcall(ts.GetRecipeItemLink, recipeID)
      outID = okL and parseItemID(api, link) or nil
    end
    local lo, hi = 1, 1
    if type(ts.GetRecipeNumItemsProduced) == "function" then
      local okP, pMin, pMax = pcall(ts.GetRecipeNumItemsProduced, recipeID)
      if okP then
        lo = safeNumber(api, pMin) or 1
        hi = safeNumber(api, pMax) or lo
      end
    end
    local yield = math.max(1, math.floor((lo + hi) / 2))
    local reagents = {}
    local okN, rawNum = pcall(ts.GetRecipeNumReagents, recipeID)
    local numR = (okN and safeNumber(api, rawNum)) or 0
    for r = 1, numR do
      local rName, _, rCount = nil, nil, nil
      if type(ts.GetRecipeReagentInfo) == "function" then
        local okR, n, _, c = pcall(ts.GetRecipeReagentInfo, recipeID, r)
        if okR then
          rName, rCount = n, c
        end
      end
      local rLink = nil
      if type(ts.GetRecipeReagentItemLink) == "function" then
        local okRL, rl = pcall(ts.GetRecipeReagentItemLink, recipeID, r)
        if okRL then
          rLink = rl
        end
      end
      local rID = parseItemID(api, rLink)
      local qty = safeNumber(api, rCount)
      if rID and qty and qty > 0 then
        reagents[#reagents + 1] = {
          itemID = rID,
          name = safeString(api, rName) or resolveItemName(api, rID),
          qty = math.floor(qty),
        }
      end
    end
    return outID, yield, reagents
  end

  return nil, 1, {}
end

local function scanModernTradeSkill(api, charRecipes, nowTs)
  local ts = getEnvField(api, "C_TradeSkillUI")
  if type(ts) ~= "table" or type(ts.GetAllRecipeIDs) ~= "function" then
    return 0
  end
  local okIDs, recipeIDs = pcall(ts.GetAllRecipeIDs)
  if not okIDs or type(recipeIDs) ~= "table" then
    return 0
  end
  local profession = "Profession"
  if type(ts.GetBaseProfessionInfo) == "function" then
    local okP, profInfo = pcall(ts.GetBaseProfessionInfo)
    if okP and type(profInfo) == "table" and safeString(api, profInfo.professionName) then
      profession = safeString(api, profInfo.professionName)
    end
  elseif type(ts.GetTradeSkillLine) == "function" then
    local okL, _, lineName = pcall(ts.GetTradeSkillLine)
    if okL and safeString(api, lineName) then
      profession = safeString(api, lineName)
    end
  end
  local scanned = 0

  for i = 1, #recipeIDs do
    local recipeID = safeNumber(api, recipeIDs[i])
    if recipeID and type(ts.GetRecipeInfo) == "function" then
      local okInfo, info = pcall(ts.GetRecipeInfo, recipeID)
      if okInfo and type(info) == "table" and info.learned == true then
        local outID, yield, reagents = extractModernReagents(api, ts, recipeID)
        if outID and outID > 0 and #reagents > 0 then
          local cleanOut = math.floor(outID)
          charRecipes[cleanOut] = {
            itemID = cleanOut,
            name = safeString(api, info.name) or resolveItemName(api, cleanOut),
            profession = profession,
            yield = yield,
            reagents = reagents,
            scannedAt = nowTs,
          }
          scanned = scanned + 1
        end
      end
    end
  end

  return scanned
end

function ProfessionCollector.New(bus, api, rawDB)
  local collector = {
    _bus = bus,
    _api = api,
    _db = rawDB,
    _realmDB = nil,
  }

  local function ensureRealmDB()
    if not collector._db and NS.moneyCollector and type(NS.moneyCollector.GetRealmDB) == "function" then
      local mcRealmDB = NS.moneyCollector:GetRealmDB()
      local mcChar = type(NS.moneyCollector.GetCharName) == "function" and NS.moneyCollector:GetCharName() or nil
      if type(mcRealmDB) == "table" and type(mcChar) == "string" and mcChar ~= "" then
        collector._realmDB = mcRealmDB
        return mcRealmDB, mcChar
      end
    end
    local charName, realm, faction = getCharIdentity(collector._api)
    if not charName or not realm or not faction then
      return nil, nil
    end
    if not collector._db then
      if type(GoblinBankDB) == "table" then
        collector._db = GoblinBankDB
      else
        collector._db = NS.Storage.Init({})
        GoblinBankDB = collector._db
      end
    end
    collector._realmDB = NS.Storage.GetRealmDB(collector._db, realm, faction)
    return collector._realmDB, charName
  end

  function collector:GetRealmDB()
    return self._realmDB
  end

  function collector:ScanTradeSkill()
    local realmDB, charName = ensureRealmDB()
    if not realmDB or not charName then
      return 0
    end
    if type(realmDB.recipes) ~= "table" then
      realmDB.recipes = {}
    end
    if type(realmDB.recipes[charName]) ~= "table" then
      realmDB.recipes[charName] = {}
    end
    local nowTs = type(self._api.time) == "function" and (safeNumber(self._api, self._api.time()) or 0) or 0
    local count = scanClassicTradeSkill(self._api, realmDB.recipes[charName], nowTs)
    if count == 0 then
      count = scanModernTradeSkill(self._api, realmDB.recipes[charName], nowTs)
    end
    if count > 0 and self._bus and type(self._bus.Fire) == "function" then
      self._bus:Fire("RECIPES_UPDATED", charName, count)
    end
    return count
  end

  function collector:ScanMerchant()
    local realmDB = ensureRealmDB()
    if not realmDB then
      return 0
    end
    if type(realmDB.vendorPrices) ~= "table" then
      realmDB.vendorPrices = {}
    end
    local numItems = type(self._api.GetMerchantNumItems) == "function"
      and (safeNumber(self._api, self._api.GetMerchantNumItems()) or 0)
      or 0
    local nowTs = type(self._api.time) == "function" and (safeNumber(self._api, self._api.time()) or 0) or 0
    local scanned = 0

    for i = 1, numItems do
      local name, price, stack, numAvailable, hasExtendedCost = nil, nil, nil, nil, false
      local cMerch = self._api.C_MerchantFrame
      if type(cMerch) == "table" and type(cMerch.GetItemInfo) == "function" then
        local info = cMerch.GetItemInfo(i)
        if type(info) == "table" then
          name = safeString(self._api, info.name)
          price = safeNumber(self._api, info.price)
          stack = safeNumber(self._api, info.stackCount)
          numAvailable = safeNumber(self._api, info.numAvailable)
          hasExtendedCost = info.hasExtendedCost == true
        end
      elseif type(self._api.GetMerchantItemInfo) == "function" then
        local mName, _, mPrice, mQty, mAvail, _, _, mExt = self._api.GetMerchantItemInfo(i)
        name = safeString(self._api, mName)
        price = safeNumber(self._api, mPrice)
        stack = safeNumber(self._api, mQty)
        numAvailable = safeNumber(self._api, mAvail)
        hasExtendedCost = mExt == true
      end

      if numAvailable == -1 and not hasExtendedCost and price and price > 0 then
        local link = type(self._api.GetMerchantItemLink) == "function" and self._api.GetMerchantItemLink(i) or nil
        local itemID = parseItemID(self._api, link)
        if itemID then
          local unitStack = (stack and stack > 0) and math.floor(stack) or 1
          local unitPrice = math.floor(price / unitStack)
          if unitPrice > 0 then
            realmDB.vendorPrices[itemID] = {
              name = name or ("Item #" .. tostring(itemID)),
              buyPrice = unitPrice,
              unlimited = true,
              scannedAt = nowTs,
            }
            scanned = scanned + 1
          end
        end
      end
    end

    return scanned
  end

  function collector:Start()
    local function onTradeSkill()
      self:ScanTradeSkill()
    end
    local function onMerchant()
      self:ScanMerchant()
    end
    self._bus:Register("TRADE_SKILL_SHOW", onTradeSkill)
    self._bus:Register("TRADE_SKILL_UPDATE", onTradeSkill)
    self._bus:Register("TRADE_SKILL_LIST_UPDATE", onTradeSkill)
    self._bus:Register("TRADE_SKILL_DATA_SOURCE_CHANGED", onTradeSkill)
    self._bus:Register("NEW_RECIPE_LEARNED", onTradeSkill)
    self._bus:Register("MERCHANT_SHOW", onMerchant)
    self._bus:Register("MERCHANT_UPDATE", onMerchant)
  end

  return collector
end

if NS.bus and NS.liveAPI then
  NS.professionCollector = ProfessionCollector.New(NS.bus, NS.liveAPI, nil)
  NS.professionCollector:Start()
end
