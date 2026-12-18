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

-- The status Core.Rows gives one entry on its own.
local function status(entry, snap)
  return Core.Rows({ entry }, snap)[1].status
end

describe("status of one entry", function()
  local entry = { slot = "head", name = "Test Hood", itemID = 101, source = "Boss A" }

  it("is equipped when the item is worn", function()
    local s = snapshot({ equipped = { [101] = 1 } })
    assert.are.equal(Core.EQUIPPED, status(entry, s))
  end)

  it("is in bags when carried but not worn", function()
    assert.are.equal(Core.BAGS, status(entry, snapshot({ bags = { [101] = 1 } })))
  end)

  it("is in the bank when only the bank has it", function()
    assert.are.equal(Core.BANK, status(entry, snapshot({ bank = { [101] = 1 } })))
  end)

  it("prefers bags over the bank", function()
    local s = snapshot({ bags = { [101] = 1 }, bank = { [101] = 2 } })
    assert.are.equal(Core.BAGS, status(entry, s))
  end)

  it("is missing when the player has none", function()
    assert.are.equal(Core.MISSING, status(entry, snapshot({})))
  end)

  it("treats a zero count as not owned", function()
    assert.are.equal(Core.MISSING, status(entry, snapshot({ bags = { [101] = 0 }, bank = { [101] = 0 } })))
  end)

  it("is unknown when the entry has no item ID", function()
    local noID = { slot = "neck", name = "Test Chain", todo = "item ID unknown" }
    assert.are.equal(Core.UNKNOWN, status(noID, snapshot({})))
  end)

  it("treats a missing snapshot as owning nothing", function()
    assert.are.equal(Core.MISSING, status(entry, nil))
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
    local s = snapshot({ equipped = { [301] = 1 }, bank = { [202] = 1 } })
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
    assert.are.equal("Best in slot (Src, Raid): Head", Core.TooltipLine(index[101], "Src", "Raid"))
    assert.are.equal("Best in slot (Src, Raid): Ring 1", Core.TooltipLine(index[201], "Src", "Raid"))
  end)

  it("names every slot when one item fills two", function()
    local list = {
      { slot = "trinket1", name = "T", itemID = 5, source = "x" },
      { slot = "trinket2", name = "T", itemID = 5, source = "x" },
    }
    local index = Core.IndexByItemID(list)
    assert.are.equal("Best in slot (Src, Raid): Trinket 1, Trinket 2", Core.TooltipLine(index[5], "Src", "Raid"))
  end)

  it("returns nil for no entry", function()
    assert.is_nil(Core.TooltipLine(nil, "Src", "Raid"))
  end)

  it("needs a source name", function()
    local index = Core.IndexByItemID(sampleList())
    assert.has_error(function() Core.TooltipLine(index[101], nil, "Raid") end)
    assert.has_error(function() Core.TooltipLine(index[101], "", "Raid") end)
  end)

  it("needs a version name", function()
    local index = Core.IndexByItemID(sampleList())
    assert.has_error(function() Core.TooltipLine(index[101], "Src") end)
    assert.has_error(function() Core.TooltipLine(index[101], "Src", "") end)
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
                  string = string, tostring = tostring, setmetatable = setmetatable, error = error }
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
    mod.Rows(clean, snap)
    mod.ItemIDs(clean)
    mod.TooltipLine(mod.IndexByItemID(clean)[2], "Src", "Raid")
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
    rows = Core.Rows(list, snapshot({ bags = { [7] = 1 } }))
    assert.are.equal(Core.BAGS, rows[1].status)
    assert.are.equal(Core.MISSING, rows[2].status)
  end)

  it("uses equipped copies first, then bags, then bank", function()
    local rows = Core.Rows(list, snapshot({ equipped = { [7] = 1 }, bank = { [7] = 3 } }))
    assert.are.equal(Core.EQUIPPED, rows[1].status)
    assert.are.equal(Core.BANK, rows[2].status)
    rows = Core.Rows(list, snapshot({ bags = { [7] = 2 } }))
    assert.are.equal(Core.BAGS, rows[1].status)
    assert.are.equal(Core.BAGS, rows[2].status)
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

-- Two small sources for the source helpers: Wowhead with one version, Icy Veins with two.
local function sampleSources()
  return {
    { key = "wowhead", name = "Wowhead", versions = {
      { key = "raid", name = "Raid", page = "Raid BiS", url = "https://www.example.com/bis",
        retrieved = "2026-12-14", list = sampleList() },
    } },
    { key = "icyveins", name = "Icy Veins", note = "No raid list yet", versions = {
      { key = "preraid", name = "Pre-Raid", page = "Pre-Raid BiS", url = "https://www.example.org/bis",
        retrieved = "2026-12-12", note = "Pre-raid", list = sampleList() },
      { key = "affordable", name = "Affordable", page = "Affordable Pre-Raid BiS",
        url = "https://www.example.org/bis", retrieved = "2026-12-12", list = sampleList() },
    } },
  }
end

describe("Core.TooltipLine with a source and version name", function()
  it("names the source and the version", function()
    local index = Core.IndexByItemID(sampleList())
    assert.are.equal("Best in slot (Wowhead, Pre-Raid): Head", Core.TooltipLine(index[101], "Wowhead", "Pre-Raid"))
  end)
end)

describe("Core.FindSource", function()
  local sources = sampleSources()

  it("finds a source by key or name, in any case and spacing", function()
    for _, text in ipairs({ "wowhead", "WowHead", "icyveins", "Icy Veins", "icy-veins", " ICY VEINS " }) do
      assert.is_table(Core.FindSource(sources, text), text)
    end
    assert.are.equal("icyveins", Core.FindSource(sources, "Icy Veins").key)
  end)

  it("finds a source by the start of its key or name", function()
    assert.are.equal("icyveins", Core.FindSource(sources, "icy").key)
    assert.are.equal("wowhead", Core.FindSource(sources, "w").key)
  end)

  it("finds nothing for an unknown, empty or ambiguous name", function()
    assert.is_nil(Core.FindSource(sources, "mobalytics"))
    assert.is_nil(Core.FindSource(sources, ""))
    assert.is_nil(Core.FindSource(sources, nil))
    local both = { { key = "abc", name = "Abc" }, { key = "abd", name = "Abd" } }
    assert.is_nil(Core.FindSource(both, "ab"))
    assert.are.equal("abc", Core.FindSource(both, "abc").key)
  end)

  it("lists the keys in tab order", function()
    assert.are.equal("wowhead, icyveins", Core.SourceKeys(sources))
  end)
end)

describe("Core.FindVersion", function()
  local icy = sampleSources()[2]

  it("finds a source's version by its key", function()
    assert.are.equal(icy.versions[2], Core.FindVersion(icy, "affordable"))
    assert.are.equal(icy.versions[1], Core.FindVersion(icy, "preraid"))
  end)

  it("finds nothing for an unknown or missing key", function()
    assert.is_nil(Core.FindVersion(icy, "raid"))
    assert.is_nil(Core.FindVersion(icy, nil))
  end)
end)

describe("Core.ValidateSources", function()
  it("accepts good sources", function()
    assert.are.same({}, Core.ValidateSources(sampleSources()))
  end)

  it("needs at least one source", function()
    assert.are.same({ "sources: none" }, Core.ValidateSources({}))
    assert.are.same({ "sources: none" }, Core.ValidateSources(nil))
  end)

  it("reports each bad field, naming the source and the version", function()
    local s = sampleSources()
    s[1].key = "Wow Head"
    s[2].name = ""
    local v = s[2].versions[1]
    v.page = nil
    v.url = "http://insecure.example/bis"
    v.retrieved = "14/12/2026"
    local problems = table.concat(Core.ValidateSources(s), "\n")
    assert.matches("source 1: key must be lower%-case letters and digits", problems)
    assert.matches("source icyveins: no name", problems)
    assert.matches("source icyveins version preraid: no page name", problems)
    assert.matches("source icyveins version preraid: url must be an https:// address", problems)
    assert.matches("source icyveins version preraid: retrieved must be a date, YYYY%-MM%-DD", problems)
  end)

  it("rejects \"|\" in a list's names, sources and TODOs, a source's name and note, and a version's fields", function()
    local s = sampleSources()
    local raid, preraid = s[1].versions[1], s[2].versions[1]
    raid.list[1].name = "Hood|r"
    raid.list[2].todo = "a|cffff0000b"
    raid.list[3].source = "Boss||B"
    s[1].name = "Wow|head"
    s[2].note = "x|y"
    preraid.name = "Pre|Raid"
    preraid.page = "Pre|Raid BiS"
    preraid.note = "x|y"
    preraid.url = "https://www.example.org/a|b"
    local problems = table.concat(Core.ValidateSources(s), "\n")
    assert.matches("source wowhead version raid: entry 1: name contains \"|\"", problems, 1, true)
    assert.matches("source wowhead version raid: entry 2: todo contains \"|\"", problems, 1, true)
    assert.matches("source wowhead version raid: entry 3: source contains \"|\"", problems, 1, true)
    assert.matches("source wowhead: name contains \"|\"", problems, 1, true)
    assert.matches("source icyveins: note contains \"|\"", problems, 1, true)
    assert.matches("source icyveins version preraid: name contains \"|\"", problems, 1, true)
    assert.matches("source icyveins version preraid: page contains \"|\"", problems, 1, true)
    assert.matches("source icyveins version preraid: note contains \"|\"", problems, 1, true)
    assert.matches("source icyveins version preraid: url contains \"|\"", problems, 1, true)
  end)

  it("reports duplicate source keys", function()
    local s = sampleSources()
    s[2].key = "wowhead"
    assert.matches("duplicate key wowhead", Core.ValidateSources(s)[1])
  end)

  it("allows a version with no url only with a note saying why", function()
    local s = sampleSources()
    s[2].versions[1].url = nil
    assert.are.same({}, Core.ValidateSources(s))
    s[2].versions[1].note = nil
    assert.are.same({ "source icyveins version preraid: no url, and no note saying why" }, Core.ValidateSources(s))
  end)

  it("checks each version's list and names its source and version", function()
    local s = sampleSources()
    s[2].versions[2].list = { { slot = "nowhere", name = "X", itemID = 1, source = "Y" } }
    assert.are.same({ "source icyveins version affordable: entry 1: unknown slot nowhere" }, Core.ValidateSources(s))
    s[2].versions[2].list = {}
    assert.are.same({ "source icyveins version affordable: no list" }, Core.ValidateSources(s))
    s[2].versions[2].list = nil
    assert.are.same({ "source icyveins version affordable: no list" }, Core.ValidateSources(s))
  end)

  it("rejects a source whose versions are missing or empty", function()
    local s = sampleSources()
    s[1].versions = nil
    s[2].versions = {}
    assert.are.same({ "source wowhead: no versions", "source icyveins: no versions" }, Core.ValidateSources(s))
    s = sampleSources()
    s[1].versions = "raid"
    assert.are.same({ "source wowhead: no versions" }, Core.ValidateSources(s))
  end)

  it("rejects a version with no valid key", function()
    for _, key in ipairs({ false, "", "Pre-Raid", "pre raid" }) do
      local s = sampleSources()
      s[2].versions[2].key = key or nil
      assert.are.same({ "source icyveins version 2: key must be lower-case letters and digits" },
        Core.ValidateSources(s), tostring(key))
    end
  end)

  it("rejects a version with no name, page, read date or list", function()
    local s = sampleSources()
    local v = s[2].versions[2]
    v.name, v.page, v.retrieved, v.list = "", nil, nil, nil
    assert.are.same({
      "source icyveins version affordable: no name",
      "source icyveins version affordable: no page name",
      "source icyveins version affordable: retrieved must be a date, YYYY-MM-DD",
      "source icyveins version affordable: no list",
    }, Core.ValidateSources(s))
  end)

  it("rejects two versions with the same key in one source, but not in two sources", function()
    local s = sampleSources()
    s[2].versions[2].key = "preraid"
    assert.are.same({ "source icyveins version 2: duplicate key preraid" }, Core.ValidateSources(s))
    s = sampleSources()
    s[1].versions[1].key = "preraid"
    assert.are.same({}, Core.ValidateSources(s))
  end)

  it("reports a version that is not a table", function()
    local s = sampleSources()
    s[2].versions[2] = "affordable"
    assert.are.same({ "source icyveins version 2: not a table" }, Core.ValidateSources(s))
  end)
end)

describe("Core.Settings", function()
  local sources = sampleSources()

  it("fills in defaults on a first login", function()
    local s = Core.Settings(nil, sources)
    assert.are.equal("wowhead", s.source)
    assert.are.same({ wowhead = "raid", icyveins = "preraid" }, s.versions)
    assert.is_false(s.minimap.hide)
    assert.are.equal(Core.DEFAULT_MINIMAP_ANGLE, s.minimap.angle)
    assert.are.equal(Core.WINDOW.width, s.window.width)
    assert.are.equal(Core.WINDOW.height, s.window.height)
  end)

  it("keeps good saved values, in the same table", function()
    local saved = { source = "icyveins", versions = { wowhead = "raid", icyveins = "affordable" },
      minimap = { hide = true, angle = 30 }, window = { width = 800, height = 600 } }
    local versions = saved.versions
    local s = Core.Settings(saved, sources)
    assert.are.equal(saved, s)
    assert.are.equal(versions, s.versions)
    assert.are.same({ source = "icyveins", versions = { wowhead = "raid", icyveins = "affordable" },
      minimap = { hide = true, angle = 30 }, window = { width = 800, height = 600 } }, s)
  end)

  it("replaces bad saved values", function()
    local s = Core.Settings({ source = "gone", minimap = { hide = "yes", angle = 0 / 0 }, window = "big" }, sources)
    assert.are.equal("wowhead", s.source)
    assert.is_false(s.minimap.hide)
    assert.are.equal(Core.DEFAULT_MINIMAP_ANGLE, s.minimap.angle)
    assert.are.equal(Core.WINDOW.width, s.window.width)
    local endless = Core.Settings({ minimap = { angle = math.huge } }, sources)
    assert.are.equal(Core.DEFAULT_MINIMAP_ANGLE, endless.minimap.angle)
    assert.are.equal("wowhead", Core.Settings("junk", sources).source)
  end)

  it("keeps the angle in [0, 360)", function()
    assert.are.equal(350, Core.Settings({ minimap = { angle = -10 } }, sources).minimap.angle)
    assert.are.equal(0, Core.Settings({ minimap = { angle = 720 } }, sources).minimap.angle)
  end)

  it("keeps a saved version only when its source has a version with that key", function()
    local s = Core.Settings({ versions = { icyveins = "affordable", wowhead = "preraid" } }, sources)
    assert.are.same({ wowhead = "raid", icyveins = "affordable" }, s.versions)
  end)

  it("falls back to each source's first version when the saved one is missing or unknown", function()
    assert.are.same({ wowhead = "raid", icyveins = "preraid" },
      Core.Settings({ versions = { icyveins = "fullraid" } }, sources).versions)
    assert.are.same({ wowhead = "raid", icyveins = "preraid" },
      Core.Settings({ versions = { icyveins = 2, gone = "raid" } }, sources).versions)
    assert.are.same({ wowhead = "raid", icyveins = "preraid" }, Core.Settings({ versions = "junk" }, sources).versions)
    assert.are.same({ wowhead = "raid", icyveins = "preraid" }, Core.Settings("junk", sources).versions)
    assert.are.same({ wowhead = "raid", icyveins = "preraid" }, Core.Settings(nil, sources).versions)
  end)
end)

describe("Core.WindowSize", function()
  it("keeps a size within the bounds", function()
    local w = Core.WINDOW
    assert.are.same({ w.minWidth, w.minHeight }, { Core.WindowSize(10, 10) })
    assert.are.same({ w.maxWidth, w.maxHeight }, { Core.WindowSize(1e6, 1e6) })
    assert.are.same({ 800, 600 }, { Core.WindowSize(800, 600) })
    assert.are.same({ w.width, w.height }, { Core.WindowSize(nil, "tall") })
  end)

  it("is a bit wider than the first window (590 px)", function()
    assert.is_true(Core.WINDOW.width > 590)
  end)
end)

describe("Core.StackRows", function()
  it("stacks rows one under the other with a gap", function()
    local tops, total = Core.StackRows({ 30, 50, 20 }, 4)
    assert.are.same({ 0, 34, 88 }, tops)
    assert.are.equal(108, total)
  end)

  it("is empty for no rows", function()
    local tops, total = Core.StackRows({}, 4)
    assert.are.same({}, tops)
    assert.are.equal(0, total)
  end)
end)

describe("minimap angles", function()
  local function near(a, b) return math.abs(a - b) < 1e-9 end

  it("measures the angle counter-clockwise from the right", function()
    assert.are.equal(0, Core.AngleOf(10, 0))
    assert.are.equal(90, Core.AngleOf(0, 10))
    assert.are.equal(180, Core.AngleOf(-10, 0))
    assert.are.equal(270, Core.AngleOf(0, -10))
    assert.are.equal(Core.DEFAULT_MINIMAP_ANGLE, Core.AngleOf(0, 0))
  end)

  it("turns an angle and a radius back into an offset", function()
    local x, y = Core.MinimapOffset(90, 80)
    assert.is_true(near(x, 0) and near(y, 80))
    x, y = Core.MinimapOffset(Core.AngleOf(-3, 4), 5)
    assert.is_true(near(x, -3) and near(y, 4))
  end)
end)
