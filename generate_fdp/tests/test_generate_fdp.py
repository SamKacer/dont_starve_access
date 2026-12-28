from __future__ import annotations

import re
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

import pytest
import yaml

import generate_fdp as generator


PROJECT_ROOT = Path(__file__).resolve().parents[1]
TEMPLATE = PROJECT_ROOT / "fmod_template.fdp"
GUID_RE = re.compile(r"^\{[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\}$")


@pytest.fixture
def project_dir(tmp_path: Path) -> Path:
    (tmp_path / "audio").mkdir()
    for name in (
        "click.ogg", "tap1.ogg", "tap2.ogg", "other.wav", "click.mp3",
        "source.wav", "source.ogg", "source.mp3", "source.mp2",
        "source.mid", "source.aif", "source.aiff", "source.wma",
        "source.asf", "source.flac", "click.txt",
    ):
        (tmp_path / "audio" / name).write_bytes(b"test audio placeholder")
    (tmp_path / "audio" / "folder.ogg").mkdir()
    return tmp_path


def valid_yaml() -> str:
    return """\
project: test_project
build_directory: build
banks:
  interface:
    sounds:
      click:
        file: audio/click.ogg
      tap:
        files: [audio/tap1.ogg, audio/tap2.ogg]
        play_mode: sequential
  world:
    sounds:
      other:
        file: audio/other.wav
event_groups:
  ui:
    click_event:
      bank: interface
      sound: click
      mode: 2d
    tap_event:
      bank: interface
      sound: tap
      mode: 3d
  ambience:
    other_event:
      bank: world
      sound: other
      mode: 3d
"""


def write_yaml(directory: Path, content: str) -> Path:
    path = directory / "project.yaml"
    path.write_text(content, encoding="utf-8")
    return path


def config_for(directory: Path, content: str | None = None) -> dict:
    return generator.load_and_validate(write_yaml(directory, content or valid_yaml()))


def test_valid_nested_schema_parses_and_resolves_paths(project_dir: Path) -> None:
    config = config_for(project_dir)
    assert config["project"] == "test_project"
    assert list(config["banks"]) == ["interface", "world"]
    assert config["banks"] == {"interface": ["click", "tap"], "world": ["other"]}
    assert config["sounds"]["click"]["files"] == [(project_dir / "audio/click.ogg").resolve()]
    assert config["sounds"]["tap"]["play_mode"] == "sequential"
    assert config["build_directory"] == "build"


@pytest.mark.parametrize(("event_name", "expected_mode"), [("click_event", "x_2d"), ("tap_event", "x_3d"), ("other_event", "x_3d")])
def test_event_mode_is_written_to_fdp(project_dir: Path, tmp_path: Path, event_name: str, expected_mode: str) -> None:
    config = config_for(project_dir)
    output = tmp_path / "modes.fdp"
    generator.generate_fdp(config, TEMPLATE, output)
    root = ET.parse(output).getroot()
    generated = next(
        item for item in root.findall("eventgroup/simpleevent")
        if item.findtext("event/name") == event_name
    )
    assert generated.findtext("event/mode") == expected_mode


@pytest.mark.parametrize(
    ("bad_mode", "message"),
    [
        ("2D", "unsupported value"),
        ("3D", "unsupported value"),
        ("3d ", "leading or trailing whitespace"),
        (" 2d", "leading or trailing whitespace"),
        ("stereo", "unsupported value"),
        ("", "expected a non-empty string"),
        ("2d3d", "unsupported value"),
    ],
)
def test_invalid_event_mode_is_rejected(project_dir: Path, bad_mode: str, message: str) -> None:
    content = valid_yaml().replace("      mode: 2d", f"      mode: '{bad_mode}'", 1)
    with pytest.raises(generator.ConfigError, match=re.escape(message)):
        config_for(project_dir, content)


@pytest.mark.parametrize(
    ("yaml_value", "expected"),
    [
        ("-6", "-6"),
        ("3.25", "3.25"),
        ("0", "0"),
    ],
)
def test_event_volume_db_is_written_to_event_property(
    project_dir: Path, tmp_path: Path, yaml_value: str, expected: str
) -> None:
    content = valid_yaml().replace(
        "      mode: 2d\n", f"      mode: 2d\n      volume_db: {yaml_value}\n", 1
    )
    config = config_for(project_dir, content)
    event = _generated_event(config, tmp_path / "volume_db.fdp", "click_event")
    assert event.findtext("volume_db") == expected


def test_event_volume_db_defaults_to_zero(project_dir: Path, tmp_path: Path) -> None:
    config = config_for(project_dir)
    event = _generated_event(config, tmp_path / "volume_db_default.fdp", "click_event")
    assert event.findtext("volume_db") == "0"


def test_event_volume_db_is_independent_between_events(project_dir: Path, tmp_path: Path) -> None:
    content = valid_yaml().replace(
        "      mode: 2d\n", "      mode: 2d\n      volume_db: -4.5\n", 1
    )
    config = config_for(project_dir, content)
    generator.generate_fdp(config, TEMPLATE, tmp_path / "volume_db_independent.fdp")
    root = ET.parse(tmp_path / "volume_db_independent.fdp").getroot()
    events = {
        item.findtext("event/name"): item.findtext("event/volume_db")
        for item in root.findall("eventgroup/simpleevent")
    }
    assert events["click_event"] == "-4.5"
    assert events["tap_event"] == "0"
    assert events["other_event"] == "0"


