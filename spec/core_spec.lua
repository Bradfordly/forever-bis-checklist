package.path = "./BisChecklist/?.lua;" .. package.path

local Core = require("Core")

-- A small hand-made list, so these tests do not depend on the real data.
local function sampleList()
  return {
    { slot = "head",     name = "Test Hood",    itemID = 101, source = "Boss A" },
    { slot = "neck",     name = "Test Chain",   itemID = nil, source = nil, todo = "item ID unknown" },
    { slot = "finger1",  name = "Ring One",     itemID = 201, source = "Boss B" },
    { slot = "finger2",  name = "Ring Two",     itemID = 202, source = "Boss C" },
    { slot = "chest",    name = "Test Robe",    itemID = 301, source = "Tailoring" },
  }
end

local function snapshot(t)
  return {
    equipped = t.equipped or {},
    bags = t.bags or {},
    bank = t.bank or {},
  }
end

describe("Core.SLOTS", function()
  it("lists every gear slot once, in paper-doll order", function()
    local seen = {}
    for i, slot in ipairs(Core.SLOTS) do
      assert.is_string(slot.key)
      assert.is_string(slot.label)
      assert.is_number(slot.invSlot)
      assert.is_nil(seen[slot.key], "duplicate slot " .. slot.key)
      seen[slot.key] = i
    end
    assert.are.equal(1, seen.head)
    assert.is_truthy(seen.finger1 < seen.finger2)
    assert.is_truthy(seen.trinket1 < seen.trinket2)
    assert.is_truthy(seen.ranged)
  end)

  it("finds a slot by key", function()
    assert.are.equal("Head", Core.GetSlot("head").label)
    assert.is_nil(Core.GetSlot("tail"))
  end)
end)

describe("Core.Status", function()
  local entry = { slot = "head", name = "Test Hood", itemID = 101, source = "Boss A" }

  it("is equipped when the item is worn", function()
    local s = snapshot({ equipped = { [101] = true } })
    assert.are.equal(Core.EQUIPPED, Core.Status(entry, s))
  end)

  it("is in bags when carried but not worn", function()
    assert.are.equal(Core.BAGS, Core.Status(entry, snapshot({ bags = { [101] = 1 } })))
  end)

  it("is in the bank when only the bank has it", function()
    assert.are.equal(Core.BANK, Core.Status(entry, snapshot({ bank = { [101] = 1 } })))
  end)

  it("prefers bags over the bank", function()
    local s = snapshot({ bags = { [101] = 1 }, bank = { [101] = 2 } })
    assert.are.equal(Core.BAGS, Core.Status(entry, s))
  end)

  it("is missing when the player has none", function()
    assert.are.equal(Core.MISSING, Core.Status(entry, snapshot({})))
  end)

  it("treats a zero count as not owned", function()
    assert.are.equal(Core.MISSING, Core.Status(entry, snapshot({ bags = { [101] = 0 }, bank = { [101] = 0 } })))
  end)

  it("is unknown when the entry has no item ID", function()
    local noID = { slot = "neck", name = "Test Chain", todo = "item ID unknown" }
    assert.are.equal(Core.UNKNOWN, Core.Status(noID, snapshot({})))
  end)

  it("treats a missing snapshot as owning nothing", function()
    assert.are.equal(Core.MISSING, Core.Status(entry, nil))
  end)
end)

describe("Core.IsOwned", function()
  it("is true for equipped, bags and bank only", function()
    assert.is_true(Core.IsOwned(Core.EQUIPPED))
    assert.is_true(Core.IsOwned(Core.BAGS))
    assert.is_true(Core.IsOwned(Core.BANK))
    assert.is_false(Core.IsOwned(Core.MISSING))
    assert.is_false(Core.IsOwned(Core.UNKNOWN))
  end)
end)

