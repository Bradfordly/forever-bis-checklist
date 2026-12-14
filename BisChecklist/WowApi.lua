-- Thin adapters around the WoW API. Everything game-specific the add-on calls goes through here,
-- so the core stays plain Lua. What github.com/zmarotrix/ForeverAPI (2026-12-13) confirms:
--   C_Item.GetItemCount  exists in game and returns a number. Its arguments (includeBank) come from
--                        Blizzard's docs. Unverified in game: that includeBank counts the bank, and
--                        whether worn copies are counted (assumed yes, see Snapshot).
--   GetInventoryItemID   exists in game and takes (unit, slot); return values unverified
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

-- Builds the snapshot Core reads: copies worn, and copies in bags and in the bank, with no overlap.
function Api.Snapshot(itemIDs)
  local snap = { equipped = {}, bags = {}, bank = {} }
  for _, slot in ipairs(Core.SLOTS) do
    local id = GetInventoryItemID("player", slot.invSlot)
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
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
    -- A failure here must never break the game's own tooltip: report it and carry on.
    local ok, err = pcall(onItem, tooltip, data)
    if not ok and geterrorhandler then geterrorhandler()(err) end
  end)
  return true
end

function Api.Print(msg)
  print("|cff9482c9BiS Checklist|r: " .. msg)
end

ns.Api = Api
return Api
