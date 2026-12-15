-- Best-in-slot list: Affliction Warlock, raid (level 60 Troll, so Horde).
--
-- Built by hand from the "Raid gear to chase (Affliction)" table of the warlock build plan
-- (Mobalytics' Affliction raid list, updated 2026-12-13; it calls itself a preview).
-- Item IDs and sources were read on 2026-12-13 from:
--   Method, Phase 1 raid loot and Tier 1 sets pages (method.gg/wow-forever/...)
--   Conquest Capped, Hyjal Summit loot and tier tokens guides (conquestcapped.com/guides/wow-forever/...)
--   MythicSim, Affliction Warlock BiS (mythicsim.com/wow-forever/bis/affliction-warlock)
--
-- Fields: slot (a key of Core.SLOTS), name, itemID (number, or nil when unknown), source,
-- todo (set whenever something in the entry is unknown or unconfirmed).
-- Nothing here is fetched at run time.

local _, ns = ...

local Data = {
  name = "Affliction Warlock (raid)",
  list = {
    { slot = "head", name = "Shawl of the Seventh Vision", itemID = 279484,
      source = "Ancient of Decay, Hyjal Summit" },
    { slot = "neck", name = "King's Covenant", itemID = nil,
      source = nil,
      todo = "Item ID and source unknown: not on Method, Conquest Capped or MythicSim (2026-12-13)" },
    { slot = "shoulder", name = "Demonheart Spaulders", itemID = 280882,
      source = "Tier 1: Corrupted Pauldrons of the Harbinger (token 279030) from Kathris the Haunted, "
        .. "Hyjal Summit, turned in through \"The Weight of the World\" (Stratholme). Or Tailoring, "
        .. "with the Rousing Seed Pod" },
    { slot = "back", name = "Astral Veil", itemID = 278539,
      source = "Time-Lost Battalion, Hyjal Summit" },
    { slot = "chest", name = "Robe of the Void", itemID = 14153,
      source = "Tailoring (binds on pickup)" },
    { slot = "wrist", name = "Dryad's Wrist Bindings", itemID = 19595,
      source = "Warsong Gulch reputation (Kelm Hargunth, Horde)",
      todo = "Source per MythicSim only; unconfirmed for Forever" },
    { slot = "hands", name = "Demonheart Gloves", itemID = 280888,
      source = "Tailoring, with a Mount Hyjal recipe",
      todo = "Item ID 280888 unconfirmed: not on the Forever item database at outof.games (2026-12-14). "
        .. "Tier 1 token (Corrupted Gloves of the Harbinger, 279036): drop source unknown (2026-12-13)" },
    { slot = "waist", name = "Belt of the Archmage", itemID = 18405,
      source = "Tailoring" },
    { slot = "legs", name = "Leggings of Overwhelming Power", itemID = 279495,
      source = "Well of Sorrow, The Barrow Deeps" },
    { slot = "feet", name = "Shriekstep Slippers", itemID = 278463,
      source = "Kathris the Haunted, Hyjal Summit" },
    { slot = "finger1", name = "Band of the Bound Wyrm", itemID = 278395,
      source = "Nythus the Dreambound, Hyjal Summit",
      todo = "Source per MythicSim and Method; the build plan had none" },
    { slot = "finger2", name = "Warden's Signet of Brilliance", itemID = nil,
      source = nil,
      todo = "Item ID and source unknown: not on Method, Conquest Capped or MythicSim (2026-12-13)" },
    { slot = "trinket1", name = "Royal Seal of Eldre'Thalas", itemID = 18467,
      source = "Quest \"Harnessing Shadows\" (Dire Maul), Warlock version" },
    { slot = "trinket2", name = "Weakness Analyzer", itemID = nil,
      source = "Pix Xizzix, 125 Tarnished Undermine Real",
      todo = "Item ID unknown: not on Method, Conquest Capped or MythicSim (2026-12-13)" },
    { slot = "mainhand", name = "Ironbark Staff", itemID = 20220,
      source = "Arathi Basin reputation (The Defilers, Horde)",
      todo = "Source per MythicSim only; unconfirmed for Forever" },
    { slot = "ranged", name = "Wand of Forgotten Wails", itemID = 278226,
      source = "Old Gloomlurker, Hyjal Summit" },
  },
}

if type(ns) == "table" then
  ns.Data = Data
  if ns.loaded then ns.loaded["Data.lua"] = true end -- last: see Boot.lua
end
return Data