describe("Core.Rows", function()
  it("returns one row per entry, sorted by slot order, with status", function()
    local s = snapshot({ equipped = { [301] = true }, bank = { [202] = 1 } })
    local rows = Core.Rows(sampleList(), s)
    assert.are.equal(5, #rows)
    local order = {}
    for i, row in ipairs(rows) do order[i] = row.entry.slot end
    assert.are.same({ "head", "neck", "chest", "finger1", "finger2" }, order)
    assert.are.equal("Head", rows[1].slotLabel)
    assert.are.equal(Core.MISSING, rows[1].status)
    assert.are.equal(Core.UNKNOWN, rows[2].status)
    assert.are.equal(Core.EQUIPPED, rows[3].status)
    assert.are.equal(Core.BANK, rows[5].status)
  end)

  it("does not change the list it is given", function()
    local list = sampleList()
    Core.Rows(list, snapshot({}))
    assert.are.equal("head", list[1].slot)
    assert.are.equal("chest", list[5].slot)
  end)
end)

describe("Core.Missing", function()
  it("returns rows the player does not own, including unknown items", function()
    local s = snapshot({ equipped = { [101] = true }, bags = { [201] = 1 } })
    local missing = Core.Missing(sampleList(), s)
    local names = {}
    for i, row in ipairs(missing) do names[i] = row.entry.name end
    assert.are.same({ "Test Chain", "Test Robe", "Ring Two" }, names)
  end)

  it("is empty when everything is owned", function()
    local list = { { slot = "head", name = "A", itemID = 1, source = "x" } }
    assert.are.same({}, Core.Missing(list, snapshot({ bank = { [1] = 1 } })))
  end)
end)

describe("Core.Summary", function()
  it("counts owned, missing and unknown", function()
    local s = snapshot({ equipped = { [101] = true }, bags = { [201] = 1 } })
    local sum = Core.Summary(sampleList(), s)
    assert.are.same({ total = 5, owned = 2, missing = 2, unknown = 1 }, sum)
  end)
end)

describe("Core.ItemIDs", function()
  it("lists the known item IDs once each", function()
    local list = sampleList()
    table.insert(list, { slot = "legs", name = "Dup", itemID = 101, source = "x" })
    local ids = Core.ItemIDs(list)
    table.sort(ids)
    assert.are.same({ 101, 201, 202, 301 }, ids)
  end)
end)

describe("Core.IndexByItemID and Core.TooltipLine", function()
  it("maps item IDs to their entries", function()
    local index = Core.IndexByItemID(sampleList())
    assert.are.equal("Test Hood", index[101].name)
    assert.is_nil(index[999])
  end)

  it("builds a tooltip line naming the slot", function()
    local index = Core.IndexByItemID(sampleList())
    assert.are.equal("Best in slot: Head", Core.TooltipLine(index[101]))
    assert.are.equal("Best in slot: Ring 1", Core.TooltipLine(index[201]))
  end)

  it("names every slot when one item fills two", function()
    local list = {
      { slot = "trinket1", name = "T", itemID = 5, source = "x" },
      { slot = "trinket2", name = "T", itemID = 5, source = "x" },
    }
    local index = Core.IndexByItemID(list)
    assert.are.equal("Best in slot: Trinket 1, Trinket 2", Core.TooltipLine(index[5]))
  end)

  it("returns nil for no entry", function()
    assert.is_nil(Core.TooltipLine(nil))
  end)
end)

describe("Core.Validate", function()
  it("accepts a well-formed list", function()
    assert.are.same({}, Core.Validate(sampleList()))
  end)

  it("reports unknown slots, missing names and entries with no ID and no TODO", function()
    local problems = Core.Validate({
      { slot = "tail", name = "X", itemID = 1, source = "s" },
      { slot = "head", itemID = 2, source = "s" },
      { slot = "neck", name = "Y" },
      { slot = "back", name = "Z", itemID = "12", source = "s" },
    })
    assert.are.equal(4, #problems)
    assert.matches("unknown slot", problems[1])
    assert.matches("no name", problems[2])
    assert.matches("TODO", problems[3])
    assert.matches("item ID", problems[4])
  end)
end)

describe("Core.StatusText", function()
  it("has a label for every status", function()
    for _, st in ipairs({ Core.EQUIPPED, Core.BAGS, Core.BANK, Core.MISSING, Core.UNKNOWN }) do
      assert.is_string(Core.StatusText(st))
    end
  end)
end)

describe("Core has no WoW globals", function()
  it("loads in a bare environment", function()
    local chunk = assert(loadfile("BisChecklist/Core.lua"))
    local env = { pairs = pairs, ipairs = ipairs, type = type, table = table,
                  string = string, tostring = tostring, setmetatable = setmetatable }
    setmetatable(env, { __index = function(_, k) error("Core read global " .. tostring(k), 2) end })
    if setfenv then setfenv(chunk, env) else chunk = assert(load(string.dump(chunk), "Core", "b", env)) end
    local mod = chunk()
    assert.is_table(mod)
    local list = {
      { slot = "head", name = "A", itemID = 1, source = "x" },
      { slot = "trinket1", name = "T", itemID = 2, source = "x" },
      { slot = "trinket2", name = "T", itemID = 2, source = "x" },
      { slot = "neck", name = "N", todo = "unknown" },
      "not a table",
    }
    local snap = { equipped = { [1] = 1 }, bags = { [2] = 1 }, bank = {} }
    local clean = { list[1], list[2], list[3], list[4] }
    mod.Rows(clean, nil)
    mod.Missing(clean, snap)
    mod.Summary(clean, snap)
    mod.ItemIDs(clean)
    mod.TooltipLine(mod.IndexByItemID(clean)[2])
    mod.Validate(list)
  end)
end)

describe("shared item IDs", function()
  local list = {
    { slot = "trinket1", name = "Seal", itemID = 7, source = "x" },
    { slot = "trinket2", name = "Seal", itemID = 7, source = "x" },
  }

  it("needs one copy per entry: one copy fills one slot", function()
    local rows = Core.Rows(list, snapshot({ equipped = { [7] = 1 } }))
    assert.are.equal(Core.EQUIPPED, rows[1].status)
    assert.are.equal(Core.MISSING, rows[2].status)
    assert.are.same({ total = 2, owned = 1, missing = 1, unknown = 0 },
      Core.Summary(list, snapshot({ bags = { [7] = 1 } })))
  end)

  it("uses equipped copies first, then bags, then bank", function()
    local rows = Core.Rows(list, snapshot({ equipped = { [7] = 1 }, bank = { [7] = 3 } }))
    assert.are.equal(Core.EQUIPPED, rows[1].status)
    assert.are.equal(Core.BANK, rows[2].status)
    rows = Core.Rows(list, snapshot({ bags = { [7] = 2 } }))
    assert.are.equal(Core.BAGS, rows[1].status)
    assert.are.equal(Core.BAGS, rows[2].status)
  end)

  it("lists only the uncovered entry as missing", function()
    local missing = Core.Missing(list, snapshot({ equipped = { [7] = true } }))
    assert.are.equal(1, #missing)
    assert.are.equal("trinket2", missing[1].entry.slot)
  end)

  it("gives Status of a single entry from the whole snapshot", function()
    assert.are.equal(Core.EQUIPPED, Core.Status(list[2], snapshot({ equipped = { [7] = 1 } })))
  end)
end)

describe("Core.Rows with an unknown slot key", function()
  it("keeps the row, labels it with the key and sorts it last", function()
    local rows = Core.Rows({
      { slot = "tabard", name = "Odd", itemID = 9, source = "x" },
      { slot = "head", name = "Hood", itemID = 1, source = "x" },
    }, snapshot({}))
    assert.are.equal("head", rows[1].entry.slot)
    assert.are.equal("tabard", rows[2].slotLabel)
    assert.are.equal(Core.MISSING, rows[2].status)
  end)
end)

describe("Core.Validate item IDs", function()
  it("rejects non-positive and fractional IDs", function()
    local problems = Core.Validate({
      { slot = "head", name = "A", itemID = 0, source = "s" },
      { slot = "neck", name = "B", itemID = -5, source = "s" },
      { slot = "back", name = "C", itemID = 1.5, source = "s" },
    })
    assert.are.equal(3, #problems)
    for _, p in ipairs(problems) do assert.matches("positive whole number", p) end
  end)

  it("allows one ID in both ring or both trinket slots", function()
    assert.are.same({}, Core.Validate({
      { slot = "trinket1", name = "T", itemID = 7, source = "s" },
      { slot = "trinket2", name = "T", itemID = 7, source = "s" },
      { slot = "finger1", name = "R", itemID = 8, source = "s" },
      { slot = "finger2", name = "R", itemID = 8, source = "s" },
    }))
  end)

  it("rejects one ID listed twice for the same ring or trinket slot", function()
    local problems = Core.Validate({
      { slot = "trinket1", name = "T", itemID = 7, source = "s" },
      { slot = "trinket1", name = "T", itemID = 7, source = "s" },
    })
    assert.are.equal(1, #problems)
    assert.matches("duplicate item ID 7", problems[1])
  end)

  it("rejects the same ID in unrelated slots", function()
    local problems = Core.Validate({
      { slot = "head", name = "A", itemID = 7, source = "s" },
      { slot = "trinket1", name = "A", itemID = 7, source = "s" },
    })
    assert.are.equal(1, #problems)
    assert.matches("duplicate item ID 7", problems[1])
  end)

  it("reports a non-table entry instead of throwing", function()
    local problems = Core.Validate({ "oops", 42 })
    assert.are.equal(2, #problems)
    assert.matches("not a table", problems[1])
  end)
end)
