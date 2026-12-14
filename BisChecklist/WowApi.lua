-- Thin adapters around the WoW API. Everything game-specific the add-on calls goes through here,
-- so the core stays plain Lua. What github.com/zmarotrix/ForeverAPI (2026-12-13) confirms:
--   C_Item.GetItemCount  exists in game and returns a number. Its arguments (includeBank) come from
--                        Blizzard's docs. Unverified in game: that includeBank counts the bank, and
--                        whether worn copies are counted (assumed yes, see Snapshot).
--   GetInventoryItemID   exists in game and takes (unit, slot); return values unverified
--   debugstack           in ForeverAPI's probe dump as a game global (status "undocumented"): it exists,
--                        but its output is unverified. Used only for error reports, and guarded
--   InCombatLockdown     exists in game; return values unverified
--   issecretvalue        verified in game
--   TooltipDataProcessor not listed; only its file (TooltipDataHandler.lua) is, so it is guarded
--   C_Item.GetItemNameByID, GetItemQualityByID, IsItemDataCachedByID, RequestLoadItemDataByID
--                        exist in game; the first three return what Blizzard's docs say
--   ITEM_DATA_LOAD_RESULT, GET_ITEM_INFO_RECEIVED  exist in game (RegisterEvent accepts them)
--   C_XMLUtil.GetTemplateInfo  exists in game; return values unverified, so it is called through pcall
--   scriptErrors         CVar, 0 by default: Lua errors are hidden from the player, hence Api.Guard

local _, ns = ...
ns = type(ns) == "table" and ns or {}

local Api = {}

function Api.InCombat()
  return InCombatLockdown ~= nil and InCombatLockdown() and true or false
end

-- Equipped inventory slots are numbered 1 to 19 (head to tabard; unverified in game). Every one is scanned
-- for worn copies, so an item counts as worn whichever slot it is in.
local FIRST_EQUIPPED_SLOT, LAST_EQUIPPED_SLOT = 1, 19

-- Builds the snapshot Core reads: copies worn, and copies in bags and in the bank, with no overlap.
function Api.Snapshot(itemIDs)
  local snap = { equipped = {}, bags = {}, bank = {} }
  for invSlot = FIRST_EQUIPPED_SLOT, LAST_EQUIPPED_SLOT do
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
  -- Adds the stack to an error, using the game's debugstack when it has one. Guarded, because a failure
  -- inside an xpcall message handler would replace the original error.
  local function withStack(err)
    local ok, stack = pcall(function()
      if debugstack then return debugstack(2) end
      return debug and debug.traceback and debug.traceback("", 2)
    end)
    return tostring(err) .. "\n" .. (ok and type(stack) == "string" and stack or "")
  end
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
    -- A failure here must never break the game's own tooltip: report it with its stack and carry on.
    -- The report is guarded too. If there is no error handler, or it throws, the error is printed instead.
    local ok, err = xpcall(function() return onItem(tooltip, data) end, withStack)
    if ok then return end
    local reported = pcall(function()
      local handler = geterrorhandler and geterrorhandler()
      if not handler then error("no error handler") end
      handler(err)
    end)
    if not reported then pcall(Api.Print, "tooltip error: " .. err) end
  end)
  return true
end

function Api.Print(msg)
  print("|cff9482c9BiS Checklist|r: " .. msg)
end

-- Item data from the client. C_Item.GetItemNameByID, GetItemQualityByID, IsItemDataCachedByID and
-- RequestLoadItemDataByID are verified in game by ForeverAPI. An item the client has not loaded yet has no name:
-- the add-on asks for it and redraws on ITEM_DATA_LOAD_RESULT, whose second value is false for an ID the server
-- does not know.

-- The client's name and quality for an item, or nil when it has not loaded the item yet.
function Api.ItemName(id)
  if not (C_Item and C_Item.GetItemNameByID) then return nil end
  local name = C_Item.GetItemNameByID(id)
  if type(name) ~= "string" or name == "" then return nil end
  local quality = C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
  return name, type(quality) == "number" and quality or nil
end

-- Asks the client to load an item it has not loaded yet. Returns true when it asked.
function Api.RequestItem(id)
  if not (C_Item and C_Item.RequestLoadItemDataByID) then return false end
  if C_Item.IsItemDataCachedByID and C_Item.IsItemDataCachedByID(id) then return false end
  C_Item.RequestLoadItemDataByID(id)
  return true
end

-- Whether the client has an XML template. True when it cannot tell (no C_XMLUtil), so the add-on then tries it.
function Api.HasTemplate(name)
  if not (C_XMLUtil and C_XMLUtil.GetTemplateInfo) then return true end
  local ok, info = pcall(C_XMLUtil.GetTemplateInfo, name)
  return ok and info ~= nil
end

-- Runs fn(...) and returns true, or prints the error and returns false. The game hides Lua errors unless the
-- scriptErrors setting is on (it is off by default), so a failure would otherwise leave an empty window and no
-- clue. The error still goes to the game's error handler, for BugSack and the like. Each message is printed once
-- a session, so an error on every bag update does not flood the chat.
local reported = {}
function Api.Guard(what, fn, ...)
  local args, n = { ... }, select("#", ...)
  local ok, err = pcall(function() return fn(unpack(args, 1, n)) end)
  if ok then return true end
  local msg = "error while " .. what .. ": " .. tostring(err)
  if not reported[msg] then
    reported[msg] = true
    pcall(Api.Print, msg)
  end
  pcall(function()
    local handler = geterrorhandler and geterrorhandler()
    if handler then handler(err) end
  end)
  return false
end

ns.Api = Api
return Api
