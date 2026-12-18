-- Best-in-slot lists: Affliction Warlock, raid boss DPS (level 60 Troll, so Horde). Each source is a tab in the
-- window, in this order, and holds every list (version) its page publishes, chosen in the drop-down on its tab.
--
-- Source fields (checked by Core.ValidateSources): key (what /bis missing <source> takes), name (the tab), note
-- (optional; it names any list the page has that is left out, because it is empty or not published yet), versions.
-- Version fields: key (what the saved choice remembers, unique within the source), name (a short label for the
-- drop-down and the item tooltip line), page (the page's title for the list, shown in the window's title), url
-- (left out only when it was not recorded, and the note says so), retrieved (the date the list was read), note
-- (optional), list. The first version is the one shown until the player picks another.
-- Entry fields: slot (a key of Core.SLOTS), name, itemID (number, or nil when unknown), source, todo (set whenever
-- something in the entry is unknown or unconfirmed).
--
-- Only slot, item and source facts are copied from the pages. Each version's comment gives the date its list was read
-- and the date its item IDs were checked against the Forever item database at db.icy-veins.com/wow-forever/items/<id>,
-- where each one shows the same item name.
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
      versions = {
        {
          key = "raid",
          name = "Raid",
          page = "Raid BiS",
          url = "https://www.wowhead.com/forever/guide/classes/warlock/affliction/bis-gear",
          -- Read on 2026-12-14; the page said it was last updated on 2026-12-14. The list is its "Raid BiS" tab: the
          -- first item of each slot's section, which the page calls the Raid BiS. Its item IDs were checked on
          -- 2026-12-14 against db.icy-veins.com/wow-forever/items/<id>.
          retrieved = "2026-12-14",
          note = "The page's Raid BiS tab showed other items on 2026-12-18",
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
          -- Read on 2026-12-18 from the same page (dateModified 2026-12-17): its "Demonheart Set" tab, "the Raid BiS
          -- gear with all 5 pieces of the tier set". Its item IDs were checked on 2026-12-18 against
          -- db.icy-veins.com/wow-forever/items/<id>. Sources are from the page's per-slot tables, read on
          -- 2026-12-18; an item the page lists as "Not confirmed yet" (Source pending) keeps a TODO.
          key = "demonheart",
          name = "Demonheart Set",
          page = "Demonheart Set",
          url = "https://www.wowhead.com/forever/guide/classes/warlock/affliction/bis-gear",
          retrieved = "2026-12-18",
          list = {
            { slot = "head", name = "Demonheart Skullcap", itemID = 280887,
              source = "Onyxia, Onyxia's Lair" },
            { slot = "neck", name = "King's Covenant", itemID = 278495,
              source = "Raid drop",
              todo = "Source not confirmed yet, per Wowhead (2026-12-18)" },
            { slot = "shoulder", name = "Demonheart Spaulders", itemID = 280882,
              source = "Tier 1 token (Corrupted Pauldrons of the Harbinger) from Kathris "
                .. "the Haunted, Hyjal Summit" },
            { slot = "back", name = "Astral Veil", itemID = 278539,
              source = "Vaelorian, Hyjal Summit" },
            { slot = "chest", name = "Demonheart Robes", itemID = 280883,
              source = "The Wild King, Hyjal Summit" },
            { slot = "wrist", name = "Dryad's Wrist Bindings", itemID = 19595,
              source = "Warsong Outriders (Horde) or Silverwing Sentinels (Alliance), Exalted" },
            { slot = "hands", name = "Demonheart Gloves", itemID = 280888,
              source = "Hyjal Summit",
              todo = "Source not confirmed yet, per Wowhead (2026-12-18)" },
            { slot = "waist", name = "Belt of the Archmage", itemID = 18405,
              source = "Tailoring 295 (pattern 18414)" },
            { slot = "legs", name = "Leggings of Overwhelming Power", itemID = 279495,
              source = "Well of Sorrow, The Barrow Deeps" },
            { slot = "feet", name = "Demonheart Boots", itemID = 280889,
              source = "Tracker Stillwind, Hyjal Summit" },
            { slot = "finger1", name = "Signet of Darkhallow", itemID = 278981,
              source = "Raid drop",
              todo = "Source not confirmed yet, per Wowhead (2026-12-18)" },
            { slot = "finger2", name = "Warden's Signet of Brilliance", itemID = 275982,
              source = "The Watchers, Exalted" },
            { slot = "trinket1", name = "Royal Seal of Eldre'Thalas", itemID = 18467,
              source = "Quest \"Harnessing Shadows\" (7502)" },
            { slot = "trinket2", name = "Weakness Analyzer", itemID = 272438,
              source = "Pix Xizzix, Stranglethorn Vale, 125 Tarnished Undermine Real" },
            { slot = "mainhand", name = "Soulrip Staff", itemID = 278229,
              source = "Kathris the Haunted, Hyjal Summit" },
            { slot = "ranged", name = "Wand of Forgotten Wails", itemID = 278226,
              source = "Old Gloomlurker, Hyjal Summit" },
          },
        },
        {
          -- Read on 2026-12-18 from the same page: its "Pre-raid Technical" tab, "the best item without raid drops,
          -- whatever it takes to get it". Its item IDs were checked on 2026-12-18, and its sources taken as for
          -- the Demonheart Set above.
          key = "technical",
          name = "Pre-Raid Technical",
          page = "Pre-raid Technical",
          url = "https://www.wowhead.com/forever/guide/classes/warlock/affliction/bis-gear",
          retrieved = "2026-12-18",
          list = {
            { slot = "head", name = "Spellweaver's Turban", itemID = 22267,
              source = "General Drakkisath, Blackrock Spire" },
            { slot = "neck", name = "Dark Advisor's Pendant", itemID = 18691,
              source = "Vectus, Scholomance" },
            { slot = "shoulder", name = "Mantle of the Timbermaw", itemID = 19050,
              source = "Tailoring 290 (pattern 19218), needs Revered with Timbermaw Hold" },
            { slot = "back", name = "Arcanoweave Cloak", itemID = 272411,
              source = "Pix Xizzix, Stranglethorn Vale, 75 Tarnished Undermine Real" },
            { slot = "chest", name = "Robe of the Void", itemID = 14153,
              source = "Tailoring 295 (pattern 14514), binds on pickup: crafter only" },
            { slot = "wrist", name = "Dryad's Wrist Bindings", itemID = 19595,
              source = "Warsong Outriders (Horde) or Silverwing Sentinels (Alliance), Exalted" },
            { slot = "hands", name = "Felcloth Gloves", itemID = 18407,
              source = "Tailoring 280 (pattern 18415)" },
            { slot = "waist", name = "Belt of the Archmage", itemID = 18405,
              source = "Tailoring 295 (pattern 18414)" },
            { slot = "legs", name = "Leggings of Torment", itemID = 22342,
              source = "Lord Valthalak, Blackrock Spire" },
            { slot = "feet", name = "Master's Boots", itemID = 10247,
              source = "World drop; the list wants the \"of Shadow Wrath\" suffix" },
            { slot = "finger1", name = "Eye of Orgrimmar", itemID = 12545,
              source = "Quest \"The Princess Saved?\" (4004, Horde); the Alliance gets "
                .. "Songstone of Ironforge (12543) from \"The Princess's Surprise\" (4363)" },
            { slot = "finger2", name = "Channeler's Ring", itemID = 272406,
              source = "Pix Xizzix, Stranglethorn Vale, 75 Tarnished Undermine Real" },
            { slot = "trinket1", name = "Weakness Analyzer", itemID = 272438,
              source = "Pix Xizzix, Stranglethorn Vale, 125 Tarnished Undermine Real" },
            { slot = "trinket2", name = "Royal Seal of Eldre'Thalas", itemID = 18467,
              source = "Quest \"Harnessing Shadows\" (7502)" },
            { slot = "mainhand", name = "Ironbark Staff", itemID = 20220,
              source = "Exalted with your Arathi Basin faction (The Defilers, Horde)" },
            { slot = "ranged", name = "Skul's Ghastly Touch", itemID = 13396,
              source = "Skul, Stratholme" },
          },
        },
        {
          -- Read on 2026-12-18 from the same page: its "Pre-raid Realistic" tab, "a pre-raid set from dungeons,
          -- quests, crafting, and Pix Xizzix, with no reputation or PvP grinds". Its item IDs were checked on
          -- 2026-12-18, and its sources taken as for the Demonheart Set above.
          key = "realistic",
          name = "Pre-Raid Realistic",
          page = "Pre-raid Realistic",
          url = "https://www.wowhead.com/forever/guide/classes/warlock/affliction/bis-gear",
          retrieved = "2026-12-18",
          list = {
            { slot = "head", name = "Spellweaver's Turban", itemID = 22267,
              source = "General Drakkisath, Blackrock Spire" },
            { slot = "neck", name = "Dark Advisor's Pendant", itemID = 18691,
              source = "Vectus, Scholomance" },
            { slot = "shoulder", name = "Felcloth Shoulders", itemID = 14112,
              source = "Tailoring 265 (pattern 14508)" },
            { slot = "back", name = "Arcanoweave Cloak", itemID = 272411,
              source = "Pix Xizzix, Stranglethorn Vale, 75 Tarnished Undermine Real" },
            { slot = "chest", name = "Robe of Winter Night", itemID = 14136,
              source = "Tailoring 245 (pattern 14493)" },
            { slot = "wrist", name = "Sublime Wristguards", itemID = 18497,
              source = "Guard Mol'dar or Guard Slip'kik, Dire Maul" },
            { slot = "hands", name = "Felcloth Gloves", itemID = 18407,
              source = "Tailoring 280 (pattern 18415)" },
            { slot = "waist", name = "Magician's Cord", itemID = 272393,
              source = "Pix Xizzix, Stranglethorn Vale, 100 Tarnished Undermine Real" },
            { slot = "legs", name = "Leggings of Torment", itemID = 22342,
              source = "Lord Valthalak, Blackrock Spire" },
            { slot = "feet", name = "Omnicast Boots", itemID = 11822,
              source = "Golem Lord Argelmach, Blackrock Depths" },
            { slot = "finger1", name = "Eye of Orgrimmar", itemID = 12545,
              source = "Quest \"The Princess Saved?\" (4004, Horde); the Alliance gets "
                .. "Songstone of Ironforge (12543) from \"The Princess's Surprise\" (4363)" },
            { slot = "finger2", name = "Channeler's Ring", itemID = 272406,
              source = "Pix Xizzix, Stranglethorn Vale, 75 Tarnished Undermine Real" },
            { slot = "trinket1", name = "Weakness Analyzer", itemID = 272438,
              source = "Pix Xizzix, Stranglethorn Vale, 125 Tarnished Undermine Real" },
            { slot = "trinket2", name = "Royal Seal of Eldre'Thalas", itemID = 18467,
              source = "Quest \"Harnessing Shadows\" (7502)" },
            { slot = "mainhand", name = "Rod of the Ogre Magi", itemID = 18534,
              source = "Gordok Tribute, Dire Maul" },
            { slot = "ranged", name = "Skul's Ghastly Touch", itemID = 13396,
              source = "Skul, Stratholme" },
          },
        },
      },
    },
    {
      key = "icyveins",
      name = "Icy Veins",
      note = "No Full Raid version: the page's table was empty on 2026-12-14 and 2026-12-18",
      versions = {
        {
          -- Read on 2026-12-14; the page said it was last updated on 2026-12-12. The list is its "Complete Pre-Raid
          -- Best in Slot" table. Its item IDs were checked on 2026-12-14 against
          -- db.icy-veins.com/wow-forever/items/<id>.
          key = "preraid",
          name = "Complete Pre-Raid",
          page = "Complete Pre-Raid BiS",
          url = "https://www.icy-veins.com/wow-forever/affliction-warlock-ranged-dps-pve-gear-best-in-slot",
          retrieved = "2026-12-14",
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
          -- Read on 2026-12-18 from the same page (last updated 2026-12-12): its "Affordable Pre-Raid Best in Slot"
          -- table. Every item ID was checked on 2026-12-18 against db.icy-veins.com/wow-forever/items/<id>, where each
          -- one shows the same item name.
          key = "affordable",
          name = "Affordable Pre-Raid",
          page = "Affordable Pre-Raid BiS",
          url = "https://www.icy-veins.com/wow-forever/affliction-warlock-ranged-dps-pve-gear-best-in-slot",
          retrieved = "2026-12-18",
          list = {
            { slot = "head", name = "Spellweaver's Turban", itemID = 22267,
              source = "General Drakkisath, Upper Blackrock Spire" },
            { slot = "neck", name = "Nacreous Shell Necklace", itemID = 22403,
              source = "Cannon Master Willey, Stratholme (Living)" },
            { slot = "shoulder", name = "Felcloth Shoulders", itemID = 14112,
              source = "Tailoring" },
            { slot = "back", name = "Arcanoweave Cloak", itemID = 272411,
              source = "Pix Xizzix, 75 Tarnished Undermine Real" },
            { slot = "chest", name = "Robe of Winter Night", itemID = 14136,
              source = "Tailoring" },
            { slot = "wrist", name = "Sublime Wristguards", itemID = 18497,
              source = "Guard Mol'dar or Guard Slip'kik, Dire Maul North" },
            { slot = "hands", name = "Felcloth Gloves", itemID = 18407,
              source = "Tailoring" },
            { slot = "waist", name = "Ban'thok Sash", itemID = 11662,
              source = "Ok'thor the Breaker, Blackrock Depths" },
            { slot = "legs", name = "Skyshroud Leggings", itemID = 13170,
              source = "Highlord Omokk, Lower Blackrock Spire" },
            { slot = "feet", name = "Omnicast Boots", itemID = 11822,
              source = "Golem Lord Argelmach, Blackrock Depths" },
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
      versions = {
        {
          -- Read on 2026-12-13, as the source's comment above says. Its item IDs were checked on 2026-12-14 against
          -- db.icy-veins.com/wow-forever/items/<id>.
          key = "raid",
          name = "Raid",
          page = "Affliction raid list (preview)",
          retrieved = "2026-12-13",
          note = "First list; 3 IDs, 2 sources from Wowhead, 1 ID confirmed there; address not recorded. Guide's "
            .. "With Raid Loot tab showed other items on 2026-12-18",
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
        {
          -- Read on 2026-12-18 from the Mobalytics guide (updated 2026-12-17): its "Affliction Pre-Raid BiS (Zero
          -- Raid Loot)" tab. The page shows no item IDs, so each was matched by name and checked on 2026-12-18
          -- against db.icy-veins.com/wow-forever/items/<id>.
          key = "preraid",
          name = "Pre-Raid",
          page = "Affliction Pre-Raid BiS (Zero Raid Loot)",
          url = "https://mobalytics.gg/wow-forever/classes/affliction-warlock-guide",
          retrieved = "2026-12-18",
          list = {
            { slot = "head", name = "Spellweaver's Turban", itemID = 22267,
              source = "General Drakkisath, Blackrock Spire" },
            { slot = "neck", name = "Nacreous Shell Necklace", itemID = 22403,
              source = "Cannon Master Willey, Stratholme" },
            { slot = "shoulder", name = "Mantle of the Timbermaw", itemID = 19050,
              source = "Tailoring" },
            { slot = "back", name = "Arcanoweave Cloak", itemID = 272411,
              source = "Pix Xizzix (vendor)" },
            { slot = "chest", name = "Robe of Winter Night", itemID = 14136,
              source = "Tailoring" },
            { slot = "wrist", name = "Master's Bracers", itemID = 10248,
              todo = "Mobalytics shows no source; it wants the bind-on-equip \"of Shadow Wrath\" suffix (2026-12-18)" },
            { slot = "hands", name = "Felcloth Gloves", itemID = 18407,
              source = "Tailoring" },
            { slot = "waist", name = "Master's Belt", itemID = 10255,
              todo = "Mobalytics shows no source; it wants the bind-on-equip \"of Shadow Wrath\" suffix (2026-12-18)" },
            { slot = "legs", name = "Leggings of Torment", itemID = 22342,
              source = "Lord Valthalak, Blackrock Spire" },
            { slot = "feet", name = "Omnicast Boots", itemID = 11822,
              source = "Golem Lord Argelmach, Blackrock Depths" },
            { slot = "finger1", name = "Channeler's Ring", itemID = 272406,
              source = "Pix Xizzix (vendor)" },
            { slot = "finger2", name = "Don Mauricio's Band of Domination", itemID = 22433,
              source = "Darkmaster Gandling, Scholomance" },
            { slot = "trinket1", name = "Royal Seal of Eldre'Thalas", itemID = 18467,
              source = "Quest \"Harnessing Shadows\"" },
            { slot = "trinket2", name = "Weakness Analyzer", itemID = 272438,
              source = "Pix Xizzix (vendor)" },
            { slot = "mainhand", name = "Ironbark Staff", itemID = 20220,
              source = "Samuel Hawke (vendor)" },
            { slot = "ranged", name = "Skul's Ghastly Touch", itemID = 13396,
              source = "Skul, Stratholme" },
          },
        },
      },
    },
  },
}

if type(ns) == "table" then
  ns.Data = Data
  if ns.loaded then ns.loaded["Data.lua"] = true end -- last: see Boot.lua
end
return Data
