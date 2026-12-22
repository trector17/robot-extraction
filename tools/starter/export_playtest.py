"""Export the optional starter playtest without changing the standard game."""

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


def stage(folder):
    for name in ("art", "data", "scenes", "scripts"):
        shutil.copytree(ROOT / name, folder / name)
    # Use a dedicated save directory even when launched from a file manager.
    project = (ROOT / "project.godot").read_text(encoding="utf-8")
    project = project.replace("res://scenes/launch.tscn", "res://scenes/starter_playtest.tscn")
    project = project.replace(
        'config/custom_user_dir_name="Scrapline Foundry"',
        'config/custom_user_dir_name="Scrapline Foundry - Phase 1"',
    )
    if 'config/custom_user_dir_name="Scrapline Foundry - Phase 1"' not in project:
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
    parser.add_argument("--output", type=Path, default=ROOT / "build" / "phase1")
    options = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="scrapline-starter-") as directory:
        folder = Path(directory)
        stage(folder)
        engine = [options.godot, "--headless", "--path", str(folder)]
        subprocess.run([*engine, "--import"], check=True)
        for platform, (name, filename) in TARGETS.items():
            if options.target not in (platform, "both"):
                continue
            output = options.output.resolve() / platform / filename
            output.parent.mkdir(exist_ok=True, parents=True)
            subprocess.run([*engine, "--export-release", name, str(output)], check=True)


if __name__ == "__main__":
    main()
