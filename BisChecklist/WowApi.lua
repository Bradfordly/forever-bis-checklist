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
--   C_Item.GetItemNameByID, GetItemQualityByID, IsItemDataCachedByID
--                        exist in game; ForeverAPI's probe saw them return a string, a number and a boolean
--                        for an item. What they return for an item not loaded yet is Blizzard's docs only.
--   C_Item.RequestLoadItemDataByID  exists in game; what it does is Blizzard's docs only
--   ITEM_DATA_LOAD_RESULT, GET_ITEM_INFO_RECEIVED  exist in game (RegisterEvent accepts them, and the probe saw
--                        them fire with a number and a boolean). That the boolean is false for an ID the server
--                        does not know is Blizzard's docs only.
--   C_Timer.After        exists in game
--   C_Item.GetItemIconByID  verified in game by ForeverAPI's probe (returns a file ID). The GetItemIcon and
--                        GetItemInfoInstant globals are missing on Forever (C_Item.GetItemInfoInstant is in game);
--                        they stay as fallbacks for other clients only
--   ChatFrameUtil.InsertLink  in game; ChatEdit_InsertLink is the deprecated shim for it, kept as a fallback
--   C_Item.GetItemInfo  verified in game by ForeverAPI's probe. The GetItemInfo global is missing on Forever; it
--                        stays as a fallback for other clients only
--   DressUpItemLink      exists in game (ForeverAPI, undocumented); that it returns false for an item it can't
--                        show (a neck, a ring, a trinket) is Blizzard's code only
--   IsShiftKeyDown, IsControlKeyDown, GetCursorPosition  verified in game by ForeverAPI's probe
--   GameTooltip:SetItemByID / SetHyperlink  unverified in game: Blizzard's docs and modern clients only. Each is
--                        checked or guarded
--   (ForeverAPI: github.com/zmarotrix/ForeverAPI, MIT, docs/api.json, read 2026-12-14)
--   scriptErrors         CVar, 0 by default: Lua errors are hidden from the player, hence Api.Report

local _, ns = ...
ns = type(ns) == "table" and ns or {}

local Api = {}

function Api.InCombat()
  return InCombatLockdown ~= nil and InCombatLockdown() and true or false
end

function Api.Print(msg)
  print("|cff9482c9BiS Checklist|r: " .. msg)
end

-- Text from the game or from an error, made safe to print: "|" starts an escape sequence in chat and font strings.
function Api.Escape(text)
  return (tostring(text):gsub("|", "||"))
end

-- --- Errors -----------------------------------------------------------------------------------------------
-- The game hides Lua errors unless the scriptErrors setting is on, and it is off by default. So every error the
-- add-on catches is printed in chat as well as handed to the game's error handler (where BugSack and the like
-- pick it up, with its stack).

-- Adds the stack to an error, using the game's debugstack when it has one. Guarded, because a failure
-- inside an xpcall message handler would replace the original error.
function Api.WithStack(err)
  local ok, stack = pcall(function()
    if debugstack then return debugstack(2) end
    return debug and debug.traceback and debug.traceback("", 2)
  end)
  return tostring(err) .. "\n" .. (ok and type(stack) == "string" and stack or "")
end

-- Messages printed by automatic work (refreshes, tooltips), so one that fails on every bag update is printed once.
-- Capped, so a stream of different messages cannot grow it for ever: past the cap, automatic errors go to the
-- error handler only.
local MAX_REPORTED = 20
local reported, reportedCount = {}, 0

-- Reports an error: in chat (only its first line, without the stack) and to the error handler. With once, a
-- message already printed is not printed again.
function Api.Report(what, err, once)
  local text = tostring(err)
  local msg = "error while " .. what .. ": " .. Api.Escape(text:match("^[^\n]*"))
  local show = true
  if once then
    if reported[msg] or reportedCount >= MAX_REPORTED then
      show = false
    else
      reported[msg] = true
      reportedCount = reportedCount + 1
      if reportedCount == MAX_REPORTED then msg = msg .. " (further errors go to the error handler only)" end
    end
  end
  if show then pcall(Api.Print, msg) end
  -- What failed goes with it (for a count, the item ID), since the stack alone does not say.
  pcall(function()
    local handler = geterrorhandler and geterrorhandler()
    if handler then handler("BiS Checklist: error while " .. what .. ": " .. text) end
  end)
