local _, NS = ...

local Storage = {}
NS.Storage = Storage

local DEFAULT_SETTINGS = NS.DEFAULT_SETTINGS or {
  retentionDays = 90,
  minimapAngle = 220,
  showMinimap = true,
  syncTrackedRecipes = false,
}

local function assertNonEmptyString(value, name)
  if type(value) ~= "string" or value == "" then
    error(name .. " must be a non-empty string", 3)
  end
  return value
end

local function assertOptionalTimestamp(value)
  if value == nil then
    return nil
  end
  if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
    error("nowTs must be a finite number or nil", 3)
  end
  return value
end

function Storage.Init(rawDB)
  if rawDB ~= nil and type(rawDB) ~= "table" then
    error("rawDB must be a table or nil", 2)
  end

  local db = rawDB or {}
  if db.schemaVersion == nil then
    db.schemaVersion = NS.SCHEMA_VERSION or 1
  end

  if type(db.settings) ~= "table" then
    db.settings = {}
  end
  for k, defaultVal in pairs(DEFAULT_SETTINGS) do
    if db.settings[k] == nil then
      db.settings[k] = defaultVal
    end
  end

  if type(db.realms) ~= "table" then
    db.realms = {}
  end

  return db
end

function Storage.BuildRealmKey(realm, faction)
  assertNonEmptyString(realm, "realm")
  assertNonEmptyString(faction, "faction")
  return realm .. "-" .. faction
end

function Storage.GetRealmDB(db, realm, faction)
  if type(db) ~= "table" then
    error("db must be a table", 2)
  end
  local key = Storage.BuildRealmKey(realm, faction)

  if type(db.realms) ~= "table" then
    db.realms = {}
  end

  local realmDB = db.realms[key]
  if type(realmDB) ~= "table" then
    realmDB = {}
    db.realms[key] = realmDB
  end

  if type(realmDB.characters) ~= "table" then
    realmDB.characters = {}
  end
  if type(realmDB.ledger) ~= "table" then
    realmDB.ledger = {}
  end
  if type(realmDB.dailyRollups) ~= "table" then
    realmDB.dailyRollups = {}
  end
  if type(realmDB.excludedChars) ~= "table" then
    realmDB.excludedChars = {}
  end
  if type(realmDB.recipes) ~= "table" then
    realmDB.recipes = {}
  end
  if type(realmDB.vendorPrices) ~= "table" then
    realmDB.vendorPrices = {}
  end
  if type(realmDB.conversions) ~= "table" then
    realmDB.conversions = {}
  end
  if type(realmDB.planner) ~= "table" then
    realmDB.planner = {
      activeItemID = nil,
      historyWindow = 60,
      tracked = {},
    }
  elseif type(realmDB.planner.tracked) ~= "table" then
    realmDB.planner.tracked = {}
  end
  if type(realmDB.nextId) ~= "number" then
    local maxId = 0
    for i = 1, #realmDB.ledger do
      local entry = realmDB.ledger[i]
      if type(entry) == "table" and type(entry.id) == "number" and entry.id > maxId then
        maxId = entry.id
      end
    end
    realmDB.nextId = maxId
  end

  return realmDB
end

function Storage.EnsureCharacter(realmDB, charName, class, nowTs)
  if type(realmDB) ~= "table" then
    error("realmDB must be a table", 2)
  end
  assertNonEmptyString(charName, "charName")
  assertOptionalTimestamp(nowTs)

  if type(realmDB.characters) ~= "table" then
    realmDB.characters = {}
  end

  local char = realmDB.characters[charName]
  if type(char) ~= "table" then
    char = {}
    realmDB.characters[charName] = char
  end

  if type(class) == "string" and class ~= "" then
    char.class = class
  elseif type(char.class) ~= "string" or char.class == "" then
    char.class = "UNKNOWN"
  end

  if nowTs ~= nil then
    char.lastSeen = nowTs
  elseif type(char.lastSeen) ~= "number" then
    char.lastSeen = 0
  end

  if type(char.money) ~= "number" then
    char.money = 0
  end
  if type(char.assetsValue) ~= "number" then
    char.assetsValue = 0
  end

  if type(char.assets) ~= "table" then
    char.assets = {}
  end
  if type(char.assets.bags) ~= "table" then
    char.assets.bags = {}
  end
  if type(char.assets.bank) ~= "table" then
    char.assets.bank = {}
  end
  if type(char.assets.mail) ~= "table" then
    char.assets.mail = {}
  end
  if type(char.assets.auctions) ~= "table" then
    char.assets.auctions = {}
  end

  return char
end
