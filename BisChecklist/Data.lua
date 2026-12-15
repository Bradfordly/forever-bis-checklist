-- Best-in-slot lists: Affliction Warlock, raid boss DPS (level 60 Troll, so Horde). One list per source; each is a
-- tab in the window, in this order.
--
-- Source fields (checked by Core.ValidateSources): key (what /bis missing <source> takes), name (the tab), page
-- (which list on the page), url (left out only when it was not recorded, and the note says so), retrieved (the
-- date the list was read), note (optional).
-- Entry fields: slot (a key of Core.SLOTS), name, itemID (number, or nil when unknown), source, todo (set whenever
-- something in the entry is unknown or unconfirmed).
--
-- Only slot, item and source facts are copied from the pages. Every item ID was checked on 2026-12-14 against the
-- Forever item database at db.icy-veins.com/wow-forever/items/<id>, where each one shows the same item name.
-- An item with a random suffix ("of Shadow Wrath") is listed under its base name, which is what the game calls it;
-- any copy of it counts as owned, whatever its suffix.
-- Nothing here is fetched at run time.
--
-- The MIT licence of this add-on does not cover the ranking data in this file: which item each site ranks best for
-- each slot is those sites' work, copied here as facts (slot, item, item ID, source). See NOTICE.txt.

local _, ns = ...

