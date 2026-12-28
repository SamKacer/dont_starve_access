#!/usr/bin/env python3
"""Generate an FMOD Designer 4.44.7 .fdp project from YAML.

Usage:
    python generate_fdp.py project.yaml

Requires PyYAML:
    python -m pip install pyyaml
"""

from __future__ import annotations

import argparse
import copy
import math
import os
import re
import sys
import tempfile
import uuid
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Any

try:
    import yaml
except ImportError:
    print(
        "ERROR: PyYAML is required. Install it with: "
        "python -m pip install pyyaml",
        file=sys.stderr,
    )
    raise SystemExit(2)


TEMPLATE_PATH = Path(__file__).with_name("fmod_template.fdp")
# Source file extensions documented for the FMOD Designer 2010 / FMOD Ex-era
# import pipeline. The Designer manual explicitly mentions MIDI files as valid
# Sound Def sources. OGG means Ogg Vorbis (not Opus).
SUPPORTED_EXTENSIONS = {
    ".wav",
    ".ogg",
    ".mp3",
    ".mp2",
    ".mid",
}
PLAY_MODES = {"random", "randomnorepeat", "sequential", "shuffle"}
EVENT_MODES = {"2d": "x_2d", "3d": "x_3d"}
SOUNDDEF_FOLDER = "__simpleevent_sounddef__"

# Lua variable names from Don't Starve's mixes.lua mapped to their FMOD
# category paths. `slurp` and `mute` intentionally alias the same category.
SOUND_CATEGORIES = {
    "amb": "set_ambience/ambience",
    "cloud": "set_ambience/cloud",
    "music": "set_music/soundtrack",
    "voice": "set_sfx/voice",
    "movement": "set_sfx/movement",
    "creature": "set_sfx/creature",
    "player": "set_sfx/player",
    "HUD": "set_sfx/HUD",
    "sfx": "set_sfx/sfx",
    "slurp": "set_sfx/everything_else_muted",
    "twister": "set_sfx/twister_attack",
    "mute": "set_sfx/everything_else_muted",
    "shadow": "set_sfx/shadow",
}
DEFAULT_EVENT_CATEGORY = "player"


class ConfigError(Exception):
    """A user-correctable YAML or project validation error."""


class UniqueKeyLoader(yaml.SafeLoader):
    """Safe YAML loader that rejects duplicate mapping keys."""


def _construct_unique_mapping(loader: UniqueKeyLoader, node: yaml.MappingNode, deep: bool = False):
    mapping = {}
    for key_node, value_node in node.value:
        key = loader.construct_object(key_node, deep=deep)
        try:
            duplicate = key in mapping
        except TypeError as exc:
            raise ConfigError(f"YAML line {key_node.start_mark.line + 1}: mapping keys must be scalar values") from exc
        if duplicate:
            mark = key_node.start_mark
            raise ConfigError(
                f"YAML line {mark.line + 1}, column {mark.column + 1}: "
                f"duplicate key {key!r}"
            )
        mapping[key] = loader.construct_object(value_node, deep=deep)
    return mapping


UniqueKeyLoader.add_constructor(
    yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG,
    _construct_unique_mapping,
)


def fail(where: str, message: str) -> None:
    raise ConfigError(f"{where}: {message}")


def require_mapping(value: Any, where: str) -> dict:
    if not isinstance(value, dict):
        fail(where, "expected a mapping")
    return value


def require_string(value: Any, where: str) -> str:
    if not isinstance(value, str) or not value.strip():
        fail(where, "expected a non-empty string")
    if value != value.strip():
        fail(where, "leading or trailing whitespace is not allowed")
    return value


def require_number(value: Any, where: str) -> float | int:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        fail(where, "expected a number")
    if isinstance(value, float) and not math.isfinite(value):
        fail(where, "expected a finite number")
    return value


def format_number(value: float | int) -> str:
    """Format numeric YAML values for FMOD XML without losing precision."""
    return str(value)


def check_name(value: Any, where: str) -> str:
    name = require_string(value, where)
    if "/" in name or "\\" in name:
        fail(where, "names cannot contain '/' or '\\\\'")
    if name in {".", ".."}:
        fail(where, "'.' and '..' are not valid names")
    return name


