# FMOD Designer 4.44.7 FDP generator

Generates an FMOD Designer 4.44.7 `.fdp` project from YAML. It does not invoke
FMOD Designer or compile `.fev` / `.fsb` files.

## Files

Keep these files together:

- `generate_fdp.py` — generator
- `fmod_template.fdp` — FMOD Designer 4.44.7 project template
- `project.yaml` — your project definition

## Requirements and setup

Install [uv](https://docs.astral.sh/uv/) and run:

```bash
uv sync --extra dev
```

This installs the runtime dependency (PyYAML) and the development test
dependency (pytest) from `pyproject.toml`.

## Run

```bash
uv run python generate_fdp.py project.yaml
```

The output is `<project>.fdp` in the same directory as the YAML file. You can
also run it with a regular Python environment after installing PyYAML:

```bash
python -m pip install pyyaml
python generate_fdp.py project.yaml
```

## YAML format

Sound Definitions are nested under their owning bank. This makes it impossible
to accidentally assign one definition to multiple banks in the YAML structure.

```yaml
project: example
build_directory: build  # optional; relative to this YAML file

banks:
  interface:
    sounds:
      confirm:
        file: audio/confirm.ogg
      footsteps:
        files:
          - audio/footstep_1.ogg
          - audio/footstep_2.ogg
        play_mode: randomnorepeat

  character:
    sounds:
      grunt:
        file: audio/grunt.wav

event_groups:
  interface:
    click:
      bank: interface
      sound: confirm
      mode: 2d
      parameterized: true  # optional; adds pan (2D) and pitch parameters
      category: HUD
    footsteps:
      bank: interface
      sound: footsteps
      mode: 3d
      category: movement
  character:
    hurt:
      bank: character
      sound: grunt
      mode: 3d
      category: player
```

### Rules

- `project`, `banks`, and `event_groups` are required.
- `build_directory` is optional. It configures the FMOD PC build directory
  (where FMOD Designer writes build outputs); it does not change where this
  generator writes the `.fdp`.
- Each bank must contain a non-empty `sounds` mapping of Sound Definitions.
- A Sound Definition uses exactly one of `file` or `files`.
- `file` defines a single-file Sound Definition. `play_mode` is forbidden.
- `files` defines a multi-file Sound Definition and requires `play_mode`.
- Multi-file definitions require at least two paths.
- Supported play modes: `random`, `randomnorepeat`, `sequential`, `shuffle`.
- Audio paths must be relative to the YAML file's directory.
- Only `.ogg` and `.wav` files are accepted (case-insensitive).
- Sound Definition names must be globally unique across banks. The current
  generator places them in one shared FMOD folder and event sound references
  identify them by name; bank-scoped duplicate names would therefore be
  ambiguous without changing the generated FMOD naming scheme.
- Every declared Sound Definition must be used by at least one event.
- Event names must be unique within their event group. They may be reused in
  other groups.
- Every event must specify `mode`, exactly `2d` or `3d`. There is no default:
  `2d` generates an FMOD `x_2d` event and `3d` generates an FMOD `x_3d` event.
- Each event may optionally specify `parameterized`, a YAML boolean that defaults
  to `false`. When `true`, the generator adds a `pitch` parameter with range
  0.5 to 2.0 in Pitch Shifter ratio units (1.0 = neutral) and a Pitch Shifter
  DSP automation envelope.
  Parameterized 2D events also get a `pan` parameter with range -1 to +1
  (0 = centre) and a Pan property-automation envelope. Parameterized 3D events
  do not get a manual pan parameter because their panning is positional.
- Pitch Shifter XML is experimental until the generated project has been opened,
  saved, reopened and built in FMOD Designer 4.44.7. The generator automates
  the Pitch Shifter's Pitch property (DSP parameter index 0); FFT size and
  Max Channels are left at the DSP defaults to avoid relying on unverified
  parameter-index serialization.
- The `pitch` event parameter uses the Pitch Shifter's native ratio units,
  range 0.5 to 2.0, with 1.0 neutral. The DSP envelope is a straight linear
  pass-through from parameter value to DSP ratio. Convert semitones to ratio
  in Lua with `2 ^ (semitones / 12)`; this avoids approximating the exponential
  mapping with a finite set of envelope points. Clamp semitones to -12..+12
  because that maps to the supported ratio range 0.5..2.0.
- FMOD event parameters initialize to their minimum when no value is supplied
  (observed with the `pan` parameter). Therefore, explicitly set `pitch: 0`
  when starting a parameterized sound. For 2D sounds, also set `pan: 0` if
  centred playback is desired. Use DST `PlaySoundWithParams` to supply these
  values at playback start; use `SetParameter` for subsequent changes.
- Each event may optionally specify `category`, using a Lua variable name from
  Don't Starve's `mixes.lua`: `amb`, `cloud`, `music`, `voice`, `movement`,
  `creature`, `player`, `HUD`, `sfx`, `slurp`, `twister`, `mute`, or `shadow`.
  The generator translates that name to the corresponding FMOD category path
  in the generated FDP. `slurp` and `mute` are aliases for the same FMOD
  category (`set_sfx/everything_else_muted`).
- If `category` is omitted, events retain the existing default category
  `player` (`set_sfx/player`).
- Names cannot contain `/` or `\\`.
- Duplicate YAML mapping keys are rejected.
- Unknown YAML fields are rejected, including `volume`, `pitch`, and looping
  fields, which are not part of the current schema.

## Runtime parameter example

A parameterized 2D event exposes `pan` and `pitch`; a parameterized 3D event
exposes `pitch` only. Pitch is a frequency ratio, not semitones: 0.5 is one
octave down, 1.0 is neutral, and 2.0 is one octave up. Convert a semitone
offset to the native ratio with this Lua helper:

```lua
local function SemitonesToPitchRatio(semitones)
    -- The FMOD event parameter supports -12 to +12 semitones.
    semitones = math.max(-12, math.min(12, semitones))
    return 2 ^ (semitones / 12)
end
```

Start a centred 2D event at its original pitch:

```lua
inst.SoundEmitter:PlaySoundWithParams(
    "my_mod/sfx/loop",
    { pan = 0, pitch = SemitonesToPitchRatio(0) }
)
```

Change pitch on a named active instance:

```lua
inst.SoundEmitter:PlaySound("my_mod/sfx/loop", "loop")
inst.SoundEmitter:SetParameter("loop", "pitch", SemitonesToPitchRatio(4))
```

The helper returns 0.5 for -12 semitones, 1.0 for 0, and 2.0 for +12.
Supply `pitch = 1` at playback start when neutral pitch is required. If the
parameter is omitted, FMOD initializes it to its minimum (0.5). For a 2D event,
also supply `pan = 0` for centre.

## Path handling

Audio file paths are resolved relative to the YAML file and written to the FDP
as absolute paths, matching the path style in the FMOD Designer example
projects. `build_directory` is kept as a relative path in the FMOD PC project
configuration. Keep the audio files in place when opening the generated FDP.

## GUID handling

Every `<guid>` element in the generated project receives a fresh UUID, including
GUID-bearing structural objects retained from the template (such as event
categories, Sound Definition folders and default bank properties). GUIDs are
unique within each generated FDP. Re-running the generator creates new GUIDs.

This is appropriate when the generated FDP is treated as a fresh build input and
other systems identify events by their project/group/event path. It can break
integrations that persist GUIDs externally, such as game code or metadata that
looks up an event or bank by GUID. It also means FMOD Designer sees the objects
as newly identified objects after regeneration, rather than preserving their
previous editor identities. If you need stable GUID-based references, the next
step would be deterministic GUIDs derived from stable object paths instead of
random UUIDs.

## Tests

Run the test suite with:

```bash
uv run pytest
```

The suite exercises YAML parsing and validation, path handling, schema
constraints, XML generation, GUID uniqueness/regeneration, and CLI exit codes.
It does not replace opening the output in FMOD Designer 4.44.7 or building it
with the FMOD Designer command-line tool.

## Validation and output safety

The generator validates the complete YAML configuration and all referenced
audio files before writing output. The FDP is written using an atomic file
replacement, so validation or generation failures do not leave a partial FDP.

## FMOD Designer documentation

The [FMOD Designer 2010 User Manual (PDF, version 1.5)](
https://www.stephanschutze.com/uploads/3/1/0/6/3106267/fmod_designer_2010_v1.5_final.pdf
)
is a useful legacy reference for the Designer-era workflow and terminology.
It predates FMOD Designer 4.44.7, so treat it as background documentation rather
than a definitive specification for every 4.44.7 project-file field.
