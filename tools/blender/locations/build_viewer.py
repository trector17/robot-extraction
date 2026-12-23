"""Export one isolated location viewer. The checkout and its export preset stay untouched."""
from __future__ import annotations

import argparse
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from pack_review import pack

ART = {"rustfield": ("freight", "salvage_pallet", "yard_lift"), "hub": ("relay_bench", "shift_tech")}
EXTRAS = {
    "rustfield": ("breakers_heap", "dock_weeds", "yard_wreck", "pipe_skid", "foundry_annex"),
    "hub": ("grid_mechanic", "charge_post", "pilot"),
}
SCENES = {
    "rustfield": ("port_ground", "foundry_field_review", "annex_field_review"),
    "hub": ("grid_field_review", "pilot_field_review", "bay_route_review"),
}
MECHANISMS = {
    "rustfield": ("lift_field_review", ("yard_lift_rig", "salvage_pallet_rig")),
    "hub": ("pod_field_review", ("link_chair", "seated_pilot")),
}
MOTION = {
    "rustfield": ("pump_house_record", "pump_house_playback", "pump_house_drive", "pump_house_chase"),
    "hub": ("pilot_crowd_review", "moving_bay_review"),
}
PRODUCT = {"rustfield": "Rustfield", "hub": "Pilot Bay"}
# The preview uses the resolution/AA controls from the rendering checkout.
# These are staged only in a temporary copy, never in the location checkout.
RENDERING = (
    "scripts/autoload/settings.gd",
    "scripts/visual/post_fx.gd",
    "scripts/visual/night_sky.gd",
    "scripts/visual/surface_mats.gd",
    "scripts/ui/pause_menu.gd",
    "scripts/dev/bug_report.gd",
)


def setting(text: str, key: str, value: str) -> str:
    text, count = re.subn(rf"^{re.escape(key)}=.*$", lambda _: f"{key}={value}", text, flags=re.M)
    if count != 1:
        raise ValueError(f"Expected exactly one {key} in the source configuration")
    return text


def configure(root: Path, site: str, platform: str) -> None:
    """Run only in a new staging directory, before any Godot process starts."""
    title = f"Scrapline Art Review - {PRODUCT[site]}"
    project = root / "project.godot"
    text = project.read_text(encoding="utf8")
    for key, value in {
        "config/name": f'"{title}"',
        "config/description": '"Offline art review"',
        "config/use_custom_user_dir": "true",
        "config/custom_user_dir_name": f'"{title}"',
        "run/main_scene": '"res://review/viewer.tscn"',
    }.items():
        text = setting(text, key, value)
    text = text.replace("[display]", "[display]\n\nwindow/size/window_width_override=1280\n"
                        "window/size/window_height_override=720")
    project.write_text(text, encoding="utf8")
    preset = root / "export_presets.cfg"
    text = preset.read_text(encoding="utf8")
    for key, value in {
        "name": '"Art Review"', "platform": f'"{platform}"',
        "exclude_filter": '""', "export_path": '""',
        "binary_format/embed_pck": "true",
        "application/product_name": f'"{title}"',
        "application/file_description": '"Offline art review"',
    }.items():
        text = setting(text, key, value)
    preset.write_text(text, encoding="utf8")
    for entry in RENDERING:
        target = root / entry
        if target.resolve() != target:
            raise ValueError("Rendering files must be inside the staging tree")
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(HERE.parents[2] / entry, target)
    (root / "review").mkdir()
    for filename in ("viewer.tscn", "viewer.gd", "camera_take.gd", "distances.gd", "display_menu.gd"):
        shutil.copyfile(HERE / filename, root / "review" / filename)

    for filename in ("field_lighting.gd", "review_resources.gd", "foundry_fx.gd", "field_performance.gd"):
        shutil.copyfile(HERE.parents[2] / "tests" / "visual" / filename, root / "review" / filename)


def stage(source: Path, root: Path, site: str, platform: str, extended: bool = False,
          mechanisms: bool = False, motion: bool = False) -> None:
    """Stage the location commit plus the rendering checkout's explicit file list."""
    if motion and not mechanisms:
        raise ValueError("The motion study needs the machinery scenes")
    if mechanisms and not extended:
        raise ValueError("The machinery study needs the extended locations")
    root.mkdir()
    scenes = [site + "_field_review"]
    if extended:
        scenes.extend(SCENES[site])
    if mechanisms:
        scenes.append(MECHANISMS[site][0])
    files = [f"tests/visual/{name}.{ext}" for name in scenes for ext in ("gd", "tscn", "gd.uid")]
    if extended and site == "hub":
        files.extend(("tests/visual/pilot_appearance.gd", "tests/visual/pilot_appearance.gd.uid"))
    if motion:
        scripts = MOTION[site]
        files.extend(f"tests/visual/{name}.{ext}" for name in scripts for ext in ("gd", "gd.uid"))
        files.append(f"tests/visual/{scripts[0]}.tscn")
        if site == "hub":
            # F7 is optional on older F6-compatible commits. Never pick up
            # working-tree files or silently package an incomplete scene.
            timed = [f"tests/visual/timed_bay_review.{ext}" for ext in ("gd", "gd.uid", "tscn")]
            tree = subprocess.run(["git", "-C", str(source), "ls-tree", "--name-only", "HEAD", "--", *timed],
                                  check=True, capture_output=True, text=True)
            committed = set(tree.stdout.splitlines())
            if committed and committed != set(timed):
                raise FileNotFoundError("Incomplete committed timed_bay_review scene")
            if committed:
                files.extend(timed)
    archive = root.parent / "resources.zip"
    if archive.exists() or archive.is_symlink():
        raise FileExistsError(archive)
    subprocess.run(["git", "-C", str(source), "archive", "-o", str(archive), "HEAD", "--",
                    "project.godot", "export_presets.cfg", "scripts", "scenes", "art", "data",
                    *files], check=True)
    with zipfile.ZipFile(archive) as package:
        package.extractall(root)
    if motion:
        for filename in files:
            if not (root / filename).is_file():
                raise FileNotFoundError(f"Missing committed motion dependency: {filename}")
        if site == "rustfield":
            for filename in ("pump_drive.gd", "pump_drive.tscn"):
                shutil.copyfile(HERE / filename, root / "tests" / "visual" / filename)
    configure(root, site, platform)


