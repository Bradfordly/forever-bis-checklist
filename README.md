# forever-bis-checklist

Out-of-combat best-in-slot checklist add-on for WoW: Forever.

For each gear slot it shows the best-in-slot item, whether you have it (equipped, in your bags or in your bank),
and where it drops or how it is crafted. Item tooltips get a "Best in slot: <slot>" line for items on the list.

The list in this first version is the Affliction Warlock raid list (level 60, Horde). It is a static table in
[`BisChecklist/Data.lua`](BisChecklist/Data.lua); entries still marked `todo` have an unknown item ID or an
unconfirmed source.

## Install

1. Copy the `BisChecklist` folder into `_forever_/Interface/AddOns/`, so the path is
   `_forever_/Interface/AddOns/BisChecklist/BisChecklist.toc`. The folder must be named `BisChecklist`.
2. Restart the game, or `/reload` if it is running.

It targets the WoW: Forever client (`## Interface: 16001`). It does not load on Classic Era clients.

## Use

- `/bis` opens or closes the window (`/bischecklist` also works).
- `/bis missing` prints what you don't have yet, with sources, to chat.

Statuses: **Equipped**, **In bags**, **In bank**, **Missing**, and **Unknown item** for list entries whose item ID
isn't known yet. The bank count comes from the game's own item count (`C_Item.GetItemCount` with the bank
included). An item listed for two slots, such as one trinket for both trinket slots, needs two copies.

Entries with an unknown or unconfirmed detail show an orange TODO line in the window and in `/bis missing`; hover
over a row to read the full source and TODO.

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

## Licence

MIT. See [LICENSE](LICENSE).
