package.path = "./BisChecklist/?.lua;" .. package.path

local Core = require("Core")

local STUBS = {
  "GetInventoryItemID", "C_Item", "InCombatLockdown", "TooltipDataProcessor", "Enum", "issecretvalue",
  "geterrorhandler", "debugstack", "C_Timer", "GetItemInfo", "ChatEdit_InsertLink", "DressUpItemLink",
  "IsShiftKeyDown", "IsControlKeyDown", "GetItemIcon", "GetItemInfoInstant", "ChatFrameUtil",
}

-- Loads WowApi.lua the way the game does: with the add-on name and its shared table.
local function loadApi()
  local ns = { Core = Core }
  local chunk = assert(loadfile("BisChecklist/WowApi.lua"))
  return chunk("BisChecklist", ns), ns
end

-- A stand-in game. t.worn maps inventory slot -> item ID; t.counts[id] = { bags = n, bank = n } counts
-- copies in bags and in the bank only. Like modern clients (assumed, unverified in game), GetItemCount
-- also counts worn copies. t.counts[id].raw = { carried, withBank } returns those numbers as they are.
local function stubGame(t)
  local function worn(id)
    local n = 0
    for _, wornID in pairs(t.worn or {}) do
      if wornID == id then n = n + 1 end
    end
    return n
  end
  _G.GetInventoryItemID = function(unit, slot)
    assert.are.equal("player", unit)
    return t.worn and t.worn[slot]
  end
  _G.C_Item = {
    GetItemCount = function(id, includeBank)
      local c = t.counts and t.counts[id] or {}
      if c.raw then return includeBank and c.raw.withBank or c.raw.carried end
      local carried = worn(id) + (c.bags or 0)
      if includeBank then return carried + (c.bank or 0) end
      return carried
    end,
  }
  _G.InCombatLockdown = function() return t.combat or false end
end

