-- The /bis window, its tabs (one per BiS source) and their version drop-down, the minimap button and the tooltip
-- lines. Out of combat only:
-- /bis and the minimap button will not open the window in combat, the window closes the moment combat starts
-- (PLAYER_REGEN_DISABLED), and nothing refreshes in combat. In combat, item tooltips get no lines and the row and
-- tab tooltips do not show; the minimap button's tooltip only says it works out of combat.
--
-- Every row shows its slot and the list's name for the item as soon as the window is built. Each row's text is set
-- before its own icon lookup, and before anything else asks the game for data, so a failure later on can never
-- leave the window empty. Errors are caught and printed in chat (the game hides Lua errors by default): every time
-- for a typed command or a click on a row (with the item reads under it), once for automatic work. A click on a tab
-- or the minimap button prints its own failure every time, and the automatic work under it once.

local addonName, ns = ...
local Core, Data, Api = ns.Core, ns.Data, ns.Api

local NAME = "BisChecklistFrame"
local BUTTON_NAME = "BisChecklistMinimapButton"
local TEMPLATE = "BasicFrameTemplateWithInset"
local SCROLL_TEMPLATE = "UIPanelScrollFrameTemplate"
local TAB_TEMPLATE = "UIPanelButtonTemplate"
local MENU_NAME = "BisChecklistVersionMenu"
local MENU_TEMPLATE = "UIDropDownMenuTemplate"
-- The client's drop-down functions the version menu needs. Without any one of them, or without the template, the
-- chosen version's name shows as plain text instead.
local MENU_FUNCTIONS = {
  "UIDropDownMenu_Initialize", "UIDropDownMenu_CreateInfo", "UIDropDownMenu_AddButton", "UIDropDownMenu_SetText",
  "UIDropDownMenu_SetWidth", "UIDropDownMenu_EnableDropDown", "UIDropDownMenu_DisableDropDown",
}

-- Window layout, in pixels from the window's top left.
local LEFT = 12 -- left margin of the tabs, the summary and the list
local RIGHT = 34 -- right margin of the list: room for the scroll bar
local TABS_TOP, TAB_HEIGHT, TAB_GAP = -28, 22, 4
local MENU_TOP, MENU_HEIGHT, MENU_WIDTH = -52, 32, 180 -- the version drop-down, under the tabs
local MENU_INSET = 16 -- the drop-down template's empty margin on its left
local HEADER_TOP = -56 - MENU_HEIGHT -- the summary line
local INFO_TOP, INFO_LINES = -72 - MENU_HEIGHT, 2 -- which page the list is from: up to two lines
local LIST_TOP, LIST_BOTTOM = -104 - MENU_HEIGHT, 26 -- the scrolling list, under the page line; the bottom leaves
-- room for the resize grip
-- Row layout, from the row's top left. A row is one block: the slot label level with the item name, the source and
-- the TODO under the name, then a divider and a gap before the next slot.
local SLOT_X, ICON_X, ICON_SIZE = 4, 92, 26 -- the item's icon sits left of its name
local NAME_X = ICON_X + ICON_SIZE + 6 -- the name, and the source and TODO under it
local NO_DRESS_UP = { neck = true, finger1 = true, finger2 = true, trinket1 = true, trinket2 = true }
local UNKNOWN_ICON = 134400 -- the question mark, for an entry with no item ID or one the game turned down
local STATUS_WIDTH = 110
local ROW_PAD_TOP, ROW_PAD_BOTTOM, LINE_GAP, ROW_GAP = 5, 6, 2, 4
local LINE_HEIGHT = 12 -- a line of small text, when the game cannot say how tall a text is
local SCROLL_STEP = 40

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

-- --- Sources and settings ---------------------------------------------------------------------------------

local sources = Data.sources
-- Per version of each source: its list by item ID (for the tooltip line) and its item IDs. And every listed ID, of
-- any version, to pick our items' load events out of the rest.
local derived, listedIDs = {}, {}
for _, source in ipairs(sources) do
  for _, version in ipairs(source.versions) do
    derived[version] = { index = Core.IndexByItemID(version.list), ids = Core.ItemIDs(version.list) }
    for _, id in ipairs(derived[version].ids) do listedIDs[id] = true end
  end
end

-- The saved settings (BisChecklistDB). The game sets that global from the saved file after the add-on's files have
-- run and before ADDON_LOADED, so it is read on first use after that, and again at ADDON_LOADED.
local settings
local function getSettings()
  if not settings then
    settings = Core.Settings(BisChecklistDB, sources)
    BisChecklistDB = settings
  end
  return settings
end

local function sourceByKey(key)
  for _, source in ipairs(sources) do
    if source.key == key then return source end
  end
  return nil
end

-- The list on the selected tab.
local function currentSource()
  return sourceByKey(getSettings().source) or sources[1]
end

-- The version of a source the player chose (its first until they choose).
local function currentVersion(source)
  return Core.FindVersion(source, getSettings().versions[source.key]) or source.versions[1]
end

-- True while a typed slash command or a click on a row runs: its errors are always printed; automatic work
-- prints each error once.
local typing = false
local function guard(what, fn, ...)
  if typing then return Api.Guard(what, fn, ...) end
  return Api.GuardOnce(what, fn, ...)
end

