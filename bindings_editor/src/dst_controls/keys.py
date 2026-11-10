"""Readable key names for the key codes observed in Klei controls profiles.

These are the codes stored in controls.data, not the SDL constants exposed by
constants.lua. Unknown codes remain representable as integers in YAML.
"""
from __future__ import annotations

import re
from typing import Any

MODIFIER_BITS = {"shift": 0x01, "ctrl": 0x04, "alt": 0x10}
MODIFIER_ORDER = ("ctrl", "shift", "alt")

_KEY_TO_CODE: dict[str, int] = {}
_CODE_TO_KEY: dict[int, str] = {}


def _norm(value: str) -> str:
    return re.sub(r"[\s_-]+", "", value).casefold()


def _add(name: str, code: int, *aliases: str) -> None:
    for alias in (name, *aliases):
        _KEY_TO_CODE[_norm(alias)] = code
    _CODE_TO_KEY.setdefault(code, name)


for _n in "ABCDEFGHIJKLMNOPQRSTUVWXYZ":
    _add(_n, ord(_n))
for _n in "0123456789":
    _add(_n, ord(_n))
for _i in range(1, 25):
    _add(f"F{_i}", 111 + _i)

_add("MouseLeft", 1000, "LeftMouse", "Mouse1", "MouseButton1")
_add("MouseRight", 1001, "RightMouse", "Mouse2", "MouseButton2")
_add("MouseMiddle", 1002, "MiddleMouse", "Mouse3", "MouseButton3")
_add("MouseWheelUp", 1003, "WheelUp", "ScrollUp")
_add("MouseWheelDown", 1004, "WheelDown", "ScrollDown")

for _name, _code, _aliases in [
    ("Backspace", 8, ("Back",)),
    ("Tab", 9, ()),
    ("Enter", 13, ("Return",)),
    ("CapsLock", 20, ("Caps",)),
    ("Escape", 27, ("Esc",)),
    ("Space", 32, ("Spacebar",)),
    ("PageUp", 33, ("PgUp",)),
    ("PageDown", 34, ("PgDn",)),
    ("End", 35, ()),
    ("Home", 36, ()),
    ("ArrowLeft", 37, ("Left",)),
    ("ArrowUp", 38, ("Up",)),
    ("ArrowRight", 39, ("Right",)),
    ("ArrowDown", 40, ("Down",)),
    ("Insert", 45, ("Ins",)),
    ("Delete", 46, ("Del",)),
    ("Backquote", 192, ("Grave", "Tilde")),
    ("LeftBracket", 219, ("[",)),
    ("RightBracket", 221, ("]",)),
    ("Minus", 189, ("-",)),
    ("Equals", 187, ("=",)),
    ("Comma", 188, (",",)),
    ("Period", 190, (".",)),
    ("Slash", 191, ("/",)),
    ("Backslash", 220, ("\\",)),
    ("Semicolon", 186, (";",)),
    ("Quote", 222, ("'",)),
    ("Pause", 19, ()),
    ("PrintScreen", 44, ("Print",)),
    ("NumLock", 144, ()),
    ("ScrollLock", 145, ()),
    ("Shift", 160, ("LShift", "RShift")),
    ("Ctrl", 162, ("Control", "LCtrl", "RCtrl")),
    ("Alt", 164, ("LAlt", "RAlt", "Menu")),
]:
    _add(_name, _code, *_aliases)


def parse_key(value: Any, where: str) -> int:
    if isinstance(value, bool):
        raise ValueError(f"{where}: booleans are not valid key codes")
    if isinstance(value, int):
        code = value
    elif isinstance(value, str):
        token = _norm(value)
        if token in _KEY_TO_CODE:
            code = _KEY_TO_CODE[token]
        else:
            match = re.fullmatch(r"keycode(\d+)", token)
            if match:
                code = int(match.group(1))
            else:
                raise ValueError(f"{where}: unknown key name {value!r}")
    else:
        raise ValueError(f"{where}: key must be a key name or integer key code")
    if not 0 <= code <= 0xFFFFFFFF:
        raise ValueError(f"{where}: key code must be between 0 and 4294967295")
    return code


def format_key(code: int) -> str | int:
    return _CODE_TO_KEY.get(code, code)


def parse_modifiers(value: Any, where: str) -> int:
    if value is None:
        return 0
    if isinstance(value, bool):
        raise ValueError(f"{where}: boolean is not a valid modifier mask")
    if isinstance(value, int):
        mask = value
    elif isinstance(value, list):
        mask = 0
        for item in value:
            if not isinstance(item, str):
                raise ValueError(f"{where}: modifier names must be strings")
            name = item.casefold()
            if name == "control":
                name = "ctrl"
            if name not in MODIFIER_BITS:
                raise ValueError(
                    f"{where}: unknown modifier {item!r}; supported modifiers: "
                    + ", ".join(MODIFIER_BITS)
                )
            mask |= MODIFIER_BITS[name]
    else:
        raise ValueError(f"{where}: modifiers must be a list of names or an integer mask")
    if not 0 <= mask <= 0xFFFFFFFF:
        raise ValueError(f"{where}: modifier mask must be between 0 and 4294967295")
    return mask


def format_modifiers(mask: int) -> tuple[list[str] | None, int | None]:
    """Return known modifier names, or a raw mask when unknown bits are present."""
    known_mask = 0
    names: list[str] = []
    for name in MODIFIER_ORDER:
        bit = MODIFIER_BITS[name]
        known_mask |= bit
        if mask & bit:
            names.append(name)
    unknown = mask & ~known_mask
    if unknown:
        return None, mask
    return names, None
