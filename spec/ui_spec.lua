-- Loads the whole add-on in a stand-in client with stub frames, and checks the out-of-combat behaviour.
-- The real Data.lua is loaded, then its list is swapped for a fixture (unless a case asks for the real list),
-- so filling in the live data never breaks these specs.

local FILES = { "Core.lua", "Data.lua", "WowApi.lua", "UI.lua" }
local GLOBALS = {
  "CreateFrame", "UIParent", "UISpecialFrames", "SlashCmdList", "GameTooltip", "SLASH_BISCHECKLIST1",
  "SLASH_BISCHECKLIST2", "GetInventoryItemID", "C_Item", "C_XMLUtil", "InCombatLockdown", "TooltipDataProcessor",
  "Enum", "geterrorhandler",
}

local FIXTURE = {
  { slot = "head", name = "Fixture Hood", itemID = 101, source = "Fixture Boss" },
  { slot = "neck", name = "Fixture Chain", todo = "Fixture todo text" },
}

local function noop() end

local function newWidget(name)
  local w = { name = name, scripts = {}, events = {}, shown = true, lines = {}, fontStrings = {} }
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
  w.CreateFontString = function(_, _, _, font)
    if w.failFont and font == w.failFont then error("no font " .. font) end
    local fs = newWidget()
    fs.font = font
    w.fontStrings[#w.fontStrings + 1] = fs
    return fs
  end
  w.CreateTexture = function() return newWidget() end
  return setmetatable(w, { __index = function() return noop end })
end

-- Returns a table with the game state the test can change, the add-on table (ns), printed lines, every frame
-- made, the item tooltip post-call, and mainFrame(), row(name) and send(event, ...) helpers.
-- t.game: combat, inventoryCalls; names[id] and quality[id] for items the client has loaded; requested[id] for
-- items the add-on asked to load; templates[name] = false for a template the client lacks; countError to make
-- GetItemCount fail; failFont to make that font fail to load.
-- opts.realData keeps the real Data.lua list.
local function loadAddon(opts)
  opts = opts or {}
  local t = {
    game = { combat = false, inventoryCalls = 0, names = {}, quality = {}, requested = {}, templates = {} },
    printed = {}, frames = {}, ns = {}, errors = {},
  }
  local game = t.game
  _G.CreateFrame = function(kind, name, parent, template)
    local w = newWidget(name)
    w.kind, w.parent, w.template = kind, parent, template
    w.failFont = game.failFont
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
  _G.C_Item = {
    GetItemCount = function()
      if game.countError then error(game.countError) end
      return 0
    end,
    GetItemNameByID = function(id) return game.names[id] end,
    GetItemQualityByID = function(id) return game.quality[id] end,
    IsItemDataCachedByID = function(id) return game.names[id] ~= nil end,
    RequestLoadItemDataByID = function(id) game.requested[id] = true end,
  }
  _G.C_XMLUtil = {
    GetTemplateInfo = function(name)
      if game.templates[name] == false then return nil end
      return { type = "Frame" }
    end,
  }
  _G.InCombatLockdown = function() return game.combat end
  _G.Enum = { TooltipDataType = { Item = 0 } }
  _G.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) t.postCall = fn end }
  _G.geterrorhandler = function() return function(err) t.errors[#t.errors + 1] = err end end

  for _, file in ipairs(FILES) do
    assert(loadfile("BisChecklist/" .. file))("BisChecklist", t.ns)
    if file == "Data.lua" and not opts.realData then t.ns.Data.list = FIXTURE end
    if file == "WowApi.lua" then
      t.ns.Api.Print = function(msg) t.printed[#t.printed + 1] = msg end
    end
  end

  function t.mainFrame()
    local found
    for _, f in ipairs(t.frames) do
      if rawget(f, "name") == "BisChecklistFrame" then found = f end
    end
    return found
  end
  function t.row(itemName)
    for _, f in ipairs(t.frames) do
      if type(rawget(f, "entry")) == "table" and f.entry.name == itemName then return f end
    end
  end
  -- The window's summary line.
  function t.header()
    for _, fs in ipairs(t.mainFrame().fontStrings) do
      if type(rawget(fs, "text")) == "string" and fs.text:find("^Owned") then return fs.text end
    end
  end
  function t.send(event, ...)
    local frame = t.mainFrame()
    frame.scripts.OnEvent(frame, event, ...)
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

  -- The owner's report on 6a11c33: the window opened in game with no items in it. These cases make sure the
  -- rows never depend on a game call succeeding, and that a failure is shown instead of hidden.
  describe("rows always show", function()
    it("shows the slot and name of every entry of the real list as soon as it opens", function()
      local t = loadAddon({ realData = true })
      bis("")
      for _, entry in ipairs(t.ns.Data.list) do
        local r = t.row(entry.name)
        assert.is_table(r, entry.name)
        assert.are.equal(entry.name, r.name.text)
        assert.is_string(r.slot.text)
        assert.is_not.equal("", r.slot.text)
      end
    end)

    it("keeps the names, and prints the error, when reading the bags fails", function()
      local t = loadAddon()
      t.game.countError = "GetItemCount broke"
      bis("")
      assert.is_true(t.mainFrame():IsShown())
      assert.are.equal("Fixture Hood", t.row("Fixture Hood").name.text)
      assert.are.equal("Head", t.row("Fixture Hood").slot.text)
      assert.matches("error while filling in the window: .*GetItemCount broke", table.concat(t.printed, "\n"))
      assert.are.equal(1, #t.errors)
    end)

    it("leaves no empty window when building fails, prints why, and tries again next time", function()
      local t = loadAddon()
      t.game.failFont = "GameFontDisableSmall"
      bis("")
      assert.is_false(t.mainFrame():IsShown())
      assert.matches("error while opening the window: .*no font GameFontDisableSmall", t.printed[1])
      t.game.failFont = nil
      bis("")
      assert.is_true(t.mainFrame():IsShown())
      assert.are.equal("Fixture Hood", t.row("Fixture Hood").name.text)
    end)

    it("uses the template when the client has it", function()
      local t = loadAddon()
      bis("")
      assert.are.equal("BasicFrameTemplateWithInset", t.mainFrame().template)
    end)

    it("falls back to a plain frame with a close button when the client lacks the template", function()
      local t = loadAddon()
      t.game.templates.BasicFrameTemplateWithInset = false
      bis("")
      local frame = t.mainFrame()
      assert.is_nil(rawget(frame, "template"))
      assert.is_true(frame:IsShown())
      local close
      for _, w in ipairs(t.frames) do
        if rawget(w, "parent") == frame and rawget(w, "template") == "UIPanelCloseButton" then close = w end
      end
      assert.is_table(close)
      assert.are.equal("Fixture Hood", t.row("Fixture Hood").name.text)
    end)
  end)

  describe("item data from the game", function()
    it("asks the game to load each listed item when it opens", function()
      local t = loadAddon()
      bis("")
      assert.are.same({ [101] = true }, t.game.requested)
      assert.is_true(t.mainFrame().events.ITEM_DATA_LOAD_RESULT)
      assert.is_true(t.mainFrame().events.GET_ITEM_INFO_RECEIVED)
    end)

    it("shows the game's name in its quality colour once the item has loaded", function()
      local t = loadAddon()
      bis("")
      assert.are.equal("Fixture Hood", t.row("Fixture Hood").name.text)
      t.game.names[101], t.game.quality[101] = "Game Hood", 4
      t.send("ITEM_DATA_LOAD_RESULT", 101, true)
      assert.are.equal("|cffa335eeGame Hood|r", t.row("Fixture Hood").name.text)
    end)

    it("marks an item ID the game does not know", function()
      local t = loadAddon()
      bis("")
      t.send("ITEM_DATA_LOAD_RESULT", 101, false)
      assert.matches("Not in game", t.row("Fixture Hood").status.text)
      assert.matches("Missing 0 .*Not in game 1", t.header())
    end)

    it("ignores load events for items not on the list", function()
      local t = loadAddon()
      bis("")
      t.game.inventoryCalls = 0
      t.send("ITEM_DATA_LOAD_RESULT", 999, true)
      t.send("GET_ITEM_INFO_RECEIVED", 999, true)
      assert.are.equal(0, t.game.inventoryCalls)
    end)

    it("hides instead of refreshing when an item loads in combat", function()
      local t = loadAddon()
      bis("")
      t.game.combat = true
      t.game.inventoryCalls = 0
      t.send("ITEM_DATA_LOAD_RESULT", 101, true)
      assert.is_false(t.mainFrame():IsShown())
      assert.are.equal(0, t.game.inventoryCalls)
    end)
  end)

  describe("/bis check", function()
    it("says what the game knows about each item ID", function()
      local t = loadAddon()
      bis("check")
      assert.is_true(t.game.requested[101])
      assert.matches("Head: Fixture Hood: item 101: not loaded yet", t.printed[1])
      assert.matches("Neck: Fixture Chain: no item ID in the list", t.printed[2])

      t.printed = {}
      t.game.names[101] = "Fixture Hood"
      bis("check")
      assert.matches("item 101: OK, Missing", t.printed[1])

      t.printed = {}
      t.game.names[101] = "Other Hood"
      bis("check")
      assert.matches("the game calls it \"Other Hood\"", t.printed[1])
    end)

    it("reports an ID the game turned down", function()
      local t = loadAddon()
      bis("")
      t.send("ITEM_DATA_LOAD_RESULT", 101, false)
      t.printed = {}
      bis("check")
      assert.matches("item 101: the game does not know this ID", t.printed[1])
    end)
  end)
end)
