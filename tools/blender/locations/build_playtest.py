"""Stage or export the private game playtest beside both existing district model folders."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

from build_districts import inputs
from build_viewer import HERE, RENDERING, run_engine, setting
from pack_review import _read

TITLE = "Scrapline District Playtest"
GAME = ("project.godot", "export_presets.cfg", "scripts", "scenes", "data", "art")
# Runtime differences are opt-in by file. A new or overlapping change requires review.
OWNERS = (
    set(RENDERING),
    {"scripts/deploy/" + name + ".gd" for name in (
        "deploy_world", "world_gen", "rustfield_art", "rustfield_districts",
        "rustfield_fittings", "rustfield_port", "rustfield_sites", "rustfield_pack", "rustfield_clearance",
        "rustfield_palette")} | {"scripts/deploy/rustfield_palette.gdshader"},
    {"scripts/hub/" + name + ".gd" for name in (
        "hub", "pilot_model", "plaza_life/plaza_crowd", "visual/district_models",
        "visual/district_motion", "visual/hub_district_art", "visual/pilot_appearance",
        "vendors/broker_counter")},
)


def manifest(models: Path) -> dict[str, str]:
    """Pin the packed GLBs and just their referenced, content-named image files."""
    result = {}
    for site in ("hub", "rustfield"):
        if not (models / site).is_dir():
            raise FileNotFoundError(models / site)
        for path in inputs(models, site):
            if path.resolve() != path:
                raise ValueError(f"Expected local models: {path}")
            data = path.read_bytes()
            doc, _ = _read(data)
            if not doc.get("meshes"):
                raise ValueError(f"Missing geometry: {path}")
            result[f"{site}/{path.name}"] = hashlib.sha256(data).hexdigest()
            for image in doc.get("images", []):
                uri = image.get("uri", "")
                if not re.fullmatch(r"Textures/[0-9a-f]{64}\.(png|jpg)", uri):
                    raise ValueError(f"Use packed viewer assets: {path}")
                relative = f"{site}/{uri}"
                if relative not in result:
                    picture = models / relative
                    if picture.resolve() != picture or hashlib.sha256(picture.read_bytes()).hexdigest() != picture.stem:
                        raise ValueError(f"Changed or non-local texture: {picture}")
                    result[relative] = picture.stem
    return result


def snapshot(source: Path) -> tuple[str, dict[str, str]]:
    git = ["git", "-C", str(source)]
    sha = subprocess.check_output([*git, "rev-parse", "--verify", "HEAD^{commit}"], text=True).strip()
    tree = subprocess.check_output([*git, "ls-tree", "-rz", sha, "--", *GAME]).decode()
    files = {}
    for entry in tree.split("\0")[:-1]:
        meta, path = entry.split("\t", 1)
        if not meta.startswith(("100644 blob ", "100755 blob ")):
            raise ValueError(f"Non-regular project file: {path}")
        files[path] = meta
    return sha, files


def overlays(trees: list[dict[str, str]]) -> list[list[str]]:
    """The two non-owners must agree, including absence of newly introduced files."""
    chosen = [list(GAME), [], []]
    for path in sorted(set().union(*trees)):
        versions = [tree.get(path) for tree in trees]
        if len(set(versions)) == 1:
            continue
        owner = next((i for i, paths in enumerate(OWNERS) if path.removesuffix(".uid") in paths), None)
        if owner is None or not versions[owner] or len({v for i, v in enumerate(versions) if i != owner}) != 1:
            raise ValueError(f"Unexpected or conflicting runtime change: {path}")
        if owner:
            chosen[owner].append(path)
    return chosen


def patch(path: Path, before: str, after: str) -> None:
    text = path.read_text(encoding="utf8")
    if text.count(before) != 1:
        raise ValueError(f"Expected exactly one playtest hook in {path.name}")
    path.write_text(text.replace(before, after), encoding="utf8")


def stage(sources: tuple[Path, ...], game: Path, files: dict[str, str]) -> None:
    snapshots = [snapshot(path) for path in sources]
    paths = overlays([tree for _, tree in snapshots])
    game.mkdir()
    for index, (source, (sha, _), entries) in enumerate(zip(sources, snapshots, paths)):
        print(("Rendering", "Rustfield", "Hub")[index], sha)
        if not entries:
            continue
        archive = game.parent / f"{index}.zip"
        subprocess.run(["git", "-C", str(source), "archive", "-o", str(archive), sha, "--", *entries], check=True)
        with zipfile.ZipFile(archive) as package:
            package.extractall(game)
    project = game / "project.godot"
    config = project.read_text(encoding="utf8")
    if 'run/main_scene="res://scenes/launch.tscn"' not in config:
        raise ValueError("Expected the normal launch scene")
    for key in ("config/name", "config/custom_user_dir_name"):
        config = setting(config, key, f'"{TITLE}"')
    project.write_text(setting(config, "config/use_custom_user_dir", "true"), encoding="utf8")
    preset = game / "export_presets.cfg"
    options = setting(preset.read_text(encoding="utf8"), "binary_format/embed_pck", "true")
    preset.write_text(setting(options, "application/product_name", f'"{TITLE}"'), encoding="utf8")
    patch(project, "[autoload]", '[autoload]\nPlaytestModels="*res://playtest_models.gd"')
    script = (HERE / "playtest_models.gd").read_text(encoding="utf8")
    if script.count("const FILES := {}") != 1:
        raise ValueError("Missing playtest manifest hook")
    with (game / "playtest_models.gd").open("x", encoding="utf8") as out:
        out.write(script.replace("const FILES := {}", "const FILES := " + json.dumps(files, indent="\t")))
    for path, prefix in (("hub/hub.gd", "for option in "),
                         ("deploy/deploy_world.gd", "DistrictPack.requested(map_id, ")):
        patch(game / "scripts" / path, prefix + "OS.get_cmdline_user_args()", prefix + "PlaytestModels.options")


def build(rustfield: Path, hub: Path, destination: Path, models: Path | None = None,
          export: bool = False, godot: str = "godot") -> Path:
    sources = (HERE.parents[2], rustfield.resolve(), hub.resolve())
    dest = destination.resolve()
    shared = (models or dest / "Models").resolve()
    target = dest / (TITLE + ".exe" if export else "game")
    if export and shared != dest / "Models":
        raise ValueError("Export beside the shared Models folder")
    if any(dest.is_relative_to(root) for root in (*sources, shared)) or any(
            (p / "project.godot").exists() for p in (dest, *dest.parents)):
        raise ValueError("Use a separate staging or distribution folder")
    if target.exists() or target.is_symlink():
        raise FileExistsError(target)
    files = manifest(shared)
    dest.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="district-playtest-", dir=dest) as scratch:
        game = Path(scratch) / "game"
        stage(sources, game, files)
        program = game
        if export:
            program = Path(scratch) / target.name
            run_engine(godot, game, "--import")
            run_engine(godot, game, "--export-release", "Windows Desktop", str(program))
            if not program.is_file() or program.is_symlink() or not program.stat().st_size:
                raise RuntimeError("Expected an embedded Windows executable")
        if target.exists() or target.is_symlink():
            raise FileExistsError(target)
        program.rename(target)
    return target


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--rustfield", type=Path, required=True)
    cli.add_argument("--hub", type=Path, required=True)
    cli.add_argument("--models", type=Path, help="packed Models root for editor staging")
    cli.add_argument("--godot", default="godot")
    mode = cli.add_mutually_exclusive_group(required=True)
    mode.add_argument("--stage", type=Path)
    mode.add_argument("--out", type=Path)
    args = cli.parse_args()
    try:
        print(build(args.rustfield, args.hub, args.stage or args.out, args.models, bool(args.out), args.godot))
    except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError) as exc:
        cli.error(str(exc))
