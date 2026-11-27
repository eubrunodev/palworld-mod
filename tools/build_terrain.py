from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "data" / "terrain.json"
TARGET = ROOT / "src" / "EncostedMenu" / "Scripts" / "encosted" / "data" / "terrain.lua"
WATER = "."
LOWEST, HIGHEST = 48, 126


def lua_string(value: str) -> str:
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def render(document: dict) -> str:
    bounds = document["bounds"]
    lines = [
        "return {",
        f"    min_x = {float(bounds['min_x'])!r}, max_x = {float(bounds['max_x'])!r},",
        f"    min_y = {float(bounds['min_y'])!r}, max_y = {float(bounds['max_y'])!r},",
        f"    size = {int(document['size'])},",
        f"    sea_level = {float(document['sea_level'])!r},",
        f"    height_step = {float(document['height_step'])!r},",
        "    rows = {",
    ]
    for row in document["rows"]:
        lines.append(f"        {lua_string(row)},")
    lines += ["    },", "}", ""]
    return "\n".join(lines)


def main() -> int:
    document = json.loads(SOURCE.read_text(encoding="utf-8"))
    size = int(document["size"])
    rows = document["rows"]
    if len(rows) != size or any(len(row) != size for row in rows):
        print("terrain rows do not match the grid size", file=sys.stderr)
        return 1
    for row in rows:
        if any(cell != WATER and not LOWEST <= ord(cell) <= HIGHEST for cell in row):
            print("terrain row has an unknown cell", file=sys.stderr)
            return 1
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    TARGET.write_text(render(document), encoding="utf-8", newline="\n")
    land = sum(1 for row in rows for cell in row if cell != WATER)
    print(f"{size}x{size} terrain grid with {land} land cells written to {TARGET.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
