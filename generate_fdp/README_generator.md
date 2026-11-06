# FMOD Designer 4.44.7 FDP generator

Generates an FMOD Designer 4.44.7 `.fdp` project from YAML. It does not invoke
FMOD Designer or compile `.fev` / `.fsb` files.

## Files

Keep these files together:

- `generate_fdp.py` — generator
- `fmod_template.fdp` — FMOD Designer 4.44.7 project template
- `project.yaml` — your project definition

## Requirements

Python 3.10 or later and PyYAML:

```bash
python -m pip install pyyaml
```

## Run

```bash
python generate_fdp.py project.yaml
```

The output is `<project>.fdp` in the same directory as the YAML file.

## YAML format

```yaml
project: example
build_directory: build  # optional; relative to this YAML file

sounds:
  confirm:
    file: audio/confirm.ogg

  footsteps:
    files:
      - audio/footstep_1.ogg
      - audio/footstep_2.ogg
    play_mode: randomnorepeat

banks:
  interface:
    sounds:
      - confirm
  character:
    sounds:
      - footsteps

event_groups:
  interface:
    click:
      bank: interface
      sound: confirm
  character:
    footsteps:
      bank: character
      sound: footsteps
```

### Rules

- `project`, `sounds`, `banks`, and `event_groups` are required.
- `build_directory` is optional. It configures the FMOD PC build directory
  (where FMOD Designer writes build outputs); it does not change where this
  generator writes the `.fdp`.
- A sound uses exactly one of `file` or `files`.
- `file` defines a single-file Sound Definition. `play_mode` is forbidden.
- `files` defines a multi-file Sound Definition and requires `play_mode`.
- Supported play modes: `random`, `randomnorepeat`, `sequential`, `shuffle`.
- Multi-file definitions require at least two paths.
- Audio paths must be relative to the YAML file's directory.
- Only `.ogg` and `.wav` files are accepted (case-insensitive).
- Each Sound Definition must belong to exactly one bank.
- Each bank must contain at least one declared sound.
- Every declared sound must be used by at least one event.
- Event names must be unique within their event group. They may be reused in
  other groups.
- Names cannot contain `/` or `\\`.
- Duplicate YAML mapping keys are rejected.
- Unknown YAML fields are rejected, including `volume`, `pitch`, and looping
  fields, which are not part of the current schema.

## Path handling

Audio file paths are resolved relative to the YAML file and written to the FDP
as absolute paths, matching the path style in the FMOD Designer example
projects. `build_directory` is kept as a relative path in the FMOD PC project
configuration. Keep the audio files in place when opening the generated FDP.

## Validation

The generator validates the complete YAML configuration and all referenced
audio files before writing output. The FDP is written using an atomic file
replacement, so validation or generation failures do not leave a partial FDP.
