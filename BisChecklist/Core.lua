-- Pure-Lua core: slots, ownership status and what is missing.
-- Uses no WoW globals, so it runs (and is tested) outside the game.
--
-- A snapshot describes what the player has:
--   { equipped = { [itemID] = true }, bags = { [itemID] = count }, bank = { [itemID] = count } }
-- WowApi.lua builds one in game; tests build them by hand.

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
  { key = "ranged",   label = "Wand",      invSlot = 18 },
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

local function count(map, id)
  local n = map and map[id]
  return type(n) == "number" and n or 0
end

function Core.Status(entry, snapshot)
  local id = entry.itemID
  if type(id) ~= "number" then return Core.UNKNOWN end
  snapshot = snapshot or {}
  if snapshot.equipped and snapshot.equipped[id] then return Core.EQUIPPED end
  if count(snapshot.bags, id) > 0 then return Core.BAGS end
  if count(snapshot.bank, id) > 0 then return Core.BANK end
  return Core.MISSING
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
  for i, item in ipairs(sortedEntries(list)) do
    local slot = Core.GetSlot(item.entry.slot)
    rows[i] = {
      entry = item.entry,
      slotLabel = slot and slot.label or tostring(item.entry.slot),
      status = Core.Status(item.entry, snapshot),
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

-- Returns a list of problem strings; empty when the list is fine.
function Core.Validate(list)
  local problems = {}
  local function add(i, msg) problems[#problems + 1] = "entry " .. i .. ": " .. msg end
  for i, entry in ipairs(list) do
    if not Core.GetSlot(entry.slot) then
      add(i, "unknown slot " .. tostring(entry.slot))
    elseif type(entry.name) ~= "string" or entry.name == "" then
      add(i, "no name")
    elseif entry.itemID == nil then
      if type(entry.todo) ~= "string" then add(i, "no item ID and no TODO") end
    elseif type(entry.itemID) ~= "number" then
      add(i, "item ID must be a number")
    elseif type(entry.source) ~= "string" and type(entry.todo) ~= "string" then
      add(i, "no source and no TODO")
    end
  end
  return problems
end

if type(ns) == "table" then ns.Core = Core end
return Core
