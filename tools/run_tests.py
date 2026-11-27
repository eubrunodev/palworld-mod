from __future__ import annotations

import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def main() -> int:
    try:
        from lupa import lua54
    except ImportError:
        print("lupa is required: python -m pip install lupa", file=sys.stderr)
        return 2
    os.environ["ENCOSTED_ROOT"] = ROOT.as_posix()
    os.environ["ENCOSTED_NO_EXIT"] = "1"
    runtime = lua54.LuaRuntime(unpack_returned_tuples=True)
    failed = runtime.execute((ROOT / "tests" / "run.lua").read_text(encoding="utf-8"))
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
