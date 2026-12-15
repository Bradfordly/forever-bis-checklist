-- The /bis window and the tooltip line. Out of combat only: /bis will not open in combat, the window
-- closes the moment combat starts (PLAYER_REGEN_DISABLED), and nothing refreshes or adds tooltip lines
-- in combat.
--
-- Every row shows its slot and the list's name for the item as soon as the window is built, before anything
-- asks the game for data, so a failure later on can never leave the window empty. Errors are caught and printed
-- in chat (the game hides Lua errors by default): every time for a typed command, once for automatic work.

local _, ns = ...
local Core, Data, Api = ns.Core, ns.Data, ns.Api

local NAME = "BisChecklistFrame"
local ROW_HEIGHT = 38 -- 16 rows: the window is 678 px tall, so it fits a 768 px screen
local WIDTH = 660
local ROWS_TOP = -50 -- the first row's top, from the window's top
local ROW_LEFT = 10
local TEMPLATE = "BasicFrameTemplateWithInset"
local TODO_COLOR = "ffff8040"
local GREY = "ff9d9d9d"
local REFRESH_DELAY = 0.2 -- seconds: item loads arrive in a burst when the window opens
local WINDOW_EVENTS = {
  "PLAYER_REGEN_DISABLED", "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "ITEM_DATA_LOAD_RESULT",
  "GET_ITEM_INFO_RECEIVED",
}

-- Statuses the window adds to Core's: an item ID the game turned down, and an item whose count the game could not
-- give (so whether the player has it is not known).
local NOT_IN_GAME = "notingame"
local UNCHECKED = "unchecked"

local STATUS_TEXT = { [NOT_IN_GAME] = "Not in game", [UNCHECKED] = "Can't check" }
local STATUS_COLOR = {
  [Core.EQUIPPED] = "ff40ff40",
  [Core.BAGS] = "ffffd100",
  [Core.BANK] = "ff40c0ff",
  [Core.MISSING] = "ffff4040",
  [Core.UNKNOWN] = GREY,
  [NOT_IN_GAME] = "ffff8040",
  [UNCHECKED] = GREY,
}

-- Item quality colours (poor to heirloom), as the game draws item names.
local QUALITY_COLOR = {
  [0] = GREY, [1] = "ffffffff", [2] = "ff1eff00", [3] = "ff0070dd",
  [4] = "ffa335ee", [5] = "ffff8000", [6] = "ffe6cc80", [7] = "ff00ccff",
}

local function statusText(status)
  return STATUS_TEXT[status] or Core.StatusText(status)
end

local function colored(status)
  return "|c" .. STATUS_COLOR[status] .. statusText(status) .. "|r"
end

