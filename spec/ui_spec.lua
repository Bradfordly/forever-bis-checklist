-- Loads the whole add-on in a stand-in client with stub frames, and checks the out-of-combat behaviour.
-- The real Data.lua is loaded, then its list is swapped for a fixture (unless a case asks for the real list),
-- so filling in the live data never breaks these specs.

local FILES = { "Boot.lua", "Core.lua", "Data.lua", "WowApi.lua", "UI.lua" }
local DROPDOWN_API = {
  "UIDropDownMenu_Initialize", "UIDropDownMenu_CreateInfo", "UIDropDownMenu_AddButton", "UIDropDownMenu_SetText",
  "UIDropDownMenu_SetWidth", "UIDropDownMenu_EnableDropDown", "UIDropDownMenu_DisableDropDown",
}
local GLOBALS = {
  "CreateFrame", "UIParent", "UISpecialFrames", "SlashCmdList", "GameTooltip", "SLASH_BISCHECKLIST1",
  "SLASH_BISCHECKLIST2", "GetInventoryItemID", "C_Item", "C_Timer", "InCombatLockdown", "TooltipDataProcessor",
  "Enum", "geterrorhandler", "GameFontHighlightSmall", "GetItemInfo", "IsShiftKeyDown", "IsControlKeyDown",
  "ChatEdit_InsertLink", "DressUpItemLink", "GetCursorPosition", "Minimap", "BisChecklistDB", "GetItemIcon",
  "GetItemInfoInstant",
}
for _, name in ipairs(DROPDOWN_API) do GLOBALS[#GLOBALS + 1] = name end

local FIXTURE = {
  { slot = "head", name = "Fixture Hood", itemID = 101, source = "Fixture Boss" },
  { slot = "neck", name = "Fixture Chain", todo = "Fixture todo text" },
}

-- Two sources: Alpha (the fixture above) with one version, and Beta with two: Raid, a list of one item of its own,
-- then Pre-Raid, a list of two more.
local BETA = {
  { slot = "head", name = "Beta Cowl", itemID = 301, source = "Beta Boss" },
}
local BETA_PRE = {
  { slot = "head", name = "Beta Hat", itemID = 302, source = "Beta Vendor" },
  { slot = "neck", name = "Beta Beads", itemID = 303, source = "Beta Quest" },
}
local function fixtureSources()
  return {
    { key = "alpha", name = "Alpha", versions = {
      { key = "raid", name = "Raid", page = "Alpha BiS", url = "https://alpha.example/bis", retrieved = "2026-12-01",
        list = FIXTURE },
    } },
    { key = "beta", name = "Beta", note = "Beta note", versions = {
      { key = "raid", name = "Raid", page = "Beta BiS", url = "https://beta.example/bis", retrieved = "2026-12-02",
        list = BETA },
      { key = "preraid", name = "Pre-Raid", page = "Beta Pre-Raid BiS", url = "https://beta.example/preraid",
        retrieved = "2026-12-03", note = "Pre-raid note", list = BETA_PRE },
    } },
  }
end

-- A source of one version holding list, for cases that need a list of their own.
local function oneList(list)
  return { key = "a", name = "A", versions = { { key = "v", name = "V", page = "p", url = "https://a.example/",
    retrieved = "2026-12-01", list = list } } }
end

local TEMPLATE = "BasicFrameTemplateWithInset"
local DROPDOWN_TEMPLATE = "UIDropDownMenuTemplate"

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
  function w:ClearAllPoints() self.points = {} end
  function w:SetWidth(width) self.width = width end
  function w:GetWidth() return self.width end
  function w:SetHeight(height) self.height = height end
  function w:GetHeight() return self.height end
  function w:SetSize(width, height) self.width, self.height = width, height end
  function w:SetFontString(fs) self.fontString = fs end
  function w:SetTexture(texture) self.texture = texture end
  -- Wrapped text: 12 px a line, a line holding width / 6 letters (escape sequences counted too).
  function w:GetStringHeight()
    local text = self.text or ""
    if text == "" then return 0 end
    if not self.width or self.wordWrap == false then return 12 end
    return 12 * math.ceil(#text * 6 / self.width)
  end
  function w:SetVerticalScroll(y) self.scrolled = y end
  function w:GetVerticalScroll() return self.scrolled or 0 end
  w.GetVerticalScrollRange = function() return game and game.scrollRange or 0 end
  function w:SetScrollChild(child) self.scrollChild = child end
  function w:GetText() return self.text end
  function w:IsVisible() return self.shown end
  function w:SetFontObject(font) self.fontObject = font end
  function w:GetFont()
    if rawget(self, "fontObject") then return "Fonts\\FRIZQT__.TTF", 10, "" end
    if game and game.noFont == self.font then return nil end
    return "Fonts\\ARIALN.TTF", 10, ""
  end
  w.CreateFontString = function(_, _, _, font)
    if game and game.failFont == font then error("no font " .. font) end
    local fs = newWidget(nil, game)
    fs.font = font
    w.fontStrings[#w.fontStrings + 1] = fs
    return fs
  end
  w.CreateTexture = function()
    local tex = newWidget(nil, game)
    tex.isTexture, tex.owner = true, w
    return tex
  end
  return setmetatable(w, { __index = function() return noop end })
end

-- Returns a table with the game state the test can change, the add-on table (ns), printed lines, errors handed
-- to the error handler, every frame made, the item tooltip post-call, and helpers.
-- t.game: combat, inventoryCalls; names[id] and quality[id] for items the client has loaded; counts[id] for copies
-- in bags; requested[id] for items the add-on asked to load; template = "missing" (CreateFrame raises) or
-- "ignored" (CreateFrame makes the frame without it); countError[id], nameError[id] and requestError[id] to make
-- GetItemCount, GetItemNameByID and RequestLoadItemDataByID fail for an item; nameCalls[id] counts name lookups;
-- failFont and failEvent to make that font or event fail; failClose to make the close button fail.
-- links[id] for the link GetItemInfo gives; modifier = "shift" or "ctrl" for the key held; chatOpen when a chat line
-- is open (ChatEdit_InsertLink takes the link); cursor = { x, y }; failDropDown to make CreateFrame refuse the
-- drop-down's template.
-- t.menuButtons holds what the last call to the drop-down's initialize function added (UIDropDownMenu_AddButton).
-- opts.noDropDown leaves the UIDropDownMenu_* functions out, as on a client without them.
-- opts.realData keeps the real Data.lua lists (otherwise the two fixture sources stand in); opts.saved is what the
-- game saved (BisChecklistDB); opts.skip names files to leave out, as if they failed to load.
local function loadAddon(opts)
  opts = opts or {}
  local t = {
    game = { combat = false, inventoryCalls = 0, names = {}, quality = {}, counts = {}, requested = {},
      countError = {}, nameError = {}, requestError = {}, nameCalls = {}, links = {}, chat = {}, dressed = {},
      icons = {}, cursor = { 0, 0 } },
    printed = {}, frames = {}, ns = {}, errors = {},
  }
  local game = t.game
  _G.CreateFrame = function(kind, name, parent, template)
    if template == TEMPLATE and game.template == "missing" then error("Couldn't find inherited node") end
    if template == "UIPanelCloseButton" and game.failClose then error("no close button") end
    if template == DROPDOWN_TEMPLATE and game.failDropDown then error("Couldn't find inherited node") end
    local w = newWidget(name, game)
    w.kind, w.parent = kind, parent
    if template == TEMPLATE and game.template == "ignored" then template = nil end
    if name == "BisChecklistMinimapButton" and game.failButtonDrag then
      w.RegisterForDrag = function() error("no drag") end
    end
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
    GetItemIconByID = function(id) return game.icons[id] end,
    IsItemDataCachedByID = function(id) return game.names[id] ~= nil end,
    RequestLoadItemDataByID = function(id)
      if game.requestError[id] then error(game.requestError[id]) end
      game.requested[id] = true
    end,
  }
  _G.GetItemInfo = function(id) return game.names[id], game.links[id] end
  _G.IsShiftKeyDown = function() return game.modifier == "shift" end
  _G.IsControlKeyDown = function() return game.modifier == "ctrl" end
  _G.ChatEdit_InsertLink = function(link)
    if not game.chatOpen then return false end
    game.chat[#game.chat + 1] = link
    return true
  end
  _G.DressUpItemLink = function(link) game.dressed[#game.dressed + 1] = link end
  _G.GetCursorPosition = function() return game.cursor[1], game.cursor[2] end
  _G.Minimap = newWidget("Minimap", game)
  _G.Minimap.width = 140
  _G.Minimap.GetCenter = function() return 100, 100 end
  _G.Minimap.GetEffectiveScale = function() return 1 end
  _G.BisChecklistDB = nil
  _G.InCombatLockdown = function() return game.combat end
  _G.Enum = { TooltipDataType = { Item = 0 } }
  _G.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) t.postCall = fn end }
  _G.geterrorhandler = function() return function(err) t.errors[#t.errors + 1] = err end end
  -- The drop-down functions record what they were asked: Initialize calls the initialize function at once, as the
  -- client's does.
  t.menuButtons = {}
  if not opts.noDropDown then
    _G.UIDropDownMenu_Initialize = function(frame, fn)
      frame.initialize = fn
      t.menuButtons = {}
      fn(frame, 1)
    end
    _G.UIDropDownMenu_CreateInfo = function() return {} end
    _G.UIDropDownMenu_AddButton = function(info, level)
      info.level = level
      t.menuButtons[#t.menuButtons + 1] = info
    end
    _G.UIDropDownMenu_SetText = function(frame, text) frame.menuText = text end
    _G.UIDropDownMenu_SetWidth = function(frame, width) frame.menuWidth = width end
    _G.UIDropDownMenu_EnableDropDown = function(frame) frame.menuEnabled = true end
    _G.UIDropDownMenu_DisableDropDown = function(frame) frame.menuEnabled = false end
  end

  local skip = {}
  for _, file in ipairs(opts.skip or {}) do skip[file] = true end
  for _, file in ipairs(FILES) do
    if not skip[file] then
      assert(loadfile("BisChecklist/" .. file))("BisChecklist", t.ns)
      if file == "Data.lua" and not opts.realData then t.ns.Data.sources = opts.sources or fixtureSources() end
      if file == "WowApi.lua" then
        t.ns.Api.Print = function(msg) t.printed[#t.printed + 1] = msg end
      end
    end
  end
  -- As the game does: the saved settings arrive after the add-on's files have run (and before ADDON_LOADED).
  _G.BisChecklistDB = opts.saved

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
  -- The shown row for an item.
  function t.row(itemName)
    for _, f in ipairs(t.frames) do
      if type(rawget(f, "entry")) == "table" and f.entry.name == itemName and f.shown then return f end
    end
  end
  -- The shown rows, top to bottom.
  function t.rows()
    local list = {}
    for _, f in ipairs(t.frames) do
      if type(rawget(f, "entry")) == "table" and f.shown then list[#list + 1] = f end
    end
    table.sort(list, function(a, b) return a.points[1][5] > b.points[1][5] end)
    return list
  end
  -- The tab button for a source name.
  function t.tab(name)
    for _, f in ipairs(t.frames) do
      if type(rawget(f, "source")) == "table" and f.source.name == name then return f end
    end
  end
  function t.minimapButton()
    for _, f in ipairs(t.frames) do
      if rawget(f, "name") == "BisChecklistMinimapButton" then return f end
    end
  end
  -- Fires ADDON_LOADED for the add-on at every frame listening for it (Boot.lua's and UI.lua's).
  function t.addonLoaded()
    for _, f in ipairs(t.frames) do
      if f.events.ADDON_LOADED then f.scripts.OnEvent(f, "ADDON_LOADED", "BisChecklist") end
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
  -- The window's version drop-down.
  function t.menu()
    for _, f in ipairs(t.frames) do
      if rawget(f, "template") == DROPDOWN_TEMPLATE then return f end
    end
  end
  -- Opens the drop-down, as a click on it does when it is enabled: returns the buttons it lists.
  function t.openMenu()
    local menu = t.menu()
    assert.is_true(menu.menuEnabled, "the drop-down is disabled")
    t.menuButtons = {}
    menu.initialize(menu, 1)
    return t.menuButtons
  end
  -- Picks a version in the drop-down by its name, as a click on its button does.
  function t.pick(name)
    for _, info in ipairs(t.openMenu()) do
      if info.text == name then return info.func({}, info.arg1, info.arg2, info.checked) end
    end
    error("no version " .. name .. " in the drop-down")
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
      assert.are.same({ "Fixture Chain", "Alpha: Source unknown", "TODO: Fixture todo text" }, _G.GameTooltip.lines)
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
      assert.are.same({ "Best in slot (Alpha, Raid): Head" }, tip.lines)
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
      for _, entry in ipairs(t.ns.Data.sources[1].versions[1].list) do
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
      assert.are.equal(2, #t.rows())
      assert.are.equal(2, t.count(function(f) return type(rawget(f, "entry")) == "table" end))
      assert.are.same({ "BisChecklistFrame" }, _G.UISpecialFrames)
    end)

    it("lays each row out as one block: the slot level with the name, the source and TODO under it", function()
      local t = loadAddon()
      bis("")
      for _, name in ipairs({ "Fixture Hood", "Fixture Chain" }) do
        local r = t.row(name)
        assert.are.equal(r.slot.points[1][5], r.name.points[1][5], name)
        assert.is_true(r.source.points[1][5] < r.name.points[1][5], name)
        assert.are.equal(r.name.points[1][4], r.source.points[1][4], name)
        -- Everything inside the row, with room to spare at its foot.
        local lowest = r.source
        if r.todo.shown and r.todo.text ~= "" then lowest = r.todo end
        assert.is_true(-lowest.points[1][5] + lowest:GetStringHeight() < r.height, name)
      end
      local chain = t.row("Fixture Chain")
      assert.is_true(chain.todo.points[1][5] < chain.source.points[1][5])
      assert.is_false(t.row("Fixture Hood").todo.shown)
    end)

    it("stacks the rows with a gap, so a row's lines never run into the next one", function()
      local t = loadAddon()
      bis("")
      local list = t.rows()
      assert.are.equal(2, #list)
      local first, second = list[1], list[2]
      assert.are.equal("Fixture Hood", first.entry.name)
      assert.is_true(-second.points[1][5] > -first.points[1][5] + first.height)
    end)

    it("wraps a long source or TODO onto more lines and makes the row taller", function()
      local long = string.rep("A long TODO line that goes on. ", 12)
      local list = { { slot = "head", name = "Hood", itemID = 1, source = "Boss", todo = long } }
      local t = loadAddon({ sources = { oneList(list) } })
      bis("")
      local r = t.row("Hood")
      assert.is_true(r.todo.wordWrap)
      assert.is_true(r.source.wordWrap)
      assert.is_true(r.todo:GetStringHeight() > 12)
      assert.is_true(r.height > 3 * 12 + r.todo:GetStringHeight() - 12)
    end)

    it("reflows the rows to the new width when the window is resized, and saves the size", function()
      local link = "|cffa335ee|Hitem:101::::::::60:::::|h[Fixture Hood]|h|r"
      local t = loadAddon()
      t.game.names[101] = "Fixture Hood"
      t.game.links[101] = link
      t.game.counts[101] = 1
      bis("")
      local frame = t.mainFrame()
      local hood = t.row("Fixture Hood")
      local before = hood.source.width
      local status = hood.status.text
      assert.matches("In bags", status)
      frame.width = frame.width + 200
      frame.scripts.OnSizeChanged(frame)
      assert.are.equal(before + 200, hood.source.width)
      -- Only the layout changes: the link, the status and the summary stay.
      assert.are.equal(link, hood.name.text)
      assert.are.equal(status, hood.status.text)
      assert.matches("^Owned 1 of 2", t.header())
      local grip
      for _, f in ipairs(t.frames) do
        if rawget(f, "parent") == frame and f.scripts.OnMouseUp then grip = f end
      end
      grip.scripts.OnMouseUp(grip)
      assert.are.equal(frame.width, _G.BisChecklistDB.window.width)
    end)

    it("keeps a size reached when the window closes in mid-resize", function()
      local t = loadAddon()
      t.addonLoaded()
      bis("")
      local frame = t.mainFrame()
      frame.width, frame.height = 1000, 800
      frame:Hide()
      assert.are.equal(1000, _G.BisChecklistDB.window.width)
      assert.are.equal(800, _G.BisChecklistDB.window.height)
    end)

    it("does not leave the list scrolled past its end", function()
      local t = loadAddon()
      bis("")
      local scroll
      for _, f in ipairs(t.frames) do
        if f.kind == "ScrollFrame" then scroll = f end
      end
      scroll.scrolled = 500
      t.game.scrollRange = 60
      local frame = t.mainFrame()
      frame.width = frame.width + 100
      frame.scripts.OnSizeChanged(frame)
      assert.are.equal(60, scroll.scrolled)
    end)

    it("anchors the page line to the window's top edge, lets it wrap, and starts the list below it", function()
      local t = loadAddon()
      bis("")
      local frame = t.mainFrame()
      local info
      for _, fs in ipairs(frame.fontStrings) do
        if type(rawget(fs, "text")) == "string" and fs.text:find("^Alpha: Alpha BiS") then info = fs end
      end
      assert.is_table(info)
      assert.are.equal(2, #info.points)
      assert.are.equal("TOPLEFT", info.points[1][1])
      assert.are.equal("TOPRIGHT", info.points[2][1])
      assert.are.equal("TOPRIGHT", info.points[2][3])
      assert.are.equal(info.points[1][5], info.points[2][5])
      assert.is_true(info.wordWrap)
      local scroll
      for _, f in ipairs(t.frames) do
        if f.kind == "ScrollFrame" then scroll = f end
      end
      -- Two lines of page text (12 px each) fit between the page line's top and the list's top.
      assert.is_true(scroll.points[1][5] <= info.points[1][5] - 2 * 12)
    end)

    it("titles the window with the selected list", function()
      local t = loadAddon()
      bis("")
      local title = t.mainFrame().fontStrings[1]
      assert.are.equal("Best in slot: Affliction Warlock (Alpha: Alpha BiS)", title.text)
      t.tab("Beta").scripts.OnClick(t.tab("Beta"))
      assert.are.equal("Best in slot: Affliction Warlock (Beta: Beta BiS)", title.text)
    end)

    it("does not call the real Icy Veins pre-raid list a raid list", function()
      local t = loadAddon({ realData = true })
      bis("")
      local icy = t.tab("Icy Veins")
      icy.scripts.OnClick(icy)
      local title = t.mainFrame().fontStrings[1].text
      assert.matches("Pre%-Raid", title)
      assert.is_nil(title:find("(raid)", 1, true))
    end)

    it("opens at the saved size", function()
      local t = loadAddon({ saved = { window = { width = 900, height = 700 } } })
      bis("")
      assert.are.equal(900, t.mainFrame().width)
      assert.are.equal(700, t.mainFrame().height)
    end)

    it("puts the rows in a scrolling list", function()
      local t = loadAddon()
      bis("")
      local scroll
      for _, f in ipairs(t.frames) do
        if f.kind == "ScrollFrame" then scroll = f end
      end
      assert.is_table(scroll)
      assert.are.equal(scroll.scrollChild, t.row("Fixture Hood").parent)
      assert.is_true(scroll.scrollChild.height > 0)
    end)

    it("gives a row's text the standard font when its font template gave it none", function()
      local t = loadAddon()
      t.game.noFont = "GameFontDisableSmall"
      bis("")
      local r = t.row("Fixture Hood")
      assert.are.equal(_G.GameFontHighlightSmall, r.source.fontObject)
      assert.is_nil(rawget(r.name, "fontObject"))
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
      local ids = t.ns.Core.ItemIDs(t.ns.Data.sources[1].versions[1].list)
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
      assert.matches("a||cffff0000b", t.printed[2], 1, true)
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
      assert.matches("item 101: the game does not know this ID", t.printed[2])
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
      assert.matches("Head: Fixture Hood: item 101: not loaded yet", t.printed[2])
      assert.matches("Neck: Fixture Chain: no item ID in the list", t.printed[3])

      t.printed = {}
      t.game.names[101] = "Fixture Hood"
      bis("check")
      assert.matches("item 101: OK, Missing", t.printed[2])

      t.printed = {}
      t.game.names[101] = "Other|Hood"
      bis("check")
      assert.matches("the game calls it \"Other||Hood\"", t.printed[2], 1, true)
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
      assert.matches("item 101: the game does not know this ID", t.printed[2])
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
        return t.printed[2]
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
      assert.matches("Head: Fixture Hood %(Fixture Boss%) %[item ID 101 is not in the game%]", t.printed[2])
    end)

    it("says when it can't check an item", function()
      local t = loadAddon()
      t.game.countError[101] = "GetItemCount broke"
      bis("missing")
      assert.matches("Head: Fixture Hood %(Fixture Boss%) %[can't check whether you have it%]", t.all())
    end)

    it("says when you have everything", function()
      local sources = fixtureSources()
      sources[1].versions[1].list = { FIXTURE[1] }
      local t = loadAddon({ sources = sources })
      t.game.counts[101] = 1
      bis("missing")
      assert.are.same({ "Alpha: Alpha BiS, read 2026-12-01", "you have every item on the Alpha list." }, t.printed)
    end)

    it("uses the selected tab's list", function()
      local t = loadAddon()
      bis("")
      t.tab("Beta").scripts.OnClick(t.tab("Beta"))
      t.printed = {}
      bis("missing")
      assert.are.equal("Beta: Beta BiS, read 2026-12-02. Beta note", t.printed[1])
      assert.matches("^Head: Beta Cowl %(Beta Boss%)", t.printed[2])
      assert.is_nil(t.all():find("Fixture", 1, true))
    end)

    it("takes a list by key or name, in any case, or by the start of one", function()
      for _, arg in ipairs({ "beta", "Beta", "BE", " beta " }) do
        local t = loadAddon()
        bis("missing " .. arg)
        assert.matches("^Head: Beta Cowl", t.printed[2], arg)
        assert.is_true(t.game.requested[301], arg)
      end
    end)

    it("names the lists when it is given one that does not exist", function()
      local t = loadAddon()
      bis("missing gamma")
      assert.are.same({ "no list called \"gamma\". Lists: alpha, beta." }, t.printed)
    end)

    it("does not change the selected tab", function()
      local t = loadAddon()
      t.addonLoaded()
      bis("missing beta")
      assert.are.equal("alpha", _G.BisChecklistDB.source)
    end)
  end)

  describe("/bis check with a list", function()
    it("checks the list it is given", function()
      local t = loadAddon()
      t.game.names[301] = "Beta Cowl"
      bis("check icy")
      assert.are.same({ "no list called \"icy\". Lists: alpha, beta." }, t.printed)
      t.printed = {}
      bis("check beta")
      assert.are.equal("Head: Beta Cowl: item 301: OK, Missing", t.printed[2])
    end)
  end)

  describe("tabs", function()
    it("has a tab for each source, in order, along the top", function()
      local t = loadAddon()
      bis("")
      local alpha, beta = t.tab("Alpha"), t.tab("Beta")
      assert.are.equal(t.mainFrame(), alpha.parent)
      assert.are.equal(alpha.points[1][5], beta.points[1][5])
      assert.is_true(beta.points[1][4] > alpha.points[1][4])
    end)

    it("opens on the first tab, and shows the other list when its tab is clicked", function()
      local t = loadAddon()
      t.addonLoaded()
      bis("")
      assert.is_table(t.row("Fixture Hood"))
      assert.matches("^Alpha: Alpha BiS", t.mainFrame().fontStrings[3].text)
      local beta = t.tab("Beta")
      beta.scripts.OnClick(beta)
      assert.is_nil(t.row("Fixture Hood"))
      assert.are.equal(1, #t.rows())
      assert.are.equal("Beta Cowl", t.rows()[1].name.text)
      assert.matches("^Owned 0 of 1", t.header())
      assert.is_true(t.game.requested[301])
      assert.are.equal("beta", _G.BisChecklistDB.source)
    end)

    it("marks the selected tab", function()
      local t = loadAddon()
      bis("")
      assert.are.equal("Alpha", t.tab("Alpha").text)
      assert.matches("Beta", t.tab("Beta").text)
      assert.is_true(t.tab("Beta").text ~= "Beta")
      t.tab("Beta").scripts.OnClick(t.tab("Beta"))
      assert.are.equal("Beta", t.tab("Beta").text)
      assert.is_true(t.tab("Alpha").text ~= "Alpha")
    end)

    it("opens on the saved tab", function()
      local t = loadAddon({ saved = { source = "beta" } })
      t.addonLoaded()
      bis("")
      assert.are.equal("Beta Cowl", t.rows()[1].name.text)
    end)

    it("falls back to the first tab when the saved one is gone", function()
      local t = loadAddon({ saved = { source = "removed" } })
      t.addonLoaded()
      bis("")
      assert.are.equal("Fixture Hood", t.rows()[1].name.text)
      assert.are.equal("alpha", _G.BisChecklistDB.source)
    end)

    it("shows the source's page, address, date and note on hover", function()
      local t = loadAddon()
      bis("")
      local beta = t.tab("Beta")
      beta.scripts.OnEnter(beta)
      local lines = table.concat(_G.GameTooltip.lines, "\n")
      assert.matches("Beta BiS", lines, 1, true)
      assert.matches("https://beta.example/bis", lines, 1, true)
      assert.matches("2026-12-02", lines, 1, true)
      assert.matches("Beta note", lines, 1, true)
    end)

    it("adds a tooltip line for each list an item is on", function()
      local sources = fixtureSources()
      sources[2].versions[1].list = { { slot = "neck", name = "Fixture Hood", itemID = 101, source = "Beta Boss" } }
      local t = loadAddon({ sources = sources })
      local tip = newWidget("ItemTooltip")
      t.postCall(tip, { id = 101 })
      assert.are.same({ "Best in slot (Alpha, Raid): Head", "Best in slot (Beta, Raid): Neck" }, tip.lines)
    end)

    it("shows the real lists' tabs", function()
      local t = loadAddon({ realData = true })
      bis("")
      assert.is_table(t.tab("Wowhead"))
      assert.is_table(t.tab("Icy Veins"))
    end)
  end)

  describe("versions", function()
    local function texts(buttons)
      local list = {}
      for i, info in ipairs(buttons) do list[i] = info.text end
      return list
    end

    local function checked(buttons)
      local list = {}
      for i, info in ipairs(buttons) do list[i] = info.checked == true end
      return list
    end

    local function info(t) return t.mainFrame().fontStrings[3].text end
    local function title(t) return t.mainFrame().fontStrings[1].text end
    local function rowNames(t)
      local list = {}
      for i, r in ipairs(t.rows()) do list[i] = r.name.text end
      return list
    end

    it("puts the drop-down between the tabs and the summary", function()
      local t = loadAddon()
      bis("")
      local menu, tab = t.menu(), t.tab("Alpha")
      assert.is_table(menu)
      assert.are.equal(t.mainFrame(), menu.parent)
      assert.is_string(rawget(menu, "name"))
      local y = menu.points[1][5]
      assert.is_true(y <= tab.points[1][5] - tab.height)
      -- The drop-down template is about 32 px tall: the summary starts below it.
      assert.is_true(t.headerString().points[1][3] <= y - 32)
    end)

    it("joins the page and the notes with single full stops, even when a note ends in one", function()
      local sources = fixtureSources()
      sources[2].note = "Beta note."
      sources[2].versions[2].note = "Pre-raid note..."
      local t = loadAddon({ sources = sources, saved = { source = "beta", versions = { beta = "preraid" } } })
      t.addonLoaded()
      bis("")
      assert.are.equal("Beta: Beta Pre-Raid BiS, read 2026-12-03. Pre-raid note. Beta note", info(t))
      assert.is_nil(info(t):find("..", 1, true))
      t.printed = {}
      bis("missing")
      assert.are.equal("Beta: Beta Pre-Raid BiS, read 2026-12-03. Pre-raid note. Beta note", t.printed[1])
    end)

    -- The page line holds two lines. At the default width, with 6 px a letter (as the stub font strings measure),
    -- every real version's page line must wrap, word by word, into two lines.
    it("fits every real version's page line into two lines at the default window width", function()
      local data = loadAddon({ realData = true }).ns.Data
      for _, source in ipairs(data.sources) do
        for _, version in ipairs(source.versions) do
          local t = loadAddon({ realData = true,
            saved = { source = source.key, versions = { [source.key] = version.key } } })
          t.addonLoaded()
          bis("")
          local frame, fs = t.mainFrame(), t.mainFrame().fontStrings[3]
          local perLine = math.floor((frame.width - fs.points[1][4] + fs.points[2][4]) / 6)
          local lines, used = 1, 0
          for word in fs.text:gmatch("%S+") do
            local need = used == 0 and #word or used + 1 + #word
            if need > perLine then
              lines, used = lines + 1, #word
            else
              used = need
            end
          end
          assert.is_true(lines <= 2, fs.text)
          assert.is_nil(fs.text:find("..", 1, true), fs.text)
        end
      end
    end)

    it("shows a source's only version greyed out, by name, so it can't be opened", function()
      local t = loadAddon()
      bis("")
      local menu = t.menu()
      assert.are.equal("Raid", menu.menuText)
      assert.is_false(menu.menuEnabled)
    end)

    it("enables the drop-down for a source with several versions, lists them all and marks the chosen one", function()
      local t = loadAddon()
      bis("")
      t.tab("Beta").scripts.OnClick(t.tab("Beta"))
      local menu = t.menu()
      assert.are.equal("Raid", menu.menuText)
      assert.is_true(menu.menuEnabled)
      local buttons = t.openMenu()
      assert.are.same({ "Raid", "Pre-Raid" }, texts(buttons))
      assert.are.same({ true, false }, checked(buttons))
      t.tab("Alpha").scripts.OnClick(t.tab("Alpha"))
      assert.is_false(menu.menuEnabled)
      assert.are.equal("Raid", menu.menuText)
    end)

    it("redraws the rows, summary, page line, title and tab tooltip from the version chosen, and saves it", function()
      local t = loadAddon()
      t.addonLoaded()
      bis("")
      t.tab("Beta").scripts.OnClick(t.tab("Beta"))
      t.game.counts[302] = 1
      t.pick("Pre-Raid")
      assert.are.same({ "Beta Hat", "Beta Beads" }, rowNames(t))
      assert.matches("^Owned 1 of 2", t.header())
      assert.are.equal("Beta: Beta Pre-Raid BiS, read 2026-12-03. Pre-raid note. Beta note", info(t))
      assert.are.equal("Best in slot: Affliction Warlock (Beta: Beta Pre-Raid BiS)", title(t))
      assert.are.equal("Pre-Raid", t.menu().menuText)
      assert.are.same({ false, true }, checked(t.openMenu()))
      assert.is_true(t.game.requested[302])
      assert.is_true(t.game.requested[303])
      assert.are.equal("preraid", _G.BisChecklistDB.versions.beta)
      assert.are.equal("beta", _G.BisChecklistDB.source)
      local beta = t.tab("Beta")
      beta.scripts.OnEnter(beta)
      local lines = table.concat(_G.GameTooltip.lines, "\n")
      for _, text in ipairs({ "Beta Pre-Raid BiS", "https://beta.example/preraid", "2026-12-03", "Pre-raid note",
        "Beta note" }) do
        assert.matches(text, lines, 1, true)
      end
      assert.is_nil(lines:find("https://beta.example/bis", 1, true))
    end)

    it("keeps each tab's choice when switching tabs", function()
      local t = loadAddon()
      bis("")
      t.tab("Beta").scripts.OnClick(t.tab("Beta"))
      t.pick("Pre-Raid")
      t.tab("Alpha").scripts.OnClick(t.tab("Alpha"))
      assert.are.same({ "Fixture Hood", "Fixture Chain" }, rowNames(t))
      assert.are.equal("Raid", t.menu().menuText)
      t.tab("Beta").scripts.OnClick(t.tab("Beta"))
      assert.are.same({ "Beta Hat", "Beta Beads" }, rowNames(t))
      assert.are.equal("Pre-Raid", t.menu().menuText)
      assert.matches("^Beta: Beta Pre%-Raid BiS", info(t))
    end)

    it("opens on the saved version after a reload, and on the first when the saved one is gone", function()
      local t = loadAddon({ saved = { source = "beta", versions = { beta = "preraid" } } })
      t.addonLoaded()
      bis("")
      assert.are.same({ "Beta Hat", "Beta Beads" }, rowNames(t))
      assert.are.equal("Pre-Raid", t.menu().menuText)
      assert.are.equal("Best in slot: Affliction Warlock (Beta: Beta Pre-Raid BiS)", title(t))

      t = loadAddon({ saved = { source = "beta", versions = { beta = "fullraid" } } })
      t.addonLoaded()
      bis("")
      assert.are.same({ "Beta Cowl" }, rowNames(t))
      assert.are.equal("Raid", t.menu().menuText)
      assert.are.equal("raid", _G.BisChecklistDB.versions.beta)
    end)

    it("counts the chosen version in the minimap button's tooltip", function()
      local t = loadAddon({ saved = { source = "beta", versions = { beta = "preraid" } } })
      t.addonLoaded()
      t.game.counts[303] = 1
      local b = t.minimapButton()
      b.scripts.OnEnter(b)
      assert.are.equal("Owned 1 of 2 (Beta, Pre-Raid)", _G.GameTooltip.lines[2])
    end)

    it("prints the chosen version in /bis missing, for the selected tab or the list named", function()
      local t = loadAddon({ saved = { source = "beta", versions = { beta = "preraid" } } })
      t.addonLoaded()
      bis("missing")
      assert.are.equal("Beta: Beta Pre-Raid BiS, read 2026-12-03. Pre-raid note. Beta note", t.printed[1])
      assert.matches("^Head: Beta Hat %(Beta Vendor%)", t.printed[2])
      assert.matches("^Neck: Beta Beads %(Beta Quest%)", t.printed[3])
      assert.is_true(t.game.requested[302])
      assert.is_nil(t.all():find("Beta Cowl", 1, true))

      t = loadAddon({ saved = { source = "alpha", versions = { beta = "preraid" } } })
      t.addonLoaded()
      bis("missing beta")
      assert.matches("^Head: Beta Hat", t.printed[2])
      assert.is_nil(t.all():find("Beta Cowl", 1, true))
    end)

    it("checks the chosen version in /bis check, for the selected tab or the list named", function()
      local t = loadAddon({ saved = { source = "alpha", versions = { beta = "preraid" } } })
      t.addonLoaded()
      t.game.names[302] = "Beta Hat"
      bis("check beta")
      assert.are.equal("Beta: Beta Pre-Raid BiS, read 2026-12-03. Pre-raid note. Beta note", t.printed[1])
      assert.are.equal("Head: Beta Hat: item 302: OK, Missing", t.printed[2])

      t = loadAddon({ saved = { source = "beta", versions = { beta = "preraid" } } })
      t.addonLoaded()
      t.game.names[302] = "Beta Hat"
      bis("check")
      assert.are.equal("Head: Beta Hat: item 302: OK, Missing", t.printed[2])
    end)

    it("gives an item tooltip one line per source, from its chosen version, naming the version", function()
      local sources = fixtureSources()
      sources[2].versions[2].list = { { slot = "neck", name = "Fixture Hood", itemID = 101, source = "Beta Boss" } }
      local t = loadAddon({ sources = sources })
      local tip = newWidget("ItemTooltip")
      t.postCall(tip, { id = 101 })
      assert.are.same({ "Best in slot (Alpha, Raid): Head" }, tip.lines)

      t = loadAddon({ sources = sources, saved = { versions = { beta = "preraid" } } })
      t.addonLoaded()
      tip = newWidget("ItemTooltip")
      t.postCall(tip, { id = 101 })
      assert.are.same({ "Best in slot (Alpha, Raid): Head", "Best in slot (Beta, Pre-Raid): Neck" }, tip.lines)
    end)

    -- A client with no usable drop-down: the version's name shows as plain text, and nothing is reported.
    local function plainText(t)
      for i, fs in ipairs(t.mainFrame().fontStrings) do
        if i > 3 and type(rawget(fs, "text")) == "string" then return fs end
      end
    end

    it("shows the saved version's name as plain text when the client has no drop-down functions", function()
      local t = loadAddon({ noDropDown = true, saved = { source = "beta", versions = { beta = "preraid" } } })
      t.addonLoaded()
      bis("")
      assert.is_true(t.mainFrame():IsShown())
      assert.is_nil(t.menu())
      assert.are.equal("Pre-Raid", plainText(t).text)
      assert.are.same({ "Beta Hat", "Beta Beads" }, rowNames(t))
      t.tab("Alpha").scripts.OnClick(t.tab("Alpha"))
      assert.are.equal("Raid", plainText(t).text)
      assert.is_nil(t.all():find("error", 1, true))
      assert.are.same({}, t.errors)
    end)

    it("shows the first version's name as plain text when the client refuses the drop-down's template", function()
      local t = loadAddon()
      t.game.failDropDown = true
      t.addonLoaded()
      bis("")
      t.tab("Beta").scripts.OnClick(t.tab("Beta"))
      assert.is_true(t.mainFrame():IsShown())
      assert.is_nil(t.menu())
      assert.are.equal("Raid", plainText(t).text)
      assert.are.same({ "Beta Cowl" }, rowNames(t))
      assert.is_nil(t.all():find("error", 1, true))
    end)
  end)

  describe("item links", function()
    local LINK = "|cffa335ee|Hitem:101::::::::60:::::|h[Fixture Hood]|h|r"

    it("shows the item's link once the game has loaded it", function()
      local t = loadAddon()
      t.game.names[101] = "Fixture Hood"
      t.game.quality[101] = 4
      t.game.links[101] = LINK
      bis("")
      assert.are.equal(LINK, t.row("Fixture Hood").name.text)
    end)

    it("keeps the list's name until the item loads", function()
      local t = loadAddon()
      t.game.links[101] = LINK -- a link with no name loaded is not trusted
      bis("")
      assert.are.equal("Fixture Hood", t.row("Fixture Hood").name.text)
    end)

    it("shows the list's own tooltip for an item the game has not loaded", function()
      local t = loadAddon()
      local asked = false
      _G.GameTooltip.SetItemByID = function() asked = true end
      bis("")
      local hood = t.row("Fixture Hood")
      hood.scripts.OnEnter(hood)
      assert.is_false(asked)
      assert.are.equal("Fixture Hood", _G.GameTooltip.lines[1])
      assert.are.equal("Alpha: Fixture Boss", _G.GameTooltip.lines[2])
    end)

    it("shows the game's tooltip for the item on hover, with the list's lines under it", function()
      local t = loadAddon()
      t.game.names[101] = "Fixture Hood"
      local shown
      _G.GameTooltip.SetItemByID = function(_, id) shown = id end
      bis("")
      local hood = t.row("Fixture Hood")
      hood.scripts.OnEnter(hood)
      assert.are.equal(101, shown)
      assert.are.equal(" ", _G.GameTooltip.lines[1])
      assert.are.equal("Alpha: Fixture Boss", _G.GameTooltip.lines[2])
    end)

    it("falls back to the link when the tooltip has no SetItemByID", function()
      local t = loadAddon()
      local shown
      _G.GameTooltip.SetItemByID = false -- the stub answers every method, so false stands for none
      _G.GameTooltip.SetHyperlink = function(_, link) shown = link end
      t.game.names[101] = "Fixture Hood"
      t.game.links[101] = LINK
      bis("")
      local hood = t.row("Fixture Hood")
      hood.scripts.OnEnter(hood)
      assert.are.equal(LINK, shown)
    end)

    it("does not ask the game's tooltip about an ID the game turned down", function()
      local t = loadAddon()
      local asked = false
      _G.GameTooltip.SetItemByID = function() asked = true end
      bis("")
      t.send("ITEM_DATA_LOAD_RESULT", 101, false)
      local hood = t.row("Fixture Hood")
      hood.scripts.OnEnter(hood)
      assert.is_false(asked)
      assert.are.equal("Fixture Hood", _G.GameTooltip.lines[1])
      assert.matches("does not know this item ID", table.concat(_G.GameTooltip.lines, "\n"))
    end)

    it("puts the link in chat on shift-click", function()
      local t = loadAddon()
      t.game.names[101] = "Fixture Hood"
      t.game.links[101] = LINK
      t.game.chatOpen = true
      bis("")
      local hood = t.row("Fixture Hood")
      t.game.modifier = "shift"
      hood.scripts.OnClick(hood, "LeftButton")
      assert.are.same({ LINK }, t.game.chat)
    end)

    it("says to open a chat line when none is open", function()
      local t = loadAddon()
      t.game.names[101] = "Fixture Hood"
      t.game.links[101] = LINK
      bis("")
      local hood = t.row("Fixture Hood")
      t.game.modifier = "shift"
      hood.scripts.OnClick(hood, "LeftButton")
      assert.are.same({}, t.game.chat)
      assert.matches("open a chat line first", t.all())
    end)

    it("opens the dressing room on ctrl-click", function()
      local t = loadAddon()
      t.game.names[101] = "Fixture Hood"
      t.game.links[101] = LINK
      bis("")
      local hood = t.row("Fixture Hood")
      t.game.modifier = "ctrl"
      hood.scripts.OnClick(hood, "LeftButton")
      assert.are.same({ LINK }, t.game.dressed)
    end)

    it("says so when the client has no dressing room", function()
      local t = loadAddon()
      _G.DressUpItemLink = nil
      t.game.names[101] = "Fixture Hood"
      t.game.links[101] = LINK
      bis("")
      local hood = t.row("Fixture Hood")
      t.game.modifier = "ctrl"
      hood.scripts.OnClick(hood, "LeftButton")
      assert.matches("no dressing room", t.all())
    end)

    it("does nothing on a plain click, and says why a modified click has no link yet", function()
      local t = loadAddon()
      bis("")
      local hood = t.row("Fixture Hood")
      hood.scripts.OnClick(hood, "LeftButton")
      assert.are.same({}, t.printed)
      t.game.modifier = "shift"
      hood.scripts.OnClick(hood, "LeftButton")
      assert.matches("Fixture Hood: the game has not loaded this item", t.all())
      local chain = t.row("Fixture Chain")
      t.printed = {}
      chain.scripts.OnClick(chain, "LeftButton")
      assert.are.same({}, t.printed)
    end)
  end)

  describe("minimap button", function()
    local function button(t)
      t.addonLoaded()
      return t.minimapButton()
    end

    it("is made on the minimap once the add-on has loaded", function()
      local t = loadAddon()
      assert.is_nil(t.minimapButton())
      local b = button(t)
      assert.is_table(b)
      assert.are.equal(_G.Minimap, b.parent)
      assert.is_true(b.shown)
    end)

    it("opens and closes the window on click", function()
      local t = loadAddon()
      local b = button(t)
      b.scripts.OnClick(b, "LeftButton")
      assert.is_true(t.mainFrame():IsShown())
      b.scripts.OnClick(b, "LeftButton")
      assert.is_false(t.mainFrame():IsShown())
    end)

    it("does not open the window in combat", function()
      local t = loadAddon()
      local b = button(t)
      t.game.combat = true
      b.scripts.OnClick(b, "LeftButton")
      assert.is_nil(t.mainFrame())
      assert.matches("out of combat only", t.all())
    end)

    it("names the add-on and says how much of the selected list you own", function()
      local t = loadAddon()
      local b = button(t)
      t.game.counts[101] = 1
      b.scripts.OnEnter(b)
      assert.are.equal("BiS Checklist", _G.GameTooltip.lines[1])
      assert.are.equal("Owned 1 of 2 (Alpha, Raid)", _G.GameTooltip.lines[2])
      t.game.combat = true
      _G.GameTooltip.lines = {}
      b.scripts.OnEnter(b)
      assert.are.same({ "BiS Checklist", "Out of combat only." }, _G.GameTooltip.lines)
    end)

    it("sits at the saved angle on the minimap's edge", function()
      local t = loadAddon({ saved = { minimap = { angle = 90 } } })
      local b = button(t)
      local p = b.points[#b.points]
      assert.are.equal(_G.Minimap, p[2])
      assert.is_true(math.abs(p[4]) < 0.001)
      assert.are.equal(80, p[5]) -- half the minimap's 140 px, plus 10
    end)

    it("follows the cursor round the edge while dragged, and saves where it is left", function()
      local t = loadAddon()
      local b = button(t)
      b.scripts.OnDragStart(b)
      t.game.cursor = { 100, 200 } -- straight above the minimap's centre (100, 100)
      b.scripts.OnUpdate(b)
      assert.are.equal(90, _G.BisChecklistDB.minimap.angle)
      t.game.cursor = { 0, 100 } -- straight left
      b.scripts.OnUpdate(b)
      b.scripts.OnDragStop(b)
      assert.are.equal(180, _G.BisChecklistDB.minimap.angle)
      assert.is_nil(b.scripts.OnUpdate)
      local p = b.points[#b.points]
      assert.are.equal(-80, p[4])
    end)

    it("hides and shows with /bis minimap, and the choice is saved", function()
      local t = loadAddon()
      local b = button(t)
      bis("minimap")
      assert.is_false(b.shown)
      assert.is_true(_G.BisChecklistDB.minimap.hide)
      assert.matches("minimap button hidden", t.all())
      bis("minimap")
      assert.is_true(b.shown)
      bis("minimap hide")
      bis("minimap hide")
      assert.is_false(b.shown)
      bis("minimap show")
      assert.is_true(b.shown)
      assert.is_false(_G.BisChecklistDB.minimap.hide)
    end)

    it("stays hidden after a reload when it was hidden", function()
      local t = loadAddon({ saved = { minimap = { hide = true } } })
      t.addonLoaded()
      assert.is_nil(t.minimapButton())
      bis("minimap")
      assert.is_true(t.minimapButton().shown)
    end)

    it("says so when the client has no minimap", function()
      local t = loadAddon()
      _G.Minimap = nil
      t.addonLoaded()
      bis("minimap show")
      assert.matches("no minimap", t.all())
    end)
  end)

  describe("item icons", function()
    local LINK = "|cffa335ee|Hitem:101::::::::60:::::|h[Fixture Hood]|h|r"

    it("shows each item's icon, from its ID, before the item has loaded", function()
      local t = loadAddon()
      t.game.icons[101] = 135000
      bis("")
      assert.are.equal(135000, t.row("Fixture Hood").icon.texture)
      assert.is_nil(t.game.names[101])
    end)

    it("shows the question mark for an entry with no item ID", function()
      local t = loadAddon()
      bis("")
      assert.are.equal(134400, t.row("Fixture Chain").icon.texture)
    end)

    it("shows the question mark once the game turns the ID down", function()
      local t = loadAddon()
      t.game.icons[101] = 135000
      bis("")
      t.send("ITEM_DATA_LOAD_RESULT", 101, false)
      assert.are.equal(134400, t.row("Fixture Hood").icon.texture)
    end)

    it("shows the question mark when the game gives no icon, or reading it fails", function()
      local t = loadAddon()
      bis("")
      assert.are.equal(134400, t.row("Fixture Hood").icon.texture)
      _G.C_Item.GetItemIconByID = function() error("icons broke") end
      t.ns.Refresh()
      t.ns.Refresh()
      assert.are.equal(134400, t.row("Fixture Hood").icon.texture)
      -- Once a session, under one label, however many items and refreshes fail.
      local n = 0
      for _, line in ipairs(t.printed) do
        if line:find("error while reading item icons", 1, true) then n = n + 1 end
      end
      assert.are.equal(1, n)
      assert.matches("error while reading item icons: .*icons broke", t.all())
      assert.is_nil(t.all():find("icon of item", 1, true))
      assert.are.equal("Fixture Hood", t.row("Fixture Hood").name.text)
    end)

    it("sits left of the name, level with it, and the row is tall enough for it", function()
      local t = loadAddon()
      bis("")
      local r = t.row("Fixture Hood")
      local icon, name = r.icon.points[1], r.name.points[1]
      assert.are.equal(r, icon[2])
      assert.are.equal(name[5], icon[5])
      assert.is_true(icon[4] > r.slot.points[1][4] + r.slot.width - 1)
      assert.is_true(name[4] >= icon[4] + r.icon.width)
      assert.are.equal(name[4], r.source.points[1][4])
      assert.is_true(r.icon.width >= 24 and r.icon.width <= 28)
      assert.are.equal(r.icon.width, r.icon.height)
      assert.is_true(r.height >= -icon[5] + r.icon.height)
      -- The next row starts below this one's icon.
      local list = t.rows()
      assert.is_true(-list[2].points[1][5] >= -list[1].points[1][5] + r.height)
    end)

    it("is part of the row, so hovering and clicking it work as on the row", function()
      local t = loadAddon()
      t.game.names[101] = "Fixture Hood"
      t.game.links[101] = LINK
      t.game.chatOpen = true
      bis("")
      local r = t.row("Fixture Hood")
      -- A texture drawn by the row button: the button takes the mouse over it.
      assert.are.equal(r, r.icon.owner)
      assert.is_nil(rawget(r.icon, "scripts").OnEnter)
      r.scripts.OnEnter(r)
      assert.is_true(_G.GameTooltip:IsShown())
      t.game.modifier = "shift"
      r.scripts.OnClick(r, "LeftButton")
      assert.are.same({ LINK }, t.game.chat)
    end)
  end)

  describe("clicks and commands", function()
    local LINK = "|cffa335ee|Hitem:101::::::::60:::::|h[Fixture Hood]|h|r"

    it("says the client can't put links in chat when it has no ChatEdit_InsertLink", function()
      local t = loadAddon()
      _G.ChatEdit_InsertLink = nil
      t.game.names[101] = "Fixture Hood"
      t.game.links[101] = LINK
      bis("")
      local hood = t.row("Fixture Hood")
      t.game.modifier = "shift"
      hood.scripts.OnClick(hood, "LeftButton")
      assert.matches("can't put links in chat", t.all())
      assert.is_nil(t.all():find("open a chat line", 1, true))
    end)

    it("says an item the game turned down has no link", function()
      local t = loadAddon()
      bis("")
      t.send("ITEM_DATA_LOAD_RESULT", 101, false)
      local hood = t.row("Fixture Hood")
      t.game.modifier = "shift"
      hood.scripts.OnClick(hood, "LeftButton")
      assert.matches("Fixture Hood: item ID 101 is not in the game", t.all())
    end)

    it("prints a click's error every time, as for a typed command", function()
      local t = loadAddon()
      bis("")
      local hood = t.row("Fixture Hood")
      t.game.modifier = "shift"
      _G.IsShiftKeyDown = function() error("keys broke") end
      hood.scripts.OnClick(hood, "LeftButton")
      hood.scripts.OnClick(hood, "LeftButton")
      local n = 0
      for _, line in ipairs(t.printed) do
        if line:find("error while clicking a row", 1, true) then n = n + 1 end
      end
      assert.are.equal(2, n)
    end)

    local function countLines(t, text)
      local n = 0
      for _, line in ipairs(t.printed) do
        if line:find(text, 1, true) then n = n + 1 end
      end
      return n
    end

    it("goes back to printing automatic errors once after a row click", function()
      local t = loadAddon()
      bis("")
      local hood = t.row("Fixture Hood")
      hood.scripts.OnClick(hood, "LeftButton")
      t.game.countError[101] = "GetItemCount broke"
      t.printed = {}
      t.send("BAG_UPDATE_DELAYED")
      t.send("BAG_UPDATE_DELAYED")
      assert.are.equal(1, countLines(t, "error while counting item 101"))
    end)

    it("says the link could not be read when reading the item's name fails", function()
      local t = loadAddon()
      bis("")
      t.game.nameError[101] = "names broke"
      local hood = t.row("Fixture Hood")
      t.game.modifier = "shift"
      t.printed = {}
      hood.scripts.OnClick(hood, "LeftButton")
      assert.matches("error while reading the name of item 101: .*names broke", t.all())
      assert.matches("Fixture Hood: could not read its link", t.all())
      assert.is_nil(t.all():find("has not loaded", 1, true))
    end)

    it("says when the game gives no link for a loaded item", function()
      local t = loadAddon()
      t.game.names[101] = "Fixture Hood"
      t.game.chatOpen = true
      bis("")
      local hood = t.row("Fixture Hood")
      t.game.modifier = "shift"
      hood.scripts.OnClick(hood, "LeftButton")
      assert.matches("Fixture Hood: the game gives no link for this item", t.all())
      assert.are.same({}, t.game.chat)
    end)

    it("prints a tab click's own failure every time, and the list's automatic errors once", function()
      local t = loadAddon()
      bis("")
      local beta = t.tab("Beta")
      local refresh = t.ns.Refresh
      t.ns.Refresh = function() error("refresh broke") end
      t.printed = {}
      beta.scripts.OnClick(beta)
      beta.scripts.OnClick(beta)
      assert.are.equal(2, countLines(t, "error while switching lists: "))
      t.ns.Refresh = refresh
      t.game.countError[301] = "GetItemCount broke"
      t.printed = {}
      beta.scripts.OnClick(beta)
      t.tab("Alpha").scripts.OnClick(t.tab("Alpha"))
      beta.scripts.OnClick(beta)
      assert.are.equal(1, countLines(t, "error while counting item 301"))
    end)

    it("prints a minimap click's own failure every time, and the window's automatic errors once", function()
      local t = loadAddon()
      t.addonLoaded()
      local b = t.minimapButton()
      t.game.failFont = "GameFontDisableSmall"
      b.scripts.OnClick(b, "LeftButton")
      b.scripts.OnClick(b, "LeftButton")
      assert.are.equal(2, countLines(t, "error while opening the window: "))
      t.game.failFont = nil
      t.game.countError[101] = "GetItemCount broke"
      t.printed = {}
      b.scripts.OnClick(b, "LeftButton") -- opens
      b.scripts.OnClick(b, "LeftButton") -- closes
      b.scripts.OnClick(b, "LeftButton") -- opens again
      assert.is_true(t.mainFrame():IsShown())
      assert.are.equal(1, countLines(t, "error while counting item 101"))
    end)

    describe("dressing room", function()
      local LINK2 = "|cffa335ee|Hitem:401::::::::60:::::|h[Fixture Trinket]|h|r"
      local function trinketSources()
        local sources = fixtureSources()
        sources[1].versions[1].list = { { slot = "trinket1", name = "Fixture Trinket", itemID = 401, source = "Boss" },
          { slot = "head", name = "Fixture Hood", itemID = 101, source = "Fixture Boss" } }
        return sources
      end

      it("does not offer it in a neck, ring or trinket row's tooltip", function()
        local sources = fixtureSources()
        local slots = { "neck", "finger1", "finger2", "trinket1", "trinket2" }
        local list = { { slot = "head", name = "Fixture Hood", itemID = 101, source = "Fixture Boss" } }
        sources[1].versions[1].list = list
        for i, slot in ipairs(slots) do
          list[#list + 1] =
            { slot = slot, name = "Fixture " .. slot, itemID = 400 + i, source = "Boss" }
        end
        local t = loadAddon({ sources = sources })
        bis("")
        for _, slot in ipairs(slots) do
          _G.GameTooltip.lines = {}
          local row = t.row("Fixture " .. slot)
          row.scripts.OnEnter(row)
          local lines = table.concat(_G.GameTooltip.lines, "\n")
          assert.matches("Shift-click: link in chat.", lines, 1, true)
          assert.is_nil(lines:find("Ctrl-click", 1, true), slot .. " offers the dressing room")
        end
        _G.GameTooltip.lines = {}
        local hood = t.row("Fixture Hood")
        hood.scripts.OnEnter(hood)
        assert.matches("Ctrl-click: dressing room.", table.concat(_G.GameTooltip.lines, "\n"), 1, true)
      end)

      it("says so when the dressing room can't show the item", function()
        local t = loadAddon({ sources = trinketSources() })
        t.game.names[401] = "Fixture Trinket"
        t.game.links[401] = LINK2
        _G.DressUpItemLink = function() return false end
        bis("")
        local trinket = t.row("Fixture Trinket")
        t.game.modifier = "ctrl"
        trinket.scripts.OnClick(trinket, "LeftButton")
        assert.matches("Fixture Trinket: the dressing room can't show this item", t.all())
        assert.is_nil(t.all():find("no dressing room", 1, true))
      end)
    end)

    it("reports each different icon failure, with the item ID and stack for the error handler", function()
      local t = loadAddon()
      t.game.icons[101] = 135000
      bis("")
      local fail = "first broke"
      _G.C_Item.GetItemIconByID = function() error(fail, 0) end
      t.errors = {}
      t.ns.Refresh()
      t.ns.Refresh()
      fail = "second broke"
      t.ns.Refresh()
      assert.are.equal(1, countLines(t, "error while reading item icons: first broke"))
      assert.are.equal(1, countLines(t, "error while reading item icons: second broke"))
      assert.matches("^BiS Checklist: error while reading item icons: first broke\nitem 101\n", t.errors[1])
      assert.is_true(#t.errors[1] > #"BiS Checklist: error while reading item icons: first broke\nitem 101\n")
    end)

    it("prints usage for an unknown /bis minimap argument, and changes nothing", function()
      local t = loadAddon()
      t.addonLoaded()
      local b = t.minimapButton()
      for _, arg in ipairs({ "shwo", "help" }) do
        t.printed = {}
        bis("minimap " .. arg)
        assert.matches("^commands: /bis", t.printed[1], arg)
        assert.is_true(b.shown, arg)
        assert.is_false(_G.BisChecklistDB.minimap.hide, arg)
      end
    end)

    it("prints a failed link read on every click, and says the link could not be read", function()
      local t = loadAddon()
      t.game.names[101] = "Fixture Hood"
      _G.GetItemInfo = function() error("links broke") end
      bis("")
      local hood = t.row("Fixture Hood")
      t.game.modifier = "shift"
      t.printed = {}
      hood.scripts.OnClick(hood, "LeftButton")
      hood.scripts.OnClick(hood, "LeftButton")
      local errors, said = 0, 0
      for _, line in ipairs(t.printed) do
        if line:find("error while reading the link of item 101", 1, true) then errors = errors + 1 end
        if line:find("Fixture Hood: could not read its link", 1, true) then said = said + 1 end
      end
      assert.are.equal(2, errors)
      assert.are.equal(2, said)
      assert.is_nil(t.all():find("has not loaded", 1, true))
    end)

    it("names the list's item in the game's tooltip when the game names it differently", function()
      local t = loadAddon()
      t.game.names[101] = "Other Hood"
      _G.GameTooltip.SetItemByID = function() end
      bis("")
      local hood = t.row("Fixture Hood")
      hood.scripts.OnEnter(hood)
      assert.are.equal("List name: Fixture Hood", _G.GameTooltip.lines[2])
      _G.GameTooltip.lines = {}
      t.game.names[101] = "Fixture Hood"
      hood.scripts.OnEnter(hood)
      assert.is_nil(table.concat(_G.GameTooltip.lines, "\n"):find("List name", 1, true))
    end)

    it("prints usage for an unknown command, and does not open the window", function()
      local t = loadAddon()
      bis("frobnicate")
      assert.is_nil(t.mainFrame())
      assert.matches("^commands: /bis", t.printed[1])
      assert.matches("Lists: alpha, beta%.", t.printed[1])
    end)

    it("catches an error while finding the list a command names", function()
      local t = loadAddon()
      t.ns.Core.FindSource = function() error("find broke") end
      assert.has_no.errors(function() bis("missing beta") end)
      assert.matches("error while listing missing items: .*find broke", t.all())
    end)

    it("still says OK in /bis check when reading the link fails", function()
      local t = loadAddon()
      t.game.names[101] = "Fixture Hood"
      _G.GetItemInfo = function() error("links broke") end
      bis("check")
      assert.matches("Head: Fixture Hood: item 101: OK, Missing", t.all())
      assert.matches("error while reading the link of item 101: .*links broke", t.all())
      t.printed = {}
      t.game.names[101] = "Other Hood"
      bis("check")
      assert.matches("the game calls it \"Other Hood\", Missing", t.all(), 1, true)
    end)
  end)

  describe("minimap button, more", function()
    it("says how many items it can't check", function()
      local t = loadAddon()
      t.addonLoaded()
      local b = t.minimapButton()
      t.game.countError[101] = "GetItemCount broke"
      b.scripts.OnEnter(b)
      assert.are.equal("Owned 0 of 2 (Alpha, Raid), can't check 1", _G.GameTooltip.lines[2])
    end)

    it("stops following the cursor when hidden mid-drag", function()
      local t = loadAddon()
      t.addonLoaded()
      local b = t.minimapButton()
      b.scripts.OnDragStart(b)
      assert.is_function(b.scripts.OnUpdate)
      bis("minimap hide")
      assert.is_nil(b.scripts.OnUpdate)
    end)

    it("tries its setup again after a failure, with the same frame", function()
      local t = loadAddon()
      t.game.failButtonDrag = true
      t.addonLoaded()
      assert.matches("error while making the minimap button: .*no drag", t.all())
      local made = t.count(function(f) return rawget(f, "name") == "BisChecklistMinimapButton" end)
      assert.are.equal(1, made)
      local b
      for _, f in ipairs(t.frames) do
        if rawget(f, "name") == "BisChecklistMinimapButton" then b = f end
      end
      b.RegisterForDrag = function(self, button) self.drag = button end
      bis("minimap show")
      assert.matches("minimap button shown", t.all())
      assert.is_function(b.scripts.OnClick)
      assert.are.equal(1, t.count(function(f) return rawget(f, "name") == "BisChecklistMinimapButton" end))
    end)
  end)

  describe("saved settings", function()
    -- The game sets BisChecklistDB after the add-on's files have run, then fires ADDON_LOADED.
    it("reads what the game saved when the add-on has loaded", function()
      local t = loadAddon()
      local saved = { source = "beta", minimap = { angle = 90 } }
      _G.BisChecklistDB = saved
      t.addonLoaded()
      assert.are.equal(saved, _G.BisChecklistDB)
      bis("")
      assert.are.equal("Beta Cowl", t.rows()[1].name.text)
      local p = t.minimapButton().points[#t.minimapButton().points]
      assert.are.equal(80, p[5])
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
