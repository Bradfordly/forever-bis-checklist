std = "lua51"
max_line_length = 120

-- Globals the add-on sets: its slash command and its saved settings.
globals = { "SLASH_BISCHECKLIST1", "SLASH_BISCHECKLIST2", "SlashCmdList", "BisChecklistDB" }

-- WoW API the add-on reads, the client's drop-down menu functions (Blizzard_SharedXML's UIDropDownMenu.lua) included.
read_globals = {
  "C_Item", "C_Timer", "ChatEdit_InsertLink", "ChatFrameUtil", "CreateFrame", "DressUpItemLink", "Enum",
  "GameFontHighlightSmall",
  "GameTooltip", "GetCursorPosition", "GetInventoryItemID", "GetItemIcon", "GetItemInfo", "GetItemInfoInstant",
  "InCombatLockdown", "IsControlKeyDown", "IsShiftKeyDown", "Minimap", "debugstack", "geterrorhandler",
  "issecretvalue", "TooltipDataProcessor", "UIParent", "UISpecialFrames",
  "UIDropDownMenu_AddButton", "UIDropDownMenu_CreateInfo", "UIDropDownMenu_DisableDropDown",
  "UIDropDownMenu_EnableDropDown", "UIDropDownMenu_Initialize", "UIDropDownMenu_SetText", "UIDropDownMenu_SetWidth",
}

-- The specs stub every game function the add-on reads, and set print and the saved settings.
local specGlobals = { "print", "BisChecklistDB" }
for _, name in ipairs(read_globals) do specGlobals[#specGlobals + 1] = name end

files["spec/"] = {
  std = "+busted",
  globals = specGlobals,
}