-- The list by item ID (for the tooltip line, and to pick our items' load events out of the rest), and its IDs.
local itemIndex = Core.IndexByItemID(Data.list)
local itemIDs = Core.ItemIDs(Data.list)

-- True while a typed slash command runs: its errors are always printed; automatic work prints each error once.
local typing = false
local function guard(what, fn, ...)
  if typing then return Api.Guard(what, fn, ...) end
  return Api.GuardOnce(what, fn, ...)
end

-- --- Item loads -------------------------------------------------------------------------------------------
-- Item IDs the server turned down (ITEM_DATA_LOAD_RESULT with false). Recorded by a listener of its own that
-- starts with the first load request and stays for the rest of the session, so /bis check knows the answer with
-- the window closed. It only records; the window redraws on its own events.
local notInGame = {}

local function listed(itemID)
  return type(itemID) == "number" and itemIndex[itemID] ~= nil
end

-- True once a mark was added and the window has not redrawn since. The load watcher and the window both hear each
-- result, in either order: when the watcher hears a false one first, the window's own recordLoad sees no change, and
-- this is what still makes it redraw.
local stale = false

-- Records one load event for an item on the list: ITEM_DATA_LOAD_RESULT with false marks the ID not in game, and
-- only a load that succeeded (success true, from either event) clears the mark. Anything else (false from
-- GET_ITEM_INFO_RECEIVED, or nil, which it is said to send for an item that does not exist) changes nothing.
-- Returns true when the window should redraw: the load succeeded or the mark changed. So a stream of failed or nil
-- results cannot keep the window redrawing, and items not on the list never do.
local function recordLoad(event, itemID, success)
  if not listed(itemID) then return false end
  if success == true then
    notInGame[itemID] = nil
    return true
  end
  if success == false and event == "ITEM_DATA_LOAD_RESULT" and not notInGame[itemID] then
    notInGame[itemID] = true
    stale = true
    return true
  end
  return false
end

local function onLoadEvent(_, event, itemID, success)
  if listed(itemID) then Api.GuardOnce("recording an item load", recordLoad, event, itemID, success) end
end

-- One frame for the session, kept even when registering fails, so a later try registers it instead of making
-- another. Each event is registered on its own, so one the client refuses does not keep the other from working;
-- the watcher counts as started only once both are registered.
local LOAD_EVENTS = { "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED" }
local loadWatcher, watching
local function watchLoads()
  if watching then return end
  if not loadWatcher then
    loadWatcher = CreateFrame("Frame")
    loadWatcher:SetScript("OnEvent", onLoadEvent)
  end
  local all = true
  for _, event in ipairs(LOAD_EVENTS) do
    if not guard("watching item loads", loadWatcher.RegisterEvent, loadWatcher, event) then all = false end
  end
  watching = all
end

-- Asks the game to load every listed item it has not loaded, except IDs it has already turned down. Each request
-- is guarded on its own, so one that fails does not stop the rest.
local function requestItems()
  guard("watching item loads", watchLoads)
  for _, id in ipairs(itemIDs) do
    if not notInGame[id] then guard("loading item " .. id, Api.RequestItem, id) end
  end
end

-- --- What the player has ----------------------------------------------------------------------------------

-- The snapshot of the player's gear, bags and bank, or nil when reading it failed. Counts the game could not give
-- are reported here.
local function readSnapshot()
  local snap
  guard("reading your gear and bags", function() snap = Api.Snapshot(itemIDs) end)
  if snap and snap.failed then
    for id, err in pairs(snap.failed) do Api.Report("counting item " .. id, err, not typing) end
  end
  return snap
end

-- Core's rows with the window's statuses on top: an item not owned whose ID the game turned down is Not in game;
-- an item whose count could not be read is Can't check, not Missing.
local function currentRows(snap)
  local rows = Core.Rows(Data.list, snap)
  for _, row in ipairs(rows) do
    local id = row.entry.itemID
    if type(id) == "number" and not Core.IsOwned(row.status) then
      if notInGame[id] then
        row.status = NOT_IN_GAME
      elseif not snap or (snap.failed and snap.failed[id]) then
        row.status = UNCHECKED
      end
    end
  end
  return rows
end

local function summaryText(rows)
  local n = { owned = 0, [Core.MISSING] = 0, [Core.UNKNOWN] = 0, [NOT_IN_GAME] = 0, [UNCHECKED] = 0 }
  for _, row in ipairs(rows) do
    if Core.IsOwned(row.status) then
      n.owned = n.owned + 1
    else
      n[row.status] = n[row.status] + 1
    end
  end
  local text = ("Owned %d of %d   Missing %d   Unknown item %d"):format(
    n.owned, #rows, n[Core.MISSING], n[Core.UNKNOWN])
  if n[NOT_IN_GAME] > 0 then text = text .. ("   Not in game %d"):format(n[NOT_IN_GAME]) end
  if n[UNCHECKED] > 0 then text = text .. ("   Can't check %d"):format(n[UNCHECKED]) end
  return text
end

-- The game's name and quality for an item, or nil: not loaded yet, turned down (not asked for), or the call
-- failed, when a third value, true, says so. A failure is reported and guarded per item, so it cannot stop the
-- items after it.
local function gameName(id)
  if notInGame[id] then return nil end
  local name, quality
  local ok = guard("reading the name of item " .. id, function() name, quality = Api.ItemName(id) end)
  return name, quality, not ok
end

-- The item's name as the game has it, in its quality colour, or the list's name until the game has loaded it.
-- When the game's name differs from the list's, the list's follows in grey: one of the two is wrong.
local function displayName(e)
  if type(e.itemID) ~= "number" then return e.name end
  local name, quality = gameName(e.itemID)
  if not name then return e.name end
  local color = quality and QUALITY_COLOR[quality]
  local text = Api.Escape(name)
  if color then text = "|c" .. color .. text .. "|r" end
  if name ~= e.name then text = text .. " |c" .. GREY .. "(list: " .. e.name .. ")|r" end
  return text
end

-- --- The window -------------------------------------------------------------------------------------------

local frame, header, rows -- set once the window is fully built
-- What a failed build made, so the next try carries on with it instead of making a second window.
local partial = { rows = {}, parts = {} }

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

-- A dark background and the standard close button, for a frame made without the template. Both are optional:
-- if the client refuses either, the window still opens (Escape and /bis close it), and nothing here raises, so
-- the window's frame is never made twice.
local function decorate(f)
  pcall(function()
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT")
    bg:SetPoint("BOTTOMRIGHT")
    bg:SetColorTexture(0, 0, 0, 0.85)
  end)
  local ok, close = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButton")
  if ok and close then pcall(close.SetPoint, close, "TOPRIGHT") end
end

-- The window's frame, hidden. The template gives it a border, a title bar and a close button (its CloseButton). If
-- the client refuses the template, or makes the frame without it, a plain dark frame stands in.
local function newWindow()
  local ok, f = pcall(CreateFrame, "Frame", NAME, UIParent, TEMPLATE)
  local templated = ok and f ~= nil and type(f.CloseButton) == "table"
  if not (ok and f) then f = CreateFrame("Frame", NAME, UIParent) end
  f:Hide()
  if not templated then decorate(f) end
  return f
end

-- A font string drawn by the window frame itself. If the font template gave it no font (a template this client
-- lacks), it takes the game's standard small font, as a font string with no font draws nothing. That fallback is
-- optional: if the client refuses it, the font string is still made.
local function newText(f, font)
  local fs = f:CreateFontString(nil, "OVERLAY", font)
  pcall(function()
    if not fs:GetFont() and GameFontHighlightSmall then fs:SetFontObject(GameFontHighlightSmall) end
  end)
  return fs
end

-- Builds row i, carrying on from what a failed try left in parts.
--
-- The text is drawn by the window frame itself, like the title and the summary line, and anchored to the window.
-- In game (a5f8b73, client 16001) the window and its summary line showed but no row did, with no error. In that
-- version each row's text was drawn by the row's own child frame. The text no longer depends on that child frame's
-- level, size or visibility. The child frame is still there, invisible, for the mouse (tooltip and drag).
local function buildRow(f, i, parts)
  local top = ROWS_TOP - (i - 1) * ROW_HEIGHT
  if not parts.frame then
    -- An invisible frame over the row shows the full source and TODO on hover.
    local r = CreateFrame("Frame", nil, f)
    r:SetPoint("TOPLEFT", f, "TOPLEFT", ROW_LEFT, top)
    r:SetSize(WIDTH - 2 * ROW_LEFT, ROW_HEIGHT)
    r:EnableMouse(true)
    r:SetScript("OnEnter", function(self) Api.GuardOnce("showing a row tooltip", showRowTooltip, self) end)
    r:SetScript("OnLeave", function() Api.GuardOnce("hiding a row tooltip", hideRowTooltip) end)
    -- The row takes the mouse (for its tooltip), so it passes drags on to the window: the window moves from
    -- anywhere on it, not only from the title and the margins.
    r:RegisterForDrag("LeftButton")
    r:SetScript("OnDragStart", function() Api.GuardOnce("moving the window", f.StartMoving, f) end)
    r:SetScript("OnDragStop", function() Api.GuardOnce("moving the window", f.StopMovingOrSizing, f) end)
    parts.frame = r
  end
  local r = parts.frame
  -- x and y are from the row's top left corner, but the anchor is the window's.
  local function text(key, font, x, y, setup)
    if parts[key] then return end
    local fs = newText(f, font)
    fs:SetPoint("TOPLEFT", f, "TOPLEFT", ROW_LEFT + x, top + y)
    setup(fs)
    parts[key] = fs
  end
  text("slot", "GameFontNormalSmall", 4, -2, function(fs)
    fs:SetWidth(80)
    fs:SetJustifyH("LEFT")
  end)
  text("name", "GameFontHighlightSmall", 88, -2, function(fs)
    fs:SetWidth(430)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false) -- a long name with "(list: ...)" must not run into the TODO line below
  end)
  -- The status sits at the row's right edge, after the name.
  text("status", "GameFontHighlightSmall", 522, -2, function(fs)
    fs:SetWidth(WIDTH - 2 * ROW_LEFT - 526)
    fs:SetJustifyH("RIGHT")
  end)
  -- TODO on its own line, above the source, so it is never cut off by a long source.
  text("todo", "GameFontHighlightSmall", 88, -14, function(fs)
    fs:SetWidth(WIDTH - 112)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
  end)
  text("source", "GameFontDisableSmall", 88, -26, function(fs)
    fs:SetWidth(WIDTH - 112)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
  end)
  r.slot, r.name, r.status, r.todo, r.source = parts.slot, parts.name, parts.status, parts.todo, parts.source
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

-- Load events come in a burst (two per item) when the window opens: one refresh shortly after covers them all.
local refreshPending = false
local function scheduleRefresh()
  if refreshPending then return end
  local ran = false
  Api.After(REFRESH_DELAY, function()
    ran = true
    refreshPending = false
    Api.GuardOnce("filling in the window", function()
      if frame and frame:IsShown() then ns.Refresh() end
    end)
  end)
  -- Set only once the timer is running (After raised nothing) and has not already run (no C_Timer): a timer that
  -- failed to start must not block every later refresh.
  if not ran then refreshPending = true end
end

local function onEvent(self, event, itemID, success)
  if event == "PLAYER_REGEN_DISABLED" or Api.InCombat() then
    self:Hide()
    return
  end
  if event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then
    -- Recorded here too, not only by the load watcher, so the refresh sees it whichever frame hears it first.
    if recordLoad(event, itemID, success) or stale then scheduleRefresh() end
    return
  end
  ns.Refresh()
end

local function buildFrame()
  local p = partial
  local rowCount = #Data.list
  if not p.frame then p.frame = newWindow() end
  local f = p.frame
  if not p.placed then
    f:SetSize(WIDTH, 70 + rowCount * ROW_HEIGHT)
    f:SetPoint("CENTER")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetFrameStrata("DIALOG")
    p.placed = true
  end
  if not p.title then
    local title = newText(f, "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
    title:SetText("Best in slot: " .. Data.name)
    p.title = title
  end
  if not p.header then
    local h = newText(f, "GameFontNormal")
    h:SetPoint("TOPLEFT", 14, -32)
    p.header = h
  end

  local plain = Core.Rows(Data.list, nil)
  for i = 1, rowCount do
    if not p.rows[i] then
      p.parts[i] = p.parts[i] or {}
      p.rows[i] = buildRow(f, i, p.parts[i])
    end
    fillStatic(p.rows[i], plain[i])
  end

  if not p.scripted then
    -- Combat starting closes the window at once. The other events refresh it while it is open.
    f:SetScript("OnEvent", function(self, ...)
      Api.GuardOnce("updating the window", onEvent, self, ...)
    end)
    f:SetScript("OnShow", function(self)
      -- Shown in combat by something other than /bis (Alt+Z bringing the interface back, say): it closes again.
      if Api.InCombat() then
        self:Hide()
        return
      end
      -- Each on its own, so one the client refuses does not keep the window from hearing the others.
      for _, event in ipairs(WINDOW_EVENTS) do guard("opening the window", self.RegisterEvent, self, event) end
      guard("loading item data", requestItems)
      guard("filling in the window", ns.Refresh)
    end)
    f:SetScript("OnHide", function(self)
      guard("closing the window", function()
        self:UnregisterAllEvents()
        -- A window closed mid-drag (Escape, or combat) must not stay stuck to the cursor.
        self:StopMovingOrSizing()
      end)
    end)
    p.scripted = true
  end
  -- Last, so it runs once: nothing after it can fail and send the next /bis through the build again.
  table.insert(UISpecialFrames, NAME) -- Escape closes it
  frame, header, rows = f, p.header, p.rows
end

function ns.Refresh()
  if not frame or Api.InCombat() then return end
  stale = false
  -- Cleared first, so a refresh that fails part way does not leave the last one's numbers.
  header:SetText("")
  -- The parts that need no game data first, so they show even if a game call below fails.
  for i, row in ipairs(Core.Rows(Data.list, nil)) do fillStatic(rows[i], row) end
  local shown = currentRows(readSnapshot())
  for i, row in ipairs(shown) do
    rows[i].name:SetText(displayName(row.entry))
    rows[i].status:SetText(colored(row.status))
  end
  header:SetText(summaryText(shown))
end

-- --- Slash commands ---------------------------------------------------------------------------------------

local function printMissing()
  -- Starts the load watcher too, so an ID the game turns down shows up in the next /bis missing or /bis check.
  requestItems()
  local any = false
  for _, row in ipairs(currentRows(readSnapshot())) do
    if not Core.IsOwned(row.status) then
      any = true
      local e = row.entry
      local note = ""
      if row.status == NOT_IN_GAME then
        note = " [item ID " .. e.itemID .. " is not in the game]"
      elseif row.status == UNCHECKED then
        note = " [can't check whether you have it]"
      end
      Api.Print(("%s: %s (%s)%s"):format(row.slotLabel, e.name, e.source or "source unknown", note))
      if e.todo then Api.Print("  |c" .. TODO_COLOR .. "TODO: " .. e.todo .. "|r") end
    end
  end
  if not any then Api.Print("you have every item on the list.") end
end

-- --- What the window looks like to the game (for /bis check) -----------------------------------------------

-- obj:method() as text: numbers rounded, true and false as yes and no, text escaped and cut short. Each call is
-- guarded on its own, so a getter the client lacks or refuses shows as "?" and the rest still print.
local function readValues(obj, method)
  local function pack(...) return { n = select("#", ...), ... } end
  local res = pack(pcall(function() return obj[method](obj) end))
  if not res[1] then return { "?" } end
  local out = {}
  for i = 2, math.max(res.n, 2) do
    local v = res[i]
    if type(v) == "number" then
      v = ("%.0f"):format(v)
    elseif type(v) == "boolean" then
      v = v and "yes" or "no"
    elseif type(v) == "string" then
      v = Api.Escape(#v > 60 and v:sub(1, 60) .. "..." or v)
    else
      v = tostring(v)
    end
    out[#out + 1] = v
  end
  return out
end

local function read(obj, method)
  return table.concat(readValues(obj, method), " ")
end

-- Lines describing the window, the first row's mouse frame and its name text: shown, size, level and so on.
local function windowReport()
  if not frame then
    return { "Window: not opened yet this session. Open it with /bis, then run /bis check again." }
  end
  local r = rows[1]
  local lines = {
    ("Window: shown %s, visible %s, size %s x %s, strata %s, level %s, alpha %s, scale %s"):format(
      read(frame, "IsShown"), read(frame, "IsVisible"), read(frame, "GetWidth"), read(frame, "GetHeight"),
      read(frame, "GetFrameStrata"), read(frame, "GetFrameLevel"), read(frame, "GetAlpha"),
      read(frame, "GetEffectiveScale")),
  }
  if not r then
    lines[#lines + 1] = "Row 1: not built."
    return lines
  end
  lines[#lines + 1] = ("Row 1 mouse frame: visible %s, size %s x %s, level %s"):format(
    read(r, "IsVisible"), read(r, "GetWidth"), read(r, "GetHeight"), read(r, "GetFrameLevel"))
  local name = r.name
  lines[#lines + 1] = ("Row 1 name: visible %s, text \"%s\", size %s x %s, text width %s, font %s, alpha %s"):format(
    read(name, "IsVisible"), read(name, "GetText"), read(name, "GetWidth"), read(name, "GetHeight"),
    read(name, "GetStringWidth"), read(name, "GetFont"), read(name, "GetAlpha"))
  return lines
end

-- /bis check: one line per entry with what the game says about its item ID, for checking the list in game, then
-- what the window looks like to the game.
local function printCheck()
  requestItems()
  for _, row in ipairs(currentRows(readSnapshot())) do
    local e = row.entry
    local id = e.itemID
    local said
    if type(id) ~= "number" then
      said = "no item ID in the list"
    elseif notInGame[id] then
      said = "item " .. id .. ": the game does not know this ID"
    else
      local name, _, failed = gameName(id)
      if failed then
        said = "item " .. id .. ": could not read its name (the error is above)"
      elseif not name then
        said = "item " .. id .. ": not loaded yet, try again in a moment"
      elseif name == e.name then
        said = "item " .. id .. ": OK, " .. statusText(row.status)
      else
        said = "item " .. id .. ": the game calls it \"" .. Api.Escape(name) .. "\", " .. statusText(row.status)
      end
    end
    Api.Print(("%s: %s: %s"):format(row.slotLabel, e.name, said))
  end
  for _, line in ipairs(windowReport()) do Api.Print(line) end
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
  typing = true
  if msg == "missing" then
    Api.Guard("listing missing items", printMissing)
  elseif msg == "check" then
    Api.Guard("checking item IDs", printCheck)
  else
    Api.Guard("opening the window", toggleWindow)
  end
  typing = false
end

Api.HookItemTooltips(function(tooltip, itemID)
  local line = Core.TooltipLine(itemIndex[itemID])
  if line then tooltip:AddLine(line, 0.58, 0.51, 0.79) end
end)

if ns.loaded then ns.loaded["UI.lua"] = true end -- last: see Boot.lua