-- Runs what a click on a row asked for (one item's link), with every error printed, as for a typed command.
local function clicked(what, fn, ...)
  typing = true
  Api.Guard(what, fn, ...)
  typing = false
end

-- --- Item loads -------------------------------------------------------------------------------------------
-- Item IDs the server turned down (ITEM_DATA_LOAD_RESULT with false). Recorded by a listener of its own that
-- starts with the first load request and stays for the rest of the session, so /bis check knows the answer with
-- the window closed. It only records; the window redraws on its own events.
local notInGame = {}

local function listed(itemID)
  return type(itemID) == "number" and listedIDs[itemID] == true
end

-- True once a mark was added and the window has not redrawn since. The load watcher and the window both hear each
-- result, in either order: when the watcher hears a false one first, the window's own recordLoad sees no change, and
-- this is what still makes it redraw.
local stale = false

-- Records one load event for an item on any list: ITEM_DATA_LOAD_RESULT with false marks the ID not in game, and
-- only a load that succeeded (success true, from either event) clears the mark. Anything else (false from
-- GET_ITEM_INFO_RECEIVED, or nil, which it is said to send for an item that does not exist) changes nothing.
-- Returns true when the window should redraw: the load succeeded or the mark changed. So a stream of failed or nil
-- results cannot keep the window redrawing, and items not on a list never do.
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

-- Asks the game to load every item of a version's list it has not loaded, except IDs it has already turned down.
-- Each request is guarded on its own, so one that fails does not stop the rest.
local function requestItems(version)
  guard("watching item loads", watchLoads)
  for _, id in ipairs(derived[version].ids) do
    if not notInGame[id] then guard("loading item " .. id, Api.RequestItem, id) end
  end
end

-- --- What the player has ----------------------------------------------------------------------------------

-- The snapshot of the player's gear, bags and bank for a version's items, or nil when reading it failed. Counts the
-- game could not give are reported here.
local function readSnapshot(version)
  local snap
  guard("reading your gear and bags", function() snap = Api.Snapshot(derived[version].ids) end)
  if snap and snap.failed then
    for id, err in pairs(snap.failed) do Api.Report("counting item " .. id, err, not typing) end
  end
  return snap
end

-- Core's rows with the window's statuses on top: an item not owned whose ID the game turned down is Not in game;
-- an item whose count could not be read is Can't check, not Missing.
local function currentRows(version, snap)
  local rows = Core.Rows(version.list, snap)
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

local function ownedCount(rows)
  local n = 0
  for _, row in ipairs(rows) do
    if Core.IsOwned(row.status) then n = n + 1 end
  end
  return n
end

local function summaryText(rows)
  local n = { [Core.MISSING] = 0, [Core.UNKNOWN] = 0, [NOT_IN_GAME] = 0, [UNCHECKED] = 0 }
  for _, row in ipairs(rows) do
    if n[row.status] then n[row.status] = n[row.status] + 1 end
  end
  local text = ("Owned %d of %d   Missing %d   Unknown item %d"):format(
    ownedCount(rows), #rows, n[Core.MISSING], n[Core.UNKNOWN])
  if n[NOT_IN_GAME] > 0 then text = text .. ("   Not in game %d"):format(n[NOT_IN_GAME]) end
  if n[UNCHECKED] > 0 then text = text .. ("   Can't check %d"):format(n[UNCHECKED]) end
  return text
end

-- A note without the full stops it may end with: sourceInfo puts its own between the parts.
local function noStop(text)
  return (text:gsub("%.+$", ""))
end

-- "Wowhead: Raid BiS, read 2026-12-14", with the version's note, then the source's, joined by single full stops.
local function sourceInfo(source, version)
  local text = ("%s: %s, read %s"):format(source.name, version.page, version.retrieved)
  if version.note then text = text .. ". " .. noStop(version.note) end
  if source.note then text = text .. ". " .. noStop(source.note) end
  return text
end

-- The game's name, quality and link for an item, or nil: not loaded yet, turned down (not asked for), or reading
-- the name failed, when a fourth value, true, says so. Reading the link is guarded on its own: when only that
-- fails, the name and quality still come back, without a link, and a fifth value, true, says so. A failure is
-- reported and guarded per item, so it cannot stop the items after it.
local function gameItem(id)
  if notInGame[id] then return nil end
  local name, quality, link
  local ok = guard("reading the name of item " .. id, function() name, quality = Api.ItemName(id) end)
  local linkOK = true
  if ok and name then
    linkOK = guard("reading the link of item " .. id, function() link = Api.ItemLink(id) end)
  end
  return name, quality, link, not ok, not linkOK
end

-- The item as the game has it: its link (in its quality colour, as chat shows it) once the game has loaded the
-- item, or just its name in that colour when the game gives no link; the list's name until then. When the game's
-- name differs from the list's, the list's follows in grey: one of the two is wrong.
local function displayName(e)
  if type(e.itemID) ~= "number" then return e.name end
  local name, quality, link = gameItem(e.itemID)
  if not name then return e.name end
  local text = link
  if not text then
    local color = quality and QUALITY_COLOR[quality]
    text = Api.Escape(name)
    if color then text = "|c" .. color .. text .. "|r" end
  end
  if name ~= e.name then text = text .. " |c" .. GREY .. "(list: " .. e.name .. ")|r" end
  return text
end

-- --- The window -------------------------------------------------------------------------------------------

local frame, title, header, info, scroll, content, tabs -- set once the window is fully built
-- The version drop-down, or the plain text standing in for it (menuIsDropDown false) on a client without one.
local menu, menuIsDropDown
local rows = {} -- row frames, built as a list needs them; more than the list's length are hidden
-- What a failed build made, so the next try carries on with it instead of making a second window.
local partial = { parts = {} }

local function showRowTooltip(self)
  local e = self.entry
  if not e or Api.InCombat() then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  local id = e.itemID
  local item, shownName = false, nil
  if type(id) == "number" and not notInGame[id] then
    -- The game's own tooltip only for an item it has loaded: for one it has not, it would show an empty tooltip.
    local name, _, link = gameItem(id)
    shownName = name
    if name then
      guard("showing an item tooltip", function() item = Api.SetTooltipItem(GameTooltip, id, link) end)
      item = item and true or false
    end
  end
  if item then
    GameTooltip:AddLine(" ")
    if shownName ~= e.name then GameTooltip:AddLine("List name: " .. e.name, 0.6, 0.6, 0.6, true) end
  else
    GameTooltip:AddLine(e.name, 1, 1, 1)
  end
  GameTooltip:AddLine(currentSource().name .. ": " .. (e.source or "Source unknown"), 0.8, 0.8, 0.8, true)
  if e.todo then GameTooltip:AddLine("TODO: " .. e.todo, 1, 0.5, 0.25, true) end
  if type(id) == "number" then
    GameTooltip:AddLine("Item ID " .. id, 0.6, 0.6, 0.6)
    if notInGame[id] then
      GameTooltip:AddLine("The game does not know this item ID.", 1, 0.5, 0.25, true)
    else
      -- The dressing room shows only what can be worn on the body: not a neck, a ring or a trinket.
      local hint = NO_DRESS_UP[e.slot] and "Shift-click: link in chat."
        or "Shift-click: link in chat. Ctrl-click: dressing room."
      GameTooltip:AddLine(hint, 0.6, 0.6, 0.6)
    end
  end
  GameTooltip:Show()
end

local function hideTooltip()
  GameTooltip:Hide()
end

-- Shift-click puts the item's link in the chat line being typed; ctrl-click shows the item in the dressing room.
-- A plain click does nothing.
local function clickRow(self)
  local e = self.entry
  if not e or Api.InCombat() or type(e.itemID) ~= "number" then return end
  local key = Api.Modifier()
  if not key then return end
  if notInGame[e.itemID] then
    Api.Print(("%s: item ID %d is not in the game, so it has no link."):format(e.name, e.itemID))
    return
  end
  local name, _, link, failed, linkFailed = gameItem(e.itemID)
  if failed or linkFailed then
    Api.Print(e.name .. ": could not read its link (the error is above).")
  elseif not name then
    Api.Print(e.name .. ": the game has not loaded this item, so there is no link yet.")
  elseif not link then
    Api.Print(e.name .. ": the game gives no link for this item.")
  elseif key == "shift" then
    local inserted, why = Api.InsertChatLink(link)
    if inserted then return end
    if why == Api.NO_API then
      Api.Print("this client can't put links in chat.")
    else
      Api.Print("open a chat line first (Enter), then shift-click the item.")
    end
  else
    local shown, why = Api.DressUp(link)
    if shown then return end
    if why == Api.NO_API then
      Api.Print("this client has no dressing room.")
    else
      Api.Print(e.name .. ": the dressing room can't show this item.")
    end
  end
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

-- A font string. If the font template gave it no font (a template this client lacks), it takes the game's standard
-- small font, as a font string with no font draws nothing. That fallback is optional: if the client refuses it,
-- the font string is still made.
local function newText(parent, font)
  local fs = parent:CreateFontString(nil, "OVERLAY", font)
  pcall(function()
    if not fs:GetFont() and GameFontHighlightSmall then fs:SetFontObject(GameFontHighlightSmall) end
  end)
  return fs
end

-- How tall a text is drawn at its width (several lines when it wraps), or one line when the game cannot say.
local function textHeight(fs)
  local ok, h = pcall(fs.GetStringHeight, fs)
  if ok and type(h) == "number" and h > 0 then return h end
  return LINE_HEIGHT
end

local function startMoving()
  local f = frame or partial.frame
  if f then Api.GuardOnce("moving the window", f.StartMoving, f) end
end

local function stopMoving()
  local f = frame or partial.frame
  if f then Api.GuardOnce("moving the window", f.StopMovingOrSizing, f) end
end

-- Builds a row in the list, carrying on from what a failed try left in parts. The row is a button: hover shows the
-- item's tooltip, shift- and ctrl-click act on its link, and dragging it moves the window.
local function buildRow(parent, parts)
  if not parts.frame then
    local r = CreateFrame("Button", nil, parent)
    r:EnableMouse(true)
    pcall(r.RegisterForClicks, r, "LeftButtonUp")
    r:SetScript("OnEnter", function(self) Api.GuardOnce("showing a row tooltip", showRowTooltip, self) end)
    r:SetScript("OnLeave", function() Api.GuardOnce("hiding a row tooltip", hideTooltip) end)
    r:SetScript("OnClick", function(self) clicked("clicking a row", clickRow, self) end)
    r:RegisterForDrag("LeftButton")
    r:SetScript("OnDragStart", startMoving)
    r:SetScript("OnDragStop", stopMoving)
    parts.frame = r
  end
  local r = parts.frame
  local function text(key, font, setup)
    if parts[key] then return end
    local fs = newText(r, font)
    setup(fs)
    parts[key] = fs
  end
  local function left(fs) fs:SetJustifyH("LEFT") end
  text("slot", "GameFontNormalSmall", function(fs)
    left(fs)
    fs:SetWidth(ICON_X - SLOT_X - 4)
  end)
  text("name", "GameFontHighlightSmall", function(fs)
    left(fs)
    fs:SetWordWrap(false) -- one line: a long name with "(list: ...)" is cut short, and the tooltip has it all
  end)
  text("status", "GameFontHighlightSmall", function(fs)
    fs:SetJustifyH("RIGHT")
    fs:SetWidth(STATUS_WIDTH)
  end)
  -- The source and the TODO wrap onto as many lines as they need; the row grows to fit them.
  text("source", "GameFontDisableSmall", function(fs)
    left(fs)
    fs:SetWordWrap(true)
  end)
  text("todo", "GameFontHighlightSmall", function(fs)
    left(fs)
    fs:SetWordWrap(true)
  end)
  if not parts.icon then
    -- Drawn by the row button, so hovering or clicking the icon is hovering or clicking the row: same tooltip, same
    -- shift- and ctrl-click.
    local icon = r:CreateTexture(nil, "ARTWORK")
    icon:SetSize(ICON_SIZE, ICON_SIZE)
    icon:SetPoint("TOPLEFT", r, "TOPLEFT", ICON_X, -ROW_PAD_TOP)
    parts.icon = icon
  end
  if not parts.divider then
    -- A faint line along the row's foot, so each slot reads as its own block. Optional.
    pcall(function()
      local line = r:CreateTexture(nil, "BACKGROUND")
      line:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
      line:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 0)
      line:SetHeight(1)
      line:SetColorTexture(1, 1, 1, 0.12)
    end)
    parts.divider = true
  end
  r.slot, r.name, r.status, r.source, r.todo = parts.slot, parts.name, parts.status, parts.source, parts.todo
  r.icon = parts.icon
  return r
end

-- Lays out one row at a width: the slot label and the item name on the first line, the status at its right end,
-- then the source and the TODO (when there is one) under the name. Returns the row's height.
local function layoutRow(r, width)
  r:SetWidth(width)
  local textWidth = width - NAME_X - 4
  r.name:SetWidth(textWidth - STATUS_WIDTH - 6)
  r.source:SetWidth(textWidth)
  r.todo:SetWidth(textWidth)
  local function place(fs, x, y)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", r, "TOPLEFT", x, y)
  end
  local y = -ROW_PAD_TOP
  place(r.slot, SLOT_X, y)
  place(r.name, NAME_X, y)
  r.status:ClearAllPoints()
  r.status:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, y)
  y = y - textHeight(r.name)
  for _, fs in ipairs({ r.source, r.todo }) do
    if (fs:GetText() or "") ~= "" then
      y = y - LINE_GAP
      place(fs, NAME_X, y)
      fs:Show()
      y = y - textHeight(fs)
    else
      fs:Hide()
    end
  end
  -- At least as tall as the icon, with the same room below it as below the text.
  local height = math.max(-y, ROW_PAD_TOP + ICON_SIZE) + ROW_PAD_BOTTOM
  r:SetHeight(height)
  return height
