-- The /bis window and the tooltip line. Out of combat only: /bis will not open in combat, the window
-- closes the moment combat starts (PLAYER_REGEN_DISABLED), and nothing refreshes or adds tooltip lines
-- in combat.
--
-- Every row shows its slot and the list's name for the item as soon as the window is built, before anything
-- asks the game for data, so a failure later on can never leave the window empty. Building and refreshing
-- run through Api.Guard, which prints any error in chat: the game hides Lua errors by default.

local _, ns = ...
local Core, Data, Api = ns.Core, ns.Data, ns.Api

local ROW_HEIGHT = 38 -- 16 rows: the window is 678 px tall, so it fits a 768 px screen
local WIDTH = 660
local TEMPLATE = "BasicFrameTemplateWithInset"
local TODO_COLOR = "ffff8040"
local NOT_IN_GAME = "notingame"

local STATUS_COLOR = {
  [Core.EQUIPPED] = "ff40ff40",
  [Core.BAGS] = "ffffd100",
  [Core.BANK] = "ff40c0ff",
  [Core.MISSING] = "ffff4040",
  [Core.UNKNOWN] = "ff9d9d9d",
  [NOT_IN_GAME] = "ffff8040",
}

-- Item quality colours (poor to heirloom), as the game draws item names.
local QUALITY_COLOR = {
  [0] = "ff9d9d9d", [1] = "ffffffff", [2] = "ff1eff00", [3] = "ff0070dd",
  [4] = "ffa335ee", [5] = "ffff8000", [6] = "ffe6cc80", [7] = "ff00ccff",
}

local function colored(status)
  local text = status == NOT_IN_GAME and "Not in game" or Core.StatusText(status)
  return "|c" .. STATUS_COLOR[status] .. text .. "|r"
end

-- Item IDs the server said it does not know (ITEM_DATA_LOAD_RESULT with success false).
local notInGame = {}
-- The list by item ID, for the tooltip line and to tell our items' load events from the rest.
local itemIndex = Core.IndexByItemID(Data.list)
ns.notInGame = notInGame

-- The item's name as the game has it, in its quality colour, or the list's name until the game has loaded it.
local function displayName(e)
  if type(e.itemID) ~= "number" then return e.name end
  local name, quality = Api.ItemName(e.itemID)
  if not name then return e.name end
  local color = quality and QUALITY_COLOR[quality]
  return color and ("|c" .. color .. name .. "|r") or name
end

local function statusOf(row)
  local id = row.entry.itemID
  if row.status == Core.MISSING and type(id) == "number" and notInGame[id] then return NOT_IN_GAME end
  return row.status
end

local function requestItems()
  for _, id in ipairs(Core.ItemIDs(Data.list)) do Api.RequestItem(id) end
end

local frame, header, rows

local function showRowTooltip(self)
  local e = self.entry
  if not e or Api.InCombat() then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:AddLine(e.name, 1, 1, 1)
  GameTooltip:AddLine(e.source or "Source unknown", 0.8, 0.8, 0.8, true)
  if e.todo then GameTooltip:AddLine("TODO: " .. e.todo, 1, 0.5, 0.25, true) end
  if type(e.itemID) == "number" then
    GameTooltip:AddLine("Item ID " .. e.itemID, 0.6, 0.6, 0.6)
    if notInGame[e.itemID] then
      GameTooltip:AddLine("The game does not know this item ID.", 1, 0.5, 0.25, true)
    end
  end
  GameTooltip:Show()
end

local function hideRowTooltip()
  GameTooltip:Hide()
end

-- The window's frame. The template gives it a border, a title bar and a close button; if the client does not
-- have it, a plain dark frame with the standard close button stands in.
local function newWindow(height)
  local f
  if Api.HasTemplate(TEMPLATE) then
    f = CreateFrame("Frame", "BisChecklistFrame", UIParent, TEMPLATE)
  else
    f = CreateFrame("Frame", "BisChecklistFrame", UIParent)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT")
    bg:SetPoint("BOTTOMRIGHT")
    bg:SetColorTexture(0, 0, 0, 0.85)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT")
  end
  f:SetSize(WIDTH, height)
  return f
end

local function buildRow(f, i)
  local top = -52 - (i - 1) * ROW_HEIGHT
  -- An invisible frame over the row shows the full source and TODO on hover.
  local r = CreateFrame("Frame", nil, f)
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
  r.todo:SetPoint("TOPLEFT", 88, -14)
  r.todo:SetWidth(WIDTH - 112)
  r.todo:SetJustifyH("LEFT")
  r.todo:SetWordWrap(false)
  r.source = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  r.source:SetPoint("TOPLEFT", 88, -26)
  r.source:SetWidth(WIDTH - 112)
  r.source:SetJustifyH("LEFT")
  r.source:SetWordWrap(false)
  return r
