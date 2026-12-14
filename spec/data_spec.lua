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

  it("gives every entry a source or a TODO", function()
    for _, entry in ipairs(Data.list) do
      assert.is_truthy(entry.source or entry.todo, entry.name)
    end
  end)

  it("has no duplicate or non-positive item IDs, except one ID for both ring or both trinket slots", function()
    local pair = { finger1 = "finger", finger2 = "finger", trinket1 = "trinket", trinket2 = "trinket" }
    local seen = {}
    for _, entry in ipairs(Data.list) do
      local id = entry.itemID
      if id ~= nil then
        assert.is_true(type(id) == "number" and id > 0 and id % 1 == 0, entry.name)
        local first = seen[id]
        assert.is_true(first == nil or (first ~= entry.slot and pair[first] ~= nil
          and pair[first] == pair[entry.slot]), "duplicate item ID " .. tostring(id))
        seen[id] = entry.slot
      end
    end
  end)
end)