end

local function run(what, once, fn, ...)
  local args, n = { ... }, select("#", ...)
  local ok, err = xpcall(function() return fn(unpack(args, 1, n)) end, Api.WithStack)
  if ok then return true end
  Api.Report(what, err, once)
  return false
end

-- Runs fn(...) and returns true, or reports the error and returns false. For what the player asked for (a slash
-- command, a click): its own failure is printed every time. Guarded work under it that uses GuardOnce still prints
-- each error once.
function Api.Guard(what, fn, ...)
  return run(what, false, fn, ...)
end

-- The same for automatic work (events, refreshes, tooltips): a message already printed is not printed again.
function Api.GuardOnce(what, fn, ...)
  return run(what, true, fn, ...)
end

-- --- Inventory --------------------------------------------------------------------------------------------

-- Equipped inventory slots are numbered 1 to 19 (head to tabard; unverified in game). Every one is scanned
-- for worn copies, so an item counts as worn whichever slot it is in.
local FIRST_EQUIPPED_SLOT, LAST_EQUIPPED_SLOT = 1, 19

-- Builds the snapshot Core reads: copies worn, and copies in bags and in the bank, with no overlap.
-- An item whose count the game cannot give (GetItemCount raised an error for it) is left out of bags and bank
-- and listed in snap.failed[id] with the error and its stack, so one bad ID does not stop the others from being
-- counted.
function Api.Snapshot(itemIDs)
  local snap = { equipped = {}, bags = {}, bank = {}, failed = {} }
  for invSlot = FIRST_EQUIPPED_SLOT, LAST_EQUIPPED_SLOT do
    local id = GetInventoryItemID("player", invSlot)
    if id then snap.equipped[id] = (snap.equipped[id] or 0) + 1 end
  end
  for _, id in ipairs(itemIDs) do
    -- Unverified in game: GetItemCount is assumed to include worn copies, as on modern clients,
    -- so they are taken off the bag count. Both counts include them, so the bank is the difference.
    local ok, err = xpcall(function()
      local carried = C_Item.GetItemCount(id, false) or 0
      local withBank = C_Item.GetItemCount(id, true) or 0
      snap.bags[id] = math.max(carried - (snap.equipped[id] or 0), 0)
      snap.bank[id] = math.max(withBank - carried, 0)
    end, Api.WithStack)
    if not ok then
      snap.bags[id], snap.bank[id] = nil, nil
      snap.failed[id] = err
    end
  end
  return snap
end

-- --- Tooltips ---------------------------------------------------------------------------------------------

-- Calls fn(tooltip, itemID) for each item tooltip shown out of combat.
-- Returns false when the client has no TooltipDataProcessor, and the add-on runs without tooltip lines.
function Api.HookItemTooltips(fn)
  if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
      and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item) then
    return false
  end
  local function onItem(tooltip, data)
    if Api.InCombat() then return end
    -- A forbidden tooltip (one the game protects) must not be touched.
    if type(tooltip) == "table" and tooltip.IsForbidden and tooltip:IsForbidden() then return end
    if issecretvalue and issecretvalue(data) then return end
    if type(data) ~= "table" then return end
    local id = data.id
    if issecretvalue and issecretvalue(id) then return end
    if type(id) ~= "number" then return end
    fn(tooltip, id)
  end
  -- A failure here must never break the game's own tooltip: it is reported, once, and the tooltip carries on.
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
    Api.GuardOnce("showing an item tooltip", onItem, tooltip, data)
  end)
  return true
end

-- --- Item data --------------------------------------------------------------------------------------------
-- An item the client has not loaded yet has no name: the add-on asks for it and redraws on ITEM_DATA_LOAD_RESULT.

