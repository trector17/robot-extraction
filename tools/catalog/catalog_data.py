"""Read the same ordered part definitions as PartDB. No generated stats or balance edits."""

import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASE = ROOT / "data"
STARTER = {"light_frame", "scout_wheels", "scrap_visor", "scrap_rifle", "buzz_saw", "battery_core"}


def parts():
    result = {}
    for path in [BASE / "parts.json", *sorted((BASE / "builder").glob("*.json"))]:
        data = json.loads(path.read_text(encoding="utf-8"))
        for item in data.get("parts", []):
            result[item["id"]] = item
        for key, extras in data.get("part_patches", {}).items():
            if key in result:
                result[key].update(extras)
    return result