end

-- The width of the list in a window: the window's, less the margins and the scroll bar.
local function listWidthFor(f)
  local ok, w = pcall(f.GetWidth, f)
  if not (ok and type(w) == "number" and w > 0) then w = getSettings().window.width end
  return math.max(w - LEFT - RIGHT, 100)
end

-- Places the shown rows one under the other in the scrolling list, and sizes the list to fit them.
local function layoutRows(count)
  local width = listWidthFor(frame)
  local heights = {}
  for i = 1, count do heights[i] = layoutRow(rows[i], width) end
  local tops, total = Core.StackRows(heights, ROW_GAP)
  for i = 1, count do
    rows[i]:ClearAllPoints()
    rows[i]:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -tops[i])
    rows[i]:Show()
  end
  for i = count + 1, #rows do rows[i]:Hide() end
  content:SetWidth(width)
  content:SetHeight(math.max(total, 1))
  -- A shorter list (another tab, or a wider window) must not leave the list scrolled past its end. The client's
  -- scroll bar keeps itself in range; the plain scroll frame does not.
  pcall(function()
    if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
    local range, y = scroll:GetVerticalScrollRange(), scroll:GetVerticalScroll()
    if type(range) == "number" and type(y) == "number" and y > range then
      scroll:SetVerticalScroll(math.max(range, 0))
    end
  end)
