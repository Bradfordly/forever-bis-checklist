-- Thin adapters around the WoW API. Everything game-specific the add-on calls goes through here,
-- so the core stays plain Lua. What github.com/zmarotrix/ForeverAPI (2026-12-13) confirms:
--   C_Item.GetItemCount  exists in game and returns a number. Its arguments (includeBank) come from
--                        Blizzard's docs. Unverified in game: that includeBank counts the bank, and
--                        whether worn copies are counted (assumed yes, see Snapshot).
--   GetInventoryItemID   exists in game and takes (unit, slot); return values unverified
--   debugstack           exists in game, undocumented; used only for error reports, and guarded
--   InCombatLockdown     exists in game; return values unverified
--   issecretvalue        verified in game
--   TooltipDataProcessor not listed; only its file (TooltipDataHandler.lua) is, so it is guarded

local _, ns = ...
ns = type(ns) == "table" and ns or {}
local Core = ns.Core

local Api = {}

function Api.InCombat()
  return InCombatLockdown ~= nil and InCombatLockdown() and true or false
end

-- Equipped inventory slots are numbered 1 to 19 (head to tabard). Every one is scanned for worn copies,
-- so an item counts as worn whichever slot it is in; Core.SLOTS[].invSlot only labels the list.
local FIRST_EQUIPPED_SLOT, LAST_EQUIPPED_SLOT = 1, 19

local function equippedSlots()
  local slots, seen = {}, {}
  for slot = FIRST_EQUIPPED_SLOT, LAST_EQUIPPED_SLOT do
    slots[#slots + 1] = slot
    seen[slot] = true
  end
  for _, slot in ipairs(Core.SLOTS) do
    if not seen[slot.invSlot] then
      slots[#slots + 1] = slot.invSlot
      seen[slot.invSlot] = true
    end
  end
  return slots
end

-- Builds the snapshot Core reads: copies worn, and copies in bags and in the bank, with no overlap.
function Api.Snapshot(itemIDs)
  local snap = { equipped = {}, bags = {}, bank = {} }
  for _, invSlot in ipairs(equippedSlots()) do
    local id = GetInventoryItemID("player", invSlot)
    if id then snap.equipped[id] = (snap.equipped[id] or 0) + 1 end
  end
  for _, id in ipairs(itemIDs) do
    -- Unverified in game: GetItemCount is assumed to include worn copies, as on modern clients,
    -- so they are taken off the bag count. Both counts include them, so the bank is the difference.
    local carried = C_Item.GetItemCount(id, false) or 0
    local withBank = C_Item.GetItemCount(id, true) or 0
    snap.bags[id] = math.max(carried - (snap.equipped[id] or 0), 0)
    snap.bank[id] = math.max(withBank - carried, 0)
  end
  return snap
end

-- Calls fn(tooltip, itemID) for each item tooltip shown out of combat.
-- Returns false when the client has no TooltipDataProcessor, and the add-on runs without tooltip lines.
function Api.HookItemTooltips(fn)
  if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
      and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item) then
    return false
  end
  local function onItem(tooltip, data)
    if Api.InCombat() then return end
    if issecretvalue and issecretvalue(data) then return end
    if type(data) ~= "table" then return end
    local id = data.id
    if issecretvalue and issecretvalue(id) then return end
    if type(id) ~= "number" then return end
    fn(tooltip, id)
  end
  -- Adds the stack to an error, using the game's debugstack when it has one.
  local function withStack(err)
    local stack = (debugstack and debugstack(2))
      or (debug and debug.traceback and debug.traceback("", 2)) or ""
    return tostring(err) .. "\n" .. stack
  end
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
    -- A failure here must never break the game's own tooltip: report it with its stack and carry on.
    -- The report itself is guarded too, so a failing error handler cannot throw into the tooltip.
    local ok, err = xpcall(function() return onItem(tooltip, data) end, withStack)
    if not ok then
      pcall(function()
        local handler = geterrorhandler and geterrorhandler()
        if handler then handler(err) end
      end)
    end
  end)
  return true
end

function Api.Print(msg)
  print("|cff9482c9BiS Checklist|r: " .. msg)
end

ns.Api = Api
return Api
