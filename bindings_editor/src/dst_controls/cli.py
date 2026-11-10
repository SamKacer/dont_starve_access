from __future__ import annotations

import argparse
import os
import shutil
import sys
import tempfile
from pathlib import Path
from typing import Any

from .bindings import (
    BindingConfigError,
    dump_yaml_document,
    load_and_validate_yaml,
    load_control_map,
    make_yaml_document,
)
from .controls import ControlsFormatError, parse_controls_blob
from .profile import (
    ProfileFormatError,
    decode_controls_data,
    read_profile,
    set_controls_data,
    write_profile,
)


class UtilityError(RuntimeError):
    pass


def _layout_for_count(control_map: dict[str, Any], count: int) -> dict[str, int]:
    layout = control_map.get("layouts", {}).get(str(count))
    if not isinstance(layout, dict) or not isinstance(layout.get("records"), dict):
        supported = ", ".join(control_map.get("layouts", {}).keys())
        raise UtilityError(
            f"profile contains {count} keyboard records; supported layouts have "
            f"{supported} records. Refusing to guess record indexes."
        )
    return layout["records"]


def _atomic_write_profile(profile: dict[str, Any], destination: Path) -> None:
    destination.parent.mkdir(parents=True, exist_ok=True)
    fd, temporary_name = tempfile.mkstemp(
        prefix=f".{destination.name}.", suffix=".tmp", dir=destination.parent
    )
    os.close(fd)
    temporary = Path(temporary_name)
    try:
        write_profile(profile, temporary)
        # Verify the newly written container before it replaces the destination.
        verified = read_profile(temporary)
        decode_controls_data(verified)
        temporary.replace(destination)
    except Exception:
        temporary.unlink(missing_ok=True)
        raise


def _backup_path(source: Path) -> Path:
    candidate = source.with_name(source.name + ".bak")
    suffix = 1
    while candidate.exists():
        candidate = source.with_name(source.name + f".bak.{suffix}")
        suffix += 1
    return candidate


def command_validate(args: argparse.Namespace, control_map: dict[str, Any]) -> int:
    parsed = load_and_validate_yaml(args.yaml, control_map)
    bound = sum(bool(value) for value in parsed.values())
    unbound = len(parsed) - bound
    print(
        f"Valid YAML: all {len(parsed)} supported controls are present; "
        f"{bound} bound, {unbound} unbound. Duplicate key assignments are permitted."
    )
    return 0


def command_apply(args: argparse.Namespace, control_map: dict[str, Any]) -> int:
    desired = load_and_validate_yaml(args.yaml, control_map)
    source = Path(args.profile).resolve()
    if not source.is_file():
        raise UtilityError(f"profile file does not exist: {source}")

    profile = read_profile(source)
    original_blob = decode_controls_data(profile)
    controls_blob = parse_controls_blob(original_blob)
    layout = _layout_for_count(control_map, controls_blob.record_count)

    new_records = [list(bindings) for bindings in controls_blob.records]
    for name, bindings in desired.items():
        index = layout[name]
        if index >= len(new_records):
            raise UtilityError(f"mapping for {name} refers to missing record {index}")
        new_records[index] = list(bindings)

    from .controls import ControlsBlob

    updated_blob = ControlsBlob(
        header=controls_blob.header,
        records=new_records,
        opaque_tail=controls_blob.opaque_tail,
    ).serialize()
    if updated_blob[:16] != original_blob[:16]:
        raise UtilityError("internal safety check failed: 16-byte header changed")
    if updated_blob[-100:] != original_blob[-100:]:
        raise UtilityError("internal safety check failed: opaque 100-byte tail changed")

    set_controls_data(profile, updated_blob)
    destination = Path(args.output).resolve() if args.output else source
    in_place = destination == source
    if destination.exists() and not in_place and not args.force:
        raise UtilityError(
            f"output already exists: {destination} (use --force to overwrite it)"
        )
    if in_place and not args.no_backup:
        backup = _backup_path(source)
        shutil.copy2(source, backup)
        print(f"Backup: {backup}")

    _atomic_write_profile(profile, destination)

    # Read the written file back and verify the exact controls blob.
    written = read_profile(destination)
    written_blob = decode_controls_data(written)
    if written_blob != updated_blob:
        raise UtilityError("post-write verification failed: controls.data differs")
    print(
        f"Applied {len(desired)} controls to {destination} "
        f"(layout: {controls_blob.record_count} records)."
    )
    print("Preserved the 16-byte header and opaque 100-byte tail byte-for-byte.")
    return 0


