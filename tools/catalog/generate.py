"""Build individual, swappable catalog models with Blender 4.3+.

Usage: blender -b -t 4 --factory-startup --python-exit-code 1 -P tools/catalog/generate.py -- brawler_hull walker_legs
A slot name selects all its non-starter parts. Omit selection for all.
"""

import argparse
import importlib
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path[:0] = [str(HERE), str(HERE.parent / "starter")]

import bpy
import kit
import workshop as w
from catalog_data import ROOT, STARTER, parts


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("selection", nargs="*")
    parser.add_argument("--draft", action="store_true", help="Skip contact shadows")
    parser.add_argument("--output", type=Path, default=ROOT / "art/robots/catalog")
    parser.add_argument("--missing", action="store_true")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else [])
    items = {k: v for k, v in parts().items() if k not in STARTER}
    unknown = set(args.selection) - set(items) - {item["slot"] for item in items.values()}
    if unknown:
        parser.error("Unknown parts or slots: " + ", ".join(sorted(unknown)))
    w.font.use_fake_user = True
    jobs = [p for p in items.values() if not args.selection or {p["slot"], p["id"]}.intersection(args.selection)]
    for i, p in enumerate(jobs, 1):
        name = p["id"]
        w.OUT = args.output / p["slot"]
        if args.missing and (w.OUT / (name + ".glb")).is_file():
            continue
        w.OUT.mkdir(parents=True, exist_ok=True)
        print("BUILD", i, "/", len(jobs), p["slot"], name, flush=True)
        kit.begin(p)
        module = importlib.import_module("make_" + p["slot"])
        module.build(p)
        w.export(name, not args.draft, kit.link_instances)
        # Contact bakes and materials belong to a single part, including
        # when many different finishes are generated in one Blender run.
        bpy.data.orphans_purge(do_recursive=True)


if __name__ == "__main__":
    main()
