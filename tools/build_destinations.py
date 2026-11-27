from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "data" / "destinations.json"
TARGET = ROOT / "src" / "EncostedMenu" / "Scripts" / "encosted" / "data" / "destinations.lua"


def lua_string(value: str) -> str:
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def lua_number(value: float) -> str:
    return repr(float(value))


def render(document: dict) -> str:
    lines = ["return {", "    categories = {"]
    for category_id in sorted(document["categories"]):
        category = document["categories"][category_id]
        lines.append(
            f"        {category_id} = {{ label = {lua_string(category['label'])}, "
            f"icon = {lua_string(category['icon'])} }},"
        )
    lines += ["    },", "    destinations = {"]
    for entry in document["destinations"]:
        lines.append(
            "        { "
            f"id = {lua_string(entry['id'])}, "
            f"name = {lua_string(entry['name'])}, "
            f"category = {lua_string(entry['category'])}, "
            f"map_x = {lua_number(entry['x'])}, "
            f"map_y = {lua_number(entry['y'])}, "
            f"verified = {'true' if entry['verified'] else 'false'}"
            " },"
        )
    lines += ["    },", "}", ""]
    return "\n".join(lines)


def main() -> int:
    document = json.loads(SOURCE.read_text(encoding="utf-8"))
    known = set(document["categories"])
    for entry in document["destinations"]:
        if entry["category"] not in known:
            print(f"unknown category in {entry['id']}: {entry['category']}", file=sys.stderr)
            return 1
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    TARGET.write_text(render(document), encoding="utf-8", newline="\n")
    print(f"{len(document['destinations'])} destinations written to {TARGET.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
