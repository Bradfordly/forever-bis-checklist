package.path = "./BisChecklist/?.lua;" .. package.path

local Core = require("Core")

local STUBS = { "GetInventoryItemID", "C_Item", "InCombatLockdown", "TooltipDataProcessor", "Enum", "issecretvalue" }

-- Loads WowApi.lua the way the game does: with the add-on name and its shared table.
local function loadApi()
  local ns = { Core = Core }
  local chunk = assert(loadfile("BisChecklist/WowApi.lua"))
  return chunk("BisChecklist", ns), ns
end

local function stubGame(t)
  _G.GetInventoryItemID = function(unit, slot)
    assert.are.equal("player", unit)
    return t.worn and t.worn[slot]
  end
  _G.C_Item = {
    GetItemCount = function(id, includeBank)
      local c = t.counts and t.counts[id] or {}
      if includeBank then return c.withBank end
      return c.bags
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
    it("asks only the slots in Core.SLOTS and counts worn copies", function()
      local asked = {}
      stubGame({ worn = { [1] = 100, [13] = 7, [14] = 7 } })
      local inner = _G.GetInventoryItemID
      _G.GetInventoryItemID = function(unit, slot)
        asked[#asked + 1] = slot
        return inner(unit, slot)
      end
      local snap = loadApi().Snapshot({})
      local expected = {}
      for i, slot in ipairs(Core.SLOTS) do expected[i] = slot.invSlot end
      assert.are.same(expected, asked)
      assert.are.equal(1, snap.equipped[100])
      assert.are.equal(2, snap.equipped[7])
    end)

    it("splits counts into bags and bank", function()
      stubGame({ counts = { [5] = { bags = 1, withBank = 3 } } })
      local snap = loadApi().Snapshot({ 5 })
      assert.are.equal(1, snap.bags[5])
      assert.are.equal(2, snap.bank[5])
    end)

    it("never reports a negative bank count", function()
      stubGame({ counts = { [5] = { bags = 2, withBank = 1 } } })
      local snap = loadApi().Snapshot({ 5 })
      assert.are.equal(2, snap.bags[5])
      assert.are.equal(0, snap.bank[5])
    end)

    it("treats nil counts as zero", function()
      stubGame({})
      local snap = loadApi().Snapshot({ 5 })
      assert.are.equal(0, snap.bags[5])
      assert.are.equal(0, snap.bank[5])
    end)

    it("feeds Core: a bank copy reads as in bank", function()
      stubGame({ counts = { [5] = { bags = 0, withBank = 1 } } })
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
      _G.issecretvalue = function(v) return v == 42 end
      local called = false
      loadApi().HookItemTooltips(function() called = true end)
      postCall({}, { id = 42 })
      postCall({}, nil)
      postCall({}, { id = "x" })
      assert.is_false(called)
    end)

    it("swallows errors from the callback", function()
      stubGame({})
      stubTooltips()
      loadApi().HookItemTooltips(function() error("boom") end)
      assert.has_no.errors(function() postCall({}, { id = 42 }) end)
    end)
  end)
end)
