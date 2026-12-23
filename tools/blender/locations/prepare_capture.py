"""Stage a disposable copy for matched Godot captures, without packaging a game."""
from __future__ import annotations

import argparse
from collections.abc import Callable
from pathlib import Path
import shutil
import tempfile

from build_viewer import ART, HERE, stage


def prepare(source: Path, out: Path, site: str, extended: bool = True,
            *, mechanisms: bool = False, customize: Callable[[Path], None] | None = None) -> Path:
    source, out = source.resolve(), out.resolve()
    if out.is_relative_to(source) or out.is_relative_to(HERE.parents[2]) or any(
            (d / "project.godot").exists() for d in (out, *out.parents)):
        raise ValueError("Choose a new directory outside any game project.")
    if out.exists():
        raise FileExistsError(out)
    out.parent.mkdir(parents=True, exist_ok=True)
    # Keep a failed git archive or interrupted copy out of the requested
    # output. A missing companion commit can then be fixed and retried.
    with tempfile.TemporaryDirectory(prefix="capture-", dir=out.parent) as tmp:
        game = Path(tmp) / "game"
        stage(source, game, site, "Linux", extended, mechanisms)
        for filename in ("capture.gd", "capture.tscn"):
            shutil.copyfile(HERE / filename, game / "review" / filename)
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
    args = parser.parse_args()
    print(prepare(args.source, args.out, args.site, not args.first_only, mechanisms=args.mechanisms))
