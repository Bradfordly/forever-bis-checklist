# forever-bis-checklist

Out-of-combat best-in-slot checklist add-on for WoW: Forever.

For each gear slot it shows the best-in-slot item, whether you have it (equipped, in your bags or in your bank),
and where it drops or how it is crafted. Item tooltips get a "Best in slot (Wowhead, Raid): <slot>" line for each
site whose chosen list the item is on.

The lists are for an Affliction Warlock, judged on raid boss DPS (level 60, Horde). Each BiS site has its own tab in
the window, and a drop-down under the tabs picks which of that site's lists (versions: raid, pre-raid and so on) the
tab shows. They are static tables in [`BisChecklist/Data.lua`](BisChecklist/Data.lua): nothing is fetched while you
play.

| Tab | Version (drop-down) | Page | List used | Read |
| --- | --- | --- | --- | --- |
| Wowhead | Raid (the first) | [Affliction Warlock DPS BiS Gear (WoW: Forever)](https://www.wowhead.com/forever/guide/classes/warlock/affliction/bis-gear) | Raid BiS (page updated 2026-12-14); the tab showed other items on 2026-12-18 | 2026-12-14 |
| Wowhead | Demonheart Set | same page | Demonheart Set (page updated 2026-12-17); sources from its per-slot tables (2026-12-18); three marked "Not confirmed yet" keep a TODO | 2026-12-18 |
| Wowhead | Pre-Raid Technical | same page | Pre-raid Technical; sources from its per-slot tables | 2026-12-18 |
| Wowhead | Pre-Raid Realistic | same page | Pre-raid Realistic; sources from its per-slot tables | 2026-12-18 |
| Icy Veins | Complete Pre-Raid (the first) | [Affliction Warlock DPS Gear and Best in Slot (WoW: Forever)](https://www.icy-veins.com/wow-forever/affliction-warlock-ranged-dps-pve-gear-best-in-slot) | Complete Pre-Raid BiS (page updated 2026-12-12) | 2026-12-14 |
| Icy Veins | Affordable Pre-Raid | same page | Affordable Pre-Raid BiS. The page's Full Raid BiS table was still empty, so it has no version | 2026-12-18 |
| Mobalytics | Raid (the first) | Mobalytics' Affliction raid list (preview); its address was not recorded | The add-on's first list, with its remaining TODOs; three item IDs (278495, 275982, 272438) and the neck's and the signet's sources now come from Wowhead, which also confirmed 280888 | 2026-12-13 |
| Mobalytics | Pre-Raid | [Affliction Warlock Guide (WoW: Forever)](https://mobalytics.gg/wow-forever/classes/affliction-warlock-guide) | Affliction Pre-Raid BiS (Zero Raid Loot) (page updated 2026-12-17); item IDs matched by name, as the page gives none | 2026-12-18 |

Wowhead and Icy Veins have a WoW: Forever page, so no Classic Era page was needed. Only slot, item and source facts are
copied. Every item ID was checked against the Forever item database (`db.icy-veins.com/wow-forever/items/<id>`) on the
date its version was read (2026-12-14, or 2026-12-18 for the versions added then). Entries still marked `todo` have an
unknown item ID or an unconfirmed source. The Mobalytics tab is the add-on's first list, with these changes from
Wowhead: the item IDs of King's Covenant (278495), Warden's Signet of Brilliance (275982) and Weakness Analyzer (272438)
were filled in, and Demonheart Gloves' 280888 was confirmed. King's Covenant and the signet now give Wowhead's sources.
The TODOs for those four were cut to what is still unknown: King's Covenant's boss and the gloves' tier token drop. The
signet and the trinket no longer have a TODO.

## Install

From a checkout of this repository, in a normal (not administrator) Windows PowerShell or Command Prompt:

```powershell
powershell -NoProfile -ExecutionPolicy RemoteSigned -File scripts\install.ps1
```

This mirrors `BisChecklist\` into `_forever_\Interface\AddOns\BisChecklist`: it copies new and changed files, removes
files that are no longer in the repository, and prints the source, the target, the commit installed (marked
"modified" if `BisChecklist\` has local changes) and every file copied or removed. Apart from creating `Interface`
and `Interface\AddOns` on a fresh client, it writes nothing outside the add-on folder. It never touches `WTF\` or game
files, never starts the game, elevates or downloads anything, and refuses to run as administrator.

- **Game folder.** By default the script uses `C:\Program Files (x86)\World of Warcraft\_forever_`. If the game is
  elsewhere, give the full path of the `_forever_` folder itself (not `World of Warcraft`), either in the
  `WOW_FOREVER_DIR` environment variable or with `-WowDir`, which takes precedence. In PowerShell:

  ```powershell
  $env:WOW_FOREVER_DIR = 'D:\Games\World of Warcraft\_forever_'
  powershell -NoProfile -ExecutionPolicy RemoteSigned -File scripts\install.ps1
  ```

  Or, in PowerShell or a Command Prompt:

  ```powershell
  powershell -NoProfile -ExecutionPolicy RemoteSigned -File scripts\install.ps1 -WowDir "D:\Games\World of Warcraft\_forever_"
  ```

  The path must start with a drive letter and end in `_forever_`, on a local drive (not a subst or network
  drive), with no junction or symbolic link anywhere on it. Don't end a quoted path with a backslash
  (`"...\_forever_\"`), in a Command Prompt or in Windows PowerShell 5.1 when the path has spaces: `\"` is passed
  on as a literal quote, the arguments after it (such as `-WhatIf`) are swallowed, and the script refuses the
  result. If the folder does not exist the script stops; it does not search for the game.
- **Dry run.** Add `-WhatIf` to see what would be copied or removed without changing anything.
- **Permissions.** Folders under Program Files are not writable by normal users, and the script will not run as
  administrator (it has no switch to allow that). If the write is refused, the error prints the exact commands
  for your account. Run them once from an administrator Command Prompt to create the add-on folder and give your
  normal account write access to it. Then run the script again from a normal shell:

  ```bat
  mkdir "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\BisChecklist"
  icacls "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\BisChecklist" /grant "<PC or domain>\<your normal account>:(OI)(CI)M"
  ```

  Grant your normal account, the one `whoami` shows in a normal prompt, not `%USERNAME%` from the administrator
  prompt. If you elevate with a separate administrator account, `%USERNAME%` there names that account.
- **Elevated shells.** With UAC turned off, or as the built-in Administrator account, every shell is elevated and
  the script always refuses: install by hand (below).
- **OneDrive.** A checkout inside OneDrive may be refused, because cloud files can show up as junctions or links
  (unverified). Clone it to a normal local folder instead.
- **Loading the change.** Changed Lua files load on `/reload`; a new file or a TOC change needs a client restart.

Exit codes: 0 installed or nothing to do; 1 refused (bad or missing folder, a link on the path, an incomplete
source, run as administrator); 2 failed while preparing, reading or writing. After a 2 the message says whether
anything was changed; if the add-on may be partly updated, fix the cause and run the script again. A 1 is
normally given before anything changes, but a link that appears partway through a run is refused when it is found,
and the add-on may then be partly updated: the message says so, and running the script again after removing the
link finishes the install. A changed file is first copied to a temporary name beside it, so a failed copy leaves
the installed file as it was. If the final rename fails after the old file was deleted, the new copy stays under
its temporary name, and the next run installs the file again and removes the leftover.

To install by hand instead:

1. Copy the `BisChecklist` folder into `_forever_/Interface/AddOns/`, so the path is
   `_forever_/Interface/AddOns/BisChecklist/BisChecklist.toc`. The folder must be named `BisChecklist`. It carries its
   own copy of the MIT licence, and NOTICE.txt, which says the licence does not cover the ranking data in `Data.lua`.
2. Restart the game client: the game only finds new files when it starts. `/reload` is enough only when an update
   changes Lua files that were already installed; for a new install, or an update that adds a file or changes the
   TOC, restart the client.

It targets the WoW: Forever client (`## Interface: 16001`); the script warns if the TOC does not list it. It does not
load on Classic Era clients.

## Use

- `/bis` opens or closes the window (`/bischecklist` also works). So does a click on the minimap button.
- `/bis missing` prints what you don't have yet from the selected tab's chosen version, with sources, to chat. An item
  whose ID the game turned down is marked "not in the game"; one whose count the game could not give is marked "can't
  check".
- `/bis check` prints, for each entry of the selected tab's chosen version, what the game says about its item ID: the
  game's name for it, "not loaded yet" (run it again a moment later), or that the game does not know the ID.
- Both take a list: `/bis missing icyveins`, `/bis check wowhead`. A list's name or the start of it works too
  (`/bis missing icy`). They use the version chosen on that list's tab. This does not change the selected tab.
- `/bis minimap` hides or shows the minimap button (`/bis minimap hide`, `/bis minimap show`).
- Anything else after `/bis` prints the list of commands and lists.

The window has a tab per site along the top; hover over a tab to see its chosen version's page, address and date.
Under the tabs, a drop-down picks which of the site's lists (versions) the tab shows; for a site with one version it
is greyed out and shows that version's name. The title and the line under the summary name the selected site and
the chosen version's page. The selected tab and each tab's version are saved.

Each row is one block: the slot, the item's icon and the item on the first line with its status at the right, then
where the item comes from and any TODO under the name, wrapped to the window's width, and a faint line before the
next slot. The icon needs only the item ID, so it shows before the item has loaded; an entry with no item ID, or one
the game turned down, shows a question mark. Drag the bottom right corner to resize the window (its size is saved),
and scroll the list with the mouse wheel or the scroll bar.

Hover over a row or its icon for the item's tooltip. Once the game has loaded the item, that is the game's own
tooltip, with the list's source, TODO and item ID under it (and the list's name, when the game names the item
differently); until then it is the add-on's own, with the list's name, source, TODO and item ID. Shift-click a row
or its icon to put the item's link in the chat line you are typing; ctrl-click it to see it in the dressing room.
The dressing room can't show a neck, a ring or a trinket, so those rows don't offer it, and ctrl-clicking one says
so.

The minimap button's tooltip says how many items of the selected list you own, and how many it can't check when
the game could not give their counts. Drag the button to move it round the
minimap; where you leave it is saved.

Statuses: **Equipped**, **In bags**, **In bank**, **Missing**, and **Unknown item** for list entries whose item ID
isn't known yet. Bag and bank counts come from the game's item count (`C_Item.GetItemCount`). An item listed for
two slots, such as one trinket for both trinket slots, needs two copies. A worn item counts as Equipped whichever
slot it is in, so a one-handed item listed under main hand but worn only in the off hand shows as Equipped. An item
with a random suffix ("of Shadow Wrath") is listed under its base name, and a copy with any suffix counts as owned:
the add-on goes by item ID, which the suffix does not change, so check the suffix yourself.

Items in the window show as their link, in the item's quality colour, once the game has loaded them; until then the
row shows the list's own name. If the game's name differs from the list's, the list's follows in grey. The window,
`/bis check` and `/bis missing` ask the game to load every item of the list they show. An item ID the game turns
down shows as **Not in game**; an item whose count the game could not give shows as **Can't check**, not Missing.

Settings (selected tab, the version chosen for each list, minimap button position and visibility, window size)
are saved per account in
`WTF\Account\<account>\SavedVariables\BisChecklist.lua`.

The game hides Lua errors unless the `scriptErrors` setting is on. So errors in the add-on's own work (opening,
filling and updating the window, the row and item tooltips, clicks, the minimap button and the slash commands) are
also printed in chat as "BiS Checklist: error while ...": every time for a command you typed or a click on a row,
once a session for automatic updates. A click on a tab or the minimap button prints its own failures every time,
filling in the list included; only the item reads and counts under it print once a session, so a broken lookup
can't fill the chat. A failing icon lookup prints each different error once a session, not once per item. If a
file of the add-on fails while the game loads it, the add-on says which one once loading is done, but cannot show
the error itself: type `/console scriptErrors 1` and `/reload` to see it. Please report any of these with the text.

## Unverified in game

A screenshot of a5f8b73 in game shows the window with all 16 rows, their statuses and the summary line. It also
showed each row's source and TODO lines running into the next row and being cut short; the row layout above
replaces that. Nothing added since has been checked in game. These assumptions in particular need checking:

- `C_Item.GetItemCount` with `includeBank` counts the bank. ForeverAPI confirms only that the function exists, returns
  a number, and (per Blizzard's docs) takes that argument.
- `C_Item.GetItemCount` includes worn copies, as on modern clients. The add-on subtracts worn copies from the bag
  count; if the game does not include them, an item worn and also carried shows one copy too few.
- Equipped slots are numbered 1 to 19. The add-on scans all of them for worn copies, so the wand counts as worn
  whichever slot it sits in.
- `debugstack` exists in game (ForeverAPI lists it, undocumented), but its output is unverified. It is used only to
  add a stack to the errors handed to the game's error handler.
- `TooltipDataProcessor` exists on Forever; if not, the add-on runs without tooltip lines.
- The item link comes from `C_Item.GetItemInfo`, whose second value is the link; ForeverAPI's probe data (below)
  marks it as verified in game. The older `GetItemInfo` global is missing on Forever and stays as a fallback for
  other clients. The client's `C_Item.GetItemLink` takes an item location (a bag or equipment slot), not an item ID,
  so it is not used.
- `DressUpItemLink` exists on Forever (ForeverAPI lists it, undocumented). That it returns false for an item it
  can't show is how Blizzard's code behaves elsewhere.
- The icon comes from `C_Item.GetItemIconByID`, which ForeverAPI's probe data
  ([github.com/zmarotrix/ForeverAPI](https://github.com/zmarotrix/ForeverAPI), MIT) marks as verified in game. The
  `GetItemIcon` and `GetItemInfoInstant` globals are missing on Forever; they stay as fallbacks for other clients.
  A failing lookup shows the question mark, and each different error is reported once a session.
- Links go into chat with `ChatFrameUtil.InsertLink`, which ForeverAPI lists as in game; `ChatEdit_InsertLink`, the
  deprecated shim for it, is the fallback.
- `GameTooltip:SetItemByID` (with `SetHyperlink` as a fallback) and `DressUpItemLink` behave as on modern clients.
  ForeverAPI's probe data marks `IsShiftKeyDown`, `IsControlKeyDown` and `GetCursorPosition` as verified in game.
  Each is checked or guarded all the same. Without
  `SetItemByID` and `SetHyperlink` a row shows the add-on's own tooltip; without either chat function or
  `DressUpItemLink`, shift- or ctrl-click says the client can't do it. Without
  `IsShiftKeyDown` and `IsControlKeyDown` every click counts as a plain click, which does nothing, and nothing is
  said. Without `GetCursorPosition`, dragging the minimap button reports an error once and the button stays put.
- The window layout: `BasicFrameTemplateWithInset` (a plain frame instead if creating it fails or the frame comes
  back without the template's `CloseButton`), `UIPanelScrollFrameTemplate` (a plain scroll frame moved by the mouse
  wheel instead), `UIPanelButtonTemplate` for the tabs (plain buttons instead), `SetResizeBounds` (or the older
  `SetMinResize`), and the TOC loading on interface 16001.
- The version drop-down: `UIDropDownMenuTemplate` and the `UIDropDownMenu_Initialize`, `_CreateInfo`,
  `_AddButton`, `_SetText`, `_SetWidth`, `_EnableDropDown` and `_DisableDropDown` functions. ForeverAPI lists them in
  the client's UI code (`Blizzard_SharedXML/Mainline/UIDropDownMenu.lua`); the template and how they behave have not
  been seen in game. If the client refuses the template or lacks one of the functions, the chosen version's name
  shows as plain text instead, and the version can't be changed in game (slash commands can't choose one).
- The minimap button's textures (`MiniMap-TrackingBorder`, the zoom button highlight, and the Curse of Shadow icon)
  and its distance from the minimap's centre (half the minimap's width plus 10 px) on a round minimap.
- `ITEM_DATA_LOAD_RESULT` reports `false` for an item ID the server does not know. Blizzard's docs say so; it has not
  been seen in game.

## Out of combat only

`/bis` refuses to open in combat, and the window closes again if anything else shows it in combat (bringing the
interface back with Alt+Z, say). While the window is open it listens for the start of combat
(`PLAYER_REGEN_DISABLED`) and closes at once; it listens to no other combat events, and the window stops listening
to all of its events when it closes. Nothing refreshes in combat, item tooltips get no lines, and the row and tab
tooltips do not show.

One listener stays for the rest of the session once started: the first `/bis`, `/bis check` or `/bis missing` starts
it, and it hears the game's item load results (`ITEM_DATA_LOAD_RESULT` and `GET_ITEM_INFO_RECEIVED`) whether the
window is open or not. It only notes which listed item IDs the server turned down, so `/bis check` and `/bis
missing` can say so with the window closed; it does nothing else, in or out of combat.

In combat the minimap button does not open the window (it says "out of combat only" in chat), and its tooltip shows
only the add-on's name and "Out of combat only.", without reading your bags. It can still be dragged.

## Development

`BisChecklist/Core.lua` (slots, ownership status, what is missing) and `BisChecklist/Data.lua` are plain Lua with
no WoW globals. `WowApi.lua` wraps the few game functions used, and `UI.lua` is the window, its tabs, the minimap
button and the slash command. The minimap button is the add-on's own, with no library (no LibDBIcon or
LibDataBroker).
`Boot.lua` loads first and, once the game has loaded the add-on, says in chat if any other file did not finish.

Tests use [busted](https://lunarmodules.github.io/busted/) and lint uses
[luacheck](https://github.com/lunarmodules/luacheck), on Lua 5.1; both run in GitHub Actions on every pull request.
To run them locally:

```sh
luarocks --lua-version 5.1 install busted 2.3.0-1
luarocks --lua-version 5.1 install luacheck 1.2.0-1
luacheck BisChecklist spec
busted spec
```

The install script's tests are a plain Windows PowerShell 5.1 script (no Pester needed) that runs it against fake
`_forever_` folders in `%TEMP%`; CI runs them on `windows-latest`:

```powershell
powershell -NoProfile -ExecutionPolicy RemoteSigned -File scripts\test-install.ps1
```

CI also scans the whole git history for secrets with [gitleaks](https://github.com/gitleaks/gitleaks), including what
merge commits themselves add (gitleaks skips that by default), and lints the workflow files with
[actionlint](https://github.com/rhysd/actionlint). Everything CI downloads is pinned by version and SHA-256: Lua,
LuaRocks, every rock (dependencies included), gitleaks and actionlint; the GitHub actions are pinned by commit SHA.
Dependabot proposes updates to the actions; `.github/dependabot.yml` says how to update the rest by hand.

## Licence

MIT. See [LICENSE](LICENSE). The licence covers the add-on's code and documentation. It does not cover the ranking
data in [`BisChecklist/Data.lua`](BisChecklist/Data.lua): which item each site ranks best for each slot is that
site's work, copied as facts (slot, item, item ID and where it comes from), and the MIT licence grants nothing over
it or over the sites' pages. The add-on folder carries the same note in `BisChecklist/NOTICE.txt`, and `Data.lua`
says so in its header.
