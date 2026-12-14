-- Loads the whole add-on in a stand-in client with stub frames, and checks the out-of-combat behaviour.
-- The real Data.lua is loaded, then its list is swapped for a fixture, so filling in the live data
-- never breaks these specs.

local FILES = { "Core.lua", "Data.lua", "WowApi.lua", "UI.lua" }
local GLOBALS = {
  "CreateFrame", "UIParent", "UISpecialFrames", "SlashCmdList", "GameTooltip", "SLASH_BISCHECKLIST1",
  "SLASH_BISCHECKLIST2", "GetInventoryItemID", "C_Item", "InCombatLockdown", "TooltipDataProcessor", "Enum",
}

local FIXTURE = {
  { slot = "head", name = "Fixture Hood", itemID = 101, source = "Fixture Boss" },
  { slot = "neck", name = "Fixture Chain", todo = "Fixture todo text" },
}

local function noop() end

local function newWidget(name)
  local w = { name = name, scripts = {}, events = {}, shown = true, lines = {} }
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
  function w:AddLine(text) self.lines[#self.lines + 1] = text end
  w.CreateFontString = function() return newWidget() end
  return setmetatable(w, { __index = function() return noop end })
end

-- Returns a table with the game state the test can change (combat, inventoryCalls), the add-on table (ns),
-- printed lines, every frame made, the item tooltip post-call, and mainFrame() and row(name) finders.
local function loadAddon()
  local t = { game = { combat = false, inventoryCalls = 0 }, printed = {}, frames = {}, ns = {} }
  local game = t.game
  _G.CreateFrame = function(_, name)
    local w = newWidget(name)
    t.frames[#t.frames + 1] = w
    return w
  end
  _G.UIParent = newWidget("UIParent")
  _G.UISpecialFrames = {}
  _G.SlashCmdList = {}
  _G.GameTooltip = newWidget("GameTooltip")
  _G.GameTooltip.shown = false
  _G.GetInventoryItemID = function()
    game.inventoryCalls = game.inventoryCalls + 1
    return nil
  end
  _G.C_Item = { GetItemCount = function() return 0 end }
  _G.InCombatLockdown = function() return game.combat end
  _G.Enum = { TooltipDataType = { Item = 0 } }
  _G.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) t.postCall = fn end }

  for _, file in ipairs(FILES) do
    assert(loadfile("BisChecklist/" .. file))("BisChecklist", t.ns)
    if file == "Data.lua" then t.ns.Data.list = FIXTURE end
    if file == "WowApi.lua" then
      t.ns.Api.Print = function(msg) t.printed[#t.printed + 1] = msg end
    end
  end

  function t.mainFrame()
    for _, f in ipairs(t.frames) do
      if rawget(f, "name") == "BisChecklistFrame" then return f end
    end
  end
  function t.row(itemName)
    for _, f in ipairs(t.frames) do
      if type(rawget(f, "entry")) == "table" and f.entry.name == itemName then return f end
    end
  end
  return t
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
    local t = loadAddon()
    bis("")
    local frame = t.mainFrame()
    assert.is_true(frame:IsShown())
    assert.is_true(frame.events.PLAYER_REGEN_DISABLED)
  end)

  it("hides at once on PLAYER_REGEN_DISABLED", function()
    local t = loadAddon()
    bis("")
    local frame = t.mainFrame()
    frame.scripts.OnEvent(frame, "PLAYER_REGEN_DISABLED")
    assert.is_false(frame:IsShown())
  end)

  it("hides instead of refreshing when any event arrives in combat", function()
    local t = loadAddon()
    bis("")
    local frame = t.mainFrame()
    t.game.inventoryCalls = 0
    t.game.combat = true
    frame.scripts.OnEvent(frame, "BAG_UPDATE_DELAYED")
    assert.is_false(frame:IsShown())
    assert.are.equal(0, t.game.inventoryCalls)
  end)

  it("unregisters every event when it hides", function()
    local t = loadAddon()
    bis("")
    local frame = t.mainFrame()
    frame:Hide()
    assert.are.same({}, frame.events)
  end)

  it("refreshes on a bag change out of combat but not in combat", function()
    local t = loadAddon()
    bis("")
    local frame = t.mainFrame()
    t.game.inventoryCalls = 0
    frame.scripts.OnEvent(frame, "BAG_UPDATE_DELAYED")
    assert.is_true(t.game.inventoryCalls > 0)

    t.game.inventoryCalls = 0
    t.game.combat = true
    t.ns.Refresh()
    assert.are.equal(0, t.game.inventoryCalls)
  end)

  it("refuses /bis in combat and builds no frame", function()
    local t = loadAddon()
    t.game.combat = true
    bis("")
    assert.is_nil(t.mainFrame())
    assert.matches("out of combat only", t.printed[1])
    bis("missing")
    assert.are.equal(2, #t.printed)
  end)

  it("prints the TODO line for missing items in /bis missing", function()
    local t = loadAddon()
    bis("missing")
    local all = table.concat(t.printed, "\n")
    assert.matches("Neck: Fixture Chain %(source unknown%)\n  |c%x+TODO: Fixture todo text", all)
  end)

  it("shows a TODO line in the window for an entry with a todo", function()
    local t = loadAddon()
    bis("")
    local neck = t.row("Fixture Chain")
    assert.is_table(neck)
    assert.matches("TODO: Fixture todo text", neck.todo.text)
    assert.are.equal("Source unknown", neck.source.text)
    assert.are.equal("", t.row("Fixture Hood").todo.text)
  end)

  describe("row tooltip", function()
    it("shows the name, source and TODO out of combat", function()
      local t = loadAddon()
      bis("")
      local neck = t.row("Fixture Chain")
      neck.scripts.OnEnter(neck)
      assert.is_true(_G.GameTooltip:IsShown())
      assert.are.same({ "Fixture Chain", "Source unknown", "TODO: Fixture todo text" }, _G.GameTooltip.lines)
    end)

    it("shows nothing in combat", function()
      local t = loadAddon()
      bis("")
      local neck = t.row("Fixture Chain")
      t.game.combat = true
      neck.scripts.OnEnter(neck)
      assert.is_false(_G.GameTooltip:IsShown())
      assert.are.same({}, _G.GameTooltip.lines)
    end)
  end)

  it("row tooltip hides when the pointer leaves the row", function()
    local t = loadAddon()
    bis("")
    local neck = t.row("Fixture Chain")
    neck.scripts.OnEnter(neck)
    assert.is_true(_G.GameTooltip:IsShown())
    neck.scripts.OnLeave(neck)
    assert.is_false(_G.GameTooltip:IsShown())
  end)

  describe("item tooltip line", function()
    it("adds the slot for an item on the list", function()
      local t = loadAddon()
      local tip = newWidget("ItemTooltip")
      t.postCall(tip, { id = 101 })
      assert.are.same({ "Best in slot: Head" }, tip.lines)
    end)

    it("adds nothing for an item not on the list", function()
      local t = loadAddon()
      local tip = newWidget("ItemTooltip")
      t.postCall(tip, { id = 999 })
      assert.are.same({}, tip.lines)
    end)

    it("adds nothing in combat", function()
      local t = loadAddon()
      local tip = newWidget("ItemTooltip")
      t.game.combat = true
      t.postCall(tip, { id = 101 })
      assert.are.same({}, tip.lines)
    end)
  end)
end)
