-- Loads the whole add-on in a stand-in client with stub frames, and checks the out-of-combat behaviour.

local FILES = { "Core.lua", "Data.lua", "WowApi.lua", "UI.lua" }
local GLOBALS = {
  "CreateFrame", "UIParent", "UISpecialFrames", "SlashCmdList", "GameTooltip", "SLASH_BISCHECKLIST1",
  "SLASH_BISCHECKLIST2", "GetInventoryItemID", "C_Item", "InCombatLockdown",
}

local function noop() end

local function newWidget(name)
  local w = { name = name, scripts = {}, events = {}, shown = true }
  function w:SetScript(kind, fn) self.scripts[kind] = fn end
  function w:RegisterEvent(event) self.events[event] = true end
  function w:UnregisterAllEvents() self.events = {} end
  function w:IsShown() return self.shown end
  function w:Show()
    if self.shown then return end
    self.shown = true
    if self.scripts.OnShow then self.scripts.OnShow(self) end
  end
  function w:Hide()
    if not self.shown then return end
    self.shown = false
    if self.scripts.OnHide then self.scripts.OnHide(self) end
  end
  function w:SetShown(show) if show then self:Show() else self:Hide() end end
  function w:SetText(text) self.text = text end
  w.CreateFontString = function() return newWidget() end
  return setmetatable(w, { __index = function() return noop end })
end

-- Returns the game state the test can change, the add-on table, the printed lines and the frames made.
local function loadAddon()
  local game = { combat = false, inventoryCalls = 0 }
  local frames = {}
  _G.CreateFrame = function(_, name)
    local w = newWidget(name)
    frames[#frames + 1] = w
    return w
  end
  _G.UIParent = newWidget("UIParent")
  _G.UISpecialFrames = {}
  _G.SlashCmdList = {}
  _G.GameTooltip = newWidget("GameTooltip")
  _G.GetInventoryItemID = function()
    game.inventoryCalls = game.inventoryCalls + 1
    return nil
  end
  _G.C_Item = { GetItemCount = function() return 0 end }
  _G.InCombatLockdown = function() return game.combat end

  local ns, printed = {}, {}
  for _, file in ipairs(FILES) do
    assert(loadfile("BisChecklist/" .. file))("BisChecklist", ns)
    if file == "WowApi.lua" then
      ns.Api.Print = function(msg) printed[#printed + 1] = msg end
    end
  end
  local function mainFrame()
    for _, f in ipairs(frames) do
      if rawget(f, "name") == "BisChecklistFrame" then return f end
    end
  end
  return game, ns, printed, mainFrame, frames
end

local function bis(msg) _G.SlashCmdList.BISCHECKLIST(msg) end

describe("UI", function()
  after_each(function()
    for _, name in ipairs(GLOBALS) do _G[name] = nil end
  end)

  it("registers /bis", function()
    loadAddon()
    assert.are.equal("/bis", _G.SLASH_BISCHECKLIST1)
    assert.is_function(_G.SlashCmdList.BISCHECKLIST)
  end)

  it("opens out of combat and listens for combat starting", function()
    local _, _, _, mainFrame = loadAddon()
    bis("")
    local frame = mainFrame()
    assert.is_true(frame:IsShown())
    assert.is_true(frame.events.PLAYER_REGEN_DISABLED)
  end)

  it("hides at once on PLAYER_REGEN_DISABLED", function()
    local _, _, _, mainFrame = loadAddon()
    bis("")
    local frame = mainFrame()
    frame.scripts.OnEvent(frame, "PLAYER_REGEN_DISABLED")
    assert.is_false(frame:IsShown())
  end)

  it("unregisters every event when it hides", function()
    local _, _, _, mainFrame = loadAddon()
    bis("")
    local frame = mainFrame()
    frame:Hide()
    assert.are.same({}, frame.events)
  end)

  it("refreshes on a bag change out of combat but not in combat", function()
    local game, ns, _, mainFrame = loadAddon()
    bis("")
    local frame = mainFrame()
    game.inventoryCalls = 0
    frame.scripts.OnEvent(frame, "BAG_UPDATE_DELAYED")
    assert.is_true(game.inventoryCalls > 0)

    game.inventoryCalls = 0
    game.combat = true
    ns.Refresh()
    assert.are.equal(0, game.inventoryCalls)
  end)

  it("refuses /bis in combat and builds no frame", function()
    local game, _, printed, mainFrame = loadAddon()
    game.combat = true
    bis("")
    assert.is_nil(mainFrame())
    assert.matches("out of combat only", printed[1])
    bis("missing")
    assert.are.equal(2, #printed)
  end)

  it("prints the TODO line for missing items in /bis missing", function()
    local _, _, printed = loadAddon()
    bis("missing")
    local all = table.concat(printed, "\n")
    assert.matches("Neck: King's Covenant %(source unknown%)\n  |c%x+TODO: Item ID and source unknown", all)
  end)

  it("shows a TODO line in the window for an entry with a todo", function()
    local _, _, _, _, frames = loadAddon()
    bis("")
    local neck
    for _, f in ipairs(frames) do
      if type(rawget(f, "entry")) == "table" and f.entry.name == "King's Covenant" then neck = f end
    end
    assert.is_table(neck)
    assert.matches("TODO: Item ID and source unknown", neck.todo.text)
    assert.are.equal("Source unknown", neck.source.text)
  end)
end)
