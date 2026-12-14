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
    -- Boot first (it checks the others loaded), then Core, data, the adapters, and the UI that uses all three.
    assert.are.same({ "Boot.lua", "Core.lua", "Data.lua", "WowApi.lua", "UI.lua" }, files)
    for _, file in ipairs(files) do
      local f = io.open(DIR .. file, "r")
      assert.is_truthy(f, file .. " is missing")
      f:close()
    end
  end)

  it("has every file after Boot.lua mark itself loaded, and Boot.lua check exactly those files", function()
    local files = tocFiles()
    local boot = assert(io.open(DIR .. "Boot.lua", "r")):read("*a")
    local checked = {}
    for name in boot:match("local FILES = (%b{})"):gmatch('"([^"]+)"') do checked[#checked + 1] = name end
    local rest = {}
    for i = 2, #files do rest[#rest + 1] = files[i] end
    assert.are.same(rest, checked)
    for _, file in ipairs(rest) do
      local text = assert(io.open(DIR .. file, "r")):read("*a")
      assert.is_truthy(text:find('ns.loaded["' .. file .. '"] = true', 1, true), file)
    end
  end)

  it("loads every file as valid Lua", function()
    for _, file in ipairs(tocFiles()) do
      assert(loadfile(DIR .. file))
    end
  end)
end)
