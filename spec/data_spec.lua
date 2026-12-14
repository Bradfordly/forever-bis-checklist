package.path = "./BisChecklist/?.lua;" .. package.path

local Core = require("Core")
local Data = require("Data")

describe("Data", function()
  it("has a name and a list", function()
    assert.is_string(Data.name)
    assert.is_table(Data.list)
  end)

  it("passes validation", function()
    assert.are.same({}, Core.Validate(Data.list))
  end)

  it("fills each gear slot exactly once", function()
    local count = {}
    for _, entry in ipairs(Data.list) do
      count[entry.slot] = (count[entry.slot] or 0) + 1
    end
    for _, slot in ipairs(Core.SLOTS) do
      assert.are.equal(1, count[slot.key], "slot " .. slot.key)
    end
  end)

  it("gives every entry with an item ID a source or a TODO", function()
    for _, entry in ipairs(Data.list) do
      assert.is_truthy(entry.source or entry.todo, entry.name)
    end
  end)

  it("marks the known gaps with a TODO", function()
    local todo = {}
    for _, entry in ipairs(Data.list) do
      if entry.todo then todo[entry.name] = true end
    end
    assert.is_true(todo["King's Covenant"])
    assert.is_true(todo["Warden's Signet of Brilliance"])
    assert.is_true(todo["Weakness Analyzer"])
    assert.is_true(todo["Demonheart Gloves"])
  end)
end)