end

-- The item's icon, or the question mark for an entry with no item ID, one the game turned down, or one whose icon
-- the game can't give. The icon comes from the item ID alone, so it shows before the item has loaded. A failing
-- lookup is reported under one label, with the item ID and the stack after the error's first line: chat shows
-- each different failure once a session, not once per item, and the error handler gets every one in full.
local function iconFor(e)
  local id = e.itemID
  if type(id) ~= "number" or notInGame[id] then return UNKNOWN_ICON end
  local ok, icon = xpcall(function() return Api.ItemIcon(id) end, Api.WithStack)
  if not ok then
    local text = tostring(icon)
    local first, rest = text:match("^([^\n]*)\n?(.*)$")
    Api.Report("reading item icons", first .. "\nitem " .. id .. "\n" .. rest, true)
    return UNKNOWN_ICON
  end
  return icon or UNKNOWN_ICON
end

-- Fills in the slot, the list's name, the source and the TODO, which need no game data, then the icon, which comes
-- from a game call but cannot fail (a failure shows the question mark).
local function fillStatic(r, row)
  local e = row.entry
  r.entry = e
  r.slot:SetText(row.slotLabel)
  r.name:SetText(e.name)
  r.status:SetText("")
  r.source:SetText(e.source or "Source unknown")
  r.todo:SetText(e.todo and ("|c" .. TODO_COLOR .. "TODO: " .. e.todo .. "|r") or "")
  r.icon:SetTexture(iconFor(e))
