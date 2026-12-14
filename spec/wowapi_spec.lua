package.path = "./BisChecklist/?.lua;" .. package.path

local Core = require("Core")

local STUBS = {
  "GetInventoryItemID", "C_Item", "InCombatLockdown", "TooltipDataProcessor", "Enum", "issecretvalue",
  "geterrorhandler", "debugstack", "C_XMLUtil",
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
      local missing = Core.Missing(list, snap)
      assert.are.equal(1, #missing)
      assert.are.equal("finger2", missing[1].entry.slot)
    end)

    it("never reports a negative count", function()
      stubGame({ worn = { [11] = 5, [12] = 5 }, counts = { [5] = { raw = { carried = 1, withBank = 0 } } } })
      local snap = loadApi().Snapshot({ 5 })
      assert.are.equal(0, snap.bags[5])
      assert.are.equal(0, snap.bank[5])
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
      assert.matches("tooltip error: .*boom", printed[1])
      assert.is_nil(printed[1]:find("handler broke", 1, true))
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
      assert.is_true(Api.RequestItem(1))
      assert.is_false(Api.RequestItem(2))
      assert.are.same({ 1 }, asked)
    end)

    it("does nothing when the client cannot load items", function()
      stubGame({})
      assert.is_false(loadApi().RequestItem(1))
    end)
  end)

  describe("HasTemplate", function()
    it("follows C_XMLUtil.GetTemplateInfo, and a throwing call counts as missing", function()
      stubGame({})
      _G.C_XMLUtil = { GetTemplateInfo = function(name)
        if name == "Broken" then error("bad") end
        return name == "Here" and { type = "Frame" } or nil
      end }
      local Api = loadApi()
      assert.is_true(Api.HasTemplate("Here"))
      assert.is_false(Api.HasTemplate("Gone"))
      assert.is_false(Api.HasTemplate("Broken"))
    end)

    it("assumes the template exists when the client has no C_XMLUtil", function()
      stubGame({})
      assert.is_true(loadApi().HasTemplate("Anything"))
    end)
  end)

  describe("Guard", function()
    it("runs the function with its arguments and returns true", function()
      stubGame({})
      local got
      assert.is_true(loadApi().Guard("testing", function(a, b, c) got = { a, b, c } end, 1, nil, 3))
      assert.are.same({ 1, nil, 3 }, got)
    end)

    it("prints a failure and hands it to the error handler, and returns false", function()
      stubGame({})
      local reported
      _G.geterrorhandler = function() return function(err) reported = err end end
      local Api = loadApi()
      local printed = {}
      Api.Print = function(msg) printed[#printed + 1] = msg end
      assert.is_false(Api.Guard("testing", function() error("boom") end))
      assert.matches("error while testing: .*boom", printed[1])
      assert.matches("boom", reported)
    end)

    it("prints the same error once", function()
      stubGame({})
      local Api = loadApi()
      local printed = {}
      Api.Print = function(msg) printed[#printed + 1] = msg end
      local function fail() error("same") end
      Api.Guard("testing", fail)
      Api.Guard("testing", fail)
      Api.Guard("doing something else", fail)
      assert.are.equal(2, #printed)
    end)

    it("still prints when there is no error handler, or it throws", function()
      stubGame({})
      _G.geterrorhandler = function() return function() error("handler broke") end end
      local Api = loadApi()
      local printed = {}
      Api.Print = function(msg) printed[#printed + 1] = msg end
      assert.has_no.errors(function() Api.Guard("testing", function() error("boom") end) end)
      assert.are.equal(1, #printed)
    end)
  end)
end)
