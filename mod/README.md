# Don't Starve Access

Early accessibility prototype for the original single-player Don't Starve.

## Current behavior

At menus built with the game's standard `Menu` widget, the mod sends the
currently focused menu item's visible text to the local speech service at
`http://127.0.0.1:8080/speak`.

- The initially focused item is announced when the frontend activates it. An
  internal temporary focus used while building the reversed main-menu list is
  ignored.
- Moving keyboard focus to another menu item announces that item.
- The game keeps its existing keyboard controls and visual focus behavior; the
  mod only observes focus and sends speech requests.
- After selecting **Play!**, each save tile is announced as, for example,
  `Save slot 1: New Game` or `Save slot 2: Survival 1-6`.
- Selecting an empty slot opens the New Game screen, where its text buttons
  (including **Start**) and DLC/world-type selectors are announced.
- Selecting **Change Character** announces the selected character's name,
  title, quote, and listed traits as the player moves between portraits.
  Locked characters are announced by name as locked and unavailable.

## Install without the Mods menu

Create a directory link in the original game's `mods` directory named
`dont_starve_access` that points to this `mod` directory. Then add this line to
the game's `mods/modsettings.lua`:

```lua
ForceEnableMod("dont_starve_access")
```

Start the speech service before launching the game. It must listen on
`127.0.0.1:8080` and accept a raw-text `POST` body at `/speak`.

## Diagnostics

Use PowerShell to read relevant log entries without navigating the game UI:

```powershell
Select-String -LiteralPath 'C:\Users\samue\Documents\Klei\DoNotStarve\log.txt' -Pattern "Don't Starve Access|LUA ERROR|dont_starve_access"
```

A successful startup logs `Menu speech hook installed.` Each focus change logs
`Speaking menu item:` followed by the submitted text and the asynchronous HTTP
result.

## Scope

This iteration handles standard menu buttons, save slots, the New Game screen's
world-type selectors, and character selection. It does not yet announce custom
dialogs, world-selection screens, or in-game UI.
