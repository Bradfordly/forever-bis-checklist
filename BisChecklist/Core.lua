-- Pure-Lua core: slots, ownership status and what is missing.
-- Uses no WoW globals, so it runs (and is tested) outside the game.
--
-- A snapshot describes what the player has:
--   { equipped = { [itemID] = count }, bags = { [itemID] = count }, bank = { [itemID] = count } }
-- WowApi.lua builds one in game; tests build them by hand. Snapshot counts never overlap:
-- a worn copy is in equipped only, not also in bags.

local _, ns = ...

local Core = {}

Core.EQUIPPED = "equipped"
Core.BAGS = "bags"
Core.BANK = "bank"
Core.MISSING = "missing"
Core.UNKNOWN = "unknown"

-- Paper-doll order. The main hand holds a two-handed staff, so there is no off-hand slot.
-- Which inventory slot an item is worn in does not matter: WowApi scans every equipped slot.
Core.SLOTS = {
  { key = "head",     label = "Head" },
  { key = "neck",     label = "Neck" },
  { key = "shoulder", label = "Shoulders" },
  { key = "back",     label = "Back" },
  { key = "chest",    label = "Chest" },
  { key = "wrist",    label = "Wrist" },
  { key = "hands",    label = "Hands" },
  { key = "waist",    label = "Waist" },
  { key = "legs",     label = "Legs" },
  { key = "feet",     label = "Feet" },
  { key = "finger1",  label = "Ring 1" },
  { key = "finger2",  label = "Ring 2" },
  { key = "trinket1", label = "Trinket 1" },
  { key = "trinket2", label = "Trinket 2" },
  { key = "mainhand", label = "Main hand" },
  { key = "ranged",   label = "Wand" },
}

local slotIndex = {}
for i, slot in ipairs(Core.SLOTS) do slotIndex[slot.key] = i end

local STATUS_TEXT = {
  [Core.EQUIPPED] = "Equipped",
  [Core.BAGS] = "In bags",
  [Core.BANK] = "In bank",
  [Core.MISSING] = "Missing",
  [Core.UNKNOWN] = "Unknown item",
}

function Core.GetSlot(key)
  local i = slotIndex[key]
  return i and Core.SLOTS[i] or nil
end

function Core.StatusText(status)
  return STATUS_TEXT[status]
end

function Core.IsOwned(status)
  return status == Core.EQUIPPED or status == Core.BAGS or status == Core.BANK
end

-- How many copies a snapshot map holds.
local function count(map, id)
  local n = map and map[id]
  return type(n) == "number" and n or 0
end

local PLACES = { Core.EQUIPPED, Core.BAGS, Core.BANK }

-- Hands out the player's copies of each item to rows one at a time, equipped copies first,
-- so two entries with the same item ID (one trinket for both trinket slots) need two copies.
local function newAllocator(snapshot)
  snapshot = snapshot or {}
  local pools = {}
  return function(entry)
    local id = entry.itemID
    if type(id) ~= "number" then return Core.UNKNOWN end
    local pool = pools[id]
    if not pool then
      pool = {
        [Core.EQUIPPED] = count(snapshot.equipped, id),
        [Core.BAGS] = count(snapshot.bags, id),
        [Core.BANK] = count(snapshot.bank, id),
      }
      pools[id] = pool
    end
    for _, place in ipairs(PLACES) do
      if pool[place] > 0 then
        pool[place] = pool[place] - 1
        return place
      end
    end
    return Core.MISSING
  end
end


local function sortedEntries(list)
  local copy = {}
  for i, entry in ipairs(list) do copy[i] = { entry = entry, pos = i } end
  table.sort(copy, function(a, b)
    local sa = slotIndex[a.entry.slot] or #Core.SLOTS + 1
    local sb = slotIndex[b.entry.slot] or #Core.SLOTS + 1
    if sa ~= sb then return sa < sb end
    return a.pos < b.pos
  end)
  return copy
end

-- One row per entry in slot order: { entry, slotLabel, status }.
function Core.Rows(list, snapshot)
  local rows = {}
  local allocate = newAllocator(snapshot)
  for i, item in ipairs(sortedEntries(list)) do
    local slot = Core.GetSlot(item.entry.slot)
    rows[i] = {
      entry = item.entry,
      slotLabel = slot and slot.label or tostring(item.entry.slot),
      status = allocate(item.entry),
    }
  end
  return rows
end

