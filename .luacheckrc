std = "lua51"
max_line_length = 120

-- Globals the add-on sets: its slash command and its saved settings.
globals = { "SLASH_BISCHECKLIST1", "SLASH_BISCHECKLIST2", "SlashCmdList", "BisChecklistDB" }

-- The client's drop-down menu functions (Blizzard_SharedXML's UIDropDownMenu.lua).
local dropDown = {
  "UIDropDownMenu_AddButton", "UIDropDownMenu_CreateInfo", "UIDropDownMenu_DisableDropDown",
  "UIDropDownMenu_EnableDropDown", "UIDropDownMenu_Initialize", "UIDropDownMenu_SetText", "UIDropDownMenu_SetWidth",
}

-- WoW API the add-on reads.
read_globals = {
  "C_Item", "C_Timer", "ChatEdit_InsertLink", "ChatFrameUtil", "CreateFrame", "DressUpItemLink", "Enum",
  "GameFontHighlightSmall",
  "GameTooltip", "GetCursorPosition", "GetInventoryItemID", "GetItemIcon", "GetItemInfo", "GetItemInfoInstant",
  "InCombatLockdown", "IsControlKeyDown", "IsShiftKeyDown", "Minimap", "debugstack", "geterrorhandler",
  "issecretvalue", "TooltipDataProcessor", "UIParent", "UISpecialFrames",
}
for _, name in ipairs(dropDown) do read_globals[#read_globals + 1] = name end

local specGlobals = {
  "C_Item", "C_Timer", "Enum", "GetInventoryItemID", "InCombatLockdown", "issecretvalue", "TooltipDataProcessor",
  "debugstack", "geterrorhandler", "CreateFrame", "UIParent", "UISpecialFrames", "GameTooltip", "print",
  "GameFontHighlightSmall", "ChatEdit_InsertLink", "DressUpItemLink", "GetCursorPosition", "GetItemInfo",
  "IsControlKeyDown", "IsShiftKeyDown", "Minimap", "BisChecklistDB", "GetItemIcon", "GetItemInfoInstant",
  "ChatFrameUtil",
}
for _, name in ipairs(dropDown) do specGlobals[#specGlobals + 1] = name end

files["spec/"] = {
  std = "+busted",
  -- The specs stub the game functions.
  globals = specGlobals,
}
