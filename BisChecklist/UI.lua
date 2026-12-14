-- The /bis window and the tooltip line. Out of combat only: /bis will not open in combat, the window
-- closes the moment combat starts (PLAYER_REGEN_DISABLED), and nothing refreshes or adds tooltip lines
-- in combat.

local _, ns = ...
local Core, Data, Api = ns.Core, ns.Data, ns.Api

local ROW_HEIGHT = 36 -- 16 rows: the window is 646 px tall, so it fits a 768 px screen
local WIDTH = 660
local TODO_COLOR = "ffff8040"

local STATUS_COLOR = {
  [Core.EQUIPPED] = "ff40ff40",
  [Core.BAGS] = "ffffd100",
  [Core.BANK] = "ff40c0ff",
  [Core.MISSING] = "ffff4040",
  [Core.UNKNOWN] = "ff9d9d9d",
}

local function colored(status)
  return "|c" .. STATUS_COLOR[status] .. Core.StatusText(status) .. "|r"
end

local frame, header, rows

local function showRowTooltip(self)
  local e = self.entry
  if not e or Api.InCombat() then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:AddLine(e.name, 1, 1, 1)
  GameTooltip:AddLine(e.source or "Source unknown", 0.8, 0.8, 0.8, true)
  if e.todo then GameTooltip:AddLine("TODO: " .. e.todo, 1, 0.5, 0.25, true) end
  GameTooltip:Show()
end

local function hideRowTooltip()
  GameTooltip:Hide()
end

local function buildFrame()
  local rowCount = #Data.list
  frame = CreateFrame("Frame", "BisChecklistFrame", UIParent, "BasicFrameTemplateWithInset")
  frame:SetSize(WIDTH, 70 + rowCount * ROW_HEIGHT)
  frame:SetPoint("CENTER")
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  frame:SetFrameStrata("DIALOG")
  table.insert(UISpecialFrames, "BisChecklistFrame") -- Escape closes it

  local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  title:SetPoint("TOP", 0, -5)
  title:SetText("Best in slot: " .. Data.name)

  header = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  header:SetPoint("TOPLEFT", 14, -32)

  rows = {}
  for i = 1, rowCount do
    local top = -52 - (i - 1) * ROW_HEIGHT
    -- An invisible frame over the row shows the full source and TODO on hover.
    local r = CreateFrame("Frame", nil, frame)
    r:SetPoint("TOPLEFT", 10, top + 2)
    r:SetSize(WIDTH - 20, ROW_HEIGHT)
    r:EnableMouse(true)
    r:SetScript("OnEnter", showRowTooltip)
    r:SetScript("OnLeave", hideRowTooltip)

    r.slot = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    r.slot:SetPoint("TOPLEFT", 4, -2)
    r.slot:SetWidth(80)
    r.slot:SetJustifyH("LEFT")
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.name:SetPoint("TOPLEFT", 88, -2)
    r.name:SetWidth(430)
    r.name:SetJustifyH("LEFT")
    r.status = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.status:SetPoint("TOPRIGHT", -4, -2)
    r.status:SetJustifyH("RIGHT")
    -- TODO on its own line, above the source, so it is never cut off by a long source.
    r.todo = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.todo:SetPoint("TOPLEFT", 88, -13)
    r.todo:SetWidth(WIDTH - 112)
    r.todo:SetJustifyH("LEFT")
    r.todo:SetWordWrap(false)
    r.source = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.source:SetPoint("TOPLEFT", 88, -24)
    r.source:SetWidth(WIDTH - 112)
    r.source:SetJustifyH("LEFT")
    r.source:SetWordWrap(false)
    rows[i] = r
  end

  -- Combat starting closes the window at once. The other two events refresh it while it is open.
  frame:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_REGEN_DISABLED" or Api.InCombat() then
      self:Hide()
    else
      ns.Refresh()
    end
  end)
  frame:SetScript("OnShow", function(self)
    self:RegisterEvent("PLAYER_REGEN_DISABLED")
    self:RegisterEvent("BAG_UPDATE_DELAYED")
    self:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    ns.Refresh()
  end)
  frame:SetScript("OnHide", function(self)
    self:UnregisterAllEvents()
  end)
  frame:Hide()
end

function ns.Refresh()
  if not frame or Api.InCombat() then return end
  local snap = Api.Snapshot(Core.ItemIDs(Data.list))
  local sum = Core.Summary(Data.list, snap)
  header:SetText(("Owned %d of %d   Missing %d   Unknown item %d"):format(
    sum.owned, sum.total, sum.missing, sum.unknown))
  for i, row in ipairs(Core.Rows(Data.list, snap)) do
    local r, e = rows[i], row.entry
    r.entry = e
    r.slot:SetText(row.slotLabel)
    r.name:SetText(e.name)
    r.status:SetText(colored(row.status))
    r.todo:SetText(e.todo and ("|c" .. TODO_COLOR .. "TODO: " .. e.todo .. "|r") or "")
    r.source:SetText(e.source or "Source unknown")
  end
end

local function printMissing()
  local missing = Core.Missing(Data.list, Api.Snapshot(Core.ItemIDs(Data.list)))
  if #missing == 0 then
    Api.Print("you have every item on the list.")
    return
  end
  for _, row in ipairs(missing) do
    local e = row.entry
    Api.Print(("%s: %s (%s)"):format(row.slotLabel, e.name, e.source or "source unknown"))
    if e.todo then Api.Print("  |c" .. TODO_COLOR .. "TODO: " .. e.todo .. "|r") end
  end
end

SLASH_BISCHECKLIST1 = "/bis"
SLASH_BISCHECKLIST2 = "/bischecklist"
SlashCmdList.BISCHECKLIST = function(msg)
  if Api.InCombat() then
    Api.Print("out of combat only. Try again after combat.")
    return
  end
  msg = (msg or ""):lower():match("^%s*(.-)%s*$")
  if msg == "missing" then
    printMissing()
    return
  end
  if not frame then buildFrame() end
  frame:SetShown(not frame:IsShown())
end

local tooltipIndex = Core.IndexByItemID(Data.list)
Api.HookItemTooltips(function(tooltip, itemID)
  local line = Core.TooltipLine(tooltipIndex[itemID])
  if line then tooltip:AddLine(line, 0.58, 0.51, 0.79) end
end)