@pytest.mark.parametrize("bad_value", ["'0'", "true", "false", "null", "[]", "{}", ".nan", ".inf", "-.inf"])
def test_event_volume_db_rejects_non_finite_or_non_numeric_values(
    project_dir: Path, bad_value: str
) -> None:
    content = valid_yaml().replace(
        "      mode: 2d\n", f"      mode: 2d\n      volume_db: {bad_value}\n", 1
    )
    with pytest.raises(generator.ConfigError):
        config_for(project_dir, content)


def test_missing_event_mode_is_rejected(project_dir: Path) -> None:
    content = valid_yaml().replace("      mode: 2d\n", "", 1)
    with pytest.raises(generator.ConfigError, match="missing required property 'mode'"):
        config_for(project_dir, content)


def test_non_string_event_mode_is_rejected(project_dir: Path) -> None:
    content = valid_yaml().replace("      mode: 2d", "      mode: true", 1)
    with pytest.raises(generator.ConfigError, match="expected a non-empty string"):
        config_for(project_dir, content)


def test_single_file_defaults_to_randomnorepeat(project_dir: Path) -> None:
    config = config_for(project_dir)
    assert config["sounds"]["click"]["play_mode"] == "randomnorepeat"


@pytest.mark.parametrize(
    "extension",
    [".wav", ".ogg", ".mp3", ".mp2", ".mid"],
)
def test_supported_audio_extensions_are_accepted(project_dir: Path, extension: str) -> None:
    filename = f"audio/source{extension}"
    content = valid_yaml().replace("audio/click.ogg", filename)
    config = config_for(project_dir, content)
    assert config["sounds"]["click"]["files"][0].name == f"source{extension}"



@pytest.mark.parametrize("extension", [".aif", ".aiff", ".wma", ".asf", ".flac"])
def test_unverified_audio_extensions_are_rejected(project_dir: Path, extension: str) -> None:
    filename = f"audio/source{extension}"
    content = valid_yaml().replace("audio/click.ogg", filename)
    with pytest.raises(generator.ConfigError, match="unsupported audio extension"):
        config_for(project_dir, content)

def test_audio_extensions_are_case_insensitive(project_dir: Path) -> None:
    (project_dir / "audio" / "UPPER.MP3").write_bytes(b"audio")
    content = valid_yaml().replace("audio/click.ogg", "audio/UPPER.MP3")
    config = config_for(project_dir, content)
    assert config["sounds"]["click"]["files"][0].name == "UPPER.MP3"


@pytest.mark.parametrize("mode", ["random", "randomnorepeat", "sequential", "shuffle"])
def test_all_play_modes_are_accepted(project_dir: Path, mode: str) -> None:
    content = valid_yaml().replace("play_mode: sequential", f"play_mode: {mode}")
    assert config_for(project_dir, content)["sounds"]["tap"]["play_mode"] == mode


@pytest.mark.parametrize(
    ("replacement", "message"),
    [
        ("play_mode: sequential", "specify exactly one"),
        ("file: audio/click.ogg\n        files: [audio/tap1.ogg, audio/tap2.ogg]\n        play_mode: sequential", "specify exactly one"),
        ("files: [audio/tap1.ogg]", "at least two"),
        ("files: [audio/tap1.ogg, audio/tap2.ogg]", "play_mode"),
        ("files: [audio/tap1.ogg, audio/tap2.ogg]\n        play_mode: invalid", "unsupported value"),
        ("file: audio/missing.ogg", "does not exist"),
        ("file: audio/click.txt", "unsupported audio extension"),
        ("file: ../outside.ogg", "does not exist"),
    ],
)
def test_sound_definition_validation_errors(project_dir: Path, replacement: str, message: str) -> None:
    content = valid_yaml().replace("file: audio/click.ogg", replacement, 1)
    with pytest.raises(generator.ConfigError, match=re.escape(message)):
        config_for(project_dir, content)


def test_absolute_audio_path_is_rejected(project_dir: Path) -> None:
    absolute = str((project_dir / "audio/click.ogg").resolve()).replace("\\", "/")
    content = valid_yaml().replace("audio/click.ogg", absolute)
    with pytest.raises(generator.ConfigError, match="must be relative"):
        config_for(project_dir, content)


def test_audio_directory_is_rejected(project_dir: Path) -> None:
    content = valid_yaml().replace("audio/click.ogg", "audio/folder.ogg")
    with pytest.raises(generator.ConfigError, match="not a file"):
        config_for(project_dir, content)


def test_nested_sound_names_must_be_globally_unique(project_dir: Path) -> None:
    content = valid_yaml().replace(
        "  world:\n    sounds:\n      other:",
        "  world:\n    sounds:\n      click:\n        file: audio/other.wav\n      other:",
    )
    with pytest.raises(generator.ConfigError, match="globally unique"):
        config_for(project_dir, content)


def test_bank_must_have_sounds(project_dir: Path) -> None:
    content = valid_yaml().replace("  world:\n    sounds:\n      other:\n        file: audio/other.wav\n", "  world:\n    sounds: {}\n")
    with pytest.raises(generator.ConfigError, match="at least one Sound Definition"):
        config_for(project_dir, content)


def test_unknown_bank_field_rejected(project_dir: Path) -> None:
    content = valid_yaml().replace("  interface:\n    sounds:", "  interface:\n    mystery: true\n    sounds:")
    with pytest.raises(generator.ConfigError, match="unsupported key"):
        config_for(project_dir, content)