def command_export(args: argparse.Namespace, control_map: dict[str, Any]) -> int:
    profile = read_profile(args.profile)
    blob = decode_controls_data(profile)
    controls_blob = parse_controls_blob(blob)
    layout = _layout_for_count(control_map, controls_blob.record_count)
    document = make_yaml_document(controls_blob.records, control_map, layout)
    rendered = dump_yaml_document(document)

    if args.output:
        destination = Path(args.output)
        if destination.exists() and not args.force:
            raise UtilityError(
                f"output already exists: {destination} (use --force to overwrite it)"
            )
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_text(rendered, encoding="utf-8")
        print(f"Exported all {len(control_map['controls'])} controls to {destination}.")
    else:
        sys.stdout.write(rendered)
    return 0


def command_inspect(args: argparse.Namespace, control_map: dict[str, Any]) -> int:
    profile = read_profile(args.profile)
    blob = decode_controls_data(profile)
    controls_blob = parse_controls_blob(blob)
    layout = _layout_for_count(control_map, controls_blob.record_count)
    bound = sum(bool(controls_blob.records[index]) for index in layout.values())
    entry = profile.get("controls", [{}])[0]
    print(f"Profile: {args.profile}")
    print(f"Controls GUID: {entry.get('guid', '(not present)')}")
    print(f"Control blob size: {len(blob)} bytes")
    print(f"Header: {len(controls_blob.header)} opaque bytes")
    print(f"Keyboard records: {controls_blob.record_count}")
    print(f"Supported controls: {len(layout)} ({bound} bound, {len(layout) - bound} unbound)")
    print(f"Controller section: {len(controls_blob.opaque_tail)} opaque bytes")
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="dst-controls",
        description="Validate, apply and export Don't Starve keyboard control bindings.",
    )
    sub = parser.add_subparsers(dest="command", required=True)

    validate = sub.add_parser("validate", help="validate a complete YAML binding file")
    validate.add_argument("yaml", help="YAML binding configuration")

    apply = sub.add_parser("apply", help="apply YAML bindings to a profile")
    apply.add_argument("yaml", help="YAML binding configuration")
    apply.add_argument("profile", help="KLEI profile file to update")
    apply.add_argument("--output", help="write to another profile path instead of updating in place")
    apply.add_argument("--force", action="store_true", help="overwrite an existing --output file")
    apply.add_argument("--no-backup", action="store_true", help="do not create a .bak file for in-place edits")

    export = sub.add_parser("export", help="export a profile's bindings to complete YAML")
    export.add_argument("profile", help="KLEI profile file")
    export.add_argument("--output", help="write YAML to this path (default: stdout)")
    export.add_argument("--force", action="store_true", help="overwrite an existing YAML output file")

    inspect = sub.add_parser("inspect", help="show profile and controls-data structure")
    inspect.add_argument("profile", help="KLEI profile file")
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        control_map = load_control_map()
        if args.command == "validate":
            return command_validate(args, control_map)
        if args.command == "apply":
            return command_apply(args, control_map)
        if args.command == "export":
            return command_export(args, control_map)
        if args.command == "inspect":
            return command_inspect(args, control_map)
        parser.error("unknown command")
    except (BindingConfigError, ProfileFormatError, ControlsFormatError, UtilityError, ValueError, OSError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
