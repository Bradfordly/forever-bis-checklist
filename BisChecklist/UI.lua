-- The /bis window and the tooltip line. Out of combat only: it registers no combat events,
-- will not open in combat, and closes itself if combat starts while it is open.

local _, ns = ...
local Core, Data, Api = ns.Core, ns.Data, ns.Api

local ROW_HEIGHT = 30
local WIDTH = 660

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
    local r = {}
    r.slot = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    r.slot:SetPoint("TOPLEFT", 14, top)
    r.slot:SetWidth(80)
    r.slot:SetJustifyH("LEFT")
    r.name = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.name:SetPoint("TOPLEFT", 98, top)
    r.name:SetWidth(430)
    r.name:SetJustifyH("LEFT")
    r.status = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.status:SetPoint("TOPRIGHT", -14, top)
    r.status:SetJustifyH("RIGHT")
    r.source = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.source:SetPoint("TOPLEFT", 98, top - 12)
    r.source:SetWidth(WIDTH - 112)
    r.source:SetJustifyH("LEFT")
    r.source:SetWordWrap(false)
    rows[i] = r
  end

  local elapsed = 0
  frame:SetScript("OnUpdate", function(self, dt)
    elapsed = elapsed + dt
    if elapsed < 0.5 then return end
    elapsed = 0
    if Api.InCombat() then self:Hide() end
  end)

  -- Bag and equipment changes refresh the window only while it is open, and never in combat.
  frame:SetScript("OnEvent", function()
    if not Api.InCombat() then ns.Refresh() end
  end)
  frame:SetScript("OnShow", function(self)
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
    r.slot:SetText(row.slotLabel)
    r.name:SetText(e.name)
    r.status:SetText(colored(row.status))
    local source = e.source or ""
    if e.todo then source = source .. (source ~= "" and "  " or "") .. "|cffff8040TODO: " .. e.todo .. "|r" end
    r.source:SetText(source)
  end
end

local function printMissing()
  local missing = Core.Missing(Data.list, Api.Snapshot(Core.ItemIDs(Data.list)))
  if #missing == 0 then
    Api.Print("you have every item on the list.")
    return
  end
  for _, row in ipairs(missing) do
    Api.Print(("%s: %s (%s)"):format(row.slotLabel, row.entry.name, row.entry.source or "source unknown"))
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
