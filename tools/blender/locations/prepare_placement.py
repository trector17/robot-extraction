"""Stage a separate, audited Rustfield layout for off-screen comparison."""
from pathlib import Path
import argparse
import hashlib
import json
import re
import shutil

from prepare_capture import HERE, prepare

REGIONS = {"port": "port", "foundry": "yard", "annex": "annex"}


def point(values):
    if not isinstance(values, list) or len(values) != 3 or not all(
        type(n) in (float, int) and abs(n) <= 10000 for n in values
    ):
        raise ValueError("Invalid map coordinates")
    return values


def select(report: dict, seed: int) -> dict:
    """Copy placement data, without interpreting strings as program text."""
    if type(seed) is not int or not 0 <= seed <= 2147483647:
        raise ValueError("Choose a nonnegative 31-bit seed")
    width = point(report["starter"])[0]
    if width <= 0:
        raise ValueError("Starter width must be positive")
    samples = [row for row in report["samples"] if type(row["seed"]) is int and row["seed"] == seed]
    if len(samples) != 1 or "search" not in samples[0]:
        raise ValueError("Supply a --search report with the requested seed exactly once")
    sample = samples[0]
    poses = {}
    for scene, kind in REGIONS.items():
        result = sample["search"][kind]
        if result["status"] in ("missing", "exhausted"):
            continue
        fixed = sample[kind]
        original = point(fixed["anchor"])
        if result["status"] == "fixed":
            chosen, source, yaw, offset = fixed, "fixed", 0, [0, 0, 0]
        elif result["status"] == "candidate":
            chosen = result["candidate"]
            source, yaw, offset = result["source"], result["yaw_degrees"], point(result["offset"])
            sources = ("port", "port2") if kind == "port" else (kind,)
            if source not in sources or type(yaw) is not int or yaw not in (0, 90, -90, 180):
                raise ValueError(f"Unexpected {kind} landmark or rotation")
        else:
            raise ValueError(f"Unknown status for {kind}")
        if (chosen["pilot_clear"] is not True or chosen["conflicts"] or chosen["hits"]
                or chosen["exclusions"] or chosen["floor"]
                or any(not width <= chosen[key]["width"] <= 10000 for key in ("entry", "after"))):
            raise ValueError(f"Unclear {kind} placement")
        poses[scene] = {"original": original, "source": source, "anchor": point(chosen["anchor"]),
                        "yaw": yaw, "offset": offset}
    if not poses:
        raise ValueError("None of these sites passed on this seed")
    return {"seed": seed, "poses": poses}


def overview(layout: dict, raw: bytes, joint: dict) -> dict:
    """Check both placements and the optional two-site camera from the same audit."""
    if joint["poses_sha256"] != hashlib.sha256(raw).hexdigest():
        raise ValueError("The combined audit does not match the placement file")
    samples = [row for row in joint["samples"] if type(row["seed"]) is int and row["seed"] == layout["seed"]]
    if len(samples) != 1 or not samples[0]["camera"]:
        raise ValueError("No unique shared camera on this seed")
    row = samples[0]
    for scene in ("foundry", "annex"):
        pose = layout["poses"].get(scene)
        result = row["sites"].get(REGIONS[scene])
        if (not pose or not result or point(result["anchor"]) != pose["anchor"]
                or result["yaw_degrees"] != pose["yaw"] or result["peer_hits"]):
            raise ValueError("Overlapping or mismatched Foundry landmarks")
    pairs = [r for r in row["pairs"] if {r["a"], r["b"]} == {"annex", "yard"}]
    if len(pairs) != 1 or any(pairs[0][k] for k in ("solid_cells", "solid_lane_cells", "lane_cells")):
        raise ValueError("Overlapping or missing Foundry reservations")
    camera = row["camera"]
    eye, target = point(camera["eye"]), point(camera["target"])
    fov = camera["vertical_fov"]
    if eye[::2] == target[::2] or type(fov) not in (float, int) or not 1 <= fov <= 120:
        raise ValueError("Invalid overview lens or direction")
    return {"eye": eye, "target": target, "fov": fov}


def create(source: Path, out: Path, report: Path, seed: int, joint: Path | None = None) -> Path:
    raw = report.read_bytes()
    layout = select(json.loads(raw), seed)
    if joint:
        layout["overview"] = overview(layout, raw, json.loads(joint.read_bytes()))

    def apply_layout(game: Path) -> None:
        stage = game / "tests/visual/rustfield_field_review.gd"
        text, count = re.subn(r"^const MAP_SEED := 20417$", f"const MAP_SEED := {seed}",
                              stage.read_text(encoding="utf8"), flags=re.MULTILINE)
        if count != 1:
            raise ValueError("Check the Rustfield review version and its default seed")
        stage.write_text(text, encoding="utf8")
        (game / "review/placement.json").write_text(json.dumps(layout), encoding="utf8")
        shutil.copyfile(HERE / "placement.gd", game / "review/placement.gd")
        template = (HERE / "capture.tscn").read_text(encoding="utf8")
        (game / "review/placement.tscn").write_text(template.replace("capture.gd", "placement.gd"), encoding="utf8")

    return prepare(source, out, "rustfield", customize=apply_layout)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--report", required=True, type=Path)
    parser.add_argument("--seed", required=True, type=int)
    parser.add_argument("--joint", type=Path, help="combined placement report for an overview camera")
    args = parser.parse_args()
    print(create(args.source, args.out, args.report, args.seed, args.joint))