def test_unknown_sound_field_rejected(project_dir: Path) -> None:
    content = valid_yaml().replace("      click:\n        file:", "      click:\n        volume: 0.5\n        file:")
    with pytest.raises(generator.ConfigError, match="unsupported key"):
        config_for(project_dir, content)


def test_old_top_level_sounds_field_rejected(project_dir: Path) -> None:
    content = valid_yaml().replace("banks:\n", "sounds: {}\nbanks:\n")
    with pytest.raises(generator.ConfigError, match="unsupported key"):
        config_for(project_dir, content)


@pytest.mark.parametrize(
    ("change", "message"),
    [
        (lambda s: s.replace("project: test_project\n", ""), "missing required key"),
        (lambda s: s.replace("bank: interface", "bank: missing", 1), "undefined bank"),
        (lambda s: s.replace("sound: click", "sound: missing", 1), "undefined sound"),
        (lambda s: s.replace("bank: interface\n      sound: click", "bank: world\n      sound: click", 1), "belongs to bank"),
        (lambda s: s.replace("      sound: other\n      mode: 3d\n", "      sound: other\n      mode: 3d\n      extra: true\n", 1), "unsupported key"),
    ],
)
def test_event_and_root_validation(project_dir: Path, change, message: str) -> None:
    with pytest.raises(generator.ConfigError, match=re.escape(message)):
        config_for(project_dir, change(valid_yaml()))


@pytest.mark.parametrize(
    ("lua_name", "fmod_category"),
    [
        ("amb", "set_ambience/ambience"),
        ("cloud", "set_ambience/cloud"),
        ("music", "set_music/soundtrack"),
        ("voice", "set_sfx/voice"),
        ("movement", "set_sfx/movement"),
        ("creature", "set_sfx/creature"),
        ("player", "set_sfx/player"),
        ("HUD", "set_sfx/HUD"),
        ("sfx", "set_sfx/sfx"),
        ("slurp", "set_sfx/everything_else_muted"),
        ("twister", "set_sfx/twister_attack"),
        ("mute", "set_sfx/everything_else_muted"),
        ("shadow", "set_sfx/shadow"),
    ],
)
def test_event_category_names_map_to_fmod_categories(
    project_dir: Path, tmp_path: Path, lua_name: str, fmod_category: str
) -> None:
    content = valid_yaml().replace(
        "      sound: click\n", f"      sound: click\n      category: {lua_name}\n", 1
    )
    config = config_for(project_dir, content)
    event = next(
        event for events in config["event_groups"].values() for event in events
        if event["name"] == "click_event"
    )
    assert event["category"] == lua_name

    output = tmp_path / "category.fdp"
    generator.generate_fdp(config, TEMPLATE, output)
    root = ET.parse(output).getroot()
    generated_event = next(
        item for item in root.findall("eventgroup/simpleevent")
        if item.findtext("event/name") == "click_event"
    )
    assert generated_event.findtext("event/category") == fmod_category


def test_event_category_defaults_to_player(project_dir: Path, tmp_path: Path) -> None:
    config = config_for(project_dir)
    output = tmp_path / "default_category.fdp"
    generator.generate_fdp(config, TEMPLATE, output)
    root = ET.parse(output).getroot()
    click_event = next(
        item for item in root.findall("eventgroup/simpleevent")
        if item.findtext("event/name") == "click_event"
    )
    assert click_event.findtext("event/category") == "set_sfx/player"


def test_undefined_event_category_is_rejected(project_dir: Path) -> None:
    content = valid_yaml().replace(
        "      sound: click\n", "      sound: click\n      category: ambience\n", 1
    )
    with pytest.raises(generator.ConfigError, match="unsupported category 'ambience'"):
        config_for(project_dir, content)


def test_unused_sound_is_rejected(project_dir: Path) -> None:
    content = valid_yaml().replace(
        "event_groups:\n",
        "      unused:\n        file: audio/other.wav\nevent_groups:\n",
    )
    with pytest.raises(generator.ConfigError, match="not used by any event"):
        config_for(project_dir, content)


def test_duplicate_yaml_keys_rejected(project_dir: Path) -> None:
    content = valid_yaml().replace("project: test_project", "project: first\nproject: second")
    with pytest.raises(generator.ConfigError, match="duplicate key"):
        config_for(project_dir, content)


def test_malformed_yaml_rejected(project_dir: Path) -> None:
    with pytest.raises(generator.ConfigError, match="invalid YAML"):
        config_for(project_dir, "project: [unterminated")


def test_non_mapping_yaml_rejected(project_dir: Path) -> None:
    with pytest.raises(generator.ConfigError, match="expected a mapping"):
        config_for(project_dir, "- just\n- a\n- list\n")


def test_duplicate_sound_in_same_bank_not_possible_as_yaml_key(project_dir: Path) -> None:
    content = valid_yaml().replace("      click:\n        file:", "      click:\n        file:")
    # Duplicate mapping keys are rejected before semantic validation.
    content = content.replace("      click:\n        file: audio/click.ogg", "      click:\n        file: audio/click.ogg\n      click:\n        file: audio/other.wav")
    with pytest.raises(generator.ConfigError, match="duplicate key"):
        config_for(project_dir, content)


def test_build_directory_must_be_relative(project_dir: Path) -> None:
    content = valid_yaml().replace("build_directory: build", "build_directory: /tmp/build")
    with pytest.raises(generator.ConfigError, match="must be relative"):
        config_for(project_dir, content)


