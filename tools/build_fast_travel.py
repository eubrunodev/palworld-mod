from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "data" / "fast_travel.json"
TARGET = ROOT / "src" / "EncostedMenu" / "Scripts" / "encosted" / "data" / "fast_travel.lua"
IDENTIFIER = re.compile(r"^[A-Za-z0-9_]+$")


def lua_string(value: str) -> str:
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def render(points: list[dict]) -> str:
    lines = ["return {", "    points = {"]
    for point in points:
        lines.append(
            "        { "
            f"id = {lua_string(point['id'])}, "
            f"name = {lua_string(point['name'])}, "
            f"map = {lua_string(point['map'])}, "
            f"x = {float(point['x'])!r}, y = {float(point['y'])!r}, z = {float(point['z'])!r}"
            " },"
        )
    lines += ["    },", "}", ""]
    return "\n".join(lines)


def main() -> int:
    points = json.loads(SOURCE.read_text(encoding="utf-8"))["points"]
    seen = set()
    for point in points:
        identifier = point["id"]
        if not IDENTIFIER.match(identifier) or identifier.lower() in seen or not point["name"].strip():
            print(f"invalid or repeated point: {identifier!r}", file=sys.stderr)
            return 1
        seen.add(identifier.lower())
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    TARGET.write_text(render(points), encoding="utf-8", newline="\n")
    print(f"{len(points)} fast travel points written to {TARGET.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
