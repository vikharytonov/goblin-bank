local _, NS = ...

local Money = {}
NS.Money = Money

local COPPER_PER_SILVER = NS.COPPER_PER_SILVER or 100
local COPPER_PER_GOLD = NS.COPPER_PER_GOLD or 10000
local MAX_SAFE_COPPER = 9007199254740991 -- 2^53 - 1, exact integer ceiling in IEEE 754 double

local COLOR_GOLD = "|cffffd700g|r"
local COLOR_SILVER = "|cffc7c7cfs|r"
local COLOR_COPPER = "|cffeda55fc|r"

local function assertIntegerCopper(value, name)
  local label = name or "value"
  if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
    error(label .. " must be a finite integer copper amount", 3)
  end
  if math.floor(value) ~= value then
    error(label .. " must be a finite integer copper amount", 3)
  end
  if math.abs(value) > MAX_SAFE_COPPER then
    error(label .. " exceeds exact integer copper range", 3)
  end
  if value == 0 then
    return 0
  end
  return value
end

function Money.FromGSC(gold, silver, copper)
  local g = assertIntegerCopper(gold == nil and 0 or gold, "gold")
  local s = assertIntegerCopper(silver == nil and 0 or silver, "silver")
  local c = assertIntegerCopper(copper == nil and 0 or copper, "copper")
  if g < 0 or s < 0 or c < 0 then
    error("gold, silver, and copper components must be non-negative integers", 2)
  end
  return assertIntegerCopper(g * COPPER_PER_GOLD + s * COPPER_PER_SILVER + c, "total")
end

function Money.Add(a, b)
  assertIntegerCopper(a, "a")
  assertIntegerCopper(b, "b")
  return assertIntegerCopper(a + b, "sum")
end

function Money.Sub(a, b)
  assertIntegerCopper(a, "a")
  assertIntegerCopper(b, "b")
  return assertIntegerCopper(a - b, "difference")
end

function Money.Split(copper)
  assertIntegerCopper(copper, "copper")
  if copper == 0 then
    return 0, 0, 0, 0
  end
  local sign = copper < 0 and -1 or 1
  local absVal = copper < 0 and -copper or copper
  local gold = math.floor(absVal / COPPER_PER_GOLD)
  local remAfterGold = absVal - (gold * COPPER_PER_GOLD)
  local silver = math.floor(remAfterGold / COPPER_PER_SILVER)
  local remCopper = remAfterGold - (silver * COPPER_PER_SILVER)
  return sign, gold, silver, remCopper
end

local function formatUnits(gold, silver, copper, goldUnit, silverUnit, copperUnit)
  if gold > 0 then
    return string.format("%.0f%s %.0f%s %.0f%s", gold, goldUnit, silver, silverUnit, copper, copperUnit)
  end
  if silver > 0 then
    return string.format("%.0f%s %.0f%s", silver, silverUnit, copper, copperUnit)
  end
  return string.format("%.0f%s", copper, copperUnit)
end

local function signPrefix(sign, includePlus)
  if sign < 0 then
    return "-"
  end
  if sign > 0 and includePlus then
    return "+"
  end
  return ""
end

function Money.Format(copper)
  local sign, gold, silver, remCopper = Money.Split(copper)
  return signPrefix(sign, false) .. formatUnits(gold, silver, remCopper, "g", "s", "c")
end

function Money.FormatSigned(copper)
  local sign, gold, silver, remCopper = Money.Split(copper)
  return signPrefix(sign, true) .. formatUnits(gold, silver, remCopper, "g", "s", "c")
end

function Money.FormatColored(copper)
  local sign, gold, silver, remCopper = Money.Split(copper)
  return signPrefix(sign, false) .. formatUnits(gold, silver, remCopper, COLOR_GOLD, COLOR_SILVER, COLOR_COPPER)
end

function Money.FormatSignedColored(copper)
  local sign, gold, silver, remCopper = Money.Split(copper)
  return signPrefix(sign, true) .. formatUnits(gold, silver, remCopper, COLOR_GOLD, COLOR_SILVER, COLOR_COPPER)
end