def test_current_directory_build_directory_becomes_empty(project_dir: Path) -> None:
    content = valid_yaml().replace("build_directory: build", "build_directory: .")
    assert config_for(project_dir, content)["build_directory"] == ""


def test_project_name_windows_invalid_characters_rejected(project_dir: Path) -> None:
    content = valid_yaml().replace("project: test_project", "project: 'bad:name'")
    with pytest.raises(generator.ConfigError, match="invalid in a Windows filename"):
        config_for(project_dir, content)


def test_name_path_separators_rejected(project_dir: Path) -> None:
    content = valid_yaml().replace("  interface:\n    sounds:", "  'bad/name':\n    sounds:")
    with pytest.raises(generator.ConfigError, match="cannot contain"):
        config_for(project_dir, content)


def test_generated_xml_contains_expected_project_structure(project_dir: Path, tmp_path: Path) -> None:
    config = config_for(project_dir)
    output = tmp_path / "generated.fdp"
    generator.generate_fdp(config, TEMPLATE, output)
    root = ET.parse(output).getroot()

    assert root.findtext("name") == "test_project"
    assert root.findtext("_PC_builddirectory") == "build"
    assert root.findtext("_PC_audiosourcedirectory") == ""
    sounddefs = root.findall("sounddeffolder/sounddeffolder/sounddef")
    assert {node.findtext("name") for node in sounddefs} == {
        "/__simpleevent_sounddef__/click",
        "/__simpleevent_sounddef__/tap",
        "/__simpleevent_sounddef__/other",
    }
    assert len(root.findall("soundbank")) == 2
    assert {bank.findtext("name") for bank in root.findall("soundbank")} == {"interface", "world"}
    assert {group.findtext("name") for group in root.findall("eventgroup")} == {"ui", "ambience"}
    events = root.findall("eventgroup/simpleevent")
    assert len(events) == 3
    event_names = {item.findtext("event/name") for item in events}
    assert event_names == {"click_event", "tap_event", "other_event"}
    click_event = next(item for item in events if item.findtext("event/name") == "click_event")
    assert click_event.findtext("bankname") == "interface"
    assert click_event.findtext("event/layer/sound/name") == "/__simpleevent_sounddef__/click"


def test_all_output_guids_are_valid_and_unique(project_dir: Path, tmp_path: Path) -> None:
    config = config_for(project_dir)
    output = tmp_path / "generated.fdp"
    generator.generate_fdp(config, TEMPLATE, output)
    root = ET.parse(output).getroot()
    values = [node.text for node in root.iter("guid")]
    assert values
    assert all(value and GUID_RE.fullmatch(value) for value in values)
    assert len(values) == len(set(values))


def test_successive_generations_refresh_every_guid(project_dir: Path, tmp_path: Path) -> None:
    config = config_for(project_dir)
    first = tmp_path / "first.fdp"
    second = tmp_path / "second.fdp"
    generator.generate_fdp(config, TEMPLATE, first)
    generator.generate_fdp(config, TEMPLATE, second)
    ids1 = {node.text for node in ET.parse(first).getroot().iter("guid")}
    ids2 = {node.text for node in ET.parse(second).getroot().iter("guid")}
    assert ids1.isdisjoint(ids2)


def test_template_guids_are_not_copied_to_generated_project(project_dir: Path, tmp_path: Path) -> None:
    config = config_for(project_dir)
    output = tmp_path / "generated.fdp"
    generator.generate_fdp(config, TEMPLATE, output)
    template_ids = {node.text for node in ET.parse(TEMPLATE).getroot().iter("guid")}
    generated_ids = {node.text for node in ET.parse(output).getroot().iter("guid")}
    assert template_ids.isdisjoint(generated_ids)


def test_atomic_write_failure_cleans_temporary_file(project_dir: Path, tmp_path: Path, monkeypatch) -> None:
    config = config_for(project_dir)
    output = tmp_path / "generated.fdp"

    def fail_replace(source, destination):
        raise OSError("simulated replacement failure")

    monkeypatch.setattr(generator.os, "replace", fail_replace)
    with pytest.raises(OSError, match="simulated replacement failure"):
        generator.generate_fdp(config, TEMPLATE, output)
    assert not output.exists()
    assert list(tmp_path.glob("generated.*.tmp")) == []


def test_missing_template_fails_without_output(project_dir: Path, tmp_path: Path) -> None:
    config = config_for(project_dir)
    output = tmp_path / "out.fdp"
    with pytest.raises(RuntimeError, match="cannot load FMOD template"):
        generator.generate_fdp(config, tmp_path / "missing.fdp", output)
    assert not output.exists()


def test_generation_failure_preserves_existing_output(project_dir: Path, tmp_path: Path) -> None:
    config = config_for(project_dir)
    output = tmp_path / "out.fdp"
    output.write_bytes(b"previous output")
    with pytest.raises(RuntimeError):
        generator.generate_fdp(config, tmp_path / "missing.fdp", output)
    assert output.read_bytes() == b"previous output"


def test_cli_generates_fdp(project_dir: Path) -> None:
    yaml_path = write_yaml(project_dir, valid_yaml())
    result = subprocess.run(
        [sys.executable, str(PROJECT_ROOT / "generate_fdp.py"), str(yaml_path)],
        capture_output=True,
        text=True,
        check=False,
    )
    assert result.returncode == 0, result.stderr
    assert (project_dir / "test_project.fdp").is_file()
    assert "Generated:" in result.stdout


