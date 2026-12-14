# forever-bis-checklist

Out-of-combat best-in-slot checklist add-on for WoW: Forever.

For each gear slot it shows the best-in-slot item, whether you have it (equipped, in your bags or in your bank),
and where it drops or how it is crafted. Item tooltips get a "Best in slot: <slot>" line for items on the list.

The list in this first version is the Affliction Warlock raid list (level 60, Horde). It is a static table in
[`BisChecklist/Data.lua`](BisChecklist/Data.lua); entries still marked `todo` have an unknown item ID or an
unconfirmed source.

## Install

From a checkout of this repository, in Windows PowerShell or a command prompt:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\install.ps1
```

This mirrors `BisChecklist\` into `_forever_\Interface\AddOns\BisChecklist`: it copies new and changed files, removes
files that are no longer in the repository, and prints the source, the target, the commit installed and every file
copied or removed. It writes nothing outside that one folder, never touches `WTF\` or game files, and never starts
the game, elevates or downloads anything.

- **Game folder.** By default the script uses `C:\Program Files (x86)\World of Warcraft\_forever_`. If the game is
  elsewhere, set `WOW_FOREVER_DIR` to the `_forever_` folder itself (not `World of Warcraft`), or pass `-WowDir`,
  which takes precedence:

  ```powershell
  $env:WOW_FOREVER_DIR = 'D:\Games\World of Warcraft\_forever_'
  powershell -NoProfile -ExecutionPolicy Bypass -File scripts\install.ps1 -WowDir 'D:\Games\World of Warcraft\_forever_'
  ```

  If the folder does not exist the script stops; it does not search for the game.
- **Dry run.** Add `-WhatIf` to see what would be copied or removed without changing anything.
- **Permissions.** Folders under Program Files may need administrator rights. If the write is refused the script
  stops with the error (exit code 2); run it from an elevated PowerShell, or give your user write access to
  `Interface\AddOns` once.
- **Loading the change.** Changed Lua files load on `/reload`; a new file or a TOC change needs a client restart.

Exit codes: 0 installed or already up to date, 1 refused (folder missing, bad path, no TOC), 2 the write failed.

To install by hand instead, copy the `BisChecklist` folder into `_forever_/Interface/AddOns/`, so the path is
`_forever_/Interface/AddOns/BisChecklist/BisChecklist.toc`. The folder must be named `BisChecklist`. It carries its
own copy of the MIT licence.

It targets the WoW: Forever client (`## Interface: 16001`); the script warns if the TOC does not list it. It does not
load on Classic Era clients.

## Use

- `/bis` opens or closes the window (`/bischecklist` also works).
- `/bis missing` prints what you don't have yet, with sources, to chat.

Statuses: **Equipped**, **In bags**, **In bank**, **Missing**, and **Unknown item** for list entries whose item ID
isn't known yet. Bag and bank counts come from the game's item count (`C_Item.GetItemCount`). An item listed for
two slots, such as one trinket for both trinket slots, needs two copies. A worn item counts as Equipped whichever
slot it is in, so a one-handed item listed under main hand but worn only in the off hand shows as Equipped.

Entries with an unknown or unconfirmed detail show an orange TODO line in the window and in `/bis missing`; hover
over a row to read the full source and TODO.

## Unverified in game

Nothing here has run in game yet. These assumptions in particular need checking:

- `C_Item.GetItemCount` with `includeBank` counts the bank. ForeverAPI confirms only that the function exists, returns
  a number, and (per Blizzard's docs) takes that argument.
- `C_Item.GetItemCount` includes worn copies, as on modern clients. The add-on subtracts worn copies from the bag
  count; if the game does not include them, an item worn and also carried shows one copy too few.
- Equipped slots are numbered 1 to 19. The add-on scans all of them for worn copies, so the wand counts as worn
  whichever slot it sits in.
- `debugstack` exists in game (ForeverAPI lists it, undocumented), but its output is unverified. It is used only to
  add a stack to tooltip error reports.
- `TooltipDataProcessor` exists on Forever; if not, the add-on runs without tooltip lines.
- The window layout (`BasicFrameTemplateWithInset`), and the TOC loading on interface 16001.

## Out of combat only

`/bis` refuses to open in combat. While the window is open it listens for the start of combat
(`PLAYER_REGEN_DISABLED`) and closes at once; it listens to no other combat events and stops listening when it
closes. Nothing refreshes, and no tooltip lines are added, in combat.

## Development

`BisChecklist/Core.lua` (slots, ownership status, what is missing) and `BisChecklist/Data.lua` are plain Lua with
no WoW globals. `WowApi.lua` wraps the few game functions used, and `UI.lua` is the window and slash command.

Tests use [busted](https://lunarmodules.github.io/busted/) and lint uses [luacheck](https://github.com/lunarmodules/luacheck), on Lua 5.1; both run in GitHub Actions on every pull
request. To run them locally:

```sh
luarocks --lua-version 5.1 install busted 2.3.0-1
luarocks --lua-version 5.1 install luacheck 1.2.0-1
luacheck BisChecklist spec
busted spec
```

The install script's tests are a plain Windows PowerShell 5.1 script (no Pester needed) that runs it against fake
`_forever_` folders in `%TEMP%`; CI runs them on `windows-latest`:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\test-install.ps1
```

## Licence

MIT. See [LICENSE](LICENSE).
