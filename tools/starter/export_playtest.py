"""Export the optional starter or Parts Lab playtest without changing the standard game."""

import argparse
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TARGETS = {
    "windows": ("Windows Desktop", "Scrapline.exe"),
    "linux": ("Linux", "Scrapline.x86_64"),
}


def stage(folder, catalog=False):
    for name in ("art", "data", "scenes", "scripts"):
        shutil.copytree(ROOT / name, folder / name)
    # Use a dedicated save directory even when launched from a file manager.
    project = (ROOT / "project.godot").read_text(encoding="utf-8")
    entry = "catalog" if catalog else "starter"
    profile = "Catalog" if catalog else "Phase 1"
    scene = f"res://scenes/{entry}_playtest.tscn"
    project = project.replace("res://scenes/launch.tscn", scene)
    project = project.replace(
        'config/custom_user_dir_name="Scrapline Foundry"',
        f'config/custom_user_dir_name="Scrapline Foundry - {profile}"',
    )
    if scene not in project or f'config/custom_user_dir_name="Scrapline Foundry - {profile}"' not in project:
        raise ValueError("Could not isolate playtest saves. Check project.godot.")
    (folder / "project.godot").write_text(project, encoding="utf-8")
    windows = (ROOT / "export_presets.cfg").read_text(encoding="utf-8")
    # Reuse the Windows preset's resource filters. Both desktop platforms
    # can embed the PCK so neither build needs a separate data file.
    linux = windows.split("codesign/enable=", 1)[0]
    linux = linux.replace("preset.0", "preset.1").replace("Windows Desktop", "Linux")
    linux = linux.replace("windows/Scrapline.exe", "linux/Scrapline.x86_64")
    (folder / "export_presets.cfg").write_text(windows + "\n" + linux, encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--target", choices=[*TARGETS, "both"], default="both")
    parser.add_argument("--catalog", action="store_true", help="Launch into the Parts Lab with a separate save.")
    parser.add_argument("--output", type=Path)
    options = parser.parse_args()
    dest = options.output or ROOT / "build" / ("catalog" if options.catalog else "phase1")
    with tempfile.TemporaryDirectory(prefix="scrapline-playtest-") as directory:
        folder = Path(directory)
        stage(folder, options.catalog)
        engine = [options.godot, "--headless", "--path", str(folder)]
        subprocess.run([*engine, "--import"], check=True)
        for platform, (name, filename) in TARGETS.items():
            if options.target not in (platform, "both"):
                continue
            output = dest.resolve() / platform / filename
            output.parent.mkdir(exist_ok=True, parents=True)
            subprocess.run([*engine, "--export-release", name, str(output)], check=True)


if __name__ == "__main__":
    main()