def require_exact_keys(mapping: dict, allowed: set[str], required: set[str], where: str) -> None:
    unknown = sorted(set(mapping) - allowed)
    missing = sorted(required - set(mapping))
    if unknown:
        fail(where, f"unsupported key(s): {', '.join(unknown)}")
    if missing:
        fail(where, f"missing required key(s): {', '.join(missing)}")


def resolve_audio_file(raw_path: Any, where: str, project_dir: Path) -> Path:
    value = require_string(raw_path, where)
    candidate = Path(value)
    if candidate.is_absolute():
        fail(where, "audio paths must be relative to the YAML file's directory")
    resolved = (project_dir / candidate).resolve()
    if not resolved.exists():
        fail(where, f"audio file does not exist: {resolved}")
    if not resolved.is_file():
        fail(where, f"audio path is not a file: {resolved}")
    if resolved.suffix.lower() not in SUPPORTED_EXTENSIONS:
        fail(where, f"unsupported audio extension {resolved.suffix!r}; supported extensions: {', '.join(sorted(SUPPORTED_EXTENSIONS))}")
    if not os.access(resolved, os.R_OK):
        fail(where, f"audio file is not readable: {resolved}")
    return resolved


def load_and_validate(yaml_path: Path) -> dict:
    try:
        raw_text = yaml_path.read_text(encoding="utf-8")
    except OSError as exc:
        fail(str(yaml_path), f"cannot read YAML file: {exc}")

    try:
        data = yaml.load(raw_text, Loader=UniqueKeyLoader)
    except ConfigError:
        raise
    except yaml.YAMLError as exc:
        fail(str(yaml_path), f"invalid YAML: {exc}")

    root = require_mapping(data, "project")
    require_exact_keys(
        root,
        {"project", "build_directory", "banks", "event_groups"},
        {"project", "banks", "event_groups"},
        "project",
    )

    project_name = check_name(root["project"], "project.project")
    if any(char in project_name for char in '<>:"|?*') or project_name.endswith("."):
        fail("project.project", "contains characters that are invalid in a Windows filename")
    project_dir = yaml_path.parent.resolve()

    build_directory = root.get("build_directory")
    if build_directory is not None:
        build_directory = require_string(build_directory, "project.build_directory")
        build_path = Path(build_directory)
        if build_path.is_absolute():
            fail("project.build_directory", "must be relative to the YAML file's directory")
        if build_directory in {".", "./"}:
            build_directory = ""
        else:
            build_directory = build_path.as_posix()

    # Sound Definitions live inside their owning bank in YAML. The generated
    # FMOD project currently stores them in one shared folder and event layers
    # reference them by name, so names remain globally unique across banks.
    banks_raw = require_mapping(root["banks"], "project.banks")
    if not banks_raw:
        fail("project.banks", "declare at least one sound bank")

    sounds: dict[str, dict] = {}
    banks: dict[str, list[str]] = {}
    sound_owner: dict[str, str] = {}
    for raw_bank_name, raw_bank in banks_raw.items():
        bank_name = check_name(raw_bank_name, "project.banks key")
        where = f"project.banks.{bank_name}"
        bank = require_mapping(raw_bank, where)
        require_exact_keys(bank, {"sounds"}, {"sounds"}, where)
        sound_defs_raw = require_mapping(bank["sounds"], f"{where}.sounds")
        if not sound_defs_raw:
            fail(f"{where}.sounds", "declare at least one Sound Definition")

        members: list[str] = []
        for raw_sound_name, raw_def in sound_defs_raw.items():
            sound_name = check_name(raw_sound_name, f"{where}.sounds key")
            sound_where = f"{where}.sounds.{sound_name}"
            if sound_name in sounds:
                fail(
                    sound_where,
                    f"Sound Definition name {sound_name!r} is already used in another bank; "
                    "names must be globally unique",
                )
            definition = require_mapping(raw_def, sound_where)
            require_exact_keys(definition, {"file", "files", "play_mode"}, set(), sound_where)
            has_file = "file" in definition
            has_files = "files" in definition
            if has_file == has_files:
                fail(sound_where, "specify exactly one of 'file' or 'files'")

            if has_file:
                if "play_mode" in definition:
                    fail(f"{sound_where}.play_mode", "is only valid when 'files' contains multiple files")
                files = [resolve_audio_file(definition["file"], f"{sound_where}.file", project_dir)]
                play_mode = "randomnorepeat"
            else:
                raw_files = definition["files"]
                if not isinstance(raw_files, list):
                    fail(f"{sound_where}.files", "expected a list of audio paths")
                if len(raw_files) < 2:
                    fail(f"{sound_where}.files", "multiple-file sounds require at least two paths; use 'file' for one path")
                if "play_mode" not in definition:
                    fail(f"{sound_where}.play_mode", "required for multiple-file sounds")
                play_mode = require_string(definition["play_mode"], f"{sound_where}.play_mode")
                if play_mode not in PLAY_MODES:
                    fail(
                        f"{sound_where}.play_mode",
                        f"unsupported value {play_mode!r}; choose one of: {', '.join(sorted(PLAY_MODES))}",
                    )
                files = [
                    resolve_audio_file(item, f"{sound_where}.files[{index}]", project_dir)
                    for index, item in enumerate(raw_files)
                ]
            sounds[sound_name] = {"files": files, "play_mode": play_mode}
            sound_owner[sound_name] = bank_name
            members.append(sound_name)
        banks[bank_name] = members

    groups_raw = require_mapping(root["event_groups"], "project.event_groups")
    if not groups_raw:
        fail("project.event_groups", "declare at least one event group")

    event_groups: dict[str, list[dict]] = {}
    group_property_names = {"bank", "category", "mode", "parameterized", "volume_db_parameterized"}
    event_property_names = {
        "bank", "sound", "category", "mode", "parameterized",
        "volume_db", "volume_db_parameterized", "pitch",
    }

    def validate_mode(value: Any, where: str) -> str:
        mode_value = require_string(value, where)
        if mode_value not in EVENT_MODES:
            fail(
                where,
                f"unsupported value {mode_value!r}; choose exactly `2d` or `3d`",
            )
        return mode_value

    def validate_parameterized(value: Any, where: str) -> bool:
        if type(value) is not bool:
            fail(where, "expected a boolean (`true` or `false`)")
        return value

    def validate_category(value: Any, where: str) -> str:
        if not isinstance(value, str) or value not in SOUND_CATEGORIES:
            choices = ", ".join(SOUND_CATEGORIES)
            fail(where, f"unsupported category {value!r}; choose one of: {choices}")
        return value

    for raw_group_name, raw_group in groups_raw.items():
        group_name = check_name(raw_group_name, "project.event_groups key")
        group_where = f"project.event_groups.{group_name}"
        group_mapping = require_mapping(raw_group, group_where)

        # Group defaults are YAML-level inheritance, not FMOD Event Group
        # properties. Event-level values take precedence when resolving each
        # event below. Validate declared group values even when overridden.
        group_properties = {
            key: group_mapping[key]
            for key in group_property_names
            if key in group_mapping
        }
        if "bank" in group_properties:
            group_properties["bank"] = require_string(
                group_properties["bank"], f"{group_where}.bank"
            )
            if group_properties["bank"] not in banks:
                fail(
                    f"{group_where}.bank",
                    f"undefined bank {group_properties['bank']!r}",
                )
        if "mode" in group_properties:
            group_properties["mode"] = validate_mode(
                group_properties["mode"], f"{group_where}.mode"
            )
        if "parameterized" in group_properties:
            group_properties["parameterized"] = validate_parameterized(
                group_properties["parameterized"], f"{group_where}.parameterized"
            )
        if "volume_db_parameterized" in group_properties:
            group_properties["volume_db_parameterized"] = validate_parameterized(
                group_properties["volume_db_parameterized"],
                f"{group_where}.volume_db_parameterized",
            )
        if "category" in group_properties:
            group_properties["category"] = validate_category(
                group_properties["category"], f"{group_where}.category"
            )

        raw_events = {
            key: value
            for key, value in group_mapping.items()
            if key not in group_property_names
        }
        if not raw_events:
            fail(group_where, "declare at least one event")

        events = []
        for raw_event_name, raw_event in raw_events.items():
            event_name = check_name(raw_event_name, f"{group_where} event key")
            event_where = f"{group_where}.{event_name}"
            event = require_mapping(raw_event, event_where)
            require_exact_keys(
                event,
                event_property_names,
                {"sound"},
                event_where,
            )

            # Resolve inherited properties with event-level overrides.
            resolved_bank = event.get("bank", group_properties.get("bank"))
            if resolved_bank is None:
                fail(event_where, "missing required property 'bank' (define it on the event or event group)")
            bank_name = require_string(resolved_bank, f"{event_where}.bank")
            if bank_name not in banks:
                fail(f"{event_where}.bank", f"undefined bank {bank_name!r}")

            resolved_mode = event.get("mode", group_properties.get("mode"))
            if resolved_mode is None:
                fail(event_where, "missing required property 'mode' (define it on the event or event group)")
            mode = validate_mode(resolved_mode, f"{event_where}.mode")

            resolved_parameterized = event.get(
                "parameterized", group_properties.get("parameterized", False)
            )
            parameterized = validate_parameterized(
                resolved_parameterized, f"{event_where}.parameterized"
            )
            resolved_volume_db_parameterized = event.get(
                "volume_db_parameterized",
                group_properties.get("volume_db_parameterized", False),
            )
            volume_db_parameterized = validate_parameterized(
                resolved_volume_db_parameterized,
                f"{event_where}.volume_db_parameterized",
            )

            resolved_category = event.get(
                "category", group_properties.get("category", DEFAULT_EVENT_CATEGORY)
            )
            category = validate_category(resolved_category, f"{event_where}.category")

            volume_db = require_number(event.get("volume_db", 0), f"{event_where}.volume_db")
            pitch = require_number(event.get("pitch", 0), f"{event_where}.pitch")
            sound_name = require_string(event["sound"], f"{event_where}.sound")
            if sound_name not in sounds:
                fail(f"{event_where}.sound", f"undefined sound {sound_name!r}")
            if sound_owner.get(sound_name) != bank_name:
                owner = sound_owner.get(sound_name)
                fail(
                    event_where,
                    f"sound {sound_name!r} belongs to bank {owner!r}, not {bank_name!r}",
                )
            events.append({
                "name": event_name,
                "bank": bank_name,
                "sound": sound_name,
                "category": category,
                "mode": mode,
                "parameterized": parameterized,
                "volume_db_parameterized": volume_db_parameterized,
                "volume_db": volume_db,
                "pitch": pitch,
            })
        event_groups[group_name] = events

    # Require every declared sound to be used by at least one event. This avoids
    # silently generating unused definitions and empty bank content.
    used_sounds = {event["sound"] for events in event_groups.values() for event in events}
    unused = sorted(set(sounds) - used_sounds)
    if unused:
        fail("project.event_groups", f"sound(s) are not used by any event: {', '.join(unused)}")

    return {
        "project": project_name,
        "build_directory": build_directory,
        "sounds": sounds,
        "banks": banks,
        "event_groups": event_groups,
        "project_dir": project_dir,
    }