describe("WowApi", function()
  after_each(function()
    for _, name in ipairs(STUBS) do _G[name] = nil end
  end)

  it("registers itself on the add-on table", function()
    stubGame({})
    local Api, ns = loadApi()
    assert.are.equal(Api, ns.Api)
  end)

  describe("InCombat", function()
    it("follows InCombatLockdown", function()
      stubGame({ combat = true })
      assert.is_true(loadApi().InCombat())
      stubGame({ combat = false })
      assert.is_false(loadApi().InCombat())
    end)

    it("is false when InCombatLockdown is missing", function()
      assert.is_false(loadApi().InCombat())
    end)
  end)

  describe("Snapshot", function()
    it("asks every equipped slot, 1 to 19, once, and counts worn copies", function()
      local asked = {}
      stubGame({ worn = { [1] = 100, [13] = 7, [14] = 7 } })
      local inner = _G.GetInventoryItemID
      _G.GetInventoryItemID = function(unit, slot)
        asked[#asked + 1] = slot
        return inner(unit, slot)
      end
      local snap = loadApi().Snapshot({})
      local expected = {}
      for slot = 1, 19 do expected[slot] = slot end
      assert.are.same(expected, asked)
      assert.are.equal(1, snap.equipped[100])
      assert.are.equal(2, snap.equipped[7])
    end)

    it("splits counts into bags and bank", function()
      stubGame({ counts = { [5] = { bags = 1, bank = 2 } } })
      local snap = loadApi().Snapshot({ 5 })
      assert.are.equal(1, snap.bags[5])
      assert.are.equal(2, snap.bank[5])
    end)

    it("does not count a worn copy again in bags", function()
      stubGame({ worn = { [11] = 9 }, counts = { [9] = { bags = 1, bank = 1 } } })
      local snap = loadApi().Snapshot({ 9 })
      assert.are.equal(1, snap.equipped[9])
      assert.are.equal(1, snap.bags[9])
      assert.are.equal(1, snap.bank[9])
    end)

    it("counts a worn item as equipped whichever slot it is in", function()
      stubGame({ worn = { [17] = 278226 } })
      local list = { { slot = "ranged", name = "Wand", itemID = 278226, source = "x" } }
      local rows = Core.Rows(list, loadApi().Snapshot({ 278226 }))
      assert.are.equal(Core.EQUIPPED, rows[1].status)
    end)

    it("one worn ring listed for both ring slots fills ring 1 only", function()
      stubGame({ worn = { [11] = 9 } })
      local list = {
        { slot = "finger1", name = "R", itemID = 9, source = "x" },
        { slot = "finger2", name = "R", itemID = 9, source = "x" },
      }
      local snap = loadApi().Snapshot({ 9 })
      local rows = Core.Rows(list, snap)
      assert.are.equal(Core.EQUIPPED, rows[1].status)
      assert.are.equal(Core.MISSING, rows[2].status)
      assert.are.equal("finger2", rows[2].entry.slot)
    end)

    it("never reports a negative count", function()
      stubGame({ worn = { [11] = 5, [12] = 5 }, counts = { [5] = { raw = { carried = 1, withBank = 0 } } } })
      local snap = loadApi().Snapshot({ 5 })
      assert.are.equal(0, snap.bags[5])
      assert.are.equal(0, snap.bank[5])
    end)

    it("counts the other items when GetItemCount fails for one, and lists the failure", function()
      stubGame({ counts = { [5] = { bags = 1 } } })
      local inner = _G.C_Item.GetItemCount
      _G.C_Item.GetItemCount = function(id, includeBank)
        if id == 6 then error("bad item", 0) end
        return inner(id, includeBank)
      end
      _G.debugstack = function() return "stub stack" end
      local snap = loadApi().Snapshot({ 6, 5 })
      assert.are.equal(1, snap.bags[5])
      assert.is_nil(snap.bags[6])
      assert.is_nil(snap.bank[6])
      assert.matches("^bad item\n", snap.failed[6])
      assert.matches("stub stack", snap.failed[6])
      assert.is_nil(snap.failed[5])
    end)

    it("treats nil counts as zero", function()
      stubGame({})
      _G.C_Item.GetItemCount = function() return nil end
      local snap = loadApi().Snapshot({ 5 })
      assert.are.equal(0, snap.bags[5])
      assert.are.equal(0, snap.bank[5])
    end)

    it("feeds Core: a bank copy reads as in bank", function()
      stubGame({ counts = { [5] = { bank = 1 } } })
      local list = { { slot = "head", name = "H", itemID = 5, source = "x" } }
      local rows = Core.Rows(list, loadApi().Snapshot({ 5 }))
      assert.are.equal(Core.BANK, rows[1].status)
    end)
  end)

  describe("HookItemTooltips", function()
    it("returns false when TooltipDataProcessor is missing", function()
      stubGame({})
      assert.is_false(loadApi().HookItemTooltips(function() end))
    end)

    local postCall
    local function stubTooltips()
      _G.Enum = { TooltipDataType = { Item = 0 } }
      _G.TooltipDataProcessor = {
        AddTooltipPostCall = function(kind, fn)
          assert.are.equal(0, kind)
          postCall = fn
        end,
      }
    end

    it("passes the item ID out of combat", function()
      stubGame({})
      stubTooltips()
      local got
      assert.is_true(loadApi().HookItemTooltips(function(_, id) got = id end))
      postCall({}, { id = 42 })
      assert.are.equal(42, got)
    end)

    it("does nothing in combat", function()
      stubGame({ combat = true })
      stubTooltips()
      local called = false
      loadApi().HookItemTooltips(function() called = true end)
      postCall({}, { id = 42 })
      assert.is_false(called)
    end)

    it("skips secret values and missing data", function()
      stubGame({})
      stubTooltips()
      local secretData = {}
      _G.issecretvalue = function(v) return v == 42 or v == secretData end
      local called = false
      loadApi().HookItemTooltips(function() called = true end)
      postCall({}, { id = 42 })
      postCall({}, secretData)
      postCall({}, nil)
      postCall({}, { id = "x" })
      assert.is_false(called)
    end)

    it("hands callback errors, with a stack, to the error handler instead of raising them", function()
      stubGame({})
      stubTooltips()
      local reported
      _G.geterrorhandler = function() return function(err) reported = err end end
      _G.debugstack = function() return "stub stack" end
      loadApi().HookItemTooltips(function() error("boom") end)
      assert.has_no.errors(function() postCall({}, { id = 42 }) end)
      assert.matches("boom", reported)
      assert.matches("stub stack", reported)
    end)

    it("falls back to debug.traceback when the game has no debugstack", function()
      stubGame({})
      stubTooltips()
      local reported
      _G.geterrorhandler = function() return function(err) reported = err end end
      loadApi().HookItemTooltips(function() error("boom") end)
      postCall({}, { id = 42 })
      assert.matches("boom\n.*stack traceback", reported)
    end)

    it("prints the original error when the error handler throws", function()
      stubGame({})
      stubTooltips()
      _G.geterrorhandler = function() return function() error("handler broke") end end
      local Api = loadApi()
      local printed = {}
      Api.Print = function(msg) printed[#printed + 1] = msg end
      Api.HookItemTooltips(function() error("boom") end)
      assert.has_no.errors(function() postCall({}, { id = 42 }) end)
      assert.are.equal(1, #printed)
      assert.matches("error while showing an item tooltip: .*boom", printed[1])
      assert.is_nil(printed[1]:find("handler broke", 1, true))
    end)

    it("prints an error once, however often the tooltip shows", function()
      stubGame({})
      stubTooltips()
      local Api = loadApi()
      local printed = {}
      Api.Print = function(msg) printed[#printed + 1] = msg end
      Api.HookItemTooltips(function() error("boom", 0) end)
      postCall({}, { id = 42 })
      postCall({}, { id = 42 })
      assert.are.equal(1, #printed)
    end)

    it("leaves a forbidden tooltip alone", function()
      stubGame({})
      stubTooltips()
      local called = false
      loadApi().HookItemTooltips(function() called = true end)
      postCall({ IsForbidden = function() return true end }, { id = 42 })
      assert.is_false(called)
      postCall({ IsForbidden = function() return false end }, { id = 42 })
      assert.is_true(called)
    end)

    it("prints the original error when there is no error handler", function()
      stubGame({})
      stubTooltips()
      local Api = loadApi()
      local printed = {}
      Api.Print = function(msg) printed[#printed + 1] = msg end
      Api.HookItemTooltips(function() error("boom") end)
      postCall({}, { id = 42 })
      assert.matches("boom", printed[1])
    end)

    it("still reports the original error when debugstack throws", function()
      stubGame({})
      stubTooltips()
      local reported
      _G.geterrorhandler = function() return function(err) reported = err end end
      _G.debugstack = function() error("stack broke") end
      loadApi().HookItemTooltips(function() error("boom") end)
      assert.has_no.errors(function() postCall({}, { id = 42 }) end)
      assert.matches("boom", reported)
      assert.is_nil(reported:find("stack broke", 1, true))
    end)
  end)

  describe("ItemName", function()
    it("returns the client's name and quality", function()
      stubGame({})
      _G.C_Item.GetItemNameByID = function(id) return id == 7 and "Seven" or nil end
      _G.C_Item.GetItemQualityByID = function() return 4 end
      local Api = loadApi()
      local name, quality = Api.ItemName(7)
      assert.are.equal("Seven", name)
      assert.are.equal(4, quality)
      assert.is_nil(Api.ItemName(8))
    end)

    it("is nil for an empty name, and when the client has no GetItemNameByID", function()
      stubGame({})
      _G.C_Item.GetItemNameByID = function() return "" end
      assert.is_nil(loadApi().ItemName(7))
      stubGame({})
      assert.is_nil(loadApi().ItemName(7))
    end)
  end)

  describe("RequestItem", function()
    it("asks for an item the client has not loaded, and not for one it has", function()
      stubGame({})
      local asked = {}
      _G.C_Item.RequestLoadItemDataByID = function(id) asked[#asked + 1] = id end
      _G.C_Item.IsItemDataCachedByID = function(id) return id == 2 end
      local Api = loadApi()
      Api.RequestItem(1)
      Api.RequestItem(2)
      assert.are.same({ 1 }, asked)
    end)

    it("does nothing when the client cannot load items", function()
      stubGame({})
      assert.has_no.errors(function() loadApi().RequestItem(1) end)
    end)
  end)

  describe("After", function()
    it("uses C_Timer.After when the client has it", function()
      stubGame({})
      local delay, queued
      _G.C_Timer = { After = function(s, fn) delay, queued = s, fn end }
      local ran = false
      loadApi().After(0.2, function() ran = true end)
      assert.are.equal(0.2, delay)
      assert.is_false(ran)
      queued()
      assert.is_true(ran)
    end)

    it("runs at once without C_Timer", function()
      stubGame({})
      local ran = false
      loadApi().After(0.2, function() ran = true end)
      assert.is_true(ran)
    end)
  end)

  describe("Escape", function()
    it("doubles every |", function()
      stubGame({})
      assert.are.equal("a||b||||c", loadApi().Escape("a|b||c"))
      assert.are.equal("42", loadApi().Escape(42))
    end)
  end)

  describe("Guard", function()
    local function capture(Api)
      local printed = {}
      Api.Print = function(msg) printed[#printed + 1] = msg end
      return printed
    end

    it("runs the function with its arguments and returns true", function()
      stubGame({})
      local got
      assert.is_true(loadApi().Guard("testing", function(a, b, c) got = { a, b, c } end, 1, nil, 3))
      assert.are.same({ 1, nil, 3 }, got)
    end)

    it("prints a failure, hands it with a stack to the error handler, and returns false", function()
      stubGame({})
      local reported
      _G.geterrorhandler = function() return function(err) reported = err end end
      _G.debugstack = function() return "stub stack" end
      local Api = loadApi()
      local printed = capture(Api)
      assert.is_false(Api.Guard("testing", function() error("boom") end))
      assert.matches("error while testing: .*boom", printed[1])
      assert.is_nil(printed[1]:find("stub stack", 1, true))
      assert.matches("^BiS Checklist: error while testing: .*boom", reported)
      assert.matches("stub stack", reported)
    end)

    it("prints every failure, the same one too", function()
      stubGame({})
      local Api = loadApi()
      local printed = capture(Api)
      local function fail() error("same", 0) end
      Api.Guard("testing", fail)
      Api.Guard("testing", fail)
      assert.are.equal(2, #printed)
    end)

    it("prints when there is no error handler", function()
      stubGame({})
      local Api = loadApi()
      local printed = capture(Api)
      assert.has_no.errors(function() Api.Guard("testing", function() error("boom") end) end)
      assert.are.equal(1, #printed)
      assert.matches("boom", printed[1])
    end)

    it("prints when the error handler throws", function()
      stubGame({})
      _G.geterrorhandler = function() return function() error("handler broke") end end
      local Api = loadApi()
      local printed = capture(Api)
      assert.has_no.errors(function() Api.Guard("testing", function() error("boom") end) end)
      assert.are.equal(1, #printed)
      assert.is_nil(printed[1]:find("handler broke", 1, true))
    end)

    it("escapes | in the printed error", function()
      stubGame({})
      local Api = loadApi()
      local printed = capture(Api)
      Api.Guard("testing", function() error("a|r", 0) end)
      assert.are.equal("error while testing: a||r", printed[1])
    end)
  end)

  describe("GuardOnce", function()
    it("prints the same failure once, but hands every one to the error handler", function()
      stubGame({})
      local handled = 0
      _G.geterrorhandler = function() return function() handled = handled + 1 end end
      local Api = loadApi()
      local printed = {}
      Api.Print = function(msg) printed[#printed + 1] = msg end
      local function fail() error("same", 0) end
      Api.GuardOnce("testing", fail)
      Api.GuardOnce("testing", fail)
      Api.GuardOnce("doing something else", fail)
      assert.are.equal(2, #printed)
      assert.are.equal(3, handled)
    end)

    it("stops printing after 20 different messages, and says so", function()
      stubGame({})
      local Api = loadApi()
      local printed = {}
      Api.Print = function(msg) printed[#printed + 1] = msg end
      for i = 1, 25 do Api.GuardOnce("testing", function() error("error " .. i, 0) end) end
      assert.are.equal(20, #printed)
      assert.matches("further errors go to the error handler only", printed[20])
      -- A typed command still prints.
      Api.Guard("testing", function() error("typed", 0) end)
      assert.are.equal(21, #printed)
    end)
  end)

  describe("item links and clicks", function()
    local LINK = "|cffa335ee|Hitem:5::::::::60:::::|h[Test]|h|r"

    it("gives the link from C_Item.GetItemInfo, or the old GetItemInfo", function()
      local Api = loadApi()
      _G.C_Item = { GetItemInfo = function(id) if id == 5 then return "Test", LINK end end }
      assert.are.equal(LINK, Api.ItemLink(5))
      assert.is_nil(Api.ItemLink(6))
      _G.C_Item = {}
      _G.GetItemInfo = function() return "Test", LINK end
      assert.are.equal(LINK, Api.ItemLink(5))
    end)

    it("gives no link for a value that is not one, or a secret one", function()
      local Api = loadApi()
      _G.GetItemInfo = function() return "Test", "Test" end
      assert.is_nil(Api.ItemLink(5))
      _G.GetItemInfo = function() return "Test", LINK end
      _G.issecretvalue = function() return true end
      assert.is_nil(Api.ItemLink(5))
      _G.GetItemInfo = nil
      _G.issecretvalue = nil
      assert.is_nil(Api.ItemLink(5))
    end)

    it("gives no name or quality that is a secret value", function()
      local Api = loadApi()
      _G.C_Item = { GetItemNameByID = function() return "Test" end, GetItemQualityByID = function() return 4 end }
      assert.are.same({ "Test", 4 }, { Api.ItemName(5) })
      _G.issecretvalue = function(v) return v == "Test" end
      assert.is_nil(Api.ItemName(5))
      _G.issecretvalue = function(v) return v == 4 end
      assert.are.same({ "Test" }, { Api.ItemName(5) })
    end)

    it("gives the icon from C_Item.GetItemIconByID, GetItemIcon, or GetItemInfoInstant's fifth value", function()
      local Api = loadApi()
      _G.C_Item = { GetItemIconByID = function() return 135000 end }
      assert.are.equal(135000, Api.ItemIcon(5))
      _G.C_Item = {}
      _G.GetItemIcon = function() return "Interface\\Icons\\INV_Test" end
      assert.are.equal("Interface\\Icons\\INV_Test", Api.ItemIcon(5))
      _G.GetItemIcon = nil
      _G.C_Item = { GetItemInfoInstant = function() return 5, "Armor", "Cloth", "INVTYPE_HEAD", 136000 end }
      assert.are.equal(136000, Api.ItemIcon(5))
      _G.C_Item = {}
      _G.GetItemInfoInstant = function() return 5, "Armor", "Cloth", "INVTYPE_HEAD", 137000 end
      assert.are.equal(137000, Api.ItemIcon(5))
    end)

    it("gives no icon for nothing, an empty path, or a secret value", function()
      local Api = loadApi()
      _G.C_Item = {}
      assert.is_nil(Api.ItemIcon(5))
      _G.C_Item = { GetItemIconByID = function() return "" end }
      assert.is_nil(Api.ItemIcon(5))
      _G.C_Item = { GetItemIconByID = function() return 135000 end }
      _G.issecretvalue = function() return true end
      assert.is_nil(Api.ItemIcon(5))
    end)

    it("puts a link in chat with ChatFrameUtil.InsertLink when the client has it", function()
      local Api = loadApi()
      local got
      _G.ChatFrameUtil = { InsertLink = function(link) got = link return true end }
      _G.ChatEdit_InsertLink = function() error("the deprecated shim was used") end
      assert.is_true(Api.InsertChatLink(LINK))
      assert.are.equal(LINK, got)
      _G.ChatFrameUtil = {}
      _G.ChatEdit_InsertLink = function() return true end
      assert.is_true(Api.InsertChatLink(LINK))
    end)

    it("says why a link did not go into chat", function()
      local Api = loadApi()
      assert.are.same({ false, Api.NO_API }, { Api.InsertChatLink(LINK) })
      _G.ChatEdit_InsertLink = function() return false end
      assert.are.same({ false }, { Api.InsertChatLink(LINK) })
    end)

    it("fills a tooltip by ID, or by link, or says it can't", function()
      local Api = loadApi()
      local got = {}
      local byID = { SetItemByID = function(_, id) got.id = id end }
      assert.is_true(Api.SetTooltipItem(byID, 5, LINK))
      assert.are.equal(5, got.id)
      local byLink = { SetHyperlink = function(_, link) got.link = link end }
      assert.is_true(Api.SetTooltipItem(byLink, 5, LINK))
      assert.are.equal(LINK, got.link)
      assert.is_false(Api.SetTooltipItem(byLink, 5, nil))
      assert.is_false(Api.SetTooltipItem({}, 5, LINK))
    end)

    it("puts a link in chat only when a chat line takes it", function()
      local Api = loadApi()
      assert.is_false(Api.InsertChatLink(LINK))
      _G.ChatEdit_InsertLink = function() return false end
      assert.is_false(Api.InsertChatLink(LINK))
      _G.ChatEdit_InsertLink = function() return true end
      assert.is_true(Api.InsertChatLink(LINK))
    end)

    it("opens the dressing room when the client has one", function()
      local Api = loadApi()
      assert.is_false(Api.DressUp(LINK))
      local dressed
      _G.DressUpItemLink = function(link) dressed = link end
      assert.is_true(Api.DressUp(LINK))
      assert.are.equal(LINK, dressed)
    end)

    it("says when there is no dressing room, and when it can't show the item", function()
      local Api = loadApi()
      local shown, why = Api.DressUp(LINK)
      assert.is_false(shown)
      assert.are.equal(Api.NO_API, why)
      _G.DressUpItemLink = function() return false end
      shown, why = Api.DressUp(LINK)
      assert.is_false(shown)
      assert.is_nil(why)
    end)

    it("says which modifier key is held, shift first", function()
      local Api = loadApi()
      assert.is_nil(Api.Modifier())
      _G.IsControlKeyDown = function() return true end
      assert.are.equal("ctrl", Api.Modifier())
      _G.IsShiftKeyDown = function() return true end
      assert.are.equal("shift", Api.Modifier())
    end)
  end)
end)
