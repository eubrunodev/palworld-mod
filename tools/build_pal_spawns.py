from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "data" / "pal_spawns.json"
TARGET = ROOT / "src" / "EncostedMenu" / "Scripts" / "encosted" / "data" / "pal_spawns.lua"
CODE = re.compile(r"^[A-Za-z0-9_]+$")


def flat(rows: list[list[int]]) -> str:
    return ", ".join(str(int(value)) for row in rows for value in row)


def render(species: list[dict]) -> str:
    lines = ["return {", "    species = {"]
    for entry in species:
        lines.append(
            f'        {{ code = "{entry["code"]}", areas = {{ {flat(entry["areas"])} }}, '
            f'alphas = {{ {flat(entry["alphas"])} }} }},'
        )
    lines += ["    },", "}", ""]
    return "\n".join(lines)


def main() -> int:
    species = json.loads(SOURCE.read_text(encoding="utf-8"))["species"]
    seen = set()
    for entry in species:
        code = entry["code"]
        if not CODE.match(code) or code.lower() in seen:
            print(f"invalid or repeated species: {code!r}", file=sys.stderr)
            return 1
        seen.add(code.lower())
        if any(len(row) != 3 for row in entry["areas"] + entry["alphas"]):
            print(f"malformed rows for {code}", file=sys.stderr)
            return 1
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    TARGET.write_text(render(species), encoding="utf-8", newline="\n")
    areas = sum(len(entry["areas"]) for entry in species)
    print(f"{len(species)} species and {areas} spawn areas written to {TARGET.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