def guid() -> str:
    return "{" + str(uuid.uuid4()) + "}"


def regenerate_all_guids(root: ET.Element) -> None:
    """Give every GUID-bearing object in the output a fresh UUID.

    The template contains GUIDs on retained structural objects as well as on
    objects cloned during generation. Replacing every <guid> avoids carrying
    template identities into independent generated projects.
    """
    for element in root.iter("guid"):
        element.text = guid()


def child(parent: ET.Element, tag: str) -> ET.Element:
    found = parent.find(tag)
    if found is None:
        raise RuntimeError(f"FMOD template is missing required XML element <{tag}>")
    return found


def set_text(parent: ET.Element, tag: str, value: str) -> None:
    child(parent, tag).text = value


def remove_children(parent: ET.Element, tag: str) -> None:
    for element in list(parent.findall(tag)):
        parent.remove(element)


def format_xml(root: ET.Element) -> bytes:
    tree = ET.ElementTree(root)
    ET.indent(tree, space="  ")
    return ET.tostring(root, encoding="utf-8", xml_declaration=True)


def make_parameter(
    name: str,
    minimum: str,
    maximum: str,
    spacing: str = "0.1",
    primary: str = "1",
) -> ET.Element:
    """Build a Designer event parameter using the GOF2 parameter schema."""
    parameter = ET.Element("parameter")
    fields = (
        ("name", name),
        ("guid", guid()),
        ("primary", primary),
        ("loopmode", "0"),
        ("rangeunits", None),
        ("rangemin", minimum),
        ("rangemax", maximum),
        ("rangespacing", spacing),
        ("keyoffonsilence", "0"),
        ("velocity", "0"),
        ("seekspeed", "0"),
    )
    for tag, value in fields:
        node = ET.SubElement(parameter, tag)
        if value is not None:
            node.text = value
    return parameter


