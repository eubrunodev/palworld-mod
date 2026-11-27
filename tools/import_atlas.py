from __future__ import annotations

import json
import re
import statistics
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data"
ATLAS = "https://github.com/Nifrendil/pal-atlas (MIT)"

AREA_SIZE = 40000.0
MAIN = {"min_x": -1099400.0, "max_x": 349400.0, "min_y": -724400.0, "max_y": 724400.0}
GRID = 128
HEIGHT_STEP = 1000.0
HEIGHT_LEVELS = 78
FILL_RADIUS = 6
GROUND_LAYERS = {
    "red_berries", "ore", "paldium", "coal", "pure_quartz", "mushrooms", "sulfur", "soralite", "pal_effigy",
    "crude_oil", "fast_travel", "skill_fruit", "npc", "merchant", "pal_merchant", "note", "dungeon",
    "syndicate_tower", "alpha_pals", "bounty_targets", "sealed_realm",
}
IDENTIFIER = re.compile(r"^[A-Za-z0-9_]+$")
LEVEL = re.compile(r"Lv\s*(\d+)")
DUNGEON_REGIONS = {
    "Grass1": "Grassland", "Forest": "Forest", "Desert": "Desert", "Snow": "Snowfield", "Volcano": "Volcano",
    "Sakura": "Sakurajima", "Viking": "Northern", "Viking_B": "Northern", "Skyland": "Sky Island",
    "Yakushima": "Yakushima",
}
DUNGEON_MARKER = re.compile(r"^BP_DungeonPortalMarker(?:_(\w+?))?(?:V2)?_C_UAID_([A-Za-z0-9_]+)$")


