package.path = "./BisChecklist/?.lua;" .. package.path

local Core = require("Core")
local Data = require("Data")

describe("Data", function()
  it("has a name and at least two sources", function()
    assert.is_string(Data.name)
    assert.is_table(Data.sources)
    assert.is_true(#Data.sources >= 2)
  end)

  -- The window's title is Data.name with the selected source's name and version's page, and "|" starts an escape
  -- sequence in a font string. The sources' and versions' fields are checked by Core.ValidateSources below.
  it("has a title name with no \"|\" in it", function()
    assert.is_true(Data.name ~= "")
    assert.is_nil(Data.name:find("|", 1, true))
  end)

  it("passes validation, sources, versions and lists", function()
    assert.are.same({}, Core.ValidateSources(Data.sources))
  end)

  it("starts with the Wowhead and Icy Veins tabs", function()
    assert.are.equal("wowhead", Data.sources[1].key)
    assert.are.equal("icyveins", Data.sources[2].key)
  end)

  it("keeps the first list's TODO entries on a tab of their own", function()
    local todos = 0
    for _, source in ipairs(Data.sources) do
      for _, entry in ipairs(source.versions[1].list) do
        if entry.todo then todos = todos + 1 end
      end
    end
    assert.is_true(todos > 0)
  end)

  for _, source in ipairs(Data.sources) do
    for _, version in ipairs(source.versions) do
      describe(source.name .. ", " .. version.name, function()
        it("fills each gear slot exactly once", function()
          local count = {}
          for _, entry in ipairs(version.list) do
            count[entry.slot] = (count[entry.slot] or 0) + 1
          end
          for _, slot in ipairs(Core.SLOTS) do
            assert.are.equal(1, count[slot.key], "slot " .. slot.key)
          end
        end)

        it("gives every entry a source or a TODO", function()
          for _, entry in ipairs(version.list) do
            assert.is_truthy(entry.source or entry.todo, entry.name)
          end
        end)

        -- Duplicate IDs are left to Core.Validate (checked above), which allows one ID for both rings or trinkets.
        it("has only positive whole-number item IDs", function()
          for _, entry in ipairs(version.list) do
            local id = entry.itemID
            if id ~= nil then
              assert.is_true(type(id) == "number" and id > 0 and id % 1 == 0, entry.name)
            end
          end
        end)
      end)
    end
  end
end)