end

-- Makes sure there are count rows, carrying on from what a failed try left.
local function ensureRows(parent, count)
  for i = 1, count do
    if not rows[i] then
      partial.parts[i] = partial.parts[i] or {}
      local r = buildRow(parent, partial.parts[i])
      rows[i] = r
    end
  end
end

-- "Best in slot: Affliction Warlock (Wowhead: Raid BiS)": the chosen version on the selected tab.
local function titleText(source, version)
  return ("Best in slot: %s (%s: %s)"):format(Data.name, source.name, version.page)
end

local shownCount = 0 -- rows the selected list fills

-- Fills every row of the selected list with what needs no game data, and lays them out.
local function fillList()
  local source = currentSource()
  local version = currentVersion(source)
  local plain = Core.Rows(version.list, nil)
  ensureRows(content, #plain)
  for i, row in ipairs(plain) do fillStatic(rows[i], row) end
  shownCount = #plain
  title:SetText(titleText(source, version))
  info:SetText(sourceInfo(source, version))
  layoutRows(#plain)
  return plain
end

-- The drop-down shows the selected tab's chosen version, and opens only when that source has more than one. The
-- plain text that stands in for it shows the version's name.
local function updateMenu()
  local source = currentSource()
  local version = currentVersion(source)
  if not menuIsDropDown then
    menu:SetText(version.name)
    return
  end
  UIDropDownMenu_SetText(menu, version.name)
  if #source.versions > 1 then UIDropDownMenu_EnableDropDown(menu) else UIDropDownMenu_DisableDropDown(menu) end
end

-- Tab captions: the selected tab's in gold and held highlighted, the others in grey. Then the version drop-down.
local function updateTabs()
  local selected = currentSource()
  for _, tab in ipairs(tabs) do
    local on = tab.source == selected
    tab:SetText(on and tab.source.name or ("|c" .. GREY .. tab.source.name .. "|r"))
    if on then pcall(tab.LockHighlight, tab) else pcall(tab.UnlockHighlight, tab) end
  end
  updateMenu()
end

local function showTabTooltip(self)
  if Api.InCombat() then return end
  local s = self.source
  local v = currentVersion(s)
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
  GameTooltip:AddLine(s.name, 1, 1, 1)
  GameTooltip:AddLine(v.page, 0.8, 0.8, 0.8)
  if v.url then GameTooltip:AddLine(v.url, 0.6, 0.6, 0.6) end
  GameTooltip:AddLine("Read " .. v.retrieved, 0.6, 0.6, 0.6)
  if v.note then GameTooltip:AddLine(v.note, 1, 0.82, 0, true) end
  if s.note then GameTooltip:AddLine(s.note, 1, 0.82, 0, true) end
  GameTooltip:AddLine("/bis missing " .. s.key .. " lists what you lack from it.", 0.6, 0.6, 0.6, true)
  GameTooltip:Show()
end

-- Shows a source's list: saves the choice, and redraws an open window from the top.
local function selectSource(key)
  local source = sourceByKey(key)
  if not source then return end
  getSettings().source = source.key
  if not partial.done then return end
  updateTabs()
  pcall(scroll.SetVerticalScroll, scroll, 0)
  if frame:IsShown() then
    guard("loading item data", requestItems, currentVersion(source))
    ns.Refresh()
  end
end

-- Shows another version of a source's list: saves the choice, and redraws an open window from the top.
local function selectVersion(sourceKey, versionKey)
  local source = sourceByKey(sourceKey)
  local version = source and Core.FindVersion(source, versionKey)
  if not version then return end
  getSettings().versions[source.key] = version.key
  if not partial.done then return end
  updateTabs()
  pcall(scroll.SetVerticalScroll, scroll, 0)
  if frame:IsShown() then
    guard("loading item data", requestItems, version)
    ns.Refresh()
  end
end

-- A click on a version in the drop-down: the client passes the button, then the info's arg1 and arg2.
local function pickVersion(_, sourceKey, versionKey)
  Api.Guard("switching list versions", selectVersion, sourceKey, versionKey)
end

-- The drop-down's buttons, when it opens: the selected tab's versions, the chosen one checked.
local function fillMenu()
  local source = currentSource()
  local chosen = currentVersion(source)
  for _, version in ipairs(source.versions) do
    local item = UIDropDownMenu_CreateInfo()
    item.text = version.name
    item.checked = version == chosen
    item.arg1, item.arg2 = source.key, version.key
    item.func = pickVersion
    UIDropDownMenu_AddButton(item)
  end
end

local function hasDropDown()
  for _, name in ipairs(MENU_FUNCTIONS) do
    if type(_G[name]) ~= "function" then return false end
  end
  return true
end

-- The version drop-down under the tabs, carrying on from what a failed try left. On a client that has no drop-down
-- functions, refuses the template or fails setting it up, a plain text shows the chosen version's name instead: the
-- version can't be changed there, and only a failed setup is reported.
local function buildMenu(f, p)
  if p.menu then return end
  if p.menuFrame == nil then
    local ok, dd = false, nil
    if hasDropDown() then ok, dd = pcall(CreateFrame, "Frame", MENU_NAME, f, MENU_TEMPLATE) end
    p.menuFrame = ok and dd or false
  end
  local dd = p.menuFrame
  if dd then
    local ok, err = pcall(function()
      dd:SetPoint("TOPLEFT", f, "TOPLEFT", LEFT - MENU_INSET, MENU_TOP)
      UIDropDownMenu_SetWidth(dd, MENU_WIDTH)
      UIDropDownMenu_Initialize(dd, function() Api.Guard("opening the version drop-down", fillMenu) end)
    end)
    if ok then
      p.menu, p.menuIsDropDown = dd, true
      return
    end
    Api.Report("making the version drop-down", err, true)
    pcall(dd.Hide, dd)
    p.menuFrame = false
  end
  local text = newText(f, "GameFontHighlightSmall")
  text:SetPoint("TOPLEFT", f, "TOPLEFT", LEFT + 2, MENU_TOP - 8)
  p.menu, p.menuIsDropDown = text, false
end

-- One button per source along the top of the window, carrying on from what a failed try left.
local function buildTabs(f, p)
  p.tabs = p.tabs or {}
  local x = LEFT
  for i, source in ipairs(sources) do
    local tab = p.tabs[i]
    if not tab then
      local ok, b = pcall(CreateFrame, "Button", nil, f, TAB_TEMPLATE)
      if not (ok and b) then
        b = CreateFrame("Button", nil, f)
        -- A plain button has no text of its own: it gets one, so SetText shows.
        local label = newText(b, "GameFontNormalSmall")
        label:SetPoint("CENTER")
        b:SetFontString(label)
      end
      b.source = source
      b:SetText(source.name)
      local okWidth, textWidth = pcall(b.GetTextWidth, b)
      if not (okWidth and type(textWidth) == "number" and textWidth > 0) then textWidth = 7 * #source.name end
      b.tabWidth = math.max(70, math.floor(textWidth) + 24)
      b:SetSize(b.tabWidth, TAB_HEIGHT)
      b:SetScript("OnClick", function(self) Api.Guard("switching lists", selectSource, self.source.key) end)
      b:SetScript("OnEnter", function(self) Api.GuardOnce("showing a tab tooltip", showTabTooltip, self) end)
      b:SetScript("OnLeave", function() Api.GuardOnce("hiding a tab tooltip", hideTooltip) end)
      p.tabs[i] = b
      tab = b
    end
    tab:ClearAllPoints()
    tab:SetPoint("TOPLEFT", f, "TOPLEFT", x, TABS_TOP)
    x = x + tab.tabWidth + TAB_GAP
  end
end

-- The scrolling list: the client's scroll frame with its scroll bar, or a plain one scrolled by the mouse wheel.
local function newScroll(f)
  local ok, sf = pcall(CreateFrame, "ScrollFrame", NAME .. "Scroll", f, SCROLL_TEMPLATE)
  local templated = ok and sf ~= nil and type(sf.ScrollBar) == "table"
  if not (ok and sf) then sf = CreateFrame("ScrollFrame", nil, f) end
  sf:SetPoint("TOPLEFT", f, "TOPLEFT", LEFT, LIST_TOP)
  sf:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -RIGHT, LIST_BOTTOM)
  if not templated then
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(self, delta)
      Api.GuardOnce("scrolling the list", function()
        local range = self:GetVerticalScrollRange() or 0
        local y = (self:GetVerticalScroll() or 0) - delta * SCROLL_STEP
        self:SetVerticalScroll(math.min(math.max(y, 0), range))
      end)
    end)
  end
  return sf
