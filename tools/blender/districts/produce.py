"""Build, audit and export the complete Rustfield and hub district artwork."""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path[:0] = [str(HERE.parent / "locations"), str(HERE.parent)]
from build_districts import MODELS, inputs
from pack_review import pack
from review import run

# Source order matters. Three actors start from an earlier, freshly built rig.
RECIPES = {
    "rustfield": {
        "yard_lift": "build", "salvage_pallet": "build", "freight": "freight",
        "yard_wreck": "yard_wreck", "pipe_skid": "pipe_skid", "foundry_annex": "foundry_annex",
        "breakers_heap": "ground/breakers_heap", "dock_weeds": "ground/dock_weeds",
    },
    "hub": {
        "shift_tech": "build", "pilot": "pilot", "grid_mechanic": "grid_mechanic",
        "charge_post": "charge_post", "relay_bench": "bench", "link_chair": "link_chair",
        "seated_pilot": "seated_pilot",
    },
}
PARENT = {"pilot": "shift_tech", "grid_mechanic": "shift_tech", "seated_pilot": "pilot"}
CLIPS = {
    "shift_tech": "Radio_Check Shift_Idle", "pilot": "Preflight At_Rest Pilot_Walk",
    "grid_mechanic": "Grid_Rounds Line_Walk Off_Duty", "link_chair": "Pod_Link", "seated_pilot": "Pod_Link",
    "food_truck": "Food_Service", "skewer_stand": "Grill_Service", "arcade_cabinet": "Insert_Coin",
    "casino_portal": "Lucky_Bolt", "speaker_stack": "Sound_Check", "station_clock": "Clockwork",
    "bridge_hoist": "Hoist_Travel", "ring_emblem": "Main_Event",
}


def plan(roots, out, blender, godot, threads):
    """Yield labelled commands and their expected outputs without running any tools."""
    sources = out / "sources"
    glb = out / "glb"
    base = [blender, "-b", "--factory-startup", "--disable-autoexec", "-t", str(threads)]
    script = ["--python-exit-code", "1", "-P"]
    for site, stems in MODELS.items():
        folder = roots[site] / "tools/blender" / site
        catalog = folder / "district_art/catalog.py"
        recipes = RECIPES[site]
        for name, recipe in recipes.items():
            generator = folder / (recipe + ".py")
            if not generator.is_file():
                raise FileNotFoundError(f"Check --{site} checkout, missing {generator}")
            source = sources / (name + ".blend")
            parent = [sources / (PARENT[name] + ".blend")] if name in PARENT else []
            options = ["--pallet"] if name == "salvage_pallet" else []
            cmd = [*base, *parent, *script, generator, "--", *options, "--output", source]
            yield "Build " + name, cmd, [source]
        if not catalog.is_file():
            raise FileNotFoundError(f"Check --{site} checkout, missing {catalog}")
        new = [name for name in stems if name not in recipes]
        args = ["--", "--catalog", catalog]
        yield ("Build " + site + " catalogue",
               [*base, *script, HERE / "build.py", *args, "--out", sources, "--models", *new],
               [sources / (name + ".blend") for name in new])
        yield ("Audit " + site + " catalogue",
               [*base, *script, HERE / "audit.py", *args, "--sources", sources], [])
    for site, stems in MODELS.items():
        for name in stems:
            cmd = [sys.executable, HERE.parent / "review.py", sources / (name + ".blend"), "--out", glb,
                   "--blender", blender, "--godot", godot, "--threads", str(threads)]
            if name in RECIPES["rustfield"] or name == "relay_bench":
                cmd.append("--batch-static")
            if name not in RECIPES[site] or name in ("link_chair", "seated_pilot"):
                cmd.append("--require-filterable-uvs")
            for clip in CLIPS.get(name, "").split():
                cmd.extend(["--require-clip", clip])
            yield ("Export and verify " + name, cmd,
                   [glb / (name + suffix) for suffix in (".glb", "_lod1.glb", "_lod2.glb", ".review.json")])


def produce(roots, output, *, blender="blender", godot="godot", threads=2, packed=False, dry_run=False):
    out = output.resolve()
    if output.is_symlink() or out.exists():
        raise FileExistsError(f"Choose a new output directory: {output}")
    if any(out.is_relative_to(p.resolve()) for p in (ROOT, *roots.values())) or any(
            (p / "project.godot").exists() for p in out.parents):
        raise ValueError("Choose an output directory outside the game checkouts")
    if threads < 1:
        raise ValueError("--threads must be positive")
    steps = list(plan(roots, out, blender, godot, threads))
    if not dry_run:
        for flag, tool in (("blender", blender), ("godot", godot)):
            if not shutil.which(tool):
                raise FileNotFoundError(f"Cannot run {tool}. Use --{flag} with the executable path.")
        out.mkdir(parents=True)
        (out / "sources").mkdir()
    for index, (label, cmd, products) in enumerate(steps, 1):
        print(f"[{index}/{len(steps)}] {label}", flush=True)
        if dry_run:
            command = [str(arg) for arg in cmd]
            print(subprocess.list2cmdline(command) if os.name == "nt" else shlex.join(command))
            continue
        try:
            log = run(cmd)
            for path in products:
                if not path.is_file() or not path.stat().st_size:
                    raise FileNotFoundError(f"Missing or empty {path}")
            if not products:
                (out / (label.replace(" ", "-") + ".log")).write_text(log, encoding="utf8")
        except (RuntimeError, OSError) as exc:
            raise RuntimeError(f"{label} failed: {exc}") from exc
    total = sum(map(len, MODELS.values()))
    if dry_run:
        if packed:
            print("Pack both sites under", out / "Models")
        print(f"Plan only. {total} sources and {total * 3} GLBs. No artwork written.")
        return
    files = {site: inputs(out / "glb", site) for site in MODELS}
    if packed:
        # Only publish the shared tree once both packages are complete.
        with tempfile.TemporaryDirectory(dir=out) as temp:
            models = Path(temp) / "Models"
            for site, paths in files.items():
                print("Packed", site, pack(paths, models / site), flush=True)
            models.rename(out / "Models")
    print(f"Verified {total} sources and {total * 3} GLBs in {out}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for key in MODELS:
        parser.add_argument("--" + key, type=Path, default=ROOT, help=f"{key} checkout root (default: this checkout)")
    parser.add_argument("--out", required=True, type=Path, help="new directory outside the projects")
    parser.add_argument("--pack", action="store_true", help="also produce both shared Models folders")
    parser.add_argument("--dry-run", "--plan", action="store_true", help="show commands without running them")
    parser.add_argument("--blender", default=os.getenv("BLENDER", "blender"))
    parser.add_argument("--godot", default=os.getenv("GODOT", "godot"))
    parser.add_argument("--threads", type=int, default=2, help="Blender threads per step (default: 2)")
    args = parser.parse_args()
    try:
        produce({key: getattr(args, key).resolve() for key in MODELS}, args.out, blender=args.blender,
                godot=args.godot, threads=args.threads, packed=args.pack, dry_run=args.dry_run)
    except (OSError, ValueError, RuntimeError) as error:
        parser.error(str(error))
