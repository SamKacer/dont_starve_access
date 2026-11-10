"""Read and write the KLEI profile container used by the supplied profiles."""
from __future__ import annotations

import base64
import json
import struct
import zlib
from pathlib import Path
from typing import Any

MAGIC = b"KLEI     1D"
WRAPPER = struct.Struct("<IIII")


class ProfileFormatError(ValueError):
    pass


def read_profile(path: str | Path) -> dict[str, Any]:
    raw = Path(path).read_bytes()
    if not raw.startswith(MAGIC):
        raise ProfileFormatError(
            "not a supported KLEI profile (expected the 'KLEI     1D' signature)"
        )
    encoded = raw[len(MAGIC) :]
    try:
        wrapper = base64.b64decode(encoded, validate=True)
    except Exception as exc:
        raise ProfileFormatError(f"invalid base64 profile payload: {exc}") from exc
    if len(wrapper) < WRAPPER.size:
        raise ProfileFormatError("profile wrapper is truncated")
    version, header_size, json_size, compressed_size = WRAPPER.unpack_from(wrapper)
    if version != 1:
        raise ProfileFormatError(f"unsupported profile wrapper version: {version}")
    if header_size != WRAPPER.size:
        raise ProfileFormatError(f"unexpected wrapper header size: {header_size}")
    compressed = wrapper[header_size:]
    if len(compressed) != compressed_size:
        raise ProfileFormatError(
            f"compressed payload length mismatch: header says {compressed_size}, "
            f"found {len(compressed)}"
        )
    try:
        json_bytes = zlib.decompress(compressed)
    except zlib.error as exc:
        raise ProfileFormatError(f"could not decompress profile JSON: {exc}") from exc
    if len(json_bytes) != json_size:
        raise ProfileFormatError(
            f"JSON length mismatch: header says {json_size}, found {len(json_bytes)}"
        )
    try:
        profile = json.loads(json_bytes.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise ProfileFormatError(f"profile does not contain valid UTF-8 JSON: {exc}") from exc
    if not isinstance(profile, dict):
        raise ProfileFormatError("profile JSON root must be an object")
    return profile


def write_profile(profile: dict[str, Any], path: str | Path) -> None:
    json_bytes = json.dumps(
        profile, ensure_ascii=False, separators=(",", ":")
    ).encode("utf-8")
    compressed = zlib.compress(json_bytes)
    wrapper = WRAPPER.pack(1, WRAPPER.size, len(json_bytes), len(compressed)) + compressed
    output = MAGIC + base64.b64encode(wrapper)
    Path(path).write_bytes(output)


def get_controls_entry(profile: dict[str, Any]) -> dict[str, Any]:
    controls = profile.get("controls")
    if not isinstance(controls, list) or not controls:
        raise ProfileFormatError("profile has no controls entries")
    entry = controls[0]
    if not isinstance(entry, dict):
        raise ProfileFormatError("profile controls[0] is not an object")
    data = entry.get("data")
    if not isinstance(data, str):
        raise ProfileFormatError("profile controls[0].data is missing or is not a string")
    return entry


def decode_controls_data(profile: dict[str, Any]) -> bytes:
    entry = get_controls_entry(profile)
    try:
        return base64.b64decode(entry["data"], validate=True)
    except Exception as exc:
        raise ProfileFormatError(f"controls[0].data is not valid base64: {exc}") from exc


def set_controls_data(profile: dict[str, Any], data: bytes) -> None:
    entry = get_controls_entry(profile)
    entry["data"] = base64.b64encode(data).decode("ascii")
