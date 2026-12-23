"""Stage a disposable copy for matched Godot captures, without packaging a game."""
from __future__ import annotations

import argparse
from collections.abc import Callable
from pathlib import Path
import shutil
import tempfile

from build_viewer import ART, HERE, record_drive, run_engine, stage


def prepare(source: Path, out: Path, site: str, extended: bool = True,
            *, mechanisms: bool = False, customize: Callable[[Path], None] | None = None,
            motion: bool = False, models: Path | None = None, godot: str = "godot") -> Path:
    source, out = source.resolve(), out.resolve()
    if out.is_relative_to(source) or out.is_relative_to(HERE.parents[2]) or any(
            (d / "project.godot").exists() for d in (out, *out.parents)):
        raise ValueError("Choose a new directory outside any game project.")
    if out.exists():
        raise FileExistsError(out)
    if motion and site == "rustfield":
        if models is None:
            raise ValueError("The drive recorder needs the external models directory")
        models = models.resolve()
        if out.is_relative_to(models):
            raise ValueError("Keep the capture staging area separate from the models")
        if not (models / "foundry_annex.glb").is_file():
            raise FileNotFoundError(models / "foundry_annex.glb")
    out.parent.mkdir(parents=True, exist_ok=True)
    # Keep a failed git archive or interrupted copy out of the requested
    # output. A missing companion commit can then be fixed and retried.
    with tempfile.TemporaryDirectory(prefix="capture-", dir=out.parent) as tmp:
        game = Path(tmp) / "game"
        if motion:
            stage(source, game, site, "Linux", extended, True, True)
        else:
            stage(source, game, site, "Linux", extended, mechanisms)
        for filename in ("capture.gd", "capture.tscn"):
            shutil.copyfile(HERE / filename, game / "review" / filename)
        if motion and site == "rustfield":
            run_engine(godot, game, "--import")
            record_drive(godot, game, models)
        if customize is not None:
            customize(game)
        out.mkdir()
        game.rename(out / "game")
    return out / "game"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--site", choices=ART, required=True)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--mechanisms", action="store_true", help="include the animated lift or link pod")
    modes.add_argument("--first-only", action="store_true", help="use only the base scene and its art")
    modes.add_argument("--motion", action="store_true", help="include the machinery and the crossing or traffic study")
    parser.add_argument("--models", type=Path, help="model directory for the Rustfield drive recording")
    parser.add_argument("--godot", default="godot")
    args = parser.parse_args()
    print(prepare(args.source, args.out, args.site, not args.first_only, mechanisms=args.mechanisms,
                  motion=args.motion, models=args.models, godot=args.godot))
