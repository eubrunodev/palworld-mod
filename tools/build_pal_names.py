from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "data" / "pal_names.json"
TARGET = ROOT / "src" / "EncostedMenu" / "Scripts" / "encosted" / "data" / "pal_names.lua"
CODE = re.compile(r"^[A-Za-z0-9_]+$")


def lua_string(value: str) -> str:
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def render(names: dict[str, str]) -> str:
    lines = ["return {", "    names = {"]
    for code in sorted(names, key=str.lower):
        lines.append(f"        [{lua_string(code)}] = {lua_string(names[code])},")
    lines += ["    },", "}", ""]
    return "\n".join(lines)


def main() -> int:
    names = json.loads(SOURCE.read_text(encoding="utf-8"))["names"]
    for code, name in names.items():
        if not CODE.match(code) or not isinstance(name, str) or not name.strip():
            print(f"invalid entry: {code!r}", file=sys.stderr)
            return 1
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    TARGET.write_text(render(names), encoding="utf-8", newline="\n")
    print(f"{len(names)} Pal names written to {TARGET.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