end

-- Fills in what needs no game data: the slot, the list's name, the TODO and the source.
local function fillStatic(r, row)
  local e = row.entry
  r.entry = e
  r.slot:SetText(row.slotLabel)
  r.name:SetText(e.name)
  r.status:SetText("")
  r.todo:SetText(e.todo and ("|c" .. TODO_COLOR .. "TODO: " .. e.todo .. "|r") or "")
  r.source:SetText(e.source or "Source unknown")
end

local function onEvent(self, event, itemID, success)
  if event == "PLAYER_REGEN_DISABLED" or Api.InCombat() then
    self:Hide()
    return
  end
  if event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then
    if not (type(itemID) == "number" and itemIndex[itemID]) then return end
    if event == "ITEM_DATA_LOAD_RESULT" and success == false then notInGame[itemID] = true end
  end
  ns.Refresh()
end

local function buildFrame()
  local rowCount = #Data.list
  local f = newWindow(70 + rowCount * ROW_HEIGHT)
  -- Hidden while it is built, so a failure part way leaves nothing on screen.
  f:Hide()
  f:SetPoint("CENTER")
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:SetFrameStrata("DIALOG")

  local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  title:SetPoint("TOP", 0, -5)
  title:SetText("Best in slot: " .. Data.name)

  local h = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  h:SetPoint("TOPLEFT", 14, -32)

  local built = {}
  local plain = Core.Rows(Data.list, nil)
  for i = 1, rowCount do
    built[i] = buildRow(f, i)
    fillStatic(built[i], plain[i])
  end

  -- Combat starting closes the window at once. The other events refresh it while it is open.
  f:SetScript("OnEvent", function(self, ...)
    Api.Guard("updating the window", onEvent, self, ...)
  end)
  f:SetScript("OnShow", function(self)
    self:RegisterEvent("PLAYER_REGEN_DISABLED")
    self:RegisterEvent("BAG_UPDATE_DELAYED")
    self:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    self:RegisterEvent("ITEM_DATA_LOAD_RESULT")
    self:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    Api.Guard("loading item data", requestItems)
    Api.Guard("filling in the window", ns.Refresh)
  end)
  f:SetScript("OnHide", function(self)
    self:UnregisterAllEvents()
  end)
  table.insert(UISpecialFrames, "BisChecklistFrame") -- Escape closes it

  frame, header, rows = f, h, built
end

function ns.Refresh()
  if not frame or Api.InCombat() then return end
  local allRows = Core.Rows(Data.list, nil)
  -- The parts that need no game data first, so they show even if a game call below fails.
  for i, row in ipairs(allRows) do fillStatic(rows[i], row) end
  local snap = Api.Snapshot(Core.ItemIDs(Data.list))
  local sum = Core.Summary(Data.list, snap)
  local bad = 0
  for i, row in ipairs(Core.Rows(Data.list, snap)) do
    local r, status = rows[i], statusOf(row)
    if status == NOT_IN_GAME then bad = bad + 1 end
    r.name:SetText(displayName(row.entry))
    r.status:SetText(colored(status))
  end
  local text = ("Owned %d of %d   Missing %d   Unknown item %d"):format(
    sum.owned, sum.total, sum.missing - bad, sum.unknown)
  if bad > 0 then text = text .. ("   Not in game %d"):format(bad) end
  header:SetText(text)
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

-- /bis check: one line per entry with what the game says about its item ID, for checking the list in game.
local function printCheck()
  requestItems()
  local snap = Api.Snapshot(Core.ItemIDs(Data.list))
  for _, row in ipairs(Core.Rows(Data.list, snap)) do
    local e = row.entry
    local id = e.itemID
    local said
    if type(id) ~= "number" then
      said = "no item ID in the list"
    elseif notInGame[id] then
      said = "item " .. id .. ": the game does not know this ID"
    else
      local name = Api.ItemName(id)
      if not name then
        said = "item " .. id .. ": not loaded yet, try again in a moment"
      elseif name == e.name then
        said = "item " .. id .. ": OK, " .. Core.StatusText(row.status)
      else
        said = "item " .. id .. ": the game calls it \"" .. name .. "\", " .. Core.StatusText(row.status)
      end
    end
    Api.Print(("%s: %s: %s"):format(row.slotLabel, e.name, said))
  end
end

local function toggleWindow()
  if not frame then buildFrame() end
  frame:SetShown(not frame:IsShown())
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
    Api.Guard("listing missing items", printMissing)
  elseif msg == "check" then
    Api.Guard("checking item IDs", printCheck)
  else
    Api.Guard("opening the window", toggleWindow)
  end
end

Api.HookItemTooltips(function(tooltip, itemID)
  local line = Core.TooltipLine(itemIndex[itemID])
  if line then tooltip:AddLine(line, 0.58, 0.51, 0.79) end
end)
