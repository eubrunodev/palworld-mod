from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "data" / "dungeons.json"
TARGET = ROOT / "src" / "EncostedMenu" / "Scripts" / "encosted" / "data" / "dungeons.lua"
IDENTIFIER = re.compile(r"^[A-Za-z0-9_]+$")
KINDS = {"cave", "sealed_realm"}


def lua_string(value: str) -> str:
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def render(spots: list[dict]) -> str:
    lines = ["return {", "    spots = {"]
    for spot in spots:
        fields = [f"id = {lua_string(spot['id'])}", f"kind = {lua_string(spot['kind'])}"]
        if spot.get("region"):
            fields.append(f"region = {lua_string(spot['region'])}")
        if spot.get("boss"):
            fields.append(f"boss = {lua_string(spot['boss'])}")
        fields.append(f"x = {float(spot['x'])!r}, y = {float(spot['y'])!r}, z = {float(spot['z'])!r}")
        lines.append("        { " + ", ".join(fields) + " },")
    lines += ["    },", "}", ""]
    return "\n".join(lines)


def main() -> int:
    spots = json.loads(SOURCE.read_text(encoding="utf-8"))["spots"]
    seen = set()
    for spot in spots:
        identifier = spot["id"]
        broken = not IDENTIFIER.match(identifier) or identifier.lower() in seen or spot.get("kind") not in KINDS
        if broken or (spot["kind"] == "sealed_realm" and not IDENTIFIER.match(spot.get("boss") or "")):
            print(f"invalid or repeated spot: {identifier!r}", file=sys.stderr)
            return 1
        seen.add(identifier.lower())
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    TARGET.write_text(render(spots), encoding="utf-8", newline="\n")
    print(f"{len(spots)} dungeon spots written to {TARGET.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