def test_cli_returns_validation_exit_code(project_dir: Path) -> None:
    yaml_path = write_yaml(project_dir, valid_yaml().replace("play_mode: sequential", "play_mode: wrong"))
    result = subprocess.run(
        [sys.executable, str(PROJECT_ROOT / "generate_fdp.py"), str(yaml_path)],
        capture_output=True,
        text=True,
        check=False,
    )
    assert result.returncode == 2
    assert "unsupported value" in result.stderr
    assert not (project_dir / "test_project.fdp").exists()


def test_cli_missing_mode_does_not_create_output(project_dir: Path) -> None:
    yaml_path = write_yaml(project_dir, valid_yaml().replace("      mode: 2d\n", "", 1))
    result = subprocess.run(
        [sys.executable, str(PROJECT_ROOT / "generate_fdp.py"), str(yaml_path)],
        capture_output=True,
        text=True,
        check=False,
    )
    assert result.returncode == 2
    assert "missing required property 'mode'" in result.stderr
    assert not (project_dir / "test_project.fdp").exists()


def test_cli_returns_missing_file_exit_code(project_dir: Path) -> None:
    missing = project_dir / "missing.yaml"
    result = subprocess.run(
        [sys.executable, str(PROJECT_ROOT / "generate_fdp.py"), str(missing)],
        capture_output=True,
        text=True,
        check=False,
    )
    assert result.returncode == 2
    assert "does not exist" in result.stderr


def test_template_is_valid_xml() -> None:
    ET.parse(TEMPLATE)


def test_loader_uses_safe_yaml_semantics() -> None:
    assert issubclass(generator.UniqueKeyLoader, yaml.SafeLoader)


def _generated_event(config: dict, output: Path, event_name: str) -> ET.Element:
    generator.generate_fdp(config, TEMPLATE, output)
    root = ET.parse(output).getroot()
    return next(
        item.find("event")
        for item in root.findall("eventgroup/simpleevent")
        if item.findtext("event/name") == event_name
    )


def test_parameterized_defaults_to_false(project_dir: Path) -> None:
    config = config_for(project_dir)
    assert all(
        event["parameterized"] is False
        for events in config["event_groups"].values()
        for event in events
    )


def test_parameterized_false_preserves_simple_event_structure(project_dir: Path, tmp_path: Path) -> None:
    config = config_for(project_dir)
    event = _generated_event(config, tmp_path / "simple.fdp", "click_event")
    assert event.findtext("parameter_nextid") == "0"
    assert event.findall("parameter") == []
    assert event.findall("layer/envelope") == []
    assert event.findtext("layer/envelope_nextid") == "0"


def test_parameterized_2d_adds_pan_and_pitch_parameters_and_envelopes(project_dir: Path, tmp_path: Path) -> None:
    content = valid_yaml().replace(
        "      mode: 2d\n", "      mode: 2d\n      parameterized: true\n", 1
    )
    config = config_for(project_dir, content)
    event = _generated_event(config, tmp_path / "pan_pitch.fdp", "click_event")

    assert event.findtext("parameter_nextid") == "2"
    parameters = {p.findtext("name"): p for p in event.findall("parameter")}
    assert set(parameters) == {"pan", "pitch"}
    assert parameters["pan"].findtext("primary") == "1"
    assert parameters["pan"].findtext("rangemin") == "-1"
    assert parameters["pan"].findtext("rangemax") == "1"
    assert parameters["pan"].findtext("rangespacing") == "0.1"
    assert parameters["pitch"].findtext("primary") == "0"
    assert parameters["pitch"].findtext("rangeunits") == "semitones"
    assert parameters["pitch"].findtext("rangemin") == "-12"
    assert parameters["pitch"].findtext("rangemax") == "12"
    assert parameters["pitch"].findtext("rangespacing") == "1"
    assert event.findtext("pitch_units") == "Semitones"
    assert all(GUID_RE.fullmatch(p.findtext("guid")) for p in parameters.values())

    assert event.findtext("layer/envelope_nextid") == "2"
    envelopes = {e.findtext("dsp_name"): e for e in event.findall("layer/envelope")}
    assert set(envelopes) == {"Pan", "Pitch"}

    pan = envelopes["Pan"]
    assert pan.findtext("name") == "env000"
    assert pan.findtext("dsp_paramindex") == "0"
    assert pan.findtext("parametername") == "pan"
    assert pan.findtext("controlparameter") == "pan"
    assert [point.text for point in pan.findall("point")] == [
        "0,1,0,1", "0.5,0.5,0,1", "1,0,0,1"
    ]

    pitch = envelopes["Pitch"]
    assert pitch.findtext("name") == "env001"
    assert pitch.findtext("dsp_paramindex") == "0"
    assert pitch.findtext("parametername") == "pitch"
    assert pitch.findtext("controlparameter") == "pitch"
    points = [tuple(map(float, p.text.split(","))) for p in pitch.findall("point")]
    assert points == [(0, 0, 0, 1), (1, 1, 0, 1)]
    assert pitch.findtext("visible") == "1"