def make_pan_envelope(layer: ET.Element) -> ET.Element:
    """Build a centred, linear Pan property-automation envelope."""
    envelope = ET.Element("envelope")
    fields = (
        ("name", "env000"),
        ("dsp_name", "Pan"),
        ("dsp_paramindex", "0"),
        ("colour", "#0000ff"),
    )
    for tag, value in fields:
        ET.SubElement(envelope, tag).text = value

    # The first coordinate is the normalized parameter position (0..1),
    # corresponding to the declared pan parameter range -1..+1.
    # The second coordinate is the normalized Pan property value (0..1).
    # DST's tested playback path renders the Pan property in the opposite
    # direction to the conventional left/right mapping, so invert only the
    # output values: parameter -1 -> output 1, 0 -> 0.5, +1 -> 0.
    # The point tuple follows Designer's position,value,curve,shape format.
    for point in ("0,1,0,1", "0.5,0.5,0,1", "1,0,0,1"):
        ET.SubElement(envelope, "point").text = point
    ET.SubElement(envelope, "parametername").text = "pan"
    ET.SubElement(envelope, "controlparameter").text = "pan"

    # Use the platform enable fields from the active 4.44.7 layer template.
    for platform_node in layer:
        if platform_node.tag.startswith("_") and platform_node.tag.endswith("_enable"):
            ET.SubElement(envelope, platform_node.tag).text = platform_node.text or "1"

    for tag, value in (
        ("mute", "0"),
        ("visible", "1"),
        ("hidden", "0"),
        ("fromtemplate", "No"),
        ("mappingmethod", "0"),
        ("flags", "0"),
        ("exflags", "0"),
    ):
        ET.SubElement(envelope, tag).text = value
    return envelope