end

-- Saves the window's size after the player drags its corner.
local function saveSize(f)
  local w = getSettings().window
  w.width, w.height = Core.WindowSize(f:GetWidth(), f:GetHeight())
end

-- A grip in the bottom right corner that resizes the window. Optional: without it the window keeps its size.
local function addResizeGrip(f)
  pcall(function()
    local w = Core.WINDOW
    f:SetResizable(true)
    if f.SetResizeBounds then
      f:SetResizeBounds(w.minWidth, w.minHeight, w.maxWidth, w.maxHeight)
    elseif f.SetMinResize then
      f:SetMinResize(w.minWidth, w.minHeight)
      f:SetMaxResize(w.maxWidth, w.maxHeight)
    end
  end)
  local ok, grip = pcall(CreateFrame, "Button", nil, f)
  if not (ok and grip) then return end
  pcall(function()
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 4)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  end)
  grip:SetScript("OnMouseDown", function()
    Api.GuardOnce("resizing the window", f.StartSizing, f, "BOTTOMRIGHT")
  end)
  grip:SetScript("OnMouseUp", function()
    Api.GuardOnce("resizing the window", function()
      f:StopMovingOrSizing()
      saveSize(f)
    end)
  end)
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
  if not p.frame then p.frame = newWindow() end
  local f = p.frame
  if not p.placed then
    local size = getSettings().window
    f:SetSize(size.width, size.height)
    f:SetPoint("CENTER")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetFrameStrata("DIALOG")
    pcall(f.SetClampedToScreen, f, true)
    p.placed = true
  end
  if not p.title then
    local t = newText(f, "GameFontHighlight")
    t:SetPoint("TOP", 0, -5)
    p.title = t
  end
  buildTabs(f, p)
  if not p.header then
    local h = newText(f, "GameFontNormal")
    h:SetPoint("TOPLEFT", LEFT + 2, HEADER_TOP)
    p.header = h
  end
  if not p.info then
    local i = newText(f, "GameFontDisableSmall")
    -- Both anchors on the top edge, so the text is as wide as the window but not stretched down over the list.
    i:SetPoint("TOPLEFT", f, "TOPLEFT", LEFT + 2, INFO_TOP)
    i:SetPoint("TOPRIGHT", f, "TOPRIGHT", -RIGHT, INFO_TOP)
    i:SetJustifyH("LEFT")
    i:SetJustifyV("TOP")
    i:SetWordWrap(true)
    pcall(i.SetMaxLines, i, INFO_LINES) -- the list starts below two lines
    p.info = i
  end
  buildMenu(f, p) -- after the summary and the page line, so their font strings are made first
  if not p.scroll then p.scroll = newScroll(f) end
  if not p.content then
    local c = CreateFrame("Frame", nil, p.scroll)
    c:SetSize(listWidthFor(f), 1)
    p.scroll:SetScrollChild(c)
    p.content = c
  end
  if not p.grip then
    addResizeGrip(f)
    p.grip = true
  end

  frame, title, header, info, scroll, content, tabs = f, p.title, p.header, p.info, p.scroll, p.content, p.tabs
  menu, menuIsDropDown = p.menu, p.menuIsDropDown
  fillList()
  updateTabs()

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
      guard("loading item data", requestItems, currentVersion(currentSource()))
      guard("filling in the window", ns.Refresh)
    end)
    f:SetScript("OnHide", function(self)
      guard("closing the window", function()
        self:UnregisterAllEvents()
        -- A window closed mid-drag or mid-resize (Escape, or combat) must not stay stuck to the cursor, and keeps
        -- the size it had reached.
        self:StopMovingOrSizing()
        saveSize(self)
      end)
    end)
    -- Resizing reflows the rows: the source and TODO lines wrap to the new width. Only the layout changes: the
    -- names, links and statuses stay as the last refresh left them.
    f:SetScript("OnSizeChanged", function()
      Api.GuardOnce("resizing the window", function()
        if partial.done and frame:IsShown() and not Api.InCombat() then layoutRows(shownCount) end
      end)
    end)
    p.scripted = true
  end
  -- Last, so it runs once: nothing after it can fail and send the next /bis through the build again.
  table.insert(UISpecialFrames, NAME) -- Escape closes it
  p.done = true