-- Known item IDs, each once.
function Core.ItemIDs(list)
  local seen, ids = {}, {}
  for _, entry in ipairs(list) do
    local id = entry.itemID
    if type(id) == "number" and not seen[id] then
      seen[id] = true
      ids[#ids + 1] = id
    end
  end
  return ids
end

-- itemID -> { name, slots = { slot keys in slot order } }
function Core.IndexByItemID(list)
  local index = {}
  for _, item in ipairs(sortedEntries(list)) do
    local entry = item.entry
    local id = entry.itemID
    if type(id) == "number" then
      index[id] = index[id] or { name = entry.name, slots = {} }
      local slots = index[id].slots
      slots[#slots + 1] = entry.slot
    end
  end
  return index
end

-- "Best in slot (Wowhead): Head": the line an item's tooltip gets for one list.
function Core.TooltipLine(indexed, sourceName)
  if type(sourceName) ~= "string" or sourceName == "" then error("TooltipLine needs a source name", 2) end
  if not indexed then return nil end
  local labels = {}
  for i, key in ipairs(indexed.slots) do
    local slot = Core.GetSlot(key)
    labels[i] = slot and slot.label or tostring(key)
  end
  return "Best in slot (" .. sourceName .. "): " .. table.concat(labels, ", ")
end

-- Slots that may share one item ID: a player can wear two copies of a ring or trinket.
local PAIR = { finger1 = "finger", finger2 = "finger", trinket1 = "trinket", trinket2 = "trinket" }

-- "|" starts an escape sequence in chat and in the window's text, so the data must not contain one.
local function hasBar(v)
  return type(v) == "string" and v:find("|", 1, true) ~= nil
end

-- Returns a list of problem strings; empty when the list is fine.
function Core.Validate(list)
  local problems = {}
  local firstSlotByID = {}
  local function add(i, msg) problems[#problems + 1] = "entry " .. i .. ": " .. msg end
  for i, entry in ipairs(list) do
    if type(entry) == "table" then
      for _, field in ipairs({ "name", "source", "todo" }) do
        if hasBar(entry[field]) then add(i, field .. " contains \"|\"") end
      end
    end
    if type(entry) ~= "table" then
      add(i, "not a table")
    elseif not Core.GetSlot(entry.slot) then
      add(i, "unknown slot " .. tostring(entry.slot))
    elseif type(entry.name) ~= "string" or entry.name == "" then
      add(i, "no name")
    elseif entry.itemID == nil then
      if type(entry.todo) ~= "string" then add(i, "no item ID and no TODO") end
    elseif type(entry.itemID) ~= "number" or entry.itemID <= 0 or entry.itemID % 1 ~= 0 then
      add(i, "item ID must be a positive whole number")
    elseif type(entry.source) ~= "string" and type(entry.todo) ~= "string" then
      add(i, "no source and no TODO")
    else
      local first = firstSlotByID[entry.itemID]
      if first == nil then
        firstSlotByID[entry.itemID] = entry.slot
      elseif first == entry.slot or not (PAIR[first] and PAIR[first] == PAIR[entry.slot]) then
        add(i, "duplicate item ID " .. entry.itemID .. " (also in " .. first .. ")")
      end
    end
  end
  return problems
end

-- --- Sources ------------------------------------------------------------------------------------------------
-- A source is one site's list, shown on its own tab:
--   { key = "wowhead", name = "Wowhead", list = { entries }, page = "Raid BiS", url = "https://...",
--     retrieved = "2026-12-14", note = optional }
-- url may be left out only when the page could not be recorded, and then the note says so.
-- key is what /bis missing <source> takes and what the saved tab remembers: lower-case letters and digits.

-- Lower case, letters and digits only: "Icy Veins" and "icy-veins" both read "icyveins".
local function plain(text)
  return (tostring(text):lower():gsub("[^%w]", ""))
end

-- The source a player named, by key or name, in any case and spacing, or by the start of one ("icy"). Nil when
-- nothing matches, or when a start matches more than one source.
function Core.FindSource(sources, text)
  local wanted = plain(text or "")
  if wanted == "" then return nil end
  for _, source in ipairs(sources) do
    if plain(source.key) == wanted or plain(source.name) == wanted then return source end
  end
  local found
  for _, source in ipairs(sources) do
    if plain(source.key):sub(1, #wanted) == wanted or plain(source.name):sub(1, #wanted) == wanted then
      if found then return nil end
      found = source
    end
  end
  return found
end

-- The keys of all sources, in tab order, joined for a chat line.
function Core.SourceKeys(sources)
  local keys = {}
  for i, source in ipairs(sources) do keys[i] = source.key end
  return table.concat(keys, ", ")
end

local function nonEmpty(v) return type(v) == "string" and v ~= "" end

-- Returns a list of problem strings for the sources and every list in them; empty when all is fine.
function Core.ValidateSources(sources)
  local problems = {}
  local function add(where, msg) problems[#problems + 1] = where .. ": " .. msg end
  if type(sources) ~= "table" or #sources == 0 then
    add("sources", "none")
    return problems
  end
  local keys = {}
  for i, source in ipairs(sources) do
    local where = "source " .. i
    if type(source) ~= "table" then
      add(where, "not a table")
    else
      if type(source.key) ~= "string" or not source.key:match("^[a-z0-9]+$") then
        add(where, "key must be lower-case letters and digits")
      elseif keys[source.key] then
        add(where, "duplicate key " .. source.key)
      else
        keys[source.key] = true
        where = "source " .. source.key
      end
      if not nonEmpty(source.name) then add(where, "no name") end
      for _, field in ipairs({ "name", "page", "note", "url" }) do
        if hasBar(source[field]) then add(where, field .. " contains \"|\"") end
      end
      if not nonEmpty(source.page) then add(where, "no page name") end
      if source.url == nil then
        -- Only a list whose page could not be recorded goes without one, and its note must say why.
        if not nonEmpty(source.note) then add(where, "no url, and no note saying why") end
      elseif type(source.url) ~= "string" or not source.url:match("^https://[%w%.%-]+/%S*$") then
        add(where, "url must be an https:// address")
      end
      if type(source.retrieved) ~= "string" or not source.retrieved:match("^%d%d%d%d%-%d%d%-%d%d$") then
        add(where, "retrieved must be a date, YYYY-MM-DD")
      end
      if type(source.list) ~= "table" or #source.list == 0 then
        add(where, "no list")
      else
        for _, problem in ipairs(Core.Validate(source.list)) do add(where, problem) end
      end
    end
  end
  return problems
end

-- --- Saved settings -----------------------------------------------------------------------------------------

Core.DEFAULT_MINIMAP_ANGLE = 225 -- degrees, counter-clockwise from the right: the bottom left of the minimap

-- The window's size in pixels: the default, and the smallest and largest it can be dragged to.
Core.WINDOW = { width = 720, height = 560, minWidth = 560, minHeight = 320, maxWidth = 1400, maxHeight = 1200 }

local function finite(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

-- A width and height kept within Core.WINDOW's bounds; the default for any that is not a number.
function Core.WindowSize(width, height)
  local w = Core.WINDOW
  width = finite(width) and math.min(math.max(width, w.minWidth), w.maxWidth) or w.width
  height = finite(height) and math.min(math.max(height, w.minHeight), w.maxHeight) or w.height
  return width, height
end

-- Makes what the game saved (anything, or nil on a first login) usable, in place where it is a table so the game
-- saves the same table: source is a known source key (the first source's otherwise), minimap.hide is true or
-- false, minimap.angle a number of degrees in [0, 360), and window.width and window.height the window's size.
function Core.Settings(saved, sources)
  local s = type(saved) == "table" and saved or {}
  local known = false
  for _, source in ipairs(sources) do
    if source.key == s.source then known = true end
  end
  if not known then s.source = sources[1] and sources[1].key or nil end
  if type(s.minimap) ~= "table" then s.minimap = {} end
  local m = s.minimap
  m.hide = m.hide == true
  m.angle = (finite(m.angle) and m.angle or Core.DEFAULT_MINIMAP_ANGLE) % 360
  if type(s.window) ~= "table" then s.window = {} end
  s.window.width, s.window.height = Core.WindowSize(s.window.width, s.window.height)
  return s
end

-- --- Window layout ------------------------------------------------------------------------------------------

-- Stacks rows of the given heights one under the other, gap pixels apart: returns each row's top as a distance
-- from the top of the list, and the list's total height.
function Core.StackRows(heights, gap)
  local tops, y = {}, 0
  for i, h in ipairs(heights) do
    if i > 1 then y = y + gap end
    tops[i] = y
    y = y + h
  end
  return tops, y
end

-- --- Minimap button position -------------------------------------------------------------------------------

-- The angle in degrees, in [0, 360), of the point (dx, dy) from the minimap's centre: 0 to the right, 90 above.
function Core.AngleOf(dx, dy)
  if dx == 0 and dy == 0 then return Core.DEFAULT_MINIMAP_ANGLE end
  return math.deg(math.atan2(dy, dx)) % 360
end

-- The button's offset from the minimap's centre for an angle and a distance.
function Core.MinimapOffset(angle, radius)
  local a = math.rad(angle)
  return math.cos(a) * radius, math.sin(a) * radius
end

if type(ns) == "table" then
  ns.Core = Core
  if ns.loaded then ns.loaded["Core.lua"] = true end -- last: see Boot.lua
end
return Core
