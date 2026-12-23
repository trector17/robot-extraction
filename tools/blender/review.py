"""Export and check Blender assets in isolation. Nothing gets installed into the game."""

import argparse
import hashlib
import json
import math
import os
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent


def run(command, *, godot=False):
    proc = subprocess.run(
        [str(p) for p in command],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        errors="replace",
        check=False,
    )
    if proc.returncode or (godot and any(s in proc.stdout for s in ("ERROR:", "SCRIPT ERROR:"))):
        raise RuntimeError(f"{command[0]} failed ({proc.returncode})\n{proc.stdout[-5000:]}")
    return proc.stdout


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def inspect_glb(path):
    raw = path.read_bytes()
    magic, version, total, length, tag = struct.unpack_from("<4sIII4s", raw)
    if magic != b"glTF" or version != 2 or total != len(raw) or tag != b"JSON":
        raise ValueError(f"{path.name}: invalid GLB header")
    payload = 20 + length
    if payload + 8 > len(raw) or length % 4:
        raise ValueError(f"{path.name}: malformed GLB JSON chunk")
    binary_length, binary_tag = struct.unpack_from("<I4s", raw, payload)
    if binary_tag != b"BIN\x00" or binary_length == 0 or payload + 8 + binary_length != len(raw):
        raise ValueError(f"{path.name}: malformed GLB binary chunk")
    doc = json.loads(raw[20:payload])
    if any("uri" in r for key in ["images", "buffers"] for r in doc.get(key, [])):
        raise ValueError(f"{path.name}: exported an external dependency")
    if doc.get("cameras") or "KHR_lights_punctual" in doc.get("extensions", {}):
        raise ValueError(f"{path.name}: camera or studio light leaked into export")
    triangles = 0
    for node in doc["nodes"]:
        if "mesh" not in node:
            continue
        mesh = doc["meshes"][node["mesh"]]
        for part in mesh["primitives"]:
            if part.get("mode", 4) != 4 or "NORMAL" not in part["attributes"] or "material" not in part:
                raise ValueError(f"{path.name}: expected triangles with materials and normals")
            a = part["attributes"]
            count = doc["accessors"][part.get("indices", a["POSITION"])]["count"]
            if count == 0 or count % 3 != 0:
                raise ValueError(f"{path.name}: invalid triangle list")
            triangles += count // 3
    if not triangles:
        raise ValueError(f"{path.name}: empty GLB")
    return {
        "file_bytes": len(raw),
        "sha256": digest(path),
        "triangles": triangles,
        "textures": len(doc.get("images", [])),
        "skins": len(doc.get("skins", [])),
        "animations": [a.get("name", "") for a in doc.get("animations", [])],
    }


def import_in_godot(godot, sandbox, models):
    (sandbox / "project.godot").write_text(
        'config_version=5\n[application]\nconfig/name="Scrapline Asset Check"\n'
    )
    shutil.copy2(HERE / "inspect_asset.gd", sandbox)
    cmd = [godot, "--headless", "--path", sandbox]
    run([*cmd, "--import"], godot=True)
    log = run([*cmd, "--script", "res://inspect_asset.gd", "--", *models], godot=True)
    for line in log.splitlines():
        if line.startswith("GODOT_REVIEW "):
            return json.loads(line[len("GODOT_REVIEW ") :])
    raise ValueError("Godot didn't return an inspection report")


