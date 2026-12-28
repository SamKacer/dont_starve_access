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
    bank: interface
    mode: 2d
    category: HUD
    parameterized: true  # inherited unless an event overrides it
    volume_db_parameterized: true  # independently inherited by events
    click:
      sound: confirm
      volume_db: -3  # event-level baseline in dB, defaults to 0
      pitch: 2  # event-level baseline in semitones, defaults to 0
    footsteps:
      sound: footsteps
      mode: 3d  # event-level override
      parameterized: false  # event-level override
  character:
    bank: character
    mode: 3d
    category: player
    hurt:
      sound: grunt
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
- Supported source file extensions documented for the FMOD Designer 2010 /
  FMOD Ex-era import pipeline are `.wav`, `.ogg`, `.mp3`, `.mp2`, and `.mid`
  (case-insensitive). The Designer 2010 manual explicitly notes that MIDI
  files can be added to Sound Definitions; `.mid` is the conventional MIDI
  filename extension. `.ogg` files must contain Vorbis audio; Opus-in-Ogg is
  not supported by the legacy FMOD import pipeline. The extension check does
  not validate the file's internal codec or encoding.
- Sound Definition names must be globally unique across banks. The current
  generator places them in one shared FMOD folder and event sound references
  identify them by name; bank-scoped duplicate names would therefore be
  ambiguous without changing the generated FMOD naming scheme.
- Every declared Sound Definition must be used by at least one event.
- Event names must be unique within their event group. They may be reused in
  other groups.
- Event groups may define inherited defaults for `bank`, `category`, `mode`,
  `parameterized`, and `volume_db_parameterized`. These are YAML configuration
  defaults; the resolved values are written to each generated event. These
  five keys are reserved within an event group and cannot also be used as event
  names.
- An event inherits each group-supported property from its group when it does
  not specify the property itself. An event-level value overrides the group
  value, including explicit `parameterized: false` and
  `volume_db_parameterized: false`. `volume_db` and `pitch` are event-only
  properties and cannot be set on the group.
- `bank` and `mode` must be defined either on the group or on each event that
  does not inherit them. They are required after inheritance is resolved.
  An event may override the group's bank or mode.
- `sound` is always required on each event and is never inherited.
- `category` defaults to `player` (`set_sfx/player`) if neither the group nor
  the event specifies it. Valid Lua category names from Don't Starve's
  `mixes.lua` are `amb`, `cloud`, `music`, `voice`, `movement`, `creature`,
  `player`, `HUD`, `sfx`, `slurp`, `twister`, `mute`, and `shadow`. The
  generator translates these names to their FMOD category paths. `slurp` and
  `mute` are aliases for `set_sfx/everything_else_muted`.
- `parameterized` defaults to `false` if neither the group nor the event
  specifies it. It must be a YAML boolean. When `true`, the generator adds a
  native event-layer `Pitch` property automation controlled by a `pitch`
  parameter in semitones, range -12 to +12, spacing 1, neutral offset 0. This
  is playback-rate pitch: it changes sample duration as well as pitch and does
  not use the Pitch Shifter DSP. Parameterized 2D events also get a `pan`
  parameter with range -1 to +1 (0 = centre) and a Pan property-automation
  envelope. Parameterized 3D events do not get a manual pan parameter because
  their panning is positional.
- `volume_db_parameterized` independently enables a `volume_db` parameter. It
  defaults to `false` and can be specified on an event group or event; an
  event-level value overrides the group default. It does not depend on
  `parameterized`. The FMOD parameter range is 0.0 to 1.0, with spacing 0.01.
  Despite the parameter name, Lua must pass a linear amplitude multiplier,
  not a dB value. The native Volume property-automation envelope maps the
  parameter directly to the layer Volume property using a straight linear
  0.0-to-1.0 curve. No FMOD-side conversion or DSP is used. A value of 1.0
  is neutral; 0.0 is silence. The YAML event-level `volume_db` remains a
  separate baseline in dB.
- Each event may optionally specify `volume_db`, a finite YAML number written
  directly to the FMOD event's overall `volume_db` property. It defaults to
  `0` dB. Positive and negative values, including decimals, are accepted. This
  is event-level only and is not inherited from the group.

- Each event may optionally specify `pitch`, a finite YAML number in semitones
  written to the event's overall Pitch property. It defaults to `0`. This is
  event-level only and is not inherited from the group. When `parameterized`
  is enabled, the event-layer Pitch automation adds the Lua `pitch` parameter
  offset to this event-level baseline.
- The pitch parameter and native event Pitch property both use semitone units.
  The generated envelope is a straight linear pass-through; no Lua conversion
  or FMOD-side nonlinear mapping is required. The event's `pitch_units` field
  is set to `Semitones`.
- FMOD event parameters initialize to their minimum when no value is supplied
  (observed with the `pan` parameter). Therefore, explicitly supply neutral
  offsets at playback start: `pitch = 0` for parameterized pitch,
  `volume_db = 1.0` for neutral parameterized volume, and `pan = 0` for
  centred 2D playback. Use DST `PlaySoundWithParams` to supply these values at playback
  start; use `SetParameter` for subsequent changes.
- Names cannot contain `/` or `\`.
- Duplicate YAML mapping keys are rejected.
- Unknown YAML fields are rejected, including `volume` and looping-related
  fields. `volume_db`, `pitch`, and `volume_db_parameterized` are supported as
  described above.

## Runtime parameter example

A `parameterized` 2D event exposes `pan` and `pitch`; a parameterized 3D
event exposes `pitch` only. Independently, `volume_db_parameterized` adds a
`volume_db` parameter to either event mode. The `pitch` parameter is specified
directly in semitones. The `volume_db` parameter is different: despite its
name, it expects a linear amplitude multiplier from 0.0 to 1.0.

Convert a desired dB adjustment to the amplitude multiplier in Lua:

```lua
local function DbToVolumePercentage(db)
    db = math.max(-60, math.min(0, db))
    return 10 ^ (db / 20)
end
```

For example, -20 dB becomes 0.1, -10 dB becomes approximately 0.3162,
and 0 dB becomes 1.0. The parameter's neutral value is therefore 1.0,
not 0.0. FMOD initializes omitted parameters to their minimum, so explicitly
supply `volume_db = 1.0` when starting an event without a volume adjustment.

Start a centred 2D event with neutral pitch and volume:

```lua
inst.SoundEmitter:PlaySoundWithParams(
    "my_mod/sfx/loop",
    { pan = 0, pitch = 0, volume_db = 1.0 }
)
```

Change pitch and volume on a named active instance:

```lua
inst.SoundEmitter:PlaySound("my_mod/sfx/loop", "loop")
inst.SoundEmitter:SetParameter("loop", "pitch", 4)
inst.SoundEmitter:SetParameter("loop", "volume_db", DbToVolumePercentage(-6))
```

The YAML event-level `volume_db` remains a dB baseline. For example, an event
with YAML `volume_db: -10` and Lua `volume_db` set to `DbToVolumePercentage(-6)`
has an intended combined volume of -16 dB. The Lua parameter is clamped by
FMOD to its 0.0..1.0 range. The native event Pitch property changes playback
rate, so pitch shifts also change the sample's duration. Explicitly supply
neutral values at playback start: `pitch = 0`, `volume_db = 1.0`, and, for
centred 2D playback, `pan = 0`.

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
