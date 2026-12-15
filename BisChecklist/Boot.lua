-- Loaded first. Every later file marks itself loaded on its last line (ns.loaded["File.lua"] = true). When the
-- game says the add-on has finished loading (ADDON_LOADED), this checks that every file got that far, and says in
-- chat which did not: a Lua error while a file loads stops the rest of that file, and the game hides the error
-- unless the scriptErrors setting is on (it is off by default).
--
-- It cannot print the error itself. The only way to see it would be to replace the game's error handler while the
-- add-on loads, which would also catch every other add-on's errors and get in the way of BugSack and the like.

local addonName, ns = ...
ns = type(ns) == "table" and ns or {}
ns.loaded = {}

local FILES = { "Core.lua", "Data.lua", "WowApi.lua", "UI.lua" }

-- Returns the files that did not finish loading, and prints them when there are any.
function ns.CheckLoaded()
  local missing = {}
  for _, file in ipairs(FILES) do
    if not ns.loaded[file] then missing[#missing + 1] = file end
  end
  if #missing > 0 then
    print("|cff9482c9BiS Checklist|r: " .. table.concat(missing, ", ") .. " did not finish loading, so the "
      .. "add-on may not work. To see the error, type /console scriptErrors 1 and then /reload.")
  end
  return missing
end

if CreateFrame then
  local watcher = CreateFrame("Frame")
  watcher:SetScript("OnEvent", function(self, _, name)
    if name ~= addonName then return end
    self:UnregisterEvent("ADDON_LOADED")
    ns.CheckLoaded()
  end)
  watcher:RegisterEvent("ADDON_LOADED")
end