-- The client's name and quality for an item, or nil when it has not loaded the item yet.
function Api.ItemName(id)
  if not (C_Item and C_Item.GetItemNameByID) then return nil end
  local name = C_Item.GetItemNameByID(id)
  if issecretvalue and issecretvalue(name) then return nil end
  if type(name) ~= "string" or name == "" then return nil end
  local quality = C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
  if issecretvalue and issecretvalue(quality) then quality = nil end
  return name, type(quality) == "number" and quality or nil
end

-- The item's link ("|cff...|Hitem:...|h[Name]|h|r", in its quality colour), or nil when the client has not loaded the
-- item. From GetItemInfo's second value: C_Item.GetItemInfo where the client has it, else the old global. (The
-- client's C_Item.GetItemLink takes an item location, a bag or equipment slot, not an item ID.)
function Api.ItemLink(id)
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not getInfo then return nil end
  local _, link = getInfo(id)
  if issecretvalue and issecretvalue(link) then return nil end
  if type(link) ~= "string" or not link:find("|H", 1, true) then return nil end
  return link
end

-- The item's icon (a file ID or a texture path), or nil. It needs only the item ID, not the item loaded:
-- C_Item.GetItemIconByID (verified on Forever), else, on other clients, the old GetItemIcon, else the fifth value of
-- GetItemInfoInstant.
function Api.ItemIcon(id)
  local icon
  if C_Item and C_Item.GetItemIconByID then
    icon = C_Item.GetItemIconByID(id)
  elseif GetItemIcon then
    icon = GetItemIcon(id)
  else
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if instant then icon = select(5, instant(id)) end
  end
  if issecretvalue and issecretvalue(icon) then return nil end
  if type(icon) == "number" or (type(icon) == "string" and icon ~= "") then return icon end
  return nil
end

-- Fills a tooltip with the game's own tooltip for an item: by ID, or from its link on a client without
-- SetItemByID. Returns false when neither is possible.
function Api.SetTooltipItem(tooltip, id, link)
  if tooltip.SetItemByID then
    tooltip:SetItemByID(id)
    return true
  end
  if link and tooltip.SetHyperlink then
    tooltip:SetHyperlink(link)
    return true
  end
  return false
end

-- What InsertChatLink returns second when the client has no way to put a link in chat.
Api.NO_API = "no api"

-- Puts a link in the chat line being typed, with ChatFrameUtil.InsertLink, or the older ChatEdit_InsertLink (a
-- deprecated shim for it) when the client lacks that. Returns true, or false and Api.NO_API when the client has
-- neither, or false alone when there is no chat line open to take it.
function Api.InsertChatLink(link)
  local insert = ChatFrameUtil and ChatFrameUtil.InsertLink or ChatEdit_InsertLink
  if not insert then return false, Api.NO_API end
  return insert(link) and true or false
end

-- Shows an item on the character in the dressing room. Returns true, or false and Api.NO_API when the client has
-- no dressing room, or false alone when the dressing room can't show the item (a neck, a ring or a trinket:
-- DressUpItemLink returns false for those).
function Api.DressUp(link)
  if not DressUpItemLink then return false, Api.NO_API end
  return DressUpItemLink(link) ~= false
end

-- "shift" or "ctrl" when that key is held (shift first), or nil.
function Api.Modifier()
  if IsShiftKeyDown and IsShiftKeyDown() then return "shift" end
  if IsControlKeyDown and IsControlKeyDown() then return "ctrl" end
  return nil
end

-- The cursor's position in screen pixels, unscaled.
function Api.Cursor()
  return GetCursorPosition()
end

-- Asks the client to load an item it has not loaded yet.
function Api.RequestItem(id)
  if not (C_Item and C_Item.RequestLoadItemDataByID) then return end
  if C_Item.IsItemDataCachedByID and C_Item.IsItemDataCachedByID(id) then return end
  C_Item.RequestLoadItemDataByID(id)
end

-- Runs fn after a short delay, or at once when the client has no C_Timer.
function Api.After(seconds, fn)
  if C_Timer and C_Timer.After then
    C_Timer.After(seconds, fn)
  else
    fn()
  end
end

ns.Api = Api
if ns.loaded then ns.loaded["WowApi.lua"] = true end -- last: see Boot.lua
return Api