end


function ns.Refresh()
  if not partial.done or Api.InCombat() then return end
  stale = false
  -- Cleared first, so a refresh that fails part way does not leave the last one's numbers.
  header:SetText("")
  -- The parts that need no game data first, so they show even if a game call below fails.
  fillList()
  local version = currentVersion(currentSource())
  local shown = currentRows(version, readSnapshot(version))
  for i, row in ipairs(shown) do
    rows[i].name:SetText(displayName(row.entry))
    rows[i].status:SetText(colored(row.status))
  end
  header:SetText(summaryText(shown))
end

local function toggleWindow()
  if not partial.done then buildFrame() end
  frame:SetShown(not frame:IsShown())
end

-- --- Minimap button ---------------------------------------------------------------------------------------

local minimapButton

local function placeButton()
  local radius = 80
  pcall(function()
    local w = Minimap:GetWidth()
    if type(w) == "number" and w > 0 then radius = w / 2 + 10 end
  end)
  local x, y = Core.MinimapOffset(getSettings().minimap.angle, radius)
  minimapButton:ClearAllPoints()
  minimapButton:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

-- While dragged, the button follows the cursor round the minimap's edge, and its angle is saved.
local function followCursor()
  local mx, my = Minimap:GetCenter()
  local cx, cy = Api.Cursor()
  local scale = Minimap:GetEffectiveScale()
  getSettings().minimap.angle = Core.AngleOf(cx / scale - mx, cy / scale - my)
  placeButton()
end

