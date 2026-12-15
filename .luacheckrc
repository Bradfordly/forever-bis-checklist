std = "lua51"
max_line_length = 120

-- Globals the add-on sets: its slash command and its saved settings.
globals = { "SLASH_BISCHECKLIST1", "SLASH_BISCHECKLIST2", "SlashCmdList", "BisChecklistDB" }

-- WoW API the add-on reads.
read_globals = {
  "C_Item", "C_Timer", "ChatEdit_InsertLink", "ChatFrameUtil", "CreateFrame", "DressUpItemLink", "Enum",
  "GameFontHighlightSmall",
  "GameTooltip", "GetCursorPosition", "GetInventoryItemID", "GetItemIcon", "GetItemInfo", "GetItemInfoInstant",
  "InCombatLockdown", "IsControlKeyDown", "IsShiftKeyDown", "Minimap", "debugstack", "geterrorhandler",
  "issecretvalue", "TooltipDataProcessor", "UIParent", "UISpecialFrames",
}

files["spec/"] = {
  std = "+busted",
  -- The specs stub the game functions.
  globals = {
    "C_Item", "C_Timer", "Enum", "GetInventoryItemID", "InCombatLockdown", "issecretvalue", "TooltipDataProcessor",
    "debugstack", "geterrorhandler", "CreateFrame", "UIParent", "UISpecialFrames", "GameTooltip", "print",
    "GameFontHighlightSmall", "ChatEdit_InsertLink", "DressUpItemLink", "GetCursorPosition", "GetItemInfo",
    "IsControlKeyDown", "IsShiftKeyDown", "Minimap", "BisChecklistDB", "GetItemIcon", "GetItemInfoInstant",
    "ChatFrameUtil",
  },
}