def make_volume_db_envelope(layer: ET.Element, envelope_name: str) -> ET.Element:
    """Build a linear layer Volume automation envelope in decibels."""
    envelope = ET.Element("envelope")
    fields = (
        ("name", envelope_name),
        ("dsp_name", "Volume"),
        ("dsp_paramindex", "0"),
        ("colour", "#ff0000"),
    )
    for tag, value in fields:
        ET.SubElement(envelope, tag).text = value

    # The parameter range is -60..0 dB. The diagonal maps its value directly
    # to the layer Volume property. Event-level volume_db remains a separate
    # overall event trim, so the two dB gains combine additively.
    for point in ("0,0,0,1", "1,1,0,1"):
        ET.SubElement(envelope, "point").text = point

    ET.SubElement(envelope, "parametername").text = "volume_db"
    ET.SubElement(envelope, "controlparameter").text = "volume_db"

    for platform_node in layer:
        if platform_node.tag.startswith("_") and platform_node.tag.endswith("_enable"):
            ET.SubElement(envelope, platform_node.tag).text = platform_node.text or "1"

    for tag, value in (
        ("mute", "0"),
        ("visible", "1"),
        ("hidden", "0"),
        ("fromtemplate", "No"),
        ("mappingmethod", "0"),
        ("flags", "0"),
        ("exflags", "0"),
    ):
        ET.SubElement(envelope, tag).text = value
    return envelope


