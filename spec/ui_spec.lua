-- Loads the whole add-on in a stand-in client with stub frames, and checks the out-of-combat behaviour.
-- The real Data.lua is loaded, then its list is swapped for a fixture (unless a case asks for the real list),
-- so filling in the live data never breaks these specs.

local FILES = { "Boot.lua", "Core.lua", "Data.lua", "WowApi.lua", "UI.lua" }
local GLOBALS = {
  "CreateFrame", "UIParent", "UISpecialFrames", "SlashCmdList", "GameTooltip", "SLASH_BISCHECKLIST1",
  "SLASH_BISCHECKLIST2", "GetInventoryItemID", "C_Item", "C_Timer", "InCombatLockdown", "TooltipDataProcessor",
  "Enum", "geterrorhandler", "GameFontHighlightSmall",
}

local FIXTURE = {
  { slot = "head", name = "Fixture Hood", itemID = 101, source = "Fixture Boss" },
  { slot = "neck", name = "Fixture Chain", todo = "Fixture todo text" },
}

local TEMPLATE = "BasicFrameTemplateWithInset"

local function noop() end

-- A stub widget. Unknown methods are no-ops; game, when given, can make some of them fail.
local function newWidget(name, game)
  local w = { name = name, scripts = {}, events = {}, shown = true, lines = {}, fontStrings = {}, points = {} }
  function w:SetScript(kind, fn) self.scripts[kind] = fn end
  function w:RegisterEvent(event)
    if game and game.failEvent == event then error("cannot register " .. event) end
    self.events[event] = true
  end
  function w:UnregisterEvent(event) self.events[event] = nil end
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
  function w:StopMovingOrSizing() self.stopped = true end
  function w:StartMoving() self.moving = true end
  function w:RegisterForDrag(button) self.drag = button end
  function w:SetWordWrap(wrap) self.wordWrap = wrap end
  function w:SetPoint(...) self.points[#self.points + 1] = { ... } end
  function w:SetWidth(width) self.width = width end
  function w:GetWidth() return self.width end
  function w:GetText() return self.text end
  function w:IsVisible() return self.shown end
  function w:SetFontObject(font) self.fontObject = font end
  function w:GetFont()
    if self.fontObject then return "Fonts\\FRIZQT__.TTF", 10, "" end
    if game and game.noFont == self.font then return nil end
    return "Fonts\\ARIALN.TTF", 10, ""
  end
  function w:GetFrameStrata()
    if game and game.failGetter then error("no strata") end
    return "DIALOG"
  end
  w.CreateFontString = function(_, _, _, font)
    if game and game.failFont == font then error("no font " .. font) end
    local fs = newWidget(nil, game)
    fs.font = font
    w.fontStrings[#w.fontStrings + 1] = fs
    return fs
  end
  w.CreateTexture = function() return newWidget(nil, game) end
  return setmetatable(w, { __index = function() return noop end })
end

-- Returns a table with the game state the test can change, the add-on table (ns), printed lines, errors handed
-- to the error handler, every frame made, the item tooltip post-call, and helpers.
-- t.game: combat, inventoryCalls; names[id] and quality[id] for items the client has loaded; counts[id] for copies
-- in bags; requested[id] for items the add-on asked to load; template = "missing" (CreateFrame raises) or
-- "ignored" (CreateFrame makes the frame without it); countError[id], nameError[id] and requestError[id] to make
-- GetItemCount, GetItemNameByID and RequestLoadItemDataByID fail for an item; nameCalls[id] counts name lookups;
-- failFont and failEvent to make that font or event fail; failClose to make the close button fail.
-- opts.realData keeps the real Data.lua list; opts.skip names files to leave out, as if they failed to load.
local function loadAddon(opts)
  opts = opts or {}
  local t = {
    game = { combat = false, inventoryCalls = 0, names = {}, quality = {}, counts = {}, requested = {},
      countError = {}, nameError = {}, requestError = {}, nameCalls = {} },
    printed = {}, frames = {}, ns = {}, errors = {},
  }
  local game = t.game
  _G.CreateFrame = function(kind, name, parent, template)
    if template == TEMPLATE and game.template == "missing" then error("Couldn't find inherited node") end
    if template == "UIPanelCloseButton" and game.failClose then error("no close button") end
    local w = newWidget(name, game)
    w.kind, w.parent = kind, parent
    if template == TEMPLATE and game.template == "ignored" then template = nil end
    w.template = template
    if template == TEMPLATE then w.CloseButton = newWidget(nil, game) end
    t.frames[#t.frames + 1] = w
    return w
  end
  _G.UIParent = newWidget("UIParent")
  _G.UISpecialFrames = {}
  _G.SlashCmdList = {}
  _G.GameTooltip = newWidget("GameTooltip")
  _G.GameTooltip.shown = false
  _G.GameFontHighlightSmall = { name = "GameFontHighlightSmall" }
  _G.GetInventoryItemID = function()
    game.inventoryCalls = game.inventoryCalls + 1
    return nil
  end
  _G.C_Item = {
    GetItemCount = function(id)
      if game.countError[id] then error(game.countError[id]) end
      return game.counts[id] or 0
    end,
    GetItemNameByID = function(id)
      game.nameCalls[id] = (game.nameCalls[id] or 0) + 1
      if game.nameError[id] then error(game.nameError[id]) end
      return game.names[id]
    end,
    GetItemQualityByID = function(id) return game.quality[id] end,
    IsItemDataCachedByID = function(id) return game.names[id] ~= nil end,
    RequestLoadItemDataByID = function(id)
      if game.requestError[id] then error(game.requestError[id]) end
      game.requested[id] = true
    end,
  }
  _G.InCombatLockdown = function() return game.combat end
  _G.Enum = { TooltipDataType = { Item = 0 } }
  _G.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) t.postCall = fn end }
  _G.geterrorhandler = function() return function(err) t.errors[#t.errors + 1] = err end end

  local skip = {}
  for _, file in ipairs(opts.skip or {}) do skip[file] = true end
  for _, file in ipairs(FILES) do
    if not skip[file] then
      assert(loadfile("BisChecklist/" .. file))("BisChecklist", t.ns)
      if file == "Data.lua" and not opts.realData then t.ns.Data.list = FIXTURE end
      if file == "WowApi.lua" then
        t.ns.Api.Print = function(msg) t.printed[#t.printed + 1] = msg end
      end
    end
  end

  function t.mainFrame()
    local found
    for _, f in ipairs(t.frames) do
      if rawget(f, "name") == "BisChecklistFrame" then found = f end
    end
    return found
  end
  function t.count(test)
    local n = 0
    for _, f in ipairs(t.frames) do
      if test(f) then n = n + 1 end
    end
    return n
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
    return nil
  end
  function t.headerString()
    return t.mainFrame().fontStrings[2]
  end
  function t.send(event, ...)
    local frame = t.mainFrame()
    frame.scripts.OnEvent(frame, event, ...)
  end
  -- The frame that records item loads for the session, apart from the window.
  function t.loadWatcher()
    for _, f in ipairs(t.frames) do
      if rawget(f, "name") == nil and f.events.ITEM_DATA_LOAD_RESULT then return f end
    end
  end
  function t.all() return table.concat(t.printed, "\n") end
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

    it("fills the rows when the window is built, before any refresh", function()
      local t = loadAddon()
      t.ns.Refresh = function() end
      bis("")
      assert.are.equal("Fixture Hood", t.row("Fixture Hood").name.text)
      assert.are.equal("Head", t.row("Fixture Hood").slot.text)
      assert.are.equal("Fixture Boss", t.row("Fixture Hood").source.text)
      assert.matches("TODO: Fixture todo text", t.row("Fixture Chain").todo.text)
    end)

    -- 6a11c33 passed every ID to GetItemCount before any row had text, so an ID that made it fail blanked the
    -- whole window.
    it("keeps the names, says Can't check, and prints the error when counting one item fails", function()
      local t = loadAddon()
      t.game.countError[101] = "GetItemCount broke"
      bis("")
      assert.is_true(t.mainFrame():IsShown())
      local hood = t.row("Fixture Hood")
      assert.are.equal("Fixture Hood", hood.name.text)
      assert.are.equal("Head", hood.slot.text)
      assert.matches("Can't check", hood.status.text)
      assert.matches("Can't check 1", t.header())
      assert.matches("Missing 0", t.header())
      assert.matches("error while counting item 101: .*GetItemCount broke", t.all())
      assert.are.equal(1, #t.errors)
    end)

    it("shows Not in game rather than Can't check for a turned-down ID whose count also fails", function()
      local t = loadAddon()
      t.game.countError[101] = "GetItemCount broke"
      bis("")
      t.send("ITEM_DATA_LOAD_RESULT", 101, false)
      assert.matches("Not in game", t.row("Fixture Hood").status.text)
    end)

    it("says Can't check for every item when the gear can't be read", function()
      local t = loadAddon()
      _G.GetInventoryItemID = function() error("no gear") end
      bis("")
      assert.matches("Can't check", t.row("Fixture Hood").status.text)
      assert.are.equal("Fixture Hood", t.row("Fixture Hood").name.text)
      assert.matches("error while reading your gear and bags: .*no gear", t.all())
    end)

    it("leaves no empty window when building fails, prints why, and carries on with the same frames", function()
      local t = loadAddon()
      t.game.failFont = "GameFontDisableSmall"
      bis("")
      assert.is_false(t.mainFrame():IsShown())
      assert.matches("error while opening the window: .*no font GameFontDisableSmall", t.printed[1])
      t.game.failFont = nil
      bis("")
      local frame = t.mainFrame()
      assert.is_true(frame:IsShown())
      assert.are.equal("Fixture Hood", t.row("Fixture Hood").name.text)
      assert.are.equal(1, t.count(function(f) return rawget(f, "name") == "BisChecklistFrame" end))
      assert.are.equal(2, t.count(function(f) return rawget(f, "parent") == frame and f.kind == "Frame" end))
      assert.are.same({ "BisChecklistFrame" }, _G.UISpecialFrames)
    end)

    -- The owner's report on a5f8b73: the window and its summary line showed in game, but no row did. The summary
    -- line is drawn by the window frame itself; the rows' text was drawn by a child frame of each row.
    it("draws each row's text on the window frame, anchored to the window, like the summary line", function()
      local t = loadAddon()
      bis("")
      local frame = t.mainFrame()
      local own = {}
      for _, fs in ipairs(frame.fontStrings) do own[fs] = true end
      for _, name in ipairs({ "Fixture Hood", "Fixture Chain" }) do
        local r = t.row(name)
        assert.are.equal(0, #r.fontStrings, name)
        for _, key in ipairs({ "slot", "name", "status", "todo", "source" }) do
          local fs = r[key]
          assert.is_true(own[fs] == true, name .. " " .. key)
          assert.are.equal(1, #fs.points, name .. " " .. key)
          assert.are.equal(frame, fs.points[1][2], name .. " " .. key)
          assert.is_true(fs.width > 0, name .. " " .. key)
        end
      end
      -- Rows are placed one under the other, and inside the window.
      local hood, chain = t.row("Fixture Hood").name.points[1], t.row("Fixture Chain").name.points[1]
      assert.is_true(chain[5] < hood[5])
      assert.is_true(hood[5] < 0 and hood[4] > 0)
    end)

    it("gives a row's text the standard font when its font template gave it none", function()
      local t = loadAddon()
      t.game.noFont = "GameFontDisableSmall"
      bis("")
      local r = t.row("Fixture Hood")
      assert.are.equal(_G.GameFontHighlightSmall, r.source.fontObject)
      assert.is_nil(r.name.fontObject)
      assert.are.equal("Fixture Boss", r.source.text)
    end)

    it("lets Escape close it", function()
      loadAddon()
      bis("")
      bis("")
      bis("")
      assert.are.same({ "BisChecklistFrame" }, _G.UISpecialFrames)
    end)

    it("uses the template when the client has it", function()
      local t = loadAddon()
      bis("")
      assert.are.equal(TEMPLATE, t.mainFrame().template)
      assert.are.equal(0, t.count(function(f) return rawget(f, "template") == "UIPanelCloseButton" end))
    end)

    for _, mode in ipairs({ "missing", "ignored" }) do
      it("falls back to a plain frame with a close button when the client's template is " .. mode, function()
        local t = loadAddon()
        t.game.template = mode
        bis("")
        local frame = t.mainFrame()
        assert.is_nil(rawget(frame, "template"))
        assert.is_true(frame:IsShown())
        assert.are.equal(1, t.count(function(f)
          return rawget(f, "parent") == frame and rawget(f, "template") == "UIPanelCloseButton"
        end))
        assert.are.equal(1, t.count(function(f) return rawget(f, "name") == "BisChecklistFrame" end))
        assert.are.equal("Fixture Hood", t.row("Fixture Hood").name.text)
      end)
    end

    it("clears the summary line before a refresh, so a failed one does not leave the old numbers", function()
      local t = loadAddon()
      bis("")
      assert.matches("^Owned 0 of 2", t.header())
      t.ns.Core.Rows = function() error("rows broke") end
      t.send("BAG_UPDATE_DELAYED")
      assert.are.equal("", t.headerString().text)
      assert.matches("error while updating the window: .*rows broke", t.all())
    end)
  end)

  describe("errors", function()
    it("prints each error of a typed command every time", function()
      local t = loadAddon()
      t.ns.Core.Rows = function() error("rows broke") end
      bis("missing")
      bis("missing")
      bis("check")
      bis("check")
      bis("")
      bis("")
      local count = { missing = 0, check = 0, window = 0 }
      for _, line in ipairs(t.printed) do
        if line:find("error while listing missing items", 1, true) then count.missing = count.missing + 1 end
        if line:find("error while checking item IDs", 1, true) then count.check = count.check + 1 end
        if line:find("error while opening the window", 1, true) then count.window = count.window + 1 end
      end
      assert.are.same({ missing = 2, check = 2, window = 2 }, count)
    end)

    it("prints an error from an event once, and never raises it", function()
      local t = loadAddon()
      bis("")
      t.ns.Refresh = function() error("refresh broke") end
      t.printed = {}
      assert.has_no.errors(function()
        t.send("BAG_UPDATE_DELAYED")
        t.send("BAG_UPDATE_DELAYED")
      end)
      assert.are.equal(1, #t.printed)
      assert.matches("error while updating the window: .*refresh broke", t.printed[1])
    end)

    -- A typed command prints every time; automatic refreshes after it go back to printing each error once.
    it("prints a failing count once across automatic refreshes after a typed command", function()
      local t = loadAddon()
      t.game.countError[101] = "GetItemCount broke"
      bis("")
      assert.matches("error while counting item 101: .*GetItemCount broke", t.all())
      t.printed = {}
      t.send("BAG_UPDATE_DELAYED")
      t.send("BAG_UPDATE_DELAYED")
      assert.are.equal(1, #t.printed)
      assert.matches("error while counting item 101: .*GetItemCount broke", t.printed[1])
    end)

    it("prints a failing count on every typed command", function()
      local t = loadAddon()
      t.game.countError[101] = "GetItemCount broke"
      bis("missing")
      bis("missing")
      local n = 0
      for _, line in ipairs(t.printed) do
        if line:find("error while counting item 101", 1, true) then n = n + 1 end
      end
      assert.are.equal(2, n)
    end)

    it("keeps the other rows and the summary when reading one item's name fails", function()
      local t = loadAddon()
      t.game.nameError[101] = "names broke"
      bis("")
      local hood = t.row("Fixture Hood")
      assert.are.equal("Fixture Hood", hood.name.text)
      assert.matches("Missing", hood.status.text)
      assert.matches("Unknown", t.row("Fixture Chain").status.text)
      assert.matches("^Owned 0 of 2", t.header())
      assert.matches("error while reading the name of item 101: .*names broke", t.all())
    end)

    it("asks for the other items when asking for one fails", function()
      local t = loadAddon({ realData = true })
      local ids = t.ns.Core.ItemIDs(t.ns.Data.list)
      assert.is_true(#ids > 1)
      t.game.requestError[ids[1]] = "no loading"
      bis("check")
      for i = 2, #ids do assert.is_true(t.game.requested[ids[i]], ids[i]) end
      assert.matches("error while loading item " .. ids[1] .. ": .*no loading", t.all())
      assert.is_nil(t.all():find("error while checking item IDs", 1, true))
      assert.matches("item " .. ids[#ids] .. ":", t.all())
    end)

    it("still asks for items, and makes no second watcher, when the watcher can't listen", function()
      local t = loadAddon()
      t.game.failEvent = "ITEM_DATA_LOAD_RESULT"
      bis("check")
      assert.is_true(t.game.requested[101])
      assert.matches("error while watching item loads: .*cannot register ITEM_DATA_LOAD_RESULT", t.all())
      local made = #t.frames
      t.game.requested = {}
      bis("check")
      assert.is_true(t.game.requested[101])
      assert.are.equal(made, #t.frames)
      t.game.failEvent = nil
      bis("check")
      assert.are.equal(made, #t.frames)
      assert.is_table(t.loadWatcher())
    end)

    it("registers the watcher's other event when the client refuses one", function()
      local t = loadAddon()
      t.game.failEvent = "ITEM_DATA_LOAD_RESULT"
      bis("check")
      local watcher = t.frames[#t.frames]
      assert.is_true(watcher.events.GET_ITEM_INFO_RECEIVED)
    end)

    it("opens without a close button when the client refuses that too", function()
      local t = loadAddon()
      t.game.template = "missing"
      t.game.failClose = true
      bis("")
      assert.is_true(t.mainFrame():IsShown())
      assert.are.equal("Fixture Hood", t.row("Fixture Hood").name.text)
      assert.is_nil(t.all():find("error", 1, true))
      bis("")
      bis("")
      assert.are.equal(1, t.count(function(f) return rawget(f, "name") == "BisChecklistFrame" end))
    end)

    it("keeps refreshing after the timer fails to start once", function()
      local t = loadAddon()
      local queued, fail = {}, true
      _G.C_Timer = { After = function(_, fn)
        if fail then error("timer broke") end
        queued[#queued + 1] = fn
      end }
      bis("")
      t.send("ITEM_DATA_LOAD_RESULT", 101, true)
      assert.matches("timer broke", t.all())
      fail = false
      t.send("ITEM_DATA_LOAD_RESULT", 101, true)
      assert.are.equal(1, #queued)
    end)

    it("still fills the window when registering an event fails", function()
      local t = loadAddon()
      t.game.failEvent = "GET_ITEM_INFO_RECEIVED"
      bis("")
      assert.matches("error while opening the window: .*cannot register GET_ITEM_INFO_RECEIVED", t.all())
      assert.matches("^Owned", t.header())
    end)

    it("registers the window's other events when the client refuses one", function()
      local t = loadAddon()
      t.game.failEvent = "BAG_UPDATE_DELAYED"
      bis("")
      local frame = t.mainFrame()
      assert.is_true(frame.events.PLAYER_REGEN_DISABLED)
      assert.is_true(frame.events.ITEM_DATA_LOAD_RESULT)
      assert.is_true(frame.events.GET_ITEM_INFO_RECEIVED)
    end)

    it("still fills the window when asking for item data fails", function()
      local t = loadAddon()
      _G.C_Item.RequestLoadItemDataByID = function() error("no loading") end
      bis("")
      assert.matches("error while loading item 101: .*no loading", t.all())
      assert.matches("^Owned", t.header())
    end)

    it("prints a failed refresh on opening, and keeps the rows", function()
      local t = loadAddon()
      t.ns.Refresh = function() error("refresh broke") end
      bis("")
      assert.matches("error while filling in the window: .*refresh broke", t.all())
      assert.are.equal("Fixture Hood", t.row("Fixture Hood").name.text)
    end)

    it("catches a failing row tooltip", function()
      local t = loadAddon()
      bis("")
      _G.GameTooltip.SetOwner = function() error("tooltip broke") end
      local hood = t.row("Fixture Hood")
      assert.has_no.errors(function() hood.scripts.OnEnter(hood) end)
      assert.matches("error while showing a row tooltip: .*tooltip broke", t.all())
    end)

    it("escapes | in an error printed to chat", function()
      local t = loadAddon()
      t.ns.Core.Rows = function() error("a|cffff0000b", 0) end
      bis("missing")
      assert.matches("a||cffff0000b", t.printed[1], 1, true)
    end)

    it("moves the window when a row is dragged", function()
      local t = loadAddon()
      bis("")
      local hood = t.row("Fixture Hood")
      assert.are.equal("LeftButton", hood.drag)
      hood.scripts.OnDragStart(hood)
      assert.is_true(t.mainFrame().moving)
      hood.scripts.OnDragStop(hood)
      assert.is_true(t.mainFrame().stopped)
    end)

    it("keeps a long name to one line", function()
      local t = loadAddon()
      bis("")
      assert.is_false(t.row("Fixture Hood").name.wordWrap)
    end)

    it("closes again when it is shown in combat", function()
      local t = loadAddon()
      bis("")
      local frame = t.mainFrame()
      frame:Hide()
      t.game.combat = true
      frame:Show()
      assert.is_false(frame:IsShown())
      assert.is_nil(frame.events.BAG_UPDATE_DELAYED)
    end)

    it("stops dragging when the window closes", function()
      local t = loadAddon()
      bis("")
      bis("")
      assert.is_true(t.mainFrame().stopped)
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
      t.game.names[101], t.game.quality[101] = "Fixture Hood", 4
      t.send("ITEM_DATA_LOAD_RESULT", 101, true)
      assert.are.equal("|cffa335eeFixture Hood|r", t.row("Fixture Hood").name.text)
    end)

    it("flags a row whose game name differs from the list's", function()
      local t = loadAddon()
      bis("")
      t.game.names[101], t.game.quality[101] = "Other|Hood", 4
      t.send("GET_ITEM_INFO_RECEIVED", 101, true)
      assert.are.equal("|cffa335eeOther||Hood|r |cff9d9d9d(list: Fixture Hood)|r", t.row("Fixture Hood").name.text)
    end)

    it("marks an item ID the game does not know, and clears the mark when it loads after all", function()
      local t = loadAddon()
      bis("")
      t.send("ITEM_DATA_LOAD_RESULT", 101, false)
      assert.matches("Not in game", t.row("Fixture Hood").status.text)
      assert.matches("Missing 0 .*Not in game 1", t.header())
      t.send("ITEM_DATA_LOAD_RESULT", 101, true)
      assert.matches("Missing", t.row("Fixture Hood").status.text)
      assert.is_nil(t.row("Fixture Hood").status.text:find("Not in game", 1, true))
      assert.matches("Missing 1", t.header())
      assert.is_nil(t.header():find("Not in game", 1, true))
    end)

    it("clears the Not in game mark when the item's info arrives after all", function()
      local t = loadAddon()
      bis("")
      t.send("ITEM_DATA_LOAD_RESULT", 101, false)
      assert.matches("Not in game", t.row("Fixture Hood").status.text)
      t.game.names[101] = "Fixture Hood"
      t.send("GET_ITEM_INFO_RECEIVED", 101, true)
      assert.matches("Missing", t.row("Fixture Hood").status.text)
      t.game.nameCalls = {}
      t.send("BAG_UPDATE_DELAYED")
      assert.are.equal(1, t.game.nameCalls[101])
      assert.is_nil(t.header():find("Not in game", 1, true))
    end)

    -- GET_ITEM_INFO_RECEIVED is said to send nil for an item that does not exist: that is not a success.
    it("keeps the Not in game mark when a nil result follows a false one", function()
      local t = loadAddon()
      bis("")
      t.send("ITEM_DATA_LOAD_RESULT", 101, false)
      t.send("GET_ITEM_INFO_RECEIVED", 101, nil)
      t.send("ITEM_DATA_LOAD_RESULT", 101, nil)
      assert.matches("Not in game", t.row("Fixture Hood").status.text)
      assert.matches("Not in game 1", t.header())
    end)

    it("keeps the mark in the watcher when a nil result follows a false one", function()
      local t = loadAddon()
      bis("check")
      local watcher = t.loadWatcher()
      watcher.scripts.OnEvent(watcher, "ITEM_DATA_LOAD_RESULT", 101, false)
      watcher.scripts.OnEvent(watcher, "GET_ITEM_INFO_RECEIVED", 101, nil)
      t.printed = {}
      bis("check")
      assert.matches("item 101: the game does not know this ID", t.printed[1])
    end)

    -- Both frames hear every load result, and the watcher may hear it first.
    it("redraws once when the load watcher hears a false result before the window does", function()
      local t = loadAddon()
      local queued = {}
      _G.C_Timer = { After = function(_, fn) queued[#queued + 1] = fn end }
      bis("")
      local watcher = t.loadWatcher()
      watcher.scripts.OnEvent(watcher, "ITEM_DATA_LOAD_RESULT", 101, false)
      t.send("ITEM_DATA_LOAD_RESULT", 101, false)
      assert.are.equal(1, #queued)
      queued[1]()
      assert.matches("Not in game", t.row("Fixture Hood").status.text)
      assert.matches("Not in game 1", t.header())
      watcher.scripts.OnEvent(watcher, "ITEM_DATA_LOAD_RESULT", 101, false)
      t.send("ITEM_DATA_LOAD_RESULT", 101, false)
      assert.are.equal(1, #queued)
    end)

    it("does not redraw for failed or nil results that change nothing", function()
      local t = loadAddon()
      local queued = {}
      _G.C_Timer = { After = function(_, fn) queued[#queued + 1] = fn end }
      bis("")
      t.send("GET_ITEM_INFO_RECEIVED", 101, nil)
      t.send("GET_ITEM_INFO_RECEIVED", 101, false)
      t.send("ITEM_DATA_LOAD_RESULT", 101, nil)
      assert.are.equal(0, #queued)
      t.send("ITEM_DATA_LOAD_RESULT", 101, false)
      assert.are.equal(1, #queued)
      queued[1]()
      t.send("ITEM_DATA_LOAD_RESULT", 101, false)
      t.send("GET_ITEM_INFO_RECEIVED", 101, nil)
      assert.are.equal(1, #queued)
    end)

    it("does not mark an item not in game from GET_ITEM_INFO_RECEIVED", function()
      local t = loadAddon()
      bis("")
      t.send("GET_ITEM_INFO_RECEIVED", 101, false)
      assert.matches("Missing", t.row("Fixture Hood").status.text)
    end)

    it("does not ask the game for the name of an ID it turned down", function()
      local t = loadAddon()
      bis("")
      t.send("ITEM_DATA_LOAD_RESULT", 101, false)
      t.game.nameCalls = {}
      t.send("BAG_UPDATE_DELAYED")
      bis("check")
      assert.is_nil(t.game.nameCalls[101])
    end)

    it("refreshes at once on each load event when the client has no C_Timer", function()
      local t = loadAddon()
      bis("")
      local refreshes = 0
      t.ns.Refresh = function() refreshes = refreshes + 1 end
      t.send("ITEM_DATA_LOAD_RESULT", 101, true)
      t.send("ITEM_DATA_LOAD_RESULT", 101, true)
      assert.are.equal(2, refreshes)
    end)

    it("keeps an owned item's status even if its ID was turned down", function()
      local t = loadAddon()
      t.game.counts[101] = 1
      bis("")
      t.send("ITEM_DATA_LOAD_RESULT", 101, false)
      assert.matches("In bags", t.row("Fixture Hood").status.text)
    end)

    it("ignores load events for items not on the list", function()
      local t = loadAddon()
      bis("")
      t.game.inventoryCalls = 0
      t.send("ITEM_DATA_LOAD_RESULT", 999, true)
      t.send("GET_ITEM_INFO_RECEIVED", 999, true)
      assert.are.equal(0, t.game.inventoryCalls)
    end)

    it("redraws once for a burst of load events", function()
      local t = loadAddon()
      local queued = {}
      _G.C_Timer = { After = function(_, fn) queued[#queued + 1] = fn end }
      bis("")
      local refreshes = 0
      t.ns.Refresh = function() refreshes = refreshes + 1 end
      t.send("ITEM_DATA_LOAD_RESULT", 101, true)
      t.send("GET_ITEM_INFO_RECEIVED", 101, true)
      t.send("ITEM_DATA_LOAD_RESULT", 101, true)
      assert.are.equal(1, #queued)
      assert.are.equal(0, refreshes)
      queued[1]()
      assert.are.equal(1, refreshes)
      t.send("ITEM_DATA_LOAD_RESULT", 101, true)
      assert.are.equal(2, #queued)
    end)

    it("does not redraw a closed window when a delayed refresh comes due", function()
      local t = loadAddon()
      local queued = {}
      _G.C_Timer = { After = function(_, fn) queued[#queued + 1] = fn end }
      bis("")
      local refreshes = 0
      t.ns.Refresh = function() refreshes = refreshes + 1 end
      t.send("ITEM_DATA_LOAD_RESULT", 101, true)
      bis("")
      queued[1]()
      assert.are.equal(0, refreshes)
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
      t.game.names[101] = "Other|Hood"
      bis("check")
      assert.matches("the game calls it \"Other||Hood\"", t.printed[1], 1, true)
    end)

    it("reports an ID the game turned down, with the window never opened", function()
      local t = loadAddon()
      bis("check")
      assert.is_nil(t.mainFrame())
      local watcher = t.loadWatcher()
      assert.is_table(watcher)
      watcher.scripts.OnEvent(watcher, "ITEM_DATA_LOAD_RESULT", 101, false)
      t.printed = {}
      bis("check")
      assert.matches("item 101: the game does not know this ID", t.printed[1])
      assert.is_nil(t.mainFrame())
    end)

    -- The watcher, with the window never opened: it must take every result, failed or not, and keep listening.
    it("keeps recording load results for the session, and clears the mark when the item loads after all", function()
      local t = loadAddon()
      bis("check")
      local watcher = t.loadWatcher()
      local function result(event, success)
        watcher.scripts.OnEvent(watcher, event, 101, success)
        t.printed = {}
        bis("check")
        return t.printed[1]
      end
      assert.matches("item 101: the game does not know this ID", result("ITEM_DATA_LOAD_RESULT", false))
      assert.matches("item 101: not loaded yet", result("ITEM_DATA_LOAD_RESULT", true))
      assert.matches("item 101: the game does not know this ID", result("ITEM_DATA_LOAD_RESULT", false))
      t.game.names[101] = "Fixture Hood"
      assert.matches("item 101: OK, Missing", result("GET_ITEM_INFO_RECEIVED", true))
      assert.is_true(watcher.events.ITEM_DATA_LOAD_RESULT)
      assert.is_true(watcher.events.GET_ITEM_INFO_RECEIVED)
      assert.is_nil(t.mainFrame())
    end)

    it("carries on past an item whose name can't be read", function()
      local t = loadAddon()
      t.game.nameError[101] = "names broke"
      bis("check")
      assert.matches("Head: Fixture Hood: item 101: could not read its name", t.all())
      assert.is_nil(t.all():find("not loaded yet", 1, true))
      assert.matches("Neck: Fixture Chain: no item ID in the list", t.all())
      assert.matches("error while reading the name of item 101: .*names broke", t.all())
      assert.is_nil(t.all():find("error while checking item IDs", 1, true))
    end)

    it("starts one load watcher however often it asks", function()
      local t = loadAddon()
      bis("check")
      bis("check")
      bis("")
      assert.are.equal(1, t.count(function(f)
        return rawget(f, "name") == nil and f.events.ITEM_DATA_LOAD_RESULT == true
      end))
    end)

    it("does not ask again for an ID the game turned down", function()
      local t = loadAddon()
      bis("check")
      local watcher = t.loadWatcher()
      watcher.scripts.OnEvent(watcher, "ITEM_DATA_LOAD_RESULT", 101, false)
      t.game.requested = {}
      bis("check")
      assert.are.same({}, t.game.requested)
    end)

    it("still reports the item IDs when counting fails", function()
      local t = loadAddon()
      t.game.countError[101] = "GetItemCount broke"
      t.game.names[101] = "Fixture Hood"
      bis("check")
      assert.matches("item 101: OK, Can't check", t.all())
      assert.matches("Neck: Fixture Chain: no item ID in the list", t.all())
    end)

    describe("window report", function()
      it("says the window has not been opened yet", function()
        local t = loadAddon()
        bis("check")
        assert.matches("Window: not opened yet this session", t.printed[#t.printed])
        assert.is_nil(t.mainFrame())
      end)

      it("prints the window's size and the first row's visibility, size and text", function()
        local t = loadAddon()
        bis("")
        t.printed = {}
        bis("check")
        local all = t.all()
        assert.matches("Window: shown yes, visible yes, size", all, 1, true)
        assert.matches("strata DIALOG", all, 1, true)
        assert.matches("Row 1 mouse frame: visible yes", all, 1, true)
        assert.matches("Row 1 name: visible yes, text \"Fixture Hood\", size 430 x", all, 1, true)
        assert.matches("font Fonts\\ARIALN.TTF 10", all, 1, true)
        -- After the item lines.
        assert.matches("^Head: Fixture Hood", t.printed[1])
      end)

      it("shows ? for a value the client refuses, and prints the rest", function()
        local t = loadAddon()
        bis("")
        t.game.failGetter = true
        t.printed = {}
        bis("check")
        local all = t.all()
        assert.matches("strata ?, level", all, 1, true)
        assert.matches("Row 1 name: visible yes", all, 1, true)
        assert.is_nil(all:find("error while", 1, true))
      end)

      it("escapes | in the row's text", function()
        local t = loadAddon()
        t.game.names[101] = "Fixture Hood"
        t.game.quality[101] = 3
        bis("")
        t.printed = {}
        bis("check")
        assert.matches("text \"||cff0070ddFixture Hood||r\"", t.all(), 1, true)
      end)
    end)
  end)

  describe("/bis missing", function()
    it("asks for item data and starts the load watcher when it is the first command", function()
      local t = loadAddon()
      bis("missing")
      assert.is_true(t.game.requested[101])
      assert.is_table(t.loadWatcher())
    end)

    it("says when an ID is not in the game", function()
      local t = loadAddon()
      bis("check")
      local watcher = t.loadWatcher()
      watcher.scripts.OnEvent(watcher, "ITEM_DATA_LOAD_RESULT", 101, false)
      t.printed = {}
      bis("missing")
      assert.matches("Head: Fixture Hood %(Fixture Boss%) %[item ID 101 is not in the game%]", t.printed[1])
    end)

    it("says when it can't check an item", function()
      local t = loadAddon()
      t.game.countError[101] = "GetItemCount broke"
      bis("missing")
      assert.matches("Head: Fixture Hood %(Fixture Boss%) %[can't check whether you have it%]", t.all())
    end)

    it("says when you have everything", function()
      local t = loadAddon()
      t.ns.Data.list = { FIXTURE[1] }
      t.game.counts[101] = 1
      bis("missing")
      assert.are.same({ "you have every item on the list." }, t.printed)
    end)
  end)

  describe("loading", function()
    it("marks every file loaded, and says nothing", function()
      local t = loadAddon()
      local said = {}
      local realPrint = print
      _G.print = function(msg) said[#said + 1] = msg end
      local missing = t.ns.CheckLoaded()
      _G.print = realPrint
      assert.are.same({}, missing)
      assert.are.same({}, said)
    end)

    it("says in chat which file did not finish loading when the add-on has loaded", function()
      local t = loadAddon({ skip = { "UI.lua" } })
      local boot
      for _, f in ipairs(t.frames) do
        if f.events.ADDON_LOADED then boot = f end
      end
      assert.is_table(boot)
      local said = {}
      local realPrint = print
      _G.print = function(msg) said[#said + 1] = msg end
      boot.scripts.OnEvent(boot, "ADDON_LOADED", "SomeOtherAddon")
      assert.are.same({}, said)
      boot.scripts.OnEvent(boot, "ADDON_LOADED", "BisChecklist")
      _G.print = realPrint
      assert.are.equal(1, #said)
      assert.matches("UI%.lua did not finish loading", said[1])
      assert.matches("scriptErrors 1", said[1])
      assert.is_nil(boot.events.ADDON_LOADED)
    end)
  end)
end)
