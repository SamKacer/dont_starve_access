# Don't Starve Access

Early accessibility prototype for the original single-player Don't Starve.

## Current behavior

At the main menu, the mod sends the currently focused menu item's visible text
to the local speech service at `http://127.0.0.1:8080/speak`.

- The initially focused item is announced once when the main menu opens.
- Moving keyboard focus to another main-menu item announces that item.
- The game keeps its existing keyboard controls and visual focus behavior; the
  mod only observes focus and sends speech requests.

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

A successful startup logs `Main-menu speech hooks installed.` Each focus change
logs the text submitted to the speech service and the asynchronous HTTP result.

## Scope

This iteration handles only main-menu buttons. It does not yet announce
submenus, dialogs, world-selection screens, or in-game UI.