def verify(record, previous, required):
    file = record["file"]
    glb, game = record["glb"], record["godot"]
    size = game["size_m"]
    source = [b - a for a, b in zip(record["blender_min"], record["blender_max"])]
    if not all(math.isfinite(d) and d > 0 for d in size):
        raise ValueError(f"{file}: degenerate 3D bounds {size}")
    # Axis conversion is (X, Y, Z) -> (X, Z, -Y). Bounds of animated skins
    # can be conservative, so only compare their height in the first pose.
    if glb["skins"] and not math.isclose(size[1], source[2], rel_tol=0.15, abs_tol=0.03):
        raise ValueError(f"{file}: character scale changed on import")
    if not glb["skins"]:
        for i, dim in enumerate((source[0], source[2], source[1])):
            if not math.isclose(size[i], dim, rel_tol=0.08, abs_tol=0.015):
                raise ValueError(f"{file}: axis/scale mismatch. Blender {source}, Godot {size}")
        if abs(game["min_y_m"] - record["blender_min"][2]) > 0.03:
            raise ValueError(f"{file}: pivot moved on import")
    if glb["skins"] and not (game["bones"] and game["skinned_meshes"]):
        raise ValueError(f"{file}: skin lost on import")
    if record["armatures"] and not (glb["skins"] and game["bones"]):
        raise ValueError(f"{file}: missing skeleton or skin")
    if not (required | set(glb["animations"])).issubset(game["animations"]):
        raise ValueError(f"{file}: missing animation, imported {game['animations']}")
    if game["triangles"] != glb["triangles"]:
        raise ValueError(f"{file}: triangle count changed during import")
    if previous:
        if bool(glb["skins"]) != bool(previous["glb"]["skins"]):
            raise ValueError(f"{file}: skinning changed at a distance level")
        if glb["triangles"] >= previous["glb"]["triangles"]:
            raise ValueError(f"{file}: authored LOD did not reduce the triangle count")
        if not all(
            math.isclose(a, b, rel_tol=0.12, abs_tol=0.025) for a, b in zip(size, previous["godot"]["size_m"])
        ):
            raise ValueError(f"{file}: authored LOD has inconsistent bounds")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "source", type=Path, help="Blender file containing ASSET and optional sibling LOD1, LOD2..."
    )
    parser.add_argument(
        "--out", type=Path, required=True, help="External directory for verified review files"
    )
    parser.add_argument("--blender", default=os.getenv("BLENDER", "blender"))
    parser.add_argument("--godot", default=os.getenv("GODOT", "godot"))
    parser.add_argument("--threads", type=int, default=2)
    parser.add_argument(
        "--batch-static",
        action="store_true",
        help="Merge static mesh parts into a single object per LOD at export",
    )
    parser.add_argument(
        "--require-clip", default=[], action="append", help="Named clip expected at every detail level"
    )
    parser.add_argument(
        "--require-filterable-uvs", action="store_true",
        help="Reject textured triangles that sample one UV coordinate at all three corners",
    )
    parser.add_argument("--render", action="store_true", help="Produce a Blender Cycles studio view")
    parser.add_argument(
        "--render-lods",
        action="store_true",
        help="Produce a Cycles view for every detail level with the same framing",
    )
    parser.add_argument("--samples", default=24, type=int)
    parser.add_argument("--width", default=1400, type=int)
    parser.add_argument("--height", default=1050, type=int)
    parser.add_argument("--angle", default=35, type=float)
    parser.add_argument("--elevation", default=14, type=float)
    parser.add_argument("--frame", type=int)
    parser.add_argument(
        "--denoise", action="store_true", help="Requires a Blender build with OpenImageDenoise"
    )
    args = parser.parse_args()
    source = args.source.resolve(strict=True)
    out = args.out.resolve()
    if source.suffix.lower() != ".blend":
        parser.error("Expected a .blend source")
    if any((p / "project.godot").exists() for p in [out, *out.parents]):
        parser.error("Keep review files outside the game project")
    if min(args.width, args.height, args.samples, args.threads) < 1:
        parser.error("Resolution, thread count and sample count must be positive")
    if not math.isfinite(args.angle) or not 0 <= args.elevation <= 90:
        parser.error("Use a finite angle and an elevation from 0 to 90 degrees")
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out, prefix=".checking-") as tmp:
        folder = Path(tmp)
        export = folder / (source.stem + ".glb")
        blender = [
            args.blender,
            "-b",
            "--factory-startup",
            "--disable-autoexec",
            "-t",
            args.threads,
            source,
            "--python-exit-code",
            "1",
            "-P",
        ]
        run(
            [
                *blender,
                HERE / "export_glb.py",
                "--",
                "--output",
                export,
                *(["--batch-static"] if args.batch_static else []),
            ]
        )
        report = json.loads(export.with_suffix(".source.json").read_text())
        report.update(source=source.name, source_sha256=digest(source), stage="review")
        files = []
        for rec in report["models"]:
            path = folder / rec["file"]
            rec["glb"] = inspect_glb(path)
            files.append(path)
        result = import_in_godot(args.godot, folder, [p.name for p in files])
        report["godot"] = result["version"]
        previous = None
        for rec in report["models"]:
            rec["godot"] = result["models"][rec["file"]]
            verify(rec, previous, set(args.require_clip))
            collapsed = rec["godot"]["constant_uv_triangles"]
            if collapsed and args.require_filterable_uvs:
                raise ValueError(f"{rec['file']}: {collapsed} textured triangles have constant UVs")
            previous = rec
            print(rec["file"], json.dumps(rec["godot"]))
        if args.render or args.render_lods:
            preview = folder / (source.stem + ".png")
            cmd = [
                *blender,
                HERE / "studio.py",
                "--",
                "--output",
                preview,
                "--width",
                args.width,
                "--height",
                args.height,
                "--angle",
                args.angle,
                "--elevation",
                args.elevation,
                "--samples",
                args.samples,
            ]
            if args.frame is not None:
                cmd.extend(["--frame", args.frame])
            if args.denoise:
                cmd.append("--denoise")
            previews = [preview]
            if args.render_lods:
                cmd.append("--render-lods")
                previews = [f.with_suffix(".png") for f in files]
            run(cmd)
            for image in previews:
                if not image.is_file():
                    raise RuntimeError(f"Blender did not save {image.name}")
            files.extend(previews)
        manifest = export.with_suffix(".review.json")
        manifest.write_text(json.dumps(report, indent=2) + "\n")
        # No GLBs or previews leave this directory until the whole set passes.
        for path in files + [manifest]:
            path.replace(out / path.name)
        print("Verified", out / manifest.name)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, RuntimeError, OSError, struct.error) as exc:
        sys.exit(str(exc))
