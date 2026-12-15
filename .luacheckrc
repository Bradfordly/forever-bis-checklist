std = "lua51"
max_line_length = 120

-- Globals the add-on sets for its slash command.
globals = { "SLASH_BISCHECKLIST1", "SLASH_BISCHECKLIST2", "SlashCmdList" }

-- WoW API the add-on reads.
read_globals = {
  "C_Item", "C_Timer", "CreateFrame", "Enum", "GameFontHighlightSmall", "GameTooltip", "GetInventoryItemID",
  "InCombatLockdown", "debugstack", "geterrorhandler", "issecretvalue", "TooltipDataProcessor", "UIParent",
  "UISpecialFrames",
}

files["spec/"] = {
  std = "+busted",
  -- The WowApi spec stubs the game functions.
  globals = {
    "C_Item", "C_Timer", "Enum", "GetInventoryItemID", "InCombatLockdown", "issecretvalue", "TooltipDataProcessor",
    "debugstack", "geterrorhandler", "CreateFrame", "UIParent", "UISpecialFrames", "GameTooltip", "print",
    "GameFontHighlightSmall",
  },
}
