local _, NS = ...

local EventBus = {}
NS.EventBus = EventBus

local function buildLiveAPI()
  return {
    _env = _G,
    CreateFrame = CreateFrame,
    hooksecurefunc = hooksecurefunc,
    issecretvalue = issecretvalue,
    time = time,
    GetMoney = GetMoney,
    UnitName = UnitName,
    UnitClass = UnitClass,
    UnitFactionGroup = UnitFactionGroup,
    GetRealmName = GetRealmName,
    GetSendMailMoney = GetSendMailMoney,
    GetSendMailPrice = GetSendMailPrice,
    GetInboxHeaderInfo = GetInboxHeaderInfo,
    GetInboxInvoiceInfo = GetInboxInvoiceInfo,
    GetInboxItem = GetInboxItem,
    GetInboxItemLink = GetInboxItemLink,
    GetMerchantItemInfo = GetMerchantItemInfo,
    GetMerchantItemLink = GetMerchantItemLink,
    GetMerchantNumItems = GetMerchantNumItems,
    GetBuybackItemInfo = GetBuybackItemInfo,
    GetBuybackItemLink = GetBuybackItemLink,
    C_MerchantFrame = C_MerchantFrame,
    C_Bank = C_Bank,
    C_TradeSkillUI = C_TradeSkillUI,
    GetTradeSkillLine = GetTradeSkillLine,
    GetNumTradeSkills = GetNumTradeSkills,
    GetTradeSkillInfo = GetTradeSkillInfo,
    GetTradeSkillItemLink = GetTradeSkillItemLink,
    GetTradeSkillNumMade = GetTradeSkillNumMade,
    GetTradeSkillNumReagents = GetTradeSkillNumReagents,
    GetTradeSkillReagentInfo = GetTradeSkillReagentInfo,
    GetTradeSkillReagentItemLink = GetTradeSkillReagentItemLink,
    GetRepairAllCost = GetRepairAllCost,
    InRepairMode = InRepairMode,
    GetTrainerServiceInfo = GetTrainerServiceInfo,
    TaxiNodeName = TaxiNodeName,
    GetTitleText = GetTitleText,
    GetQuestID = GetQuestID,
    GetPlayerTradeMoney = GetPlayerTradeMoney,
    GetTargetTradeMoney = GetTargetTradeMoney,
    GetItemInfoInstant = GetItemInfoInstant,
    GetItemInfo = GetItemInfo,
    C_Item = C_Item,
    C_Container = C_Container,
    GetContainerNumSlots = GetContainerNumSlots,
    GetContainerItemInfo = GetContainerItemInfo,
    GetContainerItemLink = GetContainerItemLink,
    NUM_BAG_SLOTS = NUM_BAG_SLOTS,
    NUM_TOTAL_EQUIPPED_BAG_SLOTS = NUM_TOTAL_EQUIPPED_BAG_SLOTS,
    NUM_BANKBAGSLOTS = NUM_BANKBAGSLOTS,
    BANK_CONTAINER = BANK_CONTAINER,
    HasNewMail = HasNewMail,
    GetInboxNumItems = GetInboxNumItems,
    C_AuctionHouse = C_AuctionHouse,
    ERR_AUCTION_SOLD_S = ERR_AUCTION_SOLD_S,
    GetNumAuctionItems = GetNumAuctionItems,
    GetAuctionItemInfo = GetAuctionItemInfo,
    GetAuctionItemLink = GetAuctionItemLink,
    GetAuctionSellItemInfo = GetAuctionSellItemInfo,
  }
end

EventBus.BuildLiveAPI = buildLiveAPI

local function copyList(list)
  local snapshot = {}
  for i = 1, #list do
    snapshot[i] = list[i]
  end
  return snapshot
end

function EventBus.New(api)
  local runtime = type(api) == "table" and api or buildLiveAPI()
  local bus = {
    _api = runtime,
    _frame = nil,
    _eventHandlers = {},
    _signals = {},
    _installedHooks = {},
  }

  local function dispatch(event, ...)
    local list = bus._eventHandlers[event]
    if not list then
      return
    end
    local snapshot = copyList(list)
    for i = 1, #snapshot do
      snapshot[i](event, ...)
    end
  end

  if type(runtime.CreateFrame) == "function" then
    bus._frame = runtime.CreateFrame("Frame")
    bus._frame:SetScript("OnEvent", function(_, event, ...)
      dispatch(event, ...)
    end)
  end

  function bus:Register(event, handler)
    if type(event) ~= "string" or type(handler) ~= "function" then
      error("Register requires event string and handler function", 2)
    end
    local list = self._eventHandlers[event]
    if not list then
      list = {}
      self._eventHandlers[event] = list
      if self._frame then
        pcall(self._frame.RegisterEvent, self._frame, event)
      end
    end
    list[#list + 1] = handler
  end

  function bus:Unregister(event, handler)
    local list = self._eventHandlers[event]
    if not list then
      return
    end
    for i = #list, 1, -1 do
      if list[i] == handler then
        table.remove(list, i)
      end
    end
    if #list == 0 then
      self._eventHandlers[event] = nil
      if self._frame then
        self._frame:UnregisterEvent(event)
      end
    end
  end

  function bus:Hook(fnName, handler)
    if type(fnName) ~= "string" or type(handler) ~= "function" then
      error("Hook requires function name string and handler function", 2)
    end
    if self._installedHooks[fnName] then
      return true
    end
    if type(self._api.hooksecurefunc) ~= "function" then
      return false
    end
    if type(self._api._env) == "table" and type(self._api._env[fnName]) ~= "function" then
      return false
    end
    self._api.hooksecurefunc(fnName, handler)
    self._installedHooks[fnName] = true
    return true
  end

  function bus:HookTable(tbl, keyPrefix, fnName, handler)
    if type(tbl) ~= "table" or type(fnName) ~= "string" or type(handler) ~= "function" then
      return false
    end
    local hookKey = tostring(keyPrefix or tbl) .. "." .. fnName
    if self._installedHooks[hookKey] then
      return true
    end
    if type(self._api.hooksecurefunc) ~= "function" or type(tbl[fnName]) ~= "function" then
      return false
    end
    self._api.hooksecurefunc(tbl, fnName, handler)
    self._installedHooks[hookKey] = true
    return true
  end

  function bus.Emit(_, event, ...)
    dispatch(event, ...)
  end

  function bus:On(signal, handler)
    if type(signal) ~= "string" or type(handler) ~= "function" then
      error("On requires signal string and handler function", 2)
    end
    local list = self._signals[signal]
    if not list then
      list = {}
      self._signals[signal] = list
    end
    list[#list + 1] = handler
  end

  function bus:Fire(signal, ...)
    local list = self._signals[signal]
    if not list then
      return
    end
    local snapshot = copyList(list)
    for i = 1, #snapshot do
      snapshot[i](...)
    end
  end

  return bus
end

if type(CreateFrame) == "function" then
  NS.liveAPI = buildLiveAPI()
  NS.bus = EventBus.New(NS.liveAPI)
end
