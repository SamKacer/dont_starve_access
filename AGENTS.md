# Don't Starve Access project guide

## Project purpose

This project is an accessibility mod intended to make the original single-player
Don't Starve playable by blind players. The longer-term goals include keyboard
only play, spoken descriptions of game state and events, and screen-reader
accessible menus and inventory. Development and testing instructions must work
without visual interaction with the game.

The current scope is the original single-player game. Do not assume that Don't
Starve Together (DST) APIs, sandbox rules, or multiplayer architecture apply.
DST may be considered later, but it is not the current target.

## Workspace layout and installation

- `mod/` is the active mod prototype. In the game's mods directory it is linked
  under the name `dont_starve_access`.
- `speech_bridge_poc/` contains the separate minimal speech bridge proof of
  concept and its notes.
- `SpeechService/` contains the local speech service implementation.
- The game is installed at
  `C:\Program Files (x86)\Steam\steamapps\common\dont_starve`.
- The user's game log is
  `C:\Users\samue\Documents\Klei\DoNotStarve\log.txt`.
- Because the game menu may be inaccessible, the mod is force-enabled in
  `mods/modsettings.lua` with:

  ```lua
  ForceEnableMod("dont_starve_access")
  ```

- The developer has linked the workspace `mod/` folder into the game mods
  directory, so changes should be tested through that link rather than copied.

## Accessibility requirements

- The developer is blind. Give keyboard-accessible, screen-reader-friendly
  instructions, exact paths, and terminal commands where useful.
- Do not require mouse or visual navigation of game menus for setup or testing.
- Prefer narrow, verifiable milestones. The speech bridge is foundational; build
  menu and gameplay announcements incrementally.
- Keep spoken output useful and avoid announcing visual-only details as though
  they were available to the player.

## Verified speech bridge

The local service listens on `127.0.0.1:8080`, accepts HTTP `POST` at
`/speak`, and speaks the raw request body. The tested original Don't Starve
Windows Steam build successfully received these requests. The POC's tested
build was `578406 WIN32_STEAM`, release branch, build date 840. This confirms
localhost POST behavior for that build only; it is not evidence about every
original-game version or DST.

The working game call is:

```lua
GLOBAL.TheSim:QueryServer(url, callback, "POST", text)
```

Important runtime details established from the installed original game's source
and logs:

- `modmain.lua` runs in a restricted mod environment. `TheSim` is not directly
  available there during initial loading; access the game global as
  `GLOBAL.TheSim`.
- The environment does not expose `pcall`; using it caused mod initialization
  to fail.
- `TheSim:QueryServer` is asynchronous. The callback receives
  `(response, is_successful, result_code)`.
- The game's own scripts use the same URL/callback/`"POST"`/body argument order.
- A successful test logged an HTTP result code of 200 and the service spoke the
  raw text body.
- Keep the speech service bound to `127.0.0.1`, not exposed to the LAN.

## Current mod behavior

`mod/modmain.lua` currently announces focused standard menu buttons through the
speech service. It handles the initial main menu, the Play/save-slot screen,
New Game controls and DLC/world selectors, and character selection. Character
announcements use the game's localized name, title, quote, and description;
locked characters are identified as locked using the game's profile API.

The main menu has a construction quirk: the game builds its list in reverse
order and briefly focuses `Exit` before the frontend activates the real initial
item (`Play!`). The mod suppresses this temporary construction-time focus event.
Keep that behavior in mind when changing focus hooks.

Current mod metadata targets original Don't Starve (`api_version = 6`) and sets
`dst_compatible = false`. The original game's mod metadata parser requires a
`forumthread` field; keep it present even when empty.

## Log-based debugging

Use PowerShell to inspect relevant lines without opening the game UI:

```powershell
Select-String -LiteralPath 'C:\Users\samue\Documents\Klei\DoNotStarve\log.txt' -Pattern "Don't Starve Access|LUA ERROR|SCRIPT ERROR|QueryServer|dont_starve_access"
```

Check the log before proposing fixes. It can establish whether the mod was
discovered and enabled, whether `modmain.lua` ran, where a Lua error occurred,
whether a speech request was submitted, and what HTTP result the callback
reported. Do not attribute warnings from unrelated installed mods to this mod.

The original game's scripts are available locally under
`C:\Program Files (x86)\Steam\steamapps\common\dont_starve\data\scripts`.
Inspect them to verify hooks and API behavior; do not infer original-game
behavior from DST documentation.

## Development practices

- Keep changes focused on the current accessibility milestone.
- Preserve the existing working speech bridge and keyboard focus behavior.
- Use the original game's Lua implementation and installed scripts as the
  primary reference for lifecycle hooks, focus handling, and menu data.
- Test instructions should be keyboard-only and include expected log messages
  or spoken output.
- Do not claim a feature has been runtime-tested unless the developer reports
  testing it or the logs demonstrate it.
