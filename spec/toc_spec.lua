local DIR = "BisChecklist/"

local function tocFiles()
  local files = {}
  for line in io.lines(DIR .. "BisChecklist.toc") do
    line = line:gsub("\r$", ""):match("^%s*(.-)%s*$")
    if line ~= "" and not line:match("^#") then files[#files + 1] = line end
  end
  return files
end

describe("BisChecklist.toc", function()
  it("targets the Forever client", function()
    local found = false
    for line in io.lines(DIR .. "BisChecklist.toc") do
      if line:match("^## Interface: 16001%s*$") then found = true end
    end
    assert.is_true(found)
  end)

  it("lists files that exist, in load order", function()
    local files = tocFiles()
    -- Core first, data next, then the adapters, then the UI that uses all three.
    assert.are.same({ "Core.lua", "Data.lua", "WowApi.lua", "UI.lua" }, files)
    for _, file in ipairs(files) do
      local f = io.open(DIR .. file, "r")
      assert.is_truthy(f, file .. " is missing")
      f:close()
    end
  end)

  it("loads every file as valid Lua", function()
    for _, file in ipairs(tocFiles()) do
      assert(loadfile(DIR .. file))
    end
  end)
end)
