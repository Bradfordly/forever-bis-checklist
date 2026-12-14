-- Pure-Lua core: slots, ownership status and what is missing.
-- Uses no WoW globals, so it runs (and is tested) outside the game.
--
-- A snapshot describes what the player has:
--   { equipped = { [itemID] = count }, bags = { [itemID] = count }, bank = { [itemID] = count } }
-- (true in equipped counts as one copy.)
-- WowApi.lua builds one in game; tests build them by hand. Snapshot counts never overlap:
-- a worn copy is in equipped only, not also in bags.

local _, ns = ...

local Core = {}

Core.EQUIPPED = "equipped"
Core.BAGS = "bags"
Core.BANK = "bank"
Core.MISSING = "missing"
Core.UNKNOWN = "unknown"

-- Paper-doll order. invSlot is the inventory slot number GetInventoryItemID takes.
Core.SLOTS = {
  { key = "head",     label = "Head",      invSlot = 1 },
  { key = "neck",     label = "Neck",      invSlot = 2 },
  { key = "shoulder", label = "Shoulders", invSlot = 3 },
  { key = "back",     label = "Back",      invSlot = 15 },
  { key = "chest",    label = "Chest",     invSlot = 5 },
  { key = "wrist",    label = "Wrist",     invSlot = 9 },
  { key = "hands",    label = "Hands",     invSlot = 10 },
  { key = "waist",    label = "Waist",     invSlot = 6 },
  { key = "legs",     label = "Legs",      invSlot = 7 },
  { key = "feet",     label = "Feet",      invSlot = 8 },
  { key = "finger1",  label = "Ring 1",    invSlot = 11 },
  { key = "finger2",  label = "Ring 2",    invSlot = 12 },
  { key = "trinket1", label = "Trinket 1", invSlot = 13 },
  { key = "trinket2", label = "Trinket 2", invSlot = 14 },
  { key = "mainhand", label = "Main hand", invSlot = 16 }, -- a two-handed staff: no off-hand slot
  { key = "ranged",   label = "Wand",      invSlot = 18 }, -- slot 18 unverified in game; the worn scan covers 1-19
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

-- How many copies a snapshot map holds: a count, or true for one (an older equipped set).
local function count(map, id)
  local n = map and map[id]
  if n == true then return 1 end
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

-- Status of one entry on its own. Core.Rows is the one to use for a whole list,
-- because it shares copies between entries with the same item ID.
function Core.Status(entry, snapshot)
  return newAllocator(snapshot)(entry)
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

-- Rows the player does not own: missing items and entries whose item is unknown.
function Core.Missing(list, snapshot)
  local out = {}
  for _, row in ipairs(Core.Rows(list, snapshot)) do
    if not Core.IsOwned(row.status) then out[#out + 1] = row end
  end
  return out
end

function Core.Summary(list, snapshot)
  local sum = { total = 0, owned = 0, missing = 0, unknown = 0 }
  for _, row in ipairs(Core.Rows(list, snapshot)) do
    sum.total = sum.total + 1
    if Core.IsOwned(row.status) then
      sum.owned = sum.owned + 1
    elseif row.status == Core.UNKNOWN then
      sum.unknown = sum.unknown + 1
    else
      sum.missing = sum.missing + 1
    end
  end
  return sum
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

function Core.TooltipLine(indexed)
  if not indexed then return nil end
  local labels = {}
  for i, key in ipairs(indexed.slots) do
    local slot = Core.GetSlot(key)
    labels[i] = slot and slot.label or tostring(key)
  end
  return "Best in slot: " .. table.concat(labels, ", ")
end

-- Slots that may share one item ID: a player can wear two copies of a ring or trinket.
local PAIR = { finger1 = "finger", finger2 = "finger", trinket1 = "trinket", trinket2 = "trinket" }

-- Returns a list of problem strings; empty when the list is fine.
function Core.Validate(list)
  local problems = {}
  local firstSlotByID = {}
  local function add(i, msg) problems[#problems + 1] = "entry " .. i .. ": " .. msg end
  for i, entry in ipairs(list) do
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

if type(ns) == "table" then ns.Core = Core end
return Core