def test_parameterized_3d_adds_pitch_but_no_manual_pan(project_dir: Path, tmp_path: Path) -> None:
    content = valid_yaml().replace(
        "      mode: 3d\n", "      mode: 3d\n      parameterized: true\n", 1
    )
    config = config_for(project_dir, content)
    event = _generated_event(config, tmp_path / "parameterized_3d.fdp", "tap_event")
    assert event.findtext("mode") == "x_3d"
    assert event.findtext("parameter_nextid") == "1"
    parameters = event.findall("parameter")
    assert len(parameters) == 1
    assert parameters[0].findtext("name") == "pitch"
    assert parameters[0].findtext("rangeunits") == "semitones"
    assert parameters[0].findtext("rangemin") == "-12"
    assert parameters[0].findtext("rangemax") == "12"
    assert parameters[0].findtext("rangespacing") == "1"
    assert event.findtext("pitch_units") == "Semitones"
    assert [e.findtext("dsp_name") for e in event.findall("layer/envelope")] == [
        "Pitch"
    ]
    assert event.findtext("layer/envelope_nextid") == "1"


def test_parameterized_false_is_explicitly_supported(project_dir: Path) -> None:
    content = valid_yaml().replace(
        "      mode: 2d\n", "      mode: 2d\n      parameterized: false\n", 1
    )
    config = config_for(project_dir, content)
    assert config["event_groups"]["ui"][0]["parameterized"] is False


@pytest.mark.parametrize("bad_value", ["'true'", "'false'", "'yes'", "1", "0", "null", "[]", "{}"])
def test_parameterized_rejects_non_boolean_yaml_values(project_dir: Path, bad_value: str) -> None:
    content = valid_yaml().replace(
        "      mode: 2d\n", f"      mode: 2d\n      parameterized: {bad_value}\n", 1
    )
    with pytest.raises(generator.ConfigError, match="expected a boolean"):
        config_for(project_dir, content)


def test_parameterized_rejects_unknown_event_fields(project_dir: Path) -> None:
    content = valid_yaml().replace(
        "      mode: 2d\n", "      mode: 2d\n      parameterized_extra: true\n", 1
    )
    with pytest.raises(generator.ConfigError, match="unsupported key"):
        config_for(project_dir, content)


def test_parameter_guid_is_unique_across_generated_events(project_dir: Path, tmp_path: Path) -> None:
    content = valid_yaml().replace(
        "      mode: 2d\n", "      mode: 2d\n      parameterized: true\n", 1
    ).replace(
        "      mode: 3d\n", "      mode: 2d\n      parameterized: true\n", 1
    )
    config = config_for(project_dir, content)
    output = tmp_path / "guid_test.fdp"
    generator.generate_fdp(config, TEMPLATE, output)
    root = ET.parse(output).getroot()
    parameter_guids = [node.text for node in root.findall(".//parameter/guid")]
    assert len(parameter_guids) == 4
    assert len(parameter_guids) == len(set(parameter_guids))


def test_cli_rejects_non_boolean_parameterized(project_dir: Path) -> None:
    content = valid_yaml().replace(
        "      mode: 2d\n", "      mode: 2d\n      parameterized: 'true'\n", 1
    )
    yaml_path = write_yaml(project_dir, content)
    result = subprocess.run(
        [sys.executable, str(PROJECT_ROOT / "generate_fdp.py"), str(yaml_path)],
        capture_output=True,
        text=True,
        check=False,
    )
    assert result.returncode == 2
    assert "expected a boolean" in result.stderr
    assert not (project_dir / "test_project.fdp").exists()


def test_event_group_defaults_are_inherited(project_dir: Path, tmp_path: Path) -> None:
    content = valid_yaml().replace(
        "  ui:\n",
        "  ui:\n    bank: interface\n    mode: 2d\n    category: HUD\n    parameterized: true\n",
        1,
    ).replace(
        "      bank: interface\n", "", 2
    ).replace(
        "      mode: 2d\n", "", 1
    ).replace(
        "      mode: 3d\n", "", 1
    )
    config = config_for(project_dir, content)
    ui_events = config["event_groups"]["ui"]
    assert [(e["bank"], e["mode"], e["category"], e["parameterized"]) for e in ui_events] == [
        ("interface", "2d", "HUD", True),
        ("interface", "2d", "HUD", True),
    ]

    output = tmp_path / "group_defaults.fdp"
    generator.generate_fdp(config, TEMPLATE, output)
    root = ET.parse(output).getroot()
    click = next(
        item.find("event") for item in root.findall("eventgroup/simpleevent")
        if item.findtext("event/name") == "click_event"
    )
    assert click.findtext("mode") == "x_2d"
    assert click.findtext("category") == "set_sfx/HUD"
    assert click.findtext("parameter_nextid") == "2"


def test_event_properties_override_group_defaults(project_dir: Path) -> None:
    content = valid_yaml().replace(
        "  ui:\n",
        "  ui:\n    bank: interface\n    mode: 2d\n    category: HUD\n    parameterized: true\n",
        1,
    ).replace(
        "    click_event:\n      bank: interface\n      sound: click\n      mode: 2d\n",
        "    click_event:\n      bank: world\n      sound: other\n      mode: 3d\n      category: shadow\n      parameterized: false\n",
        1,
    ).replace(
        "    tap_event:\n      bank: interface\n      sound: tap\n      mode: 3d\n",
        "    tap_event:\n      sound: click\n",
        1,
    ).replace(
        "  ambience:\n    other_event:",
        "  ambience:\n    tap_copy:\n      bank: interface\n      sound: tap\n      mode: 3d\n    other_event:",
        1,
    )
    config = config_for(project_dir, content)
    click, tap = config["event_groups"]["ui"]
    assert (click["bank"], click["mode"], click["category"], click["parameterized"]) == (
        "world", "3d", "shadow", False
    )
    assert (tap["bank"], tap["mode"], tap["category"], tap["parameterized"]) == (
        "interface", "2d", "HUD", True
    )


