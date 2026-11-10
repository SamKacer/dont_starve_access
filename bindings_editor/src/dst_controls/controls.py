"""Parser and serializer for the controls.data binary blob."""
from __future__ import annotations

import struct
from dataclasses import dataclass

HEADER_SIZE = 16
OPAQUE_TAIL_SIZE = 100
U32 = struct.Struct("<I")
PAIR = struct.Struct("<II")


class ControlsFormatError(ValueError):
    pass


@dataclass
class ControlsBlob:
    header: bytes
    records: list[list[tuple[int, int]]]
    opaque_tail: bytes

    @property
    def record_count(self) -> int:
        return len(self.records)

    def serialize(self) -> bytes:
        chunks = [self.header]
        for index, bindings in enumerate(self.records):
            if len(bindings) > 0xFFFFFFFF:
                raise ControlsFormatError(f"record {index} has too many bindings")
            chunks.append(U32.pack(len(bindings)))
            for key_code, modifier_mask in bindings:
                if not (0 <= key_code <= 0xFFFFFFFF):
                    raise ControlsFormatError(f"record {index} has an invalid key code")
                if not (0 <= modifier_mask <= 0xFFFFFFFF):
                    raise ControlsFormatError(f"record {index} has an invalid modifier mask")
                chunks.append(PAIR.pack(key_code, modifier_mask))
        chunks.append(self.opaque_tail)
        return b"".join(chunks)


def parse_controls_blob(data: bytes) -> ControlsBlob:
    if len(data) < HEADER_SIZE + OPAQUE_TAIL_SIZE:
        raise ControlsFormatError(
            f"controls.data is too short ({len(data)} bytes); expected at least "
            f"{HEADER_SIZE + OPAQUE_TAIL_SIZE}"
        )
    records_end = len(data) - OPAQUE_TAIL_SIZE
    pos = HEADER_SIZE
    records: list[list[tuple[int, int]]] = []
    while pos < records_end:
        if pos + U32.size > records_end:
            raise ControlsFormatError(f"truncated binding count at byte offset {pos}")
        count = U32.unpack_from(data, pos)[0]
        pos += U32.size
        record_bytes = count * PAIR.size
        if record_bytes > records_end - pos:
            raise ControlsFormatError(
                f"record {len(records)} declares {count} bindings, which exceed the "
                "keyboard-record section"
            )
        bindings = [PAIR.unpack_from(data, pos + i * PAIR.size) for i in range(count)]
        records.append(bindings)
        pos += record_bytes
    if pos != records_end:
        raise ControlsFormatError("keyboard records do not end exactly before the opaque tail")
    return ControlsBlob(
        header=data[:HEADER_SIZE],
        records=records,
        opaque_tail=data[records_end:],
    )
