local addonName, NS = ...

NS.ADDON_NAME = addonName or "GoblinBank"
NS.VERSION = "@project-version@"
NS.SCHEMA_VERSION = 1

NS.COPPER_PER_SILVER = 100
NS.COPPER_PER_GOLD = 10000

NS.DEFAULT_SETTINGS = {
  retentionDays = 90,
  minimapAngle = 220,
  showMinimap = true,
  syncTrackedRecipes = false,
}

NS.DIRECTIONS = {
  INCOME = "income",
  EXPENSE = "expense",
  INTERNAL = "internal",
}

NS.CATEGORIES = {
  -- Income
  AH_SALE = "ah_sale",
  VENDOR_SELL = "vendor_sell",
  LOOT = "loot",
  QUEST = "quest",
  MAIL_IN = "mail_in",
  TRADE_IN = "trade_in",
  OTHER_IN = "other_in",

  -- Expense
  AH_BUY = "ah_buy",
  AH_DEPOSIT = "ah_deposit",
  VENDOR_BUY = "vendor_buy",
  REPAIR = "repair",
  MAIL_POSTAGE = "mail_postage",
  MAIL_OUT = "mail_out",
  TRADE_OUT = "trade_out",
  SERVICE = "service",
  OTHER_OUT = "other_out",

  -- Internal (excluded from account-wide Income/Expense totals)
  TRANSFER_OUT = "transfer_out",
  TRANSFER_IN = "transfer_in",
}

NS.CATEGORY_META = {
  ah_sale = { label = "AH Sales", direction = NS.DIRECTIONS.INCOME, countsInAccountTotals = true },
  vendor_sell = { label = "Vendor Sales", direction = NS.DIRECTIONS.INCOME, countsInAccountTotals = true },
  loot = { label = "Loot", direction = NS.DIRECTIONS.INCOME, countsInAccountTotals = true },
  quest = { label = "Quests", direction = NS.DIRECTIONS.INCOME, countsInAccountTotals = true },
  mail_in = { label = "Mail (In)", direction = NS.DIRECTIONS.INCOME, countsInAccountTotals = true },
  trade_in = { label = "Trade (In)", direction = NS.DIRECTIONS.INCOME, countsInAccountTotals = true },
  other_in = { label = "Other Income", direction = NS.DIRECTIONS.INCOME, countsInAccountTotals = true },

  ah_buy = { label = "AH Purchases", direction = NS.DIRECTIONS.EXPENSE, countsInAccountTotals = true },
  ah_deposit = { label = "AH Deposits", direction = NS.DIRECTIONS.EXPENSE, countsInAccountTotals = true },
  vendor_buy = { label = "Vendor Purchases", direction = NS.DIRECTIONS.EXPENSE, countsInAccountTotals = true },
  repair = { label = "Repairs", direction = NS.DIRECTIONS.EXPENSE, countsInAccountTotals = true },
  mail_postage = { label = "Mail Postage", direction = NS.DIRECTIONS.EXPENSE, countsInAccountTotals = true },
  mail_out = { label = "Mail (Out)", direction = NS.DIRECTIONS.EXPENSE, countsInAccountTotals = true },
  trade_out = { label = "Trade (Out)", direction = NS.DIRECTIONS.EXPENSE, countsInAccountTotals = true },
  service = { label = "Services", direction = NS.DIRECTIONS.EXPENSE, countsInAccountTotals = true },
  other_out = { label = "Other Expense", direction = NS.DIRECTIONS.EXPENSE, countsInAccountTotals = true },

  transfer_out = { label = "Alt Transfer (Out)", direction = NS.DIRECTIONS.INTERNAL, countsInAccountTotals = false },
  transfer_in = { label = "Alt Transfer (In)", direction = NS.DIRECTIONS.INTERNAL, countsInAccountTotals = false },
}

NS.SOURCE_LABELS = {
  ah_sale = "AH Sale",
  ah_buy = "AH Purchase",
  ah_post = "AH Deposit",
  sell_junk = "Junk Sale",
  vendor_sell = "Vendor Sale",
  vendor_buy = "Vendor Purchase",
  buyback = "Vendor Buyback",
  repair_all = "Repair All",
  repair_item = "Item Repair",
  mail_send = "Mail Sent",
  mail_receive = "Mail Received",
  mail_postage = "Mail Postage",
  cod = "COD Mail",
  trade = "Player Trade",
  quest = "Quest Reward",
  loot = "Coin Loot",
  taxi = "Flight Path",
  trainer = "Trainer",
  respec = "Talent Respec",
  bank_slot = "Bank Bag Slot",
  bank_tab = "Bank Tab",
  barber = "Barber Shop",
  transmog = "Transmogrification",
  service = "NPC Service",
}

function NS.GetSourceLabel(source)
  if type(source) ~= "string" or source == "" then
    return nil
  end
  return NS.SOURCE_LABELS[source]
end

function NS.IsValidCategory(cat)
  return type(cat) == "string" and NS.CATEGORY_META[cat] ~= nil
end

function NS.IsInternalCategory(cat)
  local meta = type(cat) == "string" and NS.CATEGORY_META[cat] or nil
  return meta ~= nil and meta.direction == NS.DIRECTIONS.INTERNAL
end

function NS.GetCategoryMeta(cat)
  if type(cat) ~= "string" then
    return nil
  end
  return NS.CATEGORY_META[cat]
end

-- Pure-Lua UTC YYYY-MM-DD formatter (WoW removes the os table from its Lua sandbox).
function NS.FormatUTCDate(ts)
  local z = math.floor(ts / 86400) + 719468
  local era = math.floor(z / 146097)
  local doe = z - era * 146097
  local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
  local y = yoe + era * 400
  local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
  local mp = math.floor((5 * doy + 2) / 153)
  local d = doy - math.floor((153 * mp + 2) / 5) + 1
  local m = mp + (mp < 10 and 3 or -9)
  if m <= 2 then
    y = y + 1
  end
  return string.format("%04d-%02d-%02d", y, m, d)
end

function NS.IsSecretValue(value, isSecretFn)
  local check = type(isSecretFn) == "function" and isSecretFn or _G.issecretvalue
  return type(check) == "function" and check(value) == true
end

function NS.CombineUnitName(firstName, secondPart, realmName, isSecretFn)
  if NS.IsSecretValue(firstName, isSecretFn) or type(firstName) ~= "string" or firstName == "" then
    return nil
  end
  if NS.IsSecretValue(secondPart, isSecretFn) then
    return firstName
  end
  if NS.IsSecretValue(realmName, isSecretFn) then
    realmName = nil
  end
  if type(secondPart) == "string" and secondPart ~= "" and secondPart ~= realmName then
    return firstName .. " " .. secondPart
  end
  return firstName
end
