"""YAML schema, control map loading, validation and export formatting."""
from __future__ import annotations

from pathlib import Path
from typing import Any

import yaml

from .keys import format_key, format_modifiers, parse_key, parse_modifiers

SCHEMA_VERSION = 1


class BindingConfigError(ValueError):
    pass


def load_control_map() -> dict[str, Any]:
    path = Path(__file__).with_name("control_map.yaml")
    try:
        data = yaml.safe_load(path.read_text(encoding="utf-8"))
    except (OSError, yaml.YAMLError) as exc:
        raise RuntimeError(f"could not load bundled control map: {exc}") from exc
    if not isinstance(data, dict) or data.get("version") != 1:
        raise RuntimeError("bundled control map has an unsupported format")
    controls = data.get("controls")
    layouts = data.get("layouts")
    if not isinstance(controls, list) or not isinstance(layouts, dict):
        raise RuntimeError("bundled control map is incomplete")
    names = [item.get("name") for item in controls if isinstance(item, dict)]
    if len(names) != 60 or len(set(names)) != 60:
        raise RuntimeError("bundled control map must define 60 unique controls")
    expected = set(names)
    for count, layout in layouts.items():
        records = layout.get("records") if isinstance(layout, dict) else None
        if not isinstance(records, dict) or set(records) != expected:
            raise RuntimeError(f"control map layout {count} does not cover all controls")
        values = list(records.values())
        if len(values) != len(set(values)):
            raise RuntimeError(f"control map layout {count} contains duplicate record indexes")
    return data


def control_names(control_map: dict[str, Any]) -> list[str]:
    return [item["name"] for item in control_map["controls"]]


def control_labels(control_map: dict[str, Any]) -> dict[str, str]:
    return {item["name"]: item["label"] for item in control_map["controls"]}


def _parse_one(spec: Any, where: str) -> tuple[int, int]:
    if isinstance(spec, (str, int)) and not isinstance(spec, bool):
        return parse_key(spec, where), 0
    if isinstance(spec, dict):
        unknown = set(spec) - {"key", "modifiers", "modifier_mask"}
        if unknown:
            raise BindingConfigError(f"{where}: unknown fields: {', '.join(sorted(unknown))}")
        if "key" not in spec:
            raise BindingConfigError(f"{where}: binding object requires a 'key' field")
        if "modifiers" in spec and "modifier_mask" in spec:
            raise BindingConfigError(f"{where}: use either 'modifiers' or 'modifier_mask', not both")
        key_code = parse_key(spec["key"], f"{where}.key")
        if "modifier_mask" in spec:
            mask = parse_modifiers(spec["modifier_mask"], f"{where}.modifier_mask")
        else:
            mask = parse_modifiers(spec.get("modifiers"), f"{where}.modifiers")
        return key_code, mask
    raise BindingConfigError(
        f"{where}: expected a key name, numeric key code, binding object, or null"
    )


def _parse_control_value(value: Any, where: str) -> list[tuple[int, int]]:
    if value is None:
        return []
    if isinstance(value, list):
        raise BindingConfigError(
            f"{where}: multiple key bindings per control are not currently supported; "
            "game behavior has not been verified"
        )
    return [_parse_one(value, where)]


def validate_binding_document(document: Any, control_map: dict[str, Any]) -> dict[str, list[tuple[int, int]]]:
    if not isinstance(document, dict):
        raise BindingConfigError("YAML document must be a mapping")
    unknown_top = set(document) - {"version", "bindings"}
    if unknown_top:
        raise BindingConfigError(f"unknown top-level fields: {', '.join(sorted(unknown_top))}")
    if document.get("version") != SCHEMA_VERSION or isinstance(document.get("version"), bool):
        raise BindingConfigError(f"'version' must be {SCHEMA_VERSION}")
    bindings = document.get("bindings")
    if not isinstance(bindings, dict):
        raise BindingConfigError("'bindings' must be a mapping of all supported control names")

    expected = set(control_names(control_map))
    actual = set(bindings)
    missing = sorted(expected - actual)
    unknown = sorted(actual - expected)
    problems = []
    if missing:
        problems.append("missing controls: " + ", ".join(missing))
    if unknown:
        problems.append("unknown controls: " + ", ".join(str(x) for x in unknown))
    if problems:
        raise BindingConfigError("; ".join(problems))

    parsed: dict[str, list[tuple[int, int]]] = {}
    errors: list[str] = []
    for name in control_names(control_map):
        try:
            parsed[name] = _parse_control_value(bindings[name], f"bindings.{name}")
        except BindingConfigError as exc:
            errors.append(str(exc))
        except ValueError as exc:
            errors.append(str(exc))
    if errors:
        raise BindingConfigError("\n".join(errors))
    return parsed


def load_and_validate_yaml(path: str | Path, control_map: dict[str, Any]) -> dict[str, list[tuple[int, int]]]:
    try:
        document = yaml.safe_load(Path(path).read_text(encoding="utf-8"))
    except OSError as exc:
        raise BindingConfigError(f"could not read YAML file: {exc}") from exc
    except yaml.YAMLError as exc:
        raise BindingConfigError(f"invalid YAML syntax: {exc}") from exc
    return validate_binding_document(document, control_map)


def _format_one(key_code: int, modifier_mask: int) -> Any:
    key = format_key(key_code)
    if modifier_mask == 0:
        return key
    names, raw_mask = format_modifiers(modifier_mask)
    if raw_mask is not None:
        return {"key": key, "modifier_mask": raw_mask}
    return {"key": key, "modifiers": names}


def make_yaml_document(
    records: list[list[tuple[int, int]]],
    control_map: dict[str, Any],
    layout: dict[str, int],
) -> dict[str, Any]:
    bindings: dict[str, Any] = {}
    for item in control_map["controls"]:
        name = item["name"]
        record_index = layout[name]
        current = records[record_index]
        if len(current) > 1:
            raise BindingConfigError(
                f"cannot export {name}: its profile record contains {len(current)} bindings; "
                "multiple bindings per control have not been verified in-game"
            )
        if not current:
            value = None
        else:
            key, mask = current[0]
            value = _format_one(key, mask)
        bindings[name] = value
    return {"version": SCHEMA_VERSION, "bindings": bindings}


def dump_yaml_document(document: dict[str, Any]) -> str:
    return yaml.safe_dump(
        document,
        sort_keys=False,
        allow_unicode=True,
        default_flow_style=False,
        width=100,
    )