def load(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def save(name: str, document: dict) -> None:
    target = DATA / name
    target.write_text(json.dumps(document, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(f"wrote {target.relative_to(ROOT)}")


def save_compact(name: str, document: dict) -> None:
    target = DATA / name
    target.write_text(json.dumps(document, separators=(",", ":"), ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(f"wrote {target.relative_to(ROOT)}")


def pal_names(atlas: Path) -> dict[str, str]:
    names = load(atlas / "public" / "data" / "localization" / "pal-names.json")
    return {str(code): str(name).strip() for code, name in sorted(names.items(), key=lambda item: item[0].lower())}


def fast_travel(atlas: Path, pois: list[dict]) -> list[dict]:
    maps = {poi["ftId"]: poi["mapId"] for poi in pois if poi.get("layerId") == "fast_travel" and poi.get("ftId")}
    points = {}
    for entry in load(atlas / "public" / "data" / "fast-travel-guids.json").values():
        identifier = str(entry["ftId"])
        if not IDENTIFIER.match(identifier):
            raise SystemExit(f"odd fast travel id {identifier!r}")
        world = maps.get(identifier) or ("worldtree" if identifier.lower().startswith("worldtree") else "palpagos")
        points[identifier] = {
            "id": identifier, "name": str(entry["name"]).strip(), "map": world,
            "x": round(float(entry["x"]), 1), "y": round(float(entry["y"]), 1), "z": round(float(entry["z"]), 1),
        }
    for poi in pois:
        if poi.get("layerId") == "fast_travel" and poi.get("ftId") and poi["ftId"] not in points:
            points[poi["ftId"]] = {
                "id": poi["ftId"], "name": poi["name"].strip(), "map": poi["mapId"],
                "x": round(poi["x"], 1), "y": round(poi["y"], 1), "z": round(poi["z"], 1),
            }
    return sorted(points.values(), key=lambda point: (point["map"], point["name"].lower(), point["id"]))


def layer_codes(atlas: Path, names: dict[str, str]) -> dict[str, str]:
    source = (atlas / "src" / "lib" / "palCatalog.generated.ts").read_text(encoding="utf-8")
    start = source.index("[", source.index("GENERATED_PAL_LAYERS"))
    start = source.index("[", start + 1)
    layers = json.loads(source[start:source.rindex("]") + 1])
    by_lower = {code.lower(): code for code in names}
    codes = {}
    for layer in layers:
        internal = str(layer["internalId"])
        codes[layer["id"]] = by_lower.get(internal.lower(), internal)
    return codes


def pal_spawns(zones: list[dict], pois: list[dict], codes: dict[str, str], names: dict[str, str]) -> list[dict]:
    buckets: dict[str, dict[tuple[int, int], list[tuple[float, float]]]] = defaultdict(lambda: defaultdict(list))
    skipped = set()
    for zone in zones:
        code = codes.get(zone["layerId"])
        if not code or not IDENTIFIER.match(code):
            skipped.add(zone["layerId"])
            continue
        key = (int(zone["x"] // AREA_SIZE), int(zone["y"] // AREA_SIZE))
        buckets[code][key].append((zone["x"], zone["y"]))
    by_lower = {code.lower(): code for code in names}
    alphas: dict[str, list[list[int]]] = defaultdict(list)
    for poi in pois:
        if poi.get("layerId") != "alpha_pals" or not poi.get("palId"):
            continue
        base = re.sub(r"^boss_", "", str(poi["palId"]), flags=re.IGNORECASE)
        code = by_lower.get(base.lower(), base)
        level = LEVEL.search(poi.get("notes", ""))
        alphas[code].append([round(poi["x"]), round(poi["y"]), int(level.group(1)) if level else 0])
    species = []
    for code in sorted(set(buckets) | set(alphas), key=str.lower):
        areas = []
        for key in sorted(buckets.get(code, {})):
            members = buckets[code][key]
            areas.append([
                round(sum(x for x, _ in members) / len(members)),
                round(sum(y for _, y in members) / len(members)),
                len(members),
            ])
        species.append({"code": code, "areas": areas, "alphas": sorted(alphas.get(code, []))})
    if skipped:
        print(f"spawn layers without a Pal code: {sorted(skipped)}", file=sys.stderr)
    return species


def dungeons(pois: list[dict], names: dict[str, str]) -> list[dict]:
    by_lower = {code.lower(): code for code in names}
    spots = []
    for poi in pois:
        layer = poi.get("layerId")
        if poi.get("mapId") != "palpagos" or layer not in ("dungeon", "sealed_realm"):
            continue
        position = {"x": round(poi["x"], 1), "y": round(poi["y"], 1), "z": round(poi["z"], 1)}
        if layer == "dungeon":
            match = DUNGEON_MARKER.match(str(poi["id"]))
            if not match:
                raise SystemExit(f"odd dungeon marker {poi['id']!r}")
            region = DUNGEON_REGIONS.get(match.group(1) or "")
            spots.append({"id": "cave_" + match.group(2), "kind": "cave", **({"region": region} if region else {}), **position})
            continue
        base = re.sub(r"^boss_", "", str(poi.get("palId", "")), flags=re.IGNORECASE)
        code = by_lower.get(base.lower())
        if not code or not IDENTIFIER.match(code):
            raise SystemExit(f"sealed realm without a Pal code: {poi.get('name')!r}")
        spots.append({"id": "realm_" + code, "kind": "sealed_realm", "boss": code, **position})
    return sorted(spots, key=lambda spot: (spot["kind"], spot["id"].lower()))


def terrain(zones: list[dict], pois: list[dict]) -> dict:
    cell = (MAIN["max_x"] - MAIN["min_x"]) / GRID

    def index(x: float, y: float):
        row, column = int((MAIN["max_x"] - x) / cell), int((y - MAIN["min_y"]) / cell)
        if 0 <= row < GRID and 0 <= column < GRID:
            return row, column
        return None

    samples: dict[tuple[int, int], list[float]] = defaultdict(list)
    for poi in pois:
        if poi.get("mapId") == "palpagos" and poi.get("layerId") in GROUND_LAYERS and "z" in poi:
            key = index(poi["x"], poi["y"])
            if key:
                samples[key].append(poi["z"])
    land = set(samples)
    for zone in zones:
        if zone.get("mapId") == "palpagos":
            key = index(zone["x"], zone["y"])
            if key:
                land.add(key)
    for row in range(GRID):
        for column in range(GRID):
            if (row, column) in land:
                continue
            around = sum(
                1 for dr in (-1, 0, 1) for dc in (-1, 0, 1)
                if (dr or dc) and (row + dr, column + dc) in land
            )
            if around >= 6:
                land.add((row, column))

    lowest = sorted(value for values in samples.values() for value in values)
    sea_level = lowest[len(lowest) // 100]
    known = {key: statistics.median(values) for key, values in samples.items()}

    def height(key: tuple[int, int]) -> float:
        if key in known:
            return known[key]
        total, weight = 0.0, 0.0
        for radius in range(1, FILL_RADIUS + 1):
            for dr in range(-radius, radius + 1):
                for dc in range(-radius, radius + 1):
                    if max(abs(dr), abs(dc)) != radius:
                        continue
                    near = known.get((key[0] + dr, key[1] + dc))
                    if near is not None:
                        share = 1.0 / (dr * dr + dc * dc)
                        total, weight = total + near * share, weight + share
            if weight > 0.0:
                return total / weight
        return sea_level

    rows = []
    for row in range(GRID):
        line = ""
        for column in range(GRID):
            if (row, column) not in land:
                line += "."
                continue
            level = round((height((row, column)) - sea_level) / HEIGHT_STEP)
            line += chr(48 + max(0, min(HEIGHT_LEVELS, level)))
        rows.append(line)
    return {"bounds": MAIN, "size": GRID, "sea_level": round(sea_level), "height_step": HEIGHT_STEP, "rows": rows}


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: python tools/import_atlas.py <path to a Pal Atlas checkout>", file=sys.stderr)
        return 2
    atlas = Path(sys.argv[1])
    pois = load(atlas / "public" / "data" / "pois.json")
    zones = load(atlas / "public" / "data" / "spawn-zones.json")
    names = pal_names(atlas)
    save("pal_names.json", {
        "version": 1,
        "source": f"{ATLAS}, public/data/localization/pal-names.json, internal Pal code to English name",
        "names": names,
    })
    save("fast_travel.json", {
        "version": 1,
        "source": f"{ATLAS}, public/data/fast-travel-guids.json and pois.json, fast travel points extracted from the game files, world coordinates",
        "points": fast_travel(atlas, pois),
    })
    species = pal_spawns(zones, pois, layer_codes(atlas, names), names)
    save_compact("pal_spawns.json", {
        "version": 1,
        "source": f"{ATLAS}, public/data/spawn-zones.json and pois.json, spawn zones merged into areas, world coordinates",
        "area_size": AREA_SIZE,
        "species": species,
    })
    spots = dungeons(pois, names)
    save("dungeons.json", {
        "version": 1,
        "source": f"{ATLAS}, public/data/pois.json, dungeon entrance markers and Sealed Realms extracted from the game files, world coordinates",
        "spots": spots,
    })
    grid = terrain(zones, pois)
    save("terrain.json", {
        "version": 1,
        "source": f"{ATLAS}, public/data/pois.json and spawn-zones.json, land and height estimated from where things are placed",
        **grid,
    })
    areas = sum(len(entry["areas"]) for entry in species)
    alphas = sum(len(entry["alphas"]) for entry in species)
    land = sum(1 for row in grid["rows"] for cell in row if cell != ".")
    print(f"{len(species)} species, {areas} areas, {alphas} alphas, {land} land cells, sea level {grid['sea_level']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