def inputs(models: Path, site: str, extended: bool, mechanisms: bool = False) -> list[Path]:
    names = ART[site] + (EXTRAS[site] if extended else ())
    if mechanisms:
        if not extended:
            raise ValueError("The machinery study needs the extended locations")
        names += MECHANISMS[site][1]
    paths = [models / (name + suffix + ".glb") for name in names for suffix in ("", "_lod1", "_lod2")]
    if extended and site == "rustfield":
        paths.append(models / "apron.png")
    for path in paths:
        if not path.is_file():
            raise FileNotFoundError(path)
    return paths


def run_engine(godot: str, root: Path, *command: str) -> None:
    proc = subprocess.run([godot, "--headless", "--path", str(root), *command],
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=600)
    if proc.returncode or "ERROR:" in proc.stdout:
        raise RuntimeError(proc.stdout)


def record_drive(godot: str, root: Path, models: Path) -> None:
    """Record only in a fresh staging area, after editor import and before export."""
    tracks = root.parent / "pump_tracks.res"
    target = root / "review" / tracks.name
    if any(p.exists() or p.is_symlink() for p in (target, tracks)):
        raise FileExistsError("Use a fresh working directory for the recording")
    run_engine(godot, root, "--single-threaded-scene", "--fixed-fps", "60",
               "res://tests/visual/pump_house_record.tscn", "--", f"--models={models}", f"--out={tracks}")
    if tracks.is_symlink() or not tracks.is_file() or not tracks.stat().st_size:
        raise RuntimeError("The drive recorder did not produce a native animation library")
    tracks.rename(target)
    # Only the playback script needs to ship. These are disposable git archive copies.
    for stem in MOTION["rustfield"]:
        if stem != "pump_house_playback":
            for ext in ("gd", "gd.uid", "tscn"):
                (root / "tests" / "visual" / (stem + "." + ext)).unlink(missing_ok=True)


def export(source: Path, models: Path, site: str, out: Path, platform: str,
           godot: str, extended: bool = False, mechanisms: bool = False, motion: bool = False) -> Path:
    source, models, out = source.resolve(), models.resolve(), out.resolve()
    paths = inputs(models, site, extended, mechanisms)
    if any(out.is_relative_to(p) for p in (source, HERE.parents[2], models)) or any(
            (p / "project.godot").is_file() for p in [out, *out.parents]):
        raise ValueError("Choose a fresh output directory outside both projects and the GLB directory")
    suffix = ".exe" if platform == "Windows Desktop" else ".x86_64"
    target = out / (PRODUCT[site] + suffix)
    folder = out / "Models" / site
    if folder.resolve() != folder or target.exists() or target.is_symlink() or folder.exists() or folder.is_symlink():
        raise FileExistsError("Review files already exist. Choose a fresh output directory")
    with tempfile.TemporaryDirectory(prefix="field-review-") as staging_dir:
        root = Path(staging_dir) / "game"
        stage(source, root, site, platform, extended, mechanisms, motion)
        program = root.parent / target.name
        run_engine(godot, root, "--import")
        if motion and site == "rustfield":
            record_drive(godot, root, models)
        run_engine(godot, root, "--export-release", "Art Review", str(program))
        if not program.is_file():
            raise RuntimeError("Missing embedded review executable")
        print(pack([p for p in paths if p.suffix == ".glb"], folder))
        try:
            for p in paths:
                if p.suffix == ".png":
                    shutil.copyfile(p, folder / p.name)
            shutil.copy2(program, target)
        except OSError:
            shutil.rmtree(folder)
            raise
    return target


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--site", choices=ART, required=True)
    parser.add_argument("--source", required=True, type=Path, help="game checkout containing the committed field scene")
    parser.add_argument("--models", required=True, type=Path, help="directory with the external full, middle and far GLBs")
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--extended", action="store_true", help="include all core studies for this site")
    parser.add_argument("--mechanisms", action="store_true", help="add the lift or link pod to the extended studies")
    parser.add_argument("--motion", action="store_true", help="include the machinery and moving traffic or drive studies")
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--platform", choices=("Windows Desktop", "Linux"), default="Windows Desktop")
    args = parser.parse_args()
    mechanisms = args.mechanisms or args.motion
    print(export(args.source.resolve(), args.models.resolve(), args.site, args.out.resolve(),
                 args.platform, args.godot, args.extended or mechanisms, mechanisms, args.motion))


if __name__ == "__main__":
    main()