def test_bank_and_mode_can_be_defined_only_on_events(project_dir: Path) -> None:
    config = config_for(project_dir)
    assert config["event_groups"]["ui"][0]["bank"] == "interface"
    assert config["event_groups"]["ui"][0]["mode"] == "2d"


def test_missing_bank_on_group_and_event_is_rejected(project_dir: Path) -> None:
    content = valid_yaml().replace("      bank: interface\n", "", 2)
    with pytest.raises(generator.ConfigError, match="missing required property 'bank'"):
        config_for(project_dir, content)


def test_missing_mode_on_group_and_event_is_rejected(project_dir: Path) -> None:
    content = valid_yaml().replace("      mode: 2d\n", "", 1).replace("      mode: 3d\n", "", 1)
    with pytest.raises(generator.ConfigError, match="missing required property 'mode'"):
        config_for(project_dir, content)


@pytest.mark.parametrize(
    ("group_property", "value", "message"),
    [
        ("bank", "missing", "undefined bank"),
        ("mode", "2D", "unsupported value"),
        ("category", "ambience", "unsupported category"),
        ("parameterized", "'true'", "expected a boolean"),
    ],
)
def test_invalid_event_group_properties_are_rejected(
    project_dir: Path, group_property: str, value: str, message: str
) -> None:
    content = valid_yaml().replace(
        "  ui:\n", f"  ui:\n    {group_property}: {value}\n", 1
    )
    with pytest.raises(generator.ConfigError, match=re.escape(message)):
        config_for(project_dir, content)


def test_event_group_must_contain_at_least_one_event(project_dir: Path) -> None:
    content = valid_yaml().replace(
        "  ui:\n    click_event:\n      bank: interface\n      sound: click\n      mode: 2d\n    tap_event:\n      bank: interface\n      sound: tap\n      mode: 3d\n",
        "  ui:\n    bank: interface\n    mode: 2d\n",
        1,
    )
    with pytest.raises(generator.ConfigError, match="declare at least one event"):
        config_for(project_dir, content)


@pytest.mark.parametrize(("yaml_value", "expected"), [("-4", "-4"), ("2.5", "2.5"), ("0", "0")])
def test_event_pitch_baseline_is_written_in_semitones(
    project_dir: Path, tmp_path: Path, yaml_value: str, expected: str
) -> None:
    content = valid_yaml().replace(
        "      mode: 2d\n", f"      mode: 2d\n      pitch: {yaml_value}\n", 1
    )
    config = config_for(project_dir, content)
    event = _generated_event(config, tmp_path / "pitch_baseline.fdp", "click_event")
    assert event.findtext("pitch") == expected
    assert event.findtext("pitch_units") == "Semitones"
    assert event.findall("parameter") == []


def test_event_pitch_baseline_defaults_to_zero(project_dir: Path, tmp_path: Path) -> None:
    config = config_for(project_dir)
    event = _generated_event(config, tmp_path / "pitch_default.fdp", "click_event")
    assert event.findtext("pitch") == "0"
    assert event.findtext("pitch_units") == "Semitones"


@pytest.mark.parametrize("bad_value", ["'1'", "true", "false", "null", "[]", "{}", ".nan", ".inf", "-.inf"])
def test_event_pitch_rejects_non_numeric_or_non_finite_values(project_dir: Path, bad_value: str) -> None:
    content = valid_yaml().replace(
        "      mode: 2d\n", f"      mode: 2d\n      pitch: {bad_value}\n", 1
    )
    with pytest.raises(generator.ConfigError):
        config_for(project_dir, content)


def test_volume_db_parameterized_adds_independent_parameter_and_envelope(
    project_dir: Path, tmp_path: Path
) -> None:
    content = valid_yaml().replace(
        "      mode: 2d\n", "      mode: 2d\n      volume_db: -10\n      volume_db_parameterized: true\n", 1
    )
    config = config_for(project_dir, content)
    event = _generated_event(config, tmp_path / "volume_parameter.fdp", "click_event")
    assert event.findtext("volume_db") == "-10"
    assert event.findtext("parameter_nextid") == "1"
    parameter = event.find("parameter")
    assert parameter is not None
    assert parameter.findtext("name") == "volume_db"
    assert parameter.findtext("rangemin") == "0"
    assert parameter.findtext("rangemax") == "1"
    assert parameter.findtext("rangespacing") == "0.01"
    assert parameter.findtext("primary") == "1"
    assert event.findtext("layer/envelope_nextid") == "1"
    envelope = event.find("layer/envelope")
    assert envelope is not None
    assert envelope.findtext("dsp_name") == "Volume"
    assert envelope.findtext("dsp_paramindex") == "0"
    assert envelope.findtext("parametername") == "volume_db"
    assert envelope.findtext("controlparameter") == "volume_db"
    assert [tuple(map(float, point.text.split(","))) for point in envelope.findall("point")] == [
        (0, 0, 0, 1), (1, 1, 0, 1)
    ]


