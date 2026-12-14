-- Thin adapters around the WoW API. Everything game-specific the add-on calls goes through here,
-- so the core stays plain Lua. Checked against github.com/zmarotrix/ForeverAPI (2026-12-13):
--   C_Item.GetItemCount  verified in game (signature with includeBank from Blizzard's docs)
--   GetInventoryItemID   present in game, undocumented by Blizzard; takes (unit, slot)
--   InCombatLockdown     present in game, undocumented by Blizzard
--   issecretvalue        verified in game
--   TooltipDataProcessor not listed; only its file (TooltipDataHandler.lua) is, so it is guarded

local _, ns = ...
ns = type(ns) == "table" and ns or {}
local Core = ns.Core

local Api = {}

function Api.InCombat()
  return InCombatLockdown ~= nil and InCombatLockdown() and true or false
end

-- Builds the snapshot Core reads: copies worn, and counts in bags and in the bank.
function Api.Snapshot(itemIDs)
  local snap = { equipped = {}, bags = {}, bank = {} }
  for _, slot in ipairs(Core.SLOTS) do
    local id = GetInventoryItemID("player", slot.invSlot)
    if id then snap.equipped[id] = (snap.equipped[id] or 0) + 1 end
  end
  for _, id in ipairs(itemIDs) do
    local inBags = C_Item.GetItemCount(id, false) or 0
    local withBank = C_Item.GetItemCount(id, true) or 0
    snap.bags[id] = inBags
    -- Never negative, even if the two counts disagree.
    snap.bank[id] = math.max(withBank - inBags, 0)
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
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
    if Api.InCombat() or type(data) ~= "table" then return end
    local id = data.id
    if issecretvalue and issecretvalue(id) then return end
    if type(id) ~= "number" then return end
    -- A failure here must never break the game's own tooltip.
    pcall(fn, tooltip, id)
  end)
  return true
end

function Api.Print(msg)
  print("|cff9482c9BiS Checklist|r: " .. msg)
end

ns.Api = Api
return Api