def make_native_pitch_envelope(layer: ET.Element, envelope_name: str) -> ET.Element:
    """Build a linear native event-Pitch property envelope in semitone units."""
    envelope = ET.Element("envelope")
    fields = (
        ("name", envelope_name),
        ("dsp_name", "Pitch"),
        ("dsp_paramindex", "0"),
        ("colour", "#ff00ff"),
    )
    for tag, value in fields:
        ET.SubElement(envelope, tag).text = value

    # Native event Pitch uses semitones. The event parameter and property
    # therefore share the same -12..+12 range; the normalized diagonal passes
    # the parameter value through without a ratio conversion or DSP.
    for point in ("0,0,0,1", "1,1,0,1"):
        ET.SubElement(envelope, "point").text = point

    ET.SubElement(envelope, "parametername").text = "pitch"
    ET.SubElement(envelope, "controlparameter").text = "pitch"

    for platform_node in layer:
        if platform_node.tag.startswith("_") and platform_node.tag.endswith("_enable"):
            ET.SubElement(envelope, platform_node.tag).text = platform_node.text or "1"

    for tag, value in (
        ("mute", "0"),
        ("visible", "1"),
        ("hidden", "0"),
        ("fromtemplate", "No"),
        ("mappingmethod", "0"),
        ("flags", "0"),
        ("exflags", "0"),
    ):
        ET.SubElement(envelope, tag).text = value
    return envelope

def insert_event_parameter(event: ET.Element, parameter: ET.Element) -> None:
    """Insert a parameter after the event's layers and existing parameters."""
    candidates = event.findall("layer") + event.findall("parameter")
    if not candidates:
        raise RuntimeError("FMOD event template has no layer for event parameters")
    insert_at = max(list(event).index(item) for item in candidates) + 1
    event.insert(insert_at, parameter)


def insert_layer_envelope(layer: ET.Element, envelope: ET.Element) -> None:
    """Insert an automation envelope after the sound and existing envelopes."""
    sound = layer.find("sound")
    if sound is None:
        raise RuntimeError("FMOD event layer has no sound element")
    existing = layer.findall("envelope")
    anchor = existing[-1] if existing else sound
    layer.insert(list(layer).index(anchor) + 1, envelope)


def add_pitch_parameter(event: ET.Element) -> None:
    """Add a native semitone pitch parameter and event-Pitch automation."""
    layer = event.find("layer")
    if layer is None:
        raise RuntimeError("FMOD event template has no layer for Pitch automation")

    has_pan = any(p.findtext("name") == "pan" for p in event.findall("parameter"))
    parameter = make_parameter(
        "pitch", "-12", "12", spacing="1", primary="0" if has_pan else "1"
    )
    parameter.find("rangeunits").text = "semitones"
    insert_event_parameter(event, parameter)
    set_text(event, "parameter_nextid", str(len(event.findall("parameter"))))

    # The native event Pitch property must interpret its values as semitones.
    set_text(event, "pitch_units", "Semitones")

    envelope_count = len(layer.findall("envelope"))
    envelope = make_native_pitch_envelope(layer, f"env{envelope_count:03d}")
    insert_layer_envelope(layer, envelope)
    set_text(layer, "envelope_nextid", str(envelope_count + 1))

def add_volume_db_parameter(event: ET.Element) -> None:
    """Add an independent -60..0 dB offset parameter and Volume automation."""
    layer = event.find("layer")
    if layer is None:
        raise RuntimeError("FMOD event template has no layer for Volume automation")

    # Keep exactly one primary parameter. Existing pan/pitch parameters retain
    # primary status when present; volume_db is primary when it is the only one.
    primary = "0" if event.findall("parameter") else "1"
    parameter = make_parameter("volume_db", "-60", "0", spacing="1", primary=primary)
    insert_event_parameter(event, parameter)
    set_text(event, "parameter_nextid", str(len(event.findall("parameter"))))

    envelope_count = len(layer.findall("envelope"))
    envelope = make_volume_db_envelope(layer, f"env{envelope_count:03d}")
    insert_layer_envelope(layer, envelope)
    set_text(layer, "envelope_nextid", str(envelope_count + 1))