local function showButtonTooltip(self)
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  GameTooltip:AddLine("BiS Checklist", 1, 1, 1)
  if Api.InCombat() then
    GameTooltip:AddLine("Out of combat only.", 1, 0.5, 0.25)
  else
    local source = currentSource()
    local version = currentVersion(source)
    local shown = currentRows(version, readSnapshot(version))
    local text = ("Owned %d of %d (%s, %s)"):format(ownedCount(shown), #shown, source.name, version.name)
    local unchecked = 0
    for _, row in ipairs(shown) do
      if row.status == UNCHECKED then unchecked = unchecked + 1 end
    end
    if unchecked > 0 then text = text .. (", can't check %d"):format(unchecked) end
    GameTooltip:AddLine(text, 1, 0.82, 0)
    GameTooltip:AddLine("Click: open or close the list", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("Drag: move this button", 0.8, 0.8, 0.8)
  end
  GameTooltip:Show()
end

local function clickButton()
  if Api.InCombat() then
    Api.Print("out of combat only. Try again after combat.")
    return
  end
  toggleWindow()
end

-- A round button on the minimap's edge, like the game's own. Nothing to do on a client without a minimap.
local buttonFrame -- made once; it is the minimap button only once its setup has finished
local function buildMinimapButton()
  if minimapButton or not Minimap then return end
  buttonFrame = buttonFrame or CreateFrame("Button", BUTTON_NAME, Minimap)
  local b = buttonFrame
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  pcall(b.SetFrameLevel, b, 8)
  pcall(b.RegisterForClicks, b, "LeftButtonUp")
  b:RegisterForDrag("LeftButton")
  -- The look is optional: a texture the client refuses leaves the button working.
  pcall(function()
    local icon = b:CreateTexture(nil, "BACKGROUND")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 1)
    icon:SetTexture("Interface\\Icons\\Spell_Shadow_CurseOfAchimonde")
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  end)
  b:SetScript("OnClick", function() Api.Guard("opening the window", clickButton) end)
  b:SetScript("OnEnter", function(self)
    Api.GuardOnce("showing the minimap button tooltip", showButtonTooltip, self)
  end)
  b:SetScript("OnLeave", function() Api.GuardOnce("hiding the minimap button tooltip", hideTooltip) end)
  b:SetScript("OnDragStart", function(self)
    pcall(hideTooltip)
    self:SetScript("OnUpdate", function() Api.GuardOnce("moving the minimap button", followCursor) end)
  end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  -- Hidden mid-drag (/bis minimap hide): it stops following the cursor.
  b:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
  minimapButton = b
  placeButton()
end

-- Shows or hides the button as the settings say, making it first if need be.
local function applyMinimap()
  if getSettings().minimap.hide then
    if minimapButton then minimapButton:Hide() end
    return
  end
  buildMinimapButton()
  if minimapButton then minimapButton:Show() end
end

-- --- Slash commands ---------------------------------------------------------------------------------------

-- The source a command names, or the selected tab's when it names none. Nil, after saying so, for a name that
-- matches no source.
local function sourceFrom(text)
  if text == "" then return currentSource() end
  local source = Core.FindSource(sources, text)
  if not source then
    Api.Print(("no list called \"%s\". Lists: %s."):format(Api.Escape(text), Core.SourceKeys(sources)))
  end
  return source
end

local function printMissing(source)
  local version = currentVersion(source)
  -- Starts the load watcher too, so an ID the game turns down shows up in the next /bis missing or /bis check.
  requestItems(version)
  Api.Print(sourceInfo(source, version))
  local any = false
  for _, row in ipairs(currentRows(version, readSnapshot(version))) do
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
  if not any then Api.Print("you have every item on the " .. source.name .. " list.") end
end

-- /bis check: one line per entry with what the game says about its item ID, for checking a list in game.
local function printCheck(source)
  local version = currentVersion(source)
  requestItems(version)
  Api.Print(sourceInfo(source, version))
  for _, row in ipairs(currentRows(version, readSnapshot(version))) do
    local e = row.entry
    local id = e.itemID
    local said
    if type(id) ~= "number" then
      said = "no item ID in the list"
    elseif notInGame[id] then
      said = "item " .. id .. ": the game does not know this ID"
    else
      local name, _, _, failed = gameItem(id)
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
end

local USAGE = "commands: /bis (open or close the window), /bis missing [list], /bis check [list], "
  .. "/bis minimap [show||hide]. Lists: " .. Core.SourceKeys(sources) .. "."

local function minimapCommand(arg)
  local m = getSettings().minimap
  if arg == "show" then
    m.hide = false
  elseif arg == "hide" then
    m.hide = true
  elseif arg ~= "" then
    Api.Print(USAGE)
    return
  else
    m.hide = not m.hide
  end
  applyMinimap()
  if m.hide then
    Api.Print("minimap button hidden. /bis minimap shows it again.")
  elseif minimapButton then
    Api.Print("minimap button shown.")
  else
    Api.Print("this client has no minimap to put the button on.")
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
  local command, arg = msg:match("^(%S*)%s*(.-)$")
  typing = true
  if command == "missing" then
    Api.Guard("listing missing items", function()
      local source = sourceFrom(arg)
      if source then printMissing(source) end
    end)
  elseif command == "check" then
    Api.Guard("checking item IDs", function()
      local source = sourceFrom(arg)
      if source then printCheck(source) end
    end)
  elseif command == "minimap" then
    Api.Guard("showing or hiding the minimap button", minimapCommand, arg)
  elseif msg == "" then
    Api.Guard("opening the window", toggleWindow)
  else
    Api.Print(USAGE)
  end
  typing = false
end

-- One line per source whose chosen version lists the item: "Best in slot (Wowhead, Raid): Head".
Api.HookItemTooltips(function(tooltip, itemID)
  for _, source in ipairs(sources) do
    local version = currentVersion(source)
    local line = Core.TooltipLine(derived[version].index[itemID], source.name, version.name)
    if line then tooltip:AddLine(line, 0.58, 0.51, 0.79) end
  end
end)

-- The saved settings are there from ADDON_LOADED on: read them, then put the button on the minimap.
local loader = CreateFrame("Frame")
loader:SetScript("OnEvent", function(self, _, name)
  if name ~= addonName then return end
  self:UnregisterEvent("ADDON_LOADED")
  settings = nil
  Api.GuardOnce("reading your settings", getSettings)
  Api.GuardOnce("making the minimap button", applyMinimap)
end)
loader:RegisterEvent("ADDON_LOADED")

if ns.loaded then ns.loaded["UI.lua"] = true end -- last: see Boot.lua