def test_volume_db_parameterized_is_independent_of_parameterized(
    project_dir: Path, tmp_path: Path
) -> None:
    content = valid_yaml().replace(
        "      mode: 2d\n", "      mode: 2d\n      volume_db_parameterized: true\n", 1
    )
    config = config_for(project_dir, content)
    event = _generated_event(config, tmp_path / "volume_only.fdp", "click_event")
    assert [p.findtext("name") for p in event.findall("parameter")] == ["volume_db"]
    assert [e.findtext("dsp_name") for e in event.findall("layer/envelope")] == ["Volume"]


def test_volume_db_parameterized_can_be_inherited_and_overridden(
    project_dir: Path, tmp_path: Path
) -> None:
    content = valid_yaml().replace(
        "  ui:\n", "  ui:\n    volume_db_parameterized: true\n", 1
    ).replace(
        "      mode: 3d\n", "      mode: 3d\n      volume_db_parameterized: false\n", 1
    )
    config = config_for(project_dir, content)
    assert [e["volume_db_parameterized"] for e in config["event_groups"]["ui"]] == [True, False]
    generator.generate_fdp(config, TEMPLATE, tmp_path / "volume_inheritance.fdp")
    root = ET.parse(tmp_path / "volume_inheritance.fdp").getroot()
    events = {
        item.findtext("event/name"): item.find("event")
        for item in root.findall("eventgroup/simpleevent")
    }
    assert [p.findtext("name") for p in events["click_event"].findall("parameter")] == ["volume_db"]
    assert events["tap_event"].findall("parameter") == []


def test_event_volume_db_parameterized_overrides_group_false(project_dir: Path) -> None:
    content = valid_yaml().replace(
        "  ui:\n", "  ui:\n    volume_db_parameterized: false\n", 1
    ).replace(
        "      mode: 2d\n", "      mode: 2d\n      volume_db_parameterized: true\n", 1
    )
    config = config_for(project_dir, content)
    assert config["event_groups"]["ui"][0]["volume_db_parameterized"] is True


def test_volume_db_parameterized_rejects_non_boolean_values(project_dir: Path) -> None:
    content = valid_yaml().replace(
        "      mode: 2d\n", "      mode: 2d\n      volume_db_parameterized: 'true'\n", 1
    )
    with pytest.raises(generator.ConfigError, match="expected a boolean"):
        config_for(project_dir, content)


def test_group_volume_db_parameterized_rejects_non_boolean_values(project_dir: Path) -> None:
    content = valid_yaml().replace(
        "  ui:\n", "  ui:\n    volume_db_parameterized: 1\n", 1
    )
    with pytest.raises(generator.ConfigError, match="expected a boolean"):
        config_for(project_dir, content)


def test_pitch_baseline_and_parameterized_pitch_are_combined_in_event(
    project_dir: Path, tmp_path: Path
) -> None:
    content = valid_yaml().replace(
        "      mode: 2d\n", "      mode: 2d\n      pitch: 3\n      parameterized: true\n", 1
    )
    config = config_for(project_dir, content)
    event = _generated_event(config, tmp_path / "pitch_offset.fdp", "click_event")
    assert event.findtext("pitch") == "3"
    assert event.findtext("pitch_units") == "Semitones"
    assert {p.findtext("name") for p in event.findall("parameter")} == {"pan", "pitch"}
    assert "Pitch" in {e.findtext("dsp_name") for e in event.findall("layer/envelope")}


def test_volume_and_pitch_parameters_coexist_with_existing_parameters(
    project_dir: Path, tmp_path: Path
) -> None:
    content = valid_yaml().replace(
        "      mode: 2d\n", "      mode: 2d\n      volume_db: -10\n      volume_db_parameterized: true\n      pitch: 2\n      parameterized: true\n", 1
    )
    config = config_for(project_dir, content)
    event = _generated_event(config, tmp_path / "all_parameters.fdp", "click_event")
    parameters = {p.findtext("name"): p for p in event.findall("parameter")}
    assert set(parameters) == {"pan", "pitch", "volume_db"}
    assert sum(p.findtext("primary") == "1" for p in parameters.values()) == 1
    assert event.findtext("parameter_nextid") == "3"
    assert event.findtext("layer/envelope_nextid") == "3"
    assert {e.findtext("dsp_name") for e in event.findall("layer/envelope")} == {
        "Pan", "Pitch", "Volume"
    }
    assert event.findtext("volume_db") == "-10"
    assert event.findtext("pitch") == "2"


def test_pitch_and_volume_db_are_not_group_properties(project_dir: Path) -> None:
    for prop in ("pitch", "volume_db"):
        content = valid_yaml().replace("  ui:\n", f"  ui:\n    {prop}: 1\n", 1)
        with pytest.raises(generator.ConfigError):
            config_for(project_dir, content)


def test_volume_db_parameterized_also_works_for_3d_events(
    project_dir: Path, tmp_path: Path
) -> None:
    content = valid_yaml().replace(
        "      mode: 3d\n", "      mode: 3d\n      volume_db_parameterized: true\n", 1
    )
    config = config_for(project_dir, content)
    event = _generated_event(config, tmp_path / "volume_3d.fdp", "tap_event")
    assert event.findtext("mode") == "x_3d"
    assert [p.findtext("name") for p in event.findall("parameter")] == ["volume_db"]
    assert [e.findtext("dsp_name") for e in event.findall("layer/envelope")] == ["Volume"]


def test_volume_db_parameterized_defaults_to_false(project_dir: Path) -> None:
    config = config_for(project_dir)
    assert all(
        event["volume_db_parameterized"] is False
        for events in config["event_groups"].values()
        for event in events
    )
