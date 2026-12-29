-- luacheck's settings: `luacheck . -q` from this folder; only a summary line when all is well.
-- The addon's own files only: the checks in tests/ replace the game's functions on purpose.
std = "lua51"
max_line_length = false
self = false -- a method needn't use its self
exclude_files = { "tests/", "dev/", "tools/", ".desloppify/" }
ignore = { "111/SLASH_.*" } -- the game reads slash commands from globals

-- What the addon itself makes or writes to.
globals = {
    "ForeverGearboxDB", "ForeverGearboxCharDB", "ForeverGearboxSettingsTextMixin",
    "ForeverGearbox_OnCompartmentClick", "ForeverGearbox_OnCompartmentEnter",
    "ForeverGearbox_OnCompartmentLeave", "StockpileDB", "SlashCmdList",
}

-- What it reads of the game's (and, for a few, other addons' saved settings). A name missing here is
-- reported: check that Forever has it (its UI source or generated docs), then add it.
read_globals = {
    "ATTACHMENTS_MAX_RECEIVE", "BACKPACK_CONTAINER", "BetterTrackerWatchDB", "BuyMerchantItem",
    "CHAT_FRAMES", "C_AddOnProfiler", "C_AddOns", "C_AuctionHouse", "C_CVar", "C_ChatInfo", "C_Container",
    "C_CurrencyInfo", "C_DamageMeter", "C_EventUtils", "C_FriendList", "C_InputInterfaceStyle", "C_Item", "C_Mail", "C_Map",
    "C_MerchantFrame", "C_MountJournal", "C_NamePlate", "C_PaperDollInfo", "C_PartyInfo", "C_PetInfo", "C_PetJournal", "C_PlayerInteractionManager",
    "C_QuestLog", "C_RecentAllies", "C_Secrets", "C_Spell", "C_SpellBook", "C_SuperTrack", "C_Texture", "C_Timer",
    "C_TooltipInfo", "C_ToyBox", "C_TradeSkillUI", "C_Traits", "C_UnitAuras",
    "CLOSE", "CanAutoSetGamePadCursorControl", "ChatFrameUtil", "CheckInteractDistance", "ClearCursor", "Constants",
    "CreateDataProvider", "CreateFrame", "CreateMacro", "CreateMinimalSliderFormatter", "CreateScrollBoxListLinearView",
    "CreateSettingsButtonInitializer", "CreateSettingsListSectionHeaderInitializer", "CreateVector2D",
    "DEFAULT_CHAT_FRAME", "ERR_USE_LOCKED_WITH_SPELL_KNOWN_SI", "EditMacro", "EditModeManagerFrame", "ERR_ITEM_MAX_COUNT", "Enum",
    "EventRegistry", "ForeverThreatPlateDB", "GRAY_FONT_COLOR", "GREEN_FONT_COLOR", "GameFontNormal",
    "GameTooltip", "GameTooltip_AddInstructionLine", "GameTooltip_AddNormalLine", "GameTooltip_Hide",
    "GameTooltip_SetTitle", "GetActionInfo", "GetActiveLootRollIDs", "GetBindingKey", "GetBindingText",
    "GetCVar", "GetComboPoints", "GetCritChance", "GetCursorInfo", "GetCursorPosition", "GetFramerate",
    "GetInboxHeaderInfo", "GetInboxItem", "GetInboxItemLink", "GetInboxNumItems", "GetInstanceInfo",
    "GetInventoryItemID", "GetLocale", "GetLootRollItemInfo", "GetLootRollItemLink", "GetLootSlotInfo",
    "GetLootSlotLink", "GetLootSlotType", "GetLootThreshold", "GetMacroIndexByName", "GetMacroInfo",
    "GetMaxPlayerLevel", "GetMerchantItemID", "GetMerchantItemLink", "GetMerchantItemMaxStack",
    "GetMerchantNumItems", "GetMinimapShape", "GetMoney", "GetMoneyString", "GetMouseFoci", "GetNetStats",
    "GetNumGroupMembers", "GetNumLootItems", "GetNumMacros", "GetNumSubgroupMembers", "GetNumTotemSlots",
    "GetNumTrainerServices", "GetPartyAssignment", "GetPetActionInfo", "GetPhysicalScreenSize", "GetProfessionInfo", "GetProfessions",
    "GetRaidRosterInfo", "GetRealmName", "GetServerTime", "GetShapeshiftFormID", "GetSpellCritChance",
    "GetTime", "GetTimePreciseSec", "GetTotemInfo", "GetTrainerServiceAbilityReq", "GetTrainerServiceCost", "GetTrainerServiceInfo", "GetTrainerServiceNumAbilityReq",
    "GetTrainerServiceSkillLine", "GetTrainerServiceSkillReq", "GetTrainerServiceStepIndex",
    "HIGHLIGHT_FONT_COLOR", "HandleModifiedItemClick", "HasInboxItem",
    "INSTANCE_RESET_SUCCESS", "ITEM_MIN_SKILL", "ITEM_QUALITY_COLORS", "ITEM_STARTS_QUEST",
    "InCombatLockdown", "InboxFrame", "InboxTooMuchMail", "IsAltKeyDown", "IsBindingForGamePad",
    "IsControlKeyDown", "IsInGroup", "IsInGuild", "IsInInstance", "IsInRaid", "IsModifiedClick",
    "IsMounted", "IsResting", "IsShiftKeyDown", "IsStealthed", "IsTradeskillTrainer", "IsXPUserDisabled",
    "Item", "ItemLocation", "ItemUtil", "LE_PARTY_CATEGORY_INSTANCE", "LeaveChannelByLocalID", "LibStub",
    "LootFrame", "LootSlot", "LootSlotHasItem", "MAX_ACCOUNT_MACROS", "MBB_DB", "MBB_Options",
    "MERCHANT_ITEMS_PER_PAGE", "MacroFrame", "MacroFrameText", "MailFrame", "Menu", "MenuUtil",
    "MerchantFrame", "MinimalSliderWithSteppersMixin", "Minimap", "MinimapBackdrop", "Mixin",
    "NORMAL_FONT_COLOR", "NUM_BAG_SLOTS", "NUM_PET_ACTION_SLOTS", "NUM_TOTAL_EQUIPPED_BAG_SLOTS", "NineSliceUtil", "NumberFontNormal",
    "ORANGE_FONT_COLOR", "OpenAllMail", "PanelTemplates_SetNumTabs", "PanelTemplates_SetTab",
    "PanelTemplates_TabResize", "PetFrameHappiness", "PickupMacro", "PlaceAction", "PlaySound", "PlayerCastingBarFrame",
    "PlayerFrame_GetManaBar", "PlayerHasToy", "PlumberDB", "QuiverCountDB", "RAID_CLASS_COLORS",
    "RED_FONT_COLOR", "RETRIEVING_ITEM_INFO", "RegisterStateDriver", "RollOnLoot", "SOUNDKIT", "Screenshot",
    "ScrollBoxConstants", "ScrollUtil", "SecureHandlerWrapScript", "SendMailNameEditBox",
    "SetGamePadCursorControl", "Settings", "ShrinkUntilTruncateFontStringMixin", "SpeedyAutoLootDB",
    "SpellIsTargeting", "TRANSFER_ABORT_TOO_MANY_INSTANCES", "TakeInboxMoney", "TargetFrame",
    "TooltipDataProcessor", "UIErrorsFrame", "UIParent", "UISpecialFrames", "UiMapPoint",
    "UnitAffectingCombat", "UnitCanAttack", "UnitCastingInfo", "UnitChannelInfo", "UnitClass", "UnitExists",
    "UnitFactionGroup", "UnitGUID", "UnitGroupRolesAssigned", "UnitHasIncomingResurrection", "UnitHealth", "UnitInVehicle",
    "UnitIsConnected", "UnitIsDead", "UnitIsDeadOrGhost", "UnitIsFeignDeath", "UnitIsGhost", "UnitIsGroupLeader", "UnitIsPVP",
    "UnitIsOwnerOrControllerOfUnit", "UnitIsPlayer", "UnitIsTapDenied", "UnitIsUnit", "UnitIsVisible", "UnitLevel", "UnitName", "UnitOnTaxi",
    "UnitPower", "UnitPowerMax", "UnitPowerType", "UnitRace", "UnitSelectionColor", "UnitThreatSituation", "UnitTokenFromGUID",
    "UnitXP", "UnitXPMax", "WorldFrame", "WorldMapFrame", "YELLOW_FONT_COLOR", "bit", "date",
    "debugprofilestop", "debugstack", "geterrorhandler", "hooksecurefunc", "issecretvalue",
    "issecurevariable", "strsplit", "strtrim", "tContains", "time", "tinsert", "wipe",
}