local Data = {
  name = "Affliction Warlock", -- the window's title adds the selected list's source and page
  sources = {
    {
      key = "wowhead",
      name = "Wowhead",
      page = "Raid BiS",
      url = "https://www.wowhead.com/forever/guide/classes/warlock/affliction/bis-gear",
      -- The page says it was last updated on 2026-12-14. The list is its "Raid BiS" tab: the first item of each
      -- slot's section, which the page calls the Raid BiS.
      retrieved = "2026-12-14",
      list = {
        { slot = "head", name = "Shawl of the Seventh Vision", itemID = 279484,
          source = "Ancient of Decay, Hyjal Summit" },
        { slot = "neck", name = "King's Covenant", itemID = 278495,
          source = "Raid drop",
          todo = "Boss not confirmed yet, per Wowhead (2026-12-14)" },
        { slot = "shoulder", name = "Demonheart Spaulders", itemID = 280882,
          source = "Tier 1 token (Corrupted Pauldrons of the Harbinger) from Kathris, Hyjal Summit" },
        { slot = "back", name = "Astral Veil", itemID = 278539,
          source = "Vaelorian (Time-Lost Battalion), Hyjal Summit" },
        { slot = "chest", name = "Robe of the Void", itemID = 14153,
          source = "Tailoring 295 (binds on pickup)" },
        { slot = "wrist", name = "Dryad's Wrist Bindings", itemID = 19595,
          source = "Warsong Outriders, Exalted (Horde)" },
        { slot = "hands", name = "Demonheart Gloves", itemID = 280888,
          source = "Hyjal Summit",
          todo = "Boss not confirmed yet, per Wowhead (2026-12-14)" },
        { slot = "waist", name = "Belt of the Archmage", itemID = 18405,
          source = "Tailoring 295" },
        { slot = "legs", name = "Leggings of Overwhelming Power", itemID = 279495,
          source = "Well of Sorrow, The Barrow Deeps" },
        { slot = "feet", name = "Shriekstep Slippers", itemID = 278463,
          source = "Kathris, Hyjal Summit" },
        { slot = "finger1", name = "Warden's Signet of Brilliance", itemID = 275982,
          source = "The Watchers, Exalted" },
        { slot = "finger2", name = "Band of the Bound Wyrm", itemID = 278395,
          source = "Nythus the Dreambound, Hyjal Summit" },
        { slot = "trinket1", name = "Weakness Analyzer", itemID = 272438,
          source = "Pix Xizzix, Stranglethorn Vale" },
        { slot = "trinket2", name = "Royal Seal of Eldre'Thalas", itemID = 18467,
          source = "Quest \"Harnessing Shadows\"" },
        { slot = "mainhand", name = "Ironbark Staff", itemID = 20220,
          source = "The Defilers, Exalted (Horde)" },
        { slot = "ranged", name = "Wand of Forgotten Wails", itemID = 278226,
          source = "Old Gloomlurker, Hyjal Summit" },
      },
    },
    {
      key = "icyveins",
      name = "Icy Veins",
      page = "Complete Pre-Raid BiS",
      url = "https://www.icy-veins.com/wow-forever/affliction-warlock-ranged-dps-pve-gear-best-in-slot",
      retrieved = "2026-12-14", -- the page says it was last updated on 2026-12-12
      note = "Pre-raid list: the page's Full Raid BiS table was empty on 2026-12-14",
      list = {
        { slot = "head", name = "Spellweaver's Turban", itemID = 22267,
          source = "General Drakkisath, Upper Blackrock Spire" },
        { slot = "neck", name = "Dark Advisor's Pendant", itemID = 18691,
          source = "Vectus, Scholomance" },
        { slot = "shoulder", name = "Mantle of the Timbermaw", itemID = 19050,
          source = "Tailoring" },
        { slot = "back", name = "Arcanoweave Cloak", itemID = 272411,
          source = "Pix Xizzix, 75 Tarnished Undermine Real" },
        { slot = "chest", name = "Robe of the Void", itemID = 14153,
          source = "Tailoring (binds on pickup)" },
        { slot = "wrist", name = "Tearfall Bracers", itemID = 13409,
          source = "The Unforgiven, Stratholme (Living); the list wants the \"of Shadow Wrath\" suffix" },
        { slot = "hands", name = "Felcloth Gloves", itemID = 18407,
          source = "Tailoring" },
        { slot = "waist", name = "Belt of the Archmage", itemID = 18405,
          source = "Tailoring" },
        { slot = "legs", name = "Leggings of Torment", itemID = 22342,
          source = "Lord Valthalak, Upper Blackrock Spire" },
        { slot = "feet", name = "Master's Boots", itemID = 10247,
          source = "World drop (binds on equip); the list wants the \"of Shadow Wrath\" suffix" },
        { slot = "finger1", name = "Eye of Orgrimmar", itemID = 12545,
          source = "Quest \"The Princess Saved?\" (Horde), after Emperor Dagran Thaurissan, Blackrock Depths" },
        { slot = "finger2", name = "Channeler's Ring", itemID = 272406,
          source = "Pix Xizzix, 75 Tarnished Undermine Real" },
        { slot = "trinket1", name = "Weakness Analyzer", itemID = 272438,
          source = "Pix Xizzix, 125 Tarnished Undermine Real" },
        { slot = "trinket2", name = "Royal Seal of Eldre'Thalas", itemID = 18467,
          source = "Quest \"Harnessing Shadows\" (Lorekeeper Mykos, Dire Maul)" },
        { slot = "mainhand", name = "Rod of the Ogre Magi", itemID = 18534,
          source = "Gordok Tribute chest, Dire Maul North" },
        { slot = "ranged", name = "Skul's Ghastly Touch", itemID = 13396,
          source = "Skul, Stratholme (Living)" },
      },
    },
    {
      -- The add-on's first list, with its remaining TODOs: built by hand from the "Raid gear to chase
      -- (Affliction)" table of the warlock build plan (Mobalytics' Affliction raid list, updated 2026-12-13; it
      -- calls itself a preview). Item IDs and sources were read on 2026-12-13 from:
      --   Method, Phase 1 raid loot and Tier 1 sets pages (method.gg/wow-forever/...)
      --   Conquest Capped, Hyjal Summit loot and tier tokens guides (conquestcapped.com/guides/wow-forever/...)
      --   MythicSim, Affliction Warlock BiS (mythicsim.com/wow-forever/bis/affliction-warlock)
      -- On 2026-12-14 the IDs of King's Covenant (278495), Warden's Signet of Brilliance (275982) and Weakness
      -- Analyzer (272438) were filled in from Wowhead's page (the Wowhead tab), and Demonheart Gloves' 280888
      -- confirmed there; all four were checked against the Forever item database
      -- (db.icy-veins.com/wow-forever/items/<id>). The neck's and the signet's sources are Wowhead's too, and their
      -- TODOs, the gloves' and the trinket's were cut to what is still unknown.
      key = "mobalytics",
      name = "Mobalytics",
      page = "Affliction raid list (preview)",
      retrieved = "2026-12-13",
      note = "The add-on's first list; three item IDs and two sources since taken from Wowhead, and one ID "
        .. "confirmed there. "
        .. "The Mobalytics page address was not recorded",
      list = {
        { slot = "head", name = "Shawl of the Seventh Vision", itemID = 279484,
          source = "Ancient of Decay, Hyjal Summit" },
        { slot = "neck", name = "King's Covenant", itemID = 278495,
          source = "Raid drop",
          todo = "Boss unknown: Wowhead says where it drops isn't known yet (2026-12-14)" },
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
          todo = "Tier 1 token (Corrupted Gloves of the Harbinger, 279036): drop source unknown (2026-12-13)" },
        { slot = "waist", name = "Belt of the Archmage", itemID = 18405,
          source = "Tailoring" },
        { slot = "legs", name = "Leggings of Overwhelming Power", itemID = 279495,
          source = "Well of Sorrow, The Barrow Deeps" },
        { slot = "feet", name = "Shriekstep Slippers", itemID = 278463,
          source = "Kathris the Haunted, Hyjal Summit" },
        { slot = "finger1", name = "Band of the Bound Wyrm", itemID = 278395,
          source = "Nythus the Dreambound, Hyjal Summit",
          todo = "Source per MythicSim and Method; the Mobalytics list gave none" },
        { slot = "finger2", name = "Warden's Signet of Brilliance", itemID = 275982,
          source = "The Watchers, Exalted" },
        { slot = "trinket1", name = "Royal Seal of Eldre'Thalas", itemID = 18467,
          source = "Quest \"Harnessing Shadows\" (Dire Maul), Warlock version" },
        { slot = "trinket2", name = "Weakness Analyzer", itemID = 272438,
          source = "Pix Xizzix, 125 Tarnished Undermine Real" },
        { slot = "mainhand", name = "Ironbark Staff", itemID = 20220,
          source = "Arathi Basin reputation (The Defilers, Horde)",
          todo = "Source per MythicSim only; unconfirmed for Forever" },
        { slot = "ranged", name = "Wand of Forgotten Wails", itemID = 278226,
          source = "Old Gloomlurker, Hyjal Summit" },
      },
    },
  },
}

if type(ns) == "table" then
  ns.Data = Data
  if ns.loaded then ns.loaded["Data.lua"] = true end -- last: see Boot.lua
end
return Data
