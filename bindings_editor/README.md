# dst-controls

A small Python CLI for editing the keyboard bindings stored in a Klei Don't Starve profile. The desired configuration is written in YAML; the utility validates it and applies it to `controls[0].data` in the profile.

## Scope and safety

- Supports the 46 active controls in the stock keyboard/mouse Controls screen, excluding `CONTROL_INSPECT` (`Inv. Inspect`).
- Also supports the 14 additional controls exposed by the controller Controls screen / keyboard diagnostic list.
- Requires a complete YAML configuration containing all 60 supported controls.
- Use `null` for an unbound control.
- Duplicate key assignments are allowed.
- The 16-byte controls-data header and final 100-byte section are opaque and are preserved byte-for-byte.
- Only the mapped keyboard records are changed. Other records are retained.
- The bundled map supports the two observed serialized layouts: 117 and 119 keyboard records. Other record counts are rejected rather than guessed.
- In-place application creates a backup next to the profile (`profile.bak`, or a numbered variant if that exists).

`Inv. Inspect` is intentionally not supported. The utility does not read or write its header field.

## Install

Requires Python 3.10 or newer.

```bash
python -m venv .venv
# Windows:
.\.venv\Scripts\activate
# macOS/Linux:
source .venv/bin/activate
pip install -e .
```

After installation, the `dst-controls` command is available. You can also run it without installing the console entry point:

```bash
python -m dst_controls --help
```

## Commands

Validate YAML without opening a profile:

```bash
dst-controls validate bindings.yaml
```

Apply YAML to a profile in place (creates a backup first):

```bash
dst-controls apply bindings.yaml profile
```

Write to a different profile path instead:

```bash
dst-controls apply bindings.yaml profile --output profile.modified
```

Export all supported controls from a profile. Unbound controls are emitted as `null`:

```bash
dst-controls export profile --output bindings.yaml
```

Export to standard output:

```bash
dst-controls export profile
```

Inspect the recognized profile layout:

```bash
dst-controls inspect profile
```

## YAML format

The bundled `bindings.example.yaml` is an export of the supplied test profile, so it reflects that profile’s current bindings rather than a clean default layout. It is a convenient starting point.

The file must contain exactly these top-level fields:

```yaml
version: 1
bindings:
  primary: MouseLeft
  secondary: MouseRight
  move_up:
    key: W
    modifiers: [ctrl, shift]
  move_down: S
  attack: F
  action: Space
  # Every other supported control must also be present.
```

A binding can be:

- A key name, such as `W`, `F10`, `Space`, `ArrowUp`, `MouseLeft`, or `MouseWheelUp`.
- A numeric key code, for codes not in the built-in name table.
- An object with `key` and optional `modifiers`.
- An object with `key` and optional numeric `modifier_mask`, for masks containing flags not named by this version.
- A list of any of the above to assign multiple keys to one control.
- `null` for no bindings.

Supported modifier names are `ctrl`, `shift`, and `alt`. The observed bit values are Ctrl=4, Shift=1, Alt=16. Duplicate assignments across different controls are allowed.

The key-name table uses the key-code values observed in the profile data (for example, W=87 and F1=112), rather than the SDL key constants in the Lua source. Unrecognized key codes are exported as integers so that an export/apply round trip does not lose them.

## Notes

- `apply` replaces the binding list for each of the 60 supported controls. It does not merge with the profile's previous bindings.
- Records not represented by the supported control map are left untouched.
- The first controls entry (`controls[0]`) is updated, matching the supplied profile samples.
- Always keep a separate copy of the original profile before experimenting with edited controls.
