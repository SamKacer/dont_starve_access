# Speech Bridge POC - Don't Starve (single-player)

This proof of concept verifies that the original single-player Don't Starve can send a local HTTP request to a screen-reader speech service at startup. It is intended to be testable without using the game's mouse-driven menu.

## Verified result

The POC successfully spoke this message through the local service:

```text
Don't Starve speech bridge test. The accessibility mod has loaded.
```

The successful test used the original Don't Starve Windows Steam build reported in `log.txt` as `578406 WIN32_STEAM`, release branch, build date 840. The speech service was listening on `127.0.0.1:8080` before the game was started.

The game submitted an HTTP `POST` to `http://127.0.0.1:8080/speak`, with the message above as the raw request body. Therefore, localhost POST communication works in this tested original-game build. This is an empirical result for this build, not a claim that all original-game builds share DST's localhost policy.

## Required implementation pattern

The working request in `modmain.lua` is:

```lua
GLOBAL.TheSim:QueryServer(
    "http://127.0.0.1:8080/speak",
    OnSpeechRequestComplete,
    "POST",
    "Don't Starve speech bridge test. The accessibility mod has loaded."
)
```

`QueryServer` is asynchronous. Its callback receives `(response, is_successful, result_code)`, and the POC writes the outcome to the game log. The service must accept a raw text POST body and should return a normal HTTP response.

## Findings and pitfalls

- The game discovered and force-enabled `speech_bridge_poc` through `ForceEnableMod("speech_bridge_poc")` in `mods/modsettings.lua`.
- `modmain.lua` executes during startup, before the main menu. This makes it a useful first speech-bridge test without selecting a menu item or loading a world.
- The mod sandbox does not provide `pcall`; using it causes the mod to fail to load.
- The mod sandbox also does not expose `TheSim` as a direct global while `modmain.lua` is loading. Calling `TheSim:QueryServer(...)` at that point fails with `attempt to index global 'TheSim' (a nil value)`.
- The original game's mod loader exposes the real global environment as `GLOBAL`, so `GLOBAL.TheSim:QueryServer(...)` is the correct startup form.
- `AddGamePostInit` is not appropriate for the startup speech test. It runs later in the game/frontend initialization path and did not provide a dependable message at the title screen.
- The original game itself uses `TheSim:QueryServer` with the argument order `URL, callback, "POST", body`, which matches the POC.

## Install and run without the Mods menu

1. Run the speech service and confirm that it is listening on `127.0.0.1:8080`.
2. Make the game `mods` directory contain a folder or directory symlink named `speech_bridge_poc` that points to this folder. The symlink used during the successful test lets source changes take effect without recopying files.
3. Ensure `mods/modsettings.lua` contains:

   ```lua
   ForceEnableMod("speech_bridge_poc")
   ```

4. Start Don't Starve normally. No interaction with the Mods menu is required.

## Diagnostic procedure

Read the log with this PowerShell command:

```powershell
Select-String -LiteralPath 'C:\Users\samue\Documents\Klei\DoNotStarve\log.txt' -Pattern 'Speech Bridge POC|QueryServer|LUA ERROR|speech_bridge_poc'
```

A successful run should contain these POC messages:

```text
[Speech Bridge POC] modmain.lua loaded; submitting test speech request.
[Speech Bridge POC] QueryServer call submitted.
[Speech Bridge POC] HTTP request completed. success=true, code=<HTTP status>
```

If speech is absent, preserve the service's request log and the matching game log lines. In particular, distinguish a Lua load error from a submitted request whose callback reports `success=false`.

Keep the speech service bound to `127.0.0.1`; it should not be exposed on the local network.

## Next milestone

The bridge is proven. The next accessibility milestone is announcing the main menu and its currently focused item through keyboard navigation.
