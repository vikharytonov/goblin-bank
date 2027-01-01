std = "lua51"
max_line_length = 120
unused = true
unused_args = true
unused_secondaries = true
redefined = true

-- Only GoblinBankDB and slash command globals may touch _G (scoped to Collectors/UI).
local addon_globals = {
  "GoblinBankDB",
  "SLASH_GOBLINBANK1",
  "SLASH_GOBLINBANK2",
  SlashCmdList = { other_fields = true },
  StaticPopupDialogs = { other_fields = true },
}

local wow_read_globals = {
  -- Core WoW / FrameXML globals
  "CreateFrame",
  "UIParent",
  "Minimap",
  "GameTooltip",
  "UISpecialFrames",
  "DEFAULT_CHAT_FRAME",
  "StaticPopup_Show",
  "hooksecurefunc",
  "time",
  "date",
  "wipe",
  "tinsert",
  "tremove",
  "strtrim",
  "strsplit",
  "GetTime",
  "GetBuildInfo",
  "IsShiftKeyDown",
  "GetCursorPosition",
  "issecretvalue",

  -- Character & money APIs
  "GetMoney",
  "UnitName",
  "UnitClass",
  "UnitFactionGroup",
  "GetRealmName",

  -- Item & container APIs
  "C_Item",
  "GetItemInfo",
  "GetItemInfoInstant",
  "C_Container",
  "GetContainerNumSlots",
  "GetContainerItemInfo",
  "GetContainerItemLink",
  "NUM_BAG_SLOTS",
  "NUM_TOTAL_EQUIPPED_BAG_SLOTS",
  "NUM_BANKBAGSLOTS",
  "BANK_CONTAINER",

  -- Mail APIs
  "HasNewMail",
  "GetInboxNumItems",
  "GetInboxHeaderInfo",
  "GetInboxItem",
  "GetInboxItemLink",
  "GetInboxInvoiceInfo",
  "GetSendMailMoney",
  "GetSendMailPrice",
  "SendMail",
  "TakeInboxMoney",

  -- Auction House APIs
  "C_AuctionHouse",
  "ERR_AUCTION_SOLD_S",
  "GetNumAuctionItems",
  "GetAuctionItemInfo",
  "GetAuctionItemLink",
  "GetAuctionSellItemInfo",

  -- Merchant, repair, trainer, taxi, quest, tradeskill, bank APIs
  "C_Bank",
  "C_MerchantFrame",
  "C_TradeSkillUI",
  "GetTradeSkillLine",
  "GetNumTradeSkills",
  "GetTradeSkillInfo",
  "GetTradeSkillItemLink",
  "GetTradeSkillNumMade",
  "GetTradeSkillNumReagents",
  "GetTradeSkillReagentInfo",
  "GetTradeSkillReagentItemLink",
  "GetTradeSkillSelectionIndex",
  "TradeSkillFrame",
  "ProfessionsFrame",
  "GetMerchantNumItems",
  "GetMerchantItemInfo",
  "GetMerchantItemLink",
  "GetMerchantItemCostInfo",
  "GetBuybackItemInfo",
  "GetBuybackItemLink",
  "BuyMerchantItem",
  "BuybackItem",
  "RepairAllItems",
  "GetRepairAllCost",
  "CanMerchantRepair",
  "InRepairMode",
  "GetTrainerServiceInfo",
  "BuyTrainerService",
  "TaxiNodeName",
  "GetTitleText",
  "GetQuestID",
  "PurchaseSlot",

  -- Trade APIs
  "GetTradePlayerItemInfo",
  "GetTradeTargetItemInfo",
  "GetPlayerTradeMoney",
  "GetTargetTradeMoney",

  -- UI template helpers
  "CloseDropDownMenus",
  "UIDropDownMenu_Initialize",
  "UIDropDownMenu_CreateInfo",
  "UIDropDownMenu_AddButton",
  "UIDropDownMenu_SetSelectedValue",
  "UIDropDownMenu_SetText",
  "UIDropDownMenu_SetWidth",
  "FauxScrollFrame_Update",
  "FauxScrollFrame_GetOffset",
  "FauxScrollFrame_OnVerticalScroll",
  "PanelTemplates_SetNumTabs",
  "PanelTemplates_SetTab",

  -- Optional external price-source addons (read-only)
  "Auctionator",
  "AUCTIONATOR_PRICE_DATABASE",
  "aux",
  "TSM_API",
}

-- Core/* must remain pure Lua 5.1 with zero WoW or addon globals.
files["Core/*.lua"] = {
  new_globals = {},
  new_read_globals = {},
}

files["Collectors/*.lua"] = {
  new_globals = addon_globals,
  new_read_globals = wow_read_globals,
}

files["UI/*.lua"] = {
  new_globals = addon_globals,
  new_read_globals = wow_read_globals,
}

files["tests/*.lua"] = {
  new_globals = {},
  new_read_globals = { "arg" },
}
