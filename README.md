# forever-bis-checklist

Out-of-combat best-in-slot checklist add-on for WoW: Forever.

For each gear slot it shows the best-in-slot item, whether you have it (equipped, in your bags or in your bank),
and where it drops or how it is crafted. Item tooltips get a "Best in slot: <slot>" line for items on the list.

The list in this first version is the Affliction Warlock raid list (level 60, Horde). It is a static table in
[`BisChecklist/Data.lua`](BisChecklist/Data.lua); entries still marked `todo` have an unknown item ID or an
unconfirmed source.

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
   own copy of the MIT licence.
2. Restart the game client: the game only finds new files when it starts. `/reload` is enough only when an update
   changes Lua files that were already installed; for a new install, or an update that adds a file or changes the
   TOC, restart the client.

It targets the WoW: Forever client (`## Interface: 16001`); the script warns if the TOC does not list it. It does not
load on Classic Era clients.

## Use

- `/bis` opens or closes the window (`/bischecklist` also works).
- `/bis missing` prints what you don't have yet, with sources, to chat. An item whose ID the game turned down is
  marked "not in the game"; one whose count the game could not give is marked "can't check".
- `/bis check` prints, for each entry, what the game says about its item ID: the game's name for it, "not loaded
  yet" (run it again a moment later), or that the game does not know the ID. Then it prints what the window looks like
  to the game: whether it is shown and visible, its size, strata and level, and the first row's visibility, size,
  text and font. If the window shows no rows, please report these lines.

Statuses: **Equipped**, **In bags**, **In bank**, **Missing**, and **Unknown item** for list entries whose item ID
isn't known yet. Bag and bank counts come from the game's item count (`C_Item.GetItemCount`). An item listed for
two slots, such as one trinket for both trinket slots, needs two copies. A worn item counts as Equipped whichever
slot it is in, so a one-handed item listed under main hand but worn only in the off hand shows as Equipped.

Entries with an unknown or unconfirmed detail show an orange TODO line in the window and in `/bis missing`; hover
over a row to read the full source, the TODO and the item ID.

Item names in the window come from the game once it has loaded the item, in the item's quality colour; until then
the row shows the list's own name. If the game's name differs from the list's, the list's follows in grey. The
window, `/bis check` and `/bis missing` ask the game to load every listed item. An item ID the game turns down
shows as **Not in game**; an item whose count the game could not give shows as **Can't check**, not Missing.

The game hides Lua errors unless the `scriptErrors` setting is on. So errors in the add-on's own work (opening,
filling and updating the window, the row and item tooltips, and the slash commands) are also printed in chat as
"BiS Checklist: error while ...": every time for a command you typed, once a session for automatic updates. If a
file of the add-on fails while the game loads it, the add-on says which one once loading is done, but cannot show
the error itself: type `/console scriptErrors 1` and `/reload` to see it. Please report any of these with the text.

## Unverified in game

The first version (6a11c33) was installed in game once: the window opened with no items in it, and no error showed.
The cause was not found; the window now fills its rows before any game call and prints errors in chat (above).
The build after that (a5f8b73) still showed the window and its summary line but no rows, again with no error. The
summary line is drawn by the window frame itself, while each row's text was drawn by a child frame of that row. The
row text is now drawn by the window frame too, anchored to the window, and takes the standard small font if its font
template gave it none. Whether that fixes it is unverified in game; `/bis check` now ends with lines that describe
the window and its first row (see Use).
Beyond that, nothing here has been checked in game. These assumptions in particular need checking:

- `C_Item.GetItemCount` with `includeBank` counts the bank. ForeverAPI confirms only that the function exists, returns
  a number, and (per Blizzard's docs) takes that argument.
- `C_Item.GetItemCount` includes worn copies, as on modern clients. The add-on subtracts worn copies from the bag
  count; if the game does not include them, an item worn and also carried shows one copy too few.
- Equipped slots are numbered 1 to 19. The add-on scans all of them for worn copies, so the wand counts as worn
  whichever slot it sits in.
- `debugstack` exists in game (ForeverAPI lists it, undocumented), but its output is unverified. It is used only to
  add a stack to the errors handed to the game's error handler.
- `TooltipDataProcessor` exists on Forever; if not, the add-on runs without tooltip lines.
- The window layout (`BasicFrameTemplateWithInset`, with a plain frame instead if creating it fails or the frame
  comes back without the template's `CloseButton`), and the TOC loading on interface 16001.
- `ITEM_DATA_LOAD_RESULT` reports `false` for an item ID the server does not know. Blizzard's docs say so; it has not
  been seen in game.

## Out of combat only

`/bis` refuses to open in combat, and the window closes again if anything else shows it in combat (bringing the
interface back with Alt+Z, say). While the window is open it listens for the start of combat
(`PLAYER_REGEN_DISABLED`) and closes at once; it listens to no other combat events, and the window stops listening
to all of its events when it closes. Nothing refreshes, and no tooltip lines are added, in combat.

One listener stays for the rest of the session once started: the first `/bis`, `/bis check` or `/bis missing` starts
it, and it hears the game's item load results (`ITEM_DATA_LOAD_RESULT` and `GET_ITEM_INFO_RECEIVED`) whether the
window is open or not. It only notes which listed item IDs the server turned down, so `/bis check` and `/bis
missing` can say so with the window closed; it does nothing else, in or out of combat.

## Development

`BisChecklist/Core.lua` (slots, ownership status, what is missing) and `BisChecklist/Data.lua` are plain Lua with
no WoW globals. `WowApi.lua` wraps the few game functions used, and `UI.lua` is the window and slash command.
`Boot.lua` loads first and, once the game has loaded the add-on, says in chat if any other file did not finish.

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
powershell -NoProfile -ExecutionPolicy RemoteSigned -File scripts\test-install.ps1
```

CI also scans the whole git history for secrets with [gitleaks](https://github.com/gitleaks/gitleaks), including what
merge commits themselves add (gitleaks skips that by default), and lints the workflow files with
[actionlint](https://github.com/rhysd/actionlint). Everything CI downloads is pinned by version and SHA-256: Lua,
LuaRocks, every rock (dependencies included), gitleaks and actionlint; the GitHub actions are pinned by commit SHA.
Dependabot proposes updates to the actions; `.github/dependabot.yml` says how to update the rest by hand.

## Licence

MIT. See [LICENSE](LICENSE).
