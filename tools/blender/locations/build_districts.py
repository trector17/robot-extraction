"""Stage an isolated district viewer or export a standalone one-site review."""
from __future__ import annotations

import argparse
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile

from build_viewer import HERE, configure, pack, run_engine, setting

TITLES = {"rustfield": "Rustfield Districts", "hub": "Hub Districts"}
MODELS = {
    "rustfield": ("yard_lift", "salvage_pallet", "freight", "yard_wreck", "pipe_skid",
                  "breakers_heap", "dock_weeds", "foundry_annex", "town_substation",
                  "pike_filter", "redline_checkpoint", "scrap_winch", "crusher_rolls", "vault_lock"),
    "hub": ("pilot", "shift_tech", "grid_mechanic", "charge_post", "relay_bench", "link_chair",
            "seated_pilot", "food_truck", "skewer_stand", "arcade_cabinet", "casino_portal",
            "speaker_stack", "station_clock", "bridge_hoist", "ring_emblem", "parts_case", "vendor_rack"),
}
COMMON = {"display_menu.gd", "field_performance.gd"}
VISUAL = ("district_assets.gd", "district_lighting.gd", "review_resources.gd")
SCRIPTS = ("district_hud.gd", "district_viewer.gd", "district_viewer.tscn")


def inputs(models: Path, site: str) -> list[Path]:
    folder = models / site if (models / site).is_dir() else models
    paths = [folder / f"{stem}{suffix}.glb" for stem in MODELS[site]
             for suffix in ("", "_lod1", "_lod2")]
    missing = [p.name for p in paths if not p.is_file() or not p.stat().st_size]
    if missing:
        raise FileNotFoundError(f"{site} in {folder}: missing or empty {len(missing)} of {len(paths)} GLBs"
                                f"\n" + "\n".join(missing))
    return paths


def stage(source: Path, root: Path, site: str, platform: str, capture: bool) -> None:
    """Only call in a disposable directory. Include one host scene from one commit."""
    scene = f"tests/visual/{site}_district_review"
    files = [scene + ext for ext in (".tscn", ".gd", ".gd.uid")]
    root.mkdir()
    archive = root.parent / "district.zip"
    subprocess.run(["git", "-C", str(source), "archive", "-o", str(archive), "HEAD", "--",
                    "project.godot", "export_presets.cfg", "scripts", "scenes", "art", "data", *files],
                   check=True)
    with zipfile.ZipFile(archive) as package:
        package.extractall(root)
    for path in files:
        if not (root / path).is_file():
            raise FileNotFoundError(f"Missing committed district dependency: {path}")
    # Reuse the rendering checkout's explicit overlay list and window presets.
    # The legacy viewer, takes and recorder do not ship in the district package.
    configure(root, site, platform)
    review = root / "review"
    for path in review.iterdir():
        if path.name not in COMMON:
            path.unlink()
    for filename in VISUAL:
        shutil.copyfile(HERE.parents[2] / "tests" / "visual" / filename, root / "tests" / "visual" / filename)
    for filename in SCRIPTS + (("district_capture.gd", "district_capture.tscn") if capture else ()):
        shutil.copyfile(HERE / filename, review / filename)
    title = f"Scrapline Review - {TITLES[site]}"
    project = root / "project.godot"
    config = project.read_text(encoding="utf8")
    for key in ("config/name", "config/custom_user_dir_name"):
        config = setting(config, key, f'"{title}"')
    config = setting(config, "run/main_scene", '"res://review/district_viewer.tscn"')
    project.write_text(config, encoding="utf8")
    preset = root / "export_presets.cfg"
    config = preset.read_text(encoding="utf8")
    for key in ("application/product_name", "application/file_description"):
        config = setting(config, key, f'"{title}"')
    preset.write_text(config, encoding="utf8")


def prepare(source: Path, site: str, destination: Path, models: Path | None = None,
            platform: str = "Windows Desktop", godot: str = "godot", export: bool = False) -> Path:
    source, dest = source.resolve(), destination.resolve()
    folder = models.resolve() if models else None
    if export and not folder:
        raise ValueError("Export needs --models with the original Blender GLBs")
    if any(dest.is_relative_to(p) for p in (source, HERE.parents[2], folder) if p) or any(
            (p / "project.godot").exists() for p in (dest, *dest.parents)):
        raise ValueError("Choose a destination outside the models and projects")
    suffix = ".exe" if platform == "Windows Desktop" else ".x86_64"
    target = dest / (TITLES[site] + suffix)
    art = dest / "Models" / site
    for path in ((target, art) if export else (dest,)):
        if path.exists() or path.is_symlink() or path.resolve() != path:
            raise FileExistsError(f"Choose a fresh destination: {path}")
    paths = inputs(folder, site) if folder else []
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="district-review-", dir=dest.parent) as tmp:
        working = Path(tmp)
        game = working / "game"
        stage(source, game, site, platform, not export)
        if not export:
            dest.mkdir()
            game.rename(dest / "game")
            return dest / "game"
        program = working / target.name
        packed = working / "packed"
        print(pack(paths, packed))
        run_engine(godot, game, "--import")
        run_engine(godot, game, "--export-release", "Art Review", str(program))
        if not program.is_file() or not program.stat().st_size:
            raise RuntimeError("Missing district viewer executable")
        art.parent.mkdir(parents=True, exist_ok=True)
        packed.rename(art)
        try:
            program.rename(target)
        except OSError:
            shutil.rmtree(art)
            raise
        return target


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--site", choices=MODELS, required=True)
    parser.add_argument("--source", type=Path, help="location checkout at the desired commit")
    parser.add_argument("--models", type=Path, help="external GLBs, flat or in a site subdirectory")
    parser.add_argument("--platform", choices=("Windows Desktop", "Linux"), default="Windows Desktop")
    parser.add_argument("--godot", default="godot")
    output = parser.add_mutually_exclusive_group(required=True)
    output.add_argument("--stage", type=Path, help="new directory for a temporary editor project")
    output.add_argument("--out", type=Path, help="distribution directory for a standalone viewer")
    output.add_argument("--inventory", action="store_true", help="check only this site's GLB filenames")
    args = parser.parse_args()
    try:
        if args.inventory:
            if not args.models:
                parser.error("Inventory needs --models")
            print(args.site, len(inputs(args.models, args.site)), "non-empty GLBs")
        else:
            if not args.source:
                parser.error("Staging and export need --source")
            print(prepare(args.source, args.site, args.stage or args.out, args.models,
                          args.platform, args.godot, bool(args.out)))
    except (OSError, ValueError) as exc:
        parser.error(str(exc))