def add_pan_parameter(event: ET.Element) -> None:
    """Add the pan parameter and its layer-level Pan automation."""
    layer = event.find("layer")
    if layer is None:
        raise RuntimeError("FMOD event template has no layer for Pan automation")

    parameter = make_parameter("pan", "-1", "1")
    insert_event_parameter(event, parameter)
    set_text(event, "parameter_nextid", str(len(event.findall("parameter"))))

    envelope_count = len(layer.findall("envelope"))
    envelope = make_pan_envelope(layer)
    set_text(envelope, "name", f"env{envelope_count:03d}")
    insert_layer_envelope(layer, envelope)
    set_text(layer, "envelope_nextid", str(envelope_count + 1))


def generate_fdp(config: dict, template_path: Path, output_path: Path) -> None:
    try:
        template_root = ET.parse(template_path).getroot()
    except (OSError, ET.ParseError) as exc:
        raise RuntimeError(f"cannot load FMOD template {template_path}: {exc}") from exc

    # Project identity and build output.
    set_text(template_root, "name", config["project"])
    set_text(template_root, "currentbank", next(iter(config["banks"])))
    set_text(template_root, "sounddef_nextid", str(len(config["sounds"])))
    set_text(template_root, "soundbank_nextid", str(len(config["banks"])))
    set_text(template_root, "_PC_builddirectory", config["build_directory"] or "")
    # The YAML paths are resolved to absolute filenames in each waveform entry,
    # so the template's machine-specific audio source directory must not leak.
    set_text(template_root, "_PC_audiosourcedirectory", "")

    # Sound Definition folder.
    master_folder = child(template_root, "sounddeffolder")
    simple_folder = master_folder.find("sounddeffolder")
    if simple_folder is None:
        raise RuntimeError("FMOD template has no simple-event Sound Definition folder")
    sounddef_template = simple_folder.find("sounddef")
    if sounddef_template is None:
        raise RuntimeError("FMOD template has no Sound Definition example")
    sounddef_template = copy.deepcopy(sounddef_template)
    remove_children(simple_folder, "sounddef")

    # Bank template.
    bank_template = template_root.find("soundbank")
    if bank_template is None:
        raise RuntimeError("FMOD template has no Sound Bank example")
    bank_template = copy.deepcopy(bank_template)
    template_bank_waveform = bank_template.find("waveform")
    if template_bank_waveform is None:
        raise RuntimeError("FMOD template has no Sound Bank waveform example")
    template_bank_waveform = copy.deepcopy(template_bank_waveform)
    remove_children(bank_template, "waveform")
    remove_children(template_root, "soundbank")

    # Event group and event templates.
    group_template = template_root.find("eventgroup")
    if group_template is None:
        raise RuntimeError("FMOD template has no Event Group example")
    group_template = copy.deepcopy(group_template)
    simpleevent_template = group_template.find("simpleevent")
    if simpleevent_template is None:
        raise RuntimeError("FMOD template has no simple event example")
    simpleevent_template = copy.deepcopy(simpleevent_template)
    event_template = simpleevent_template.find("event")
    if event_template is None:
        raise RuntimeError("FMOD simple event template has no event element")
    layer_template = event_template.find("layer")
    if layer_template is None or layer_template.find("sound") is None:
        raise RuntimeError("FMOD event template has no sound layer")
    sound_layer_template = copy.deepcopy(layer_template)
    remove_children(group_template, "simpleevent")
    remove_children(template_root, "eventgroup")

    # Generate Sound Definitions first. Each sound belongs to exactly one bank,
    # and each playlist entry records that bank name.
    for sound_name, sound_data in config["sounds"].items():
        sounddef = copy.deepcopy(sounddef_template)
        set_text(sounddef, "name", f"/{SOUNDDEF_FOLDER}/{sound_name}")
        set_text(sounddef, "type", sound_data["play_mode"])
        remove_children(sounddef, "waveform")

        owner = next(bank for bank, members in config["banks"].items() if sound_name in members)
        for audio_path in sound_data["files"]:
            waveform = ET.Element("waveform")
            ET.SubElement(waveform, "filename").text = str(audio_path)
            ET.SubElement(waveform, "soundbankname").text = owner
            ET.SubElement(waveform, "weight").text = "100"
            ET.SubElement(waveform, "percentagelocked").text = "0"
            sounddef.append(waveform)
        simple_folder.append(sounddef)

    # Generate Sound Banks and their waveform inventories.
    for bank_name, members in config["banks"].items():
        bank = copy.deepcopy(bank_template)
        set_text(bank, "name", bank_name)
        for sound_name in members:
            for audio_path in config["sounds"][sound_name]["files"]:
                waveform = copy.deepcopy(template_bank_waveform)
                set_text(waveform, "filename", str(audio_path))
                bank.append(waveform)
        template_root.append(bank)

    # Generate Event Groups and events.
    for group_name, events in config["event_groups"].items():
        group = copy.deepcopy(group_template)
        set_text(group, "name", group_name)
        set_text(group, "eventgroup_nextid", "0")
        set_text(group, "event_nextid", str(len(events)))
        for event_data in events:
            simpleevent = copy.deepcopy(simpleevent_template)
            event = simpleevent.find("event")
            if event is None:
                raise RuntimeError("FMOD simple event template lost its event element")
            set_text(event, "name", event_data["name"])
            set_text(event, "category", SOUND_CATEGORIES[event_data["category"]])
            set_text(event, "mode", EVENT_MODES[event_data["mode"]])
            set_text(event, "volume_db", format_number(event_data["volume_db"]))
            set_text(event, "pitch", format_number(event_data["pitch"]))
            # YAML pitch is always expressed in semitones, including static-only
            # events. Dynamic pitch automation uses this same unit.
            set_text(event, "pitch_units", "Semitones")
            if event_data["parameterized"]:
                if event_data["mode"] == "2d":
                    add_pan_parameter(event)
                add_pitch_parameter(event)
            if event_data["volume_db_parameterized"]:
                add_volume_db_parameter(event)
            sound = event.find("layer/sound")
            if sound is None:
                raise RuntimeError("FMOD event template lost its sound layer")
            set_text(sound, "name", f"/{SOUNDDEF_FOLDER}/{event_data['sound']}")
            set_text(simpleevent, "bankname", event_data["bank"])
            group.append(simpleevent)
        template_root.append(group)

    # Also refresh GUIDs on structural objects retained from the template
    # (categories, folders, default bank properties, and similar nodes).
    regenerate_all_guids(template_root)

    output_path.parent.mkdir(parents=True, exist_ok=True)
    payload = format_xml(template_root)
    # Atomic replacement prevents a partial FDP if writing is interrupted.
    fd, temporary_name = tempfile.mkstemp(
        prefix=output_path.stem + ".",
        suffix=".tmp",
        dir=str(output_path.parent),
    )
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(payload)
        os.replace(temporary_name, output_path)
    except Exception:
        try:
            os.unlink(temporary_name)
        except OSError:
            pass
        raise


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Generate an FMOD Designer 4.44.7 .fdp file from YAML."
    )
    parser.add_argument("yaml_file", type=Path, help="project YAML file")
    args = parser.parse_args(argv)

    yaml_path = args.yaml_file.expanduser().resolve()
    if not yaml_path.exists() or not yaml_path.is_file():
        print(f"ERROR: YAML file does not exist or is not a file: {yaml_path}", file=sys.stderr)
        return 2

    try:
        config = load_and_validate(yaml_path)
        if not TEMPLATE_PATH.exists():
            raise RuntimeError(
                f"FMOD template not found: {TEMPLATE_PATH}. "
                "Keep fmod_template.fdp beside generate_fdp.py."
            )
        output_path = yaml_path.parent / f"{config['project']}.fdp"
        generate_fdp(config, TEMPLATE_PATH, output_path)
    except ConfigError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2
    except Exception as exc:
        print(f"ERROR: generation failed: {exc}", file=sys.stderr)
        return 1

    print(f"Generated: {output_path}")
    print(f"Project:   {config['project']}")
    print(f"Sounds:    {len(config['sounds'])}")
    print(f"Banks:     {len(config['banks'])}")
    print(f"Groups:    {len(config['event_groups'])}")
    print(f"Events:    {sum(len(items) for items in config['event_groups'].values())}")
    if config["build_directory"]:
        print(f"FMOD build directory (PC): {config['build_directory']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
