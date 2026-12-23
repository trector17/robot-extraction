"""Copy verified Blender GLBs into a smaller review folder with shared PNGs/JPEGs."""

import argparse
import hashlib
import json
import struct
import tempfile
from collections import Counter
from pathlib import Path


def _read(data: bytes) -> tuple[dict, bytes]:
    if len(data) < 28:
        raise ValueError("truncated GLB")
    magic, version, total, size, kind = struct.unpack_from("<4sIII4s", data)
    end = 20 + size
    if (magic, version, total, kind) != (b"glTF", 2, len(data), b"JSON") or size % 4 or end + 8 > total:
        raise ValueError("invalid GLB header")
    length, kind = struct.unpack_from("<I4s", data, end)
    if kind != b"BIN\0" or length % 4 or end + 8 + length != total:
        raise ValueError("expected one binary chunk")
    doc = json.loads(data[20:end])
    buffers = doc.get("buffers", [])
    if len(buffers) != 1 or "uri" in buffers[0] or not 0 <= length - buffers[0]["byteLength"] <= 3:
        raise ValueError("expected one embedded buffer")
    # Only standard accessors and images may refer to buffer views here.
    for ext in doc.get("extensionsUsed", []):
        if not ext.startswith("KHR_materials_") and ext not in {"KHR_texture_transform", "KHR_mesh_quantization"}:
            raise ValueError(f"unsupported extension {ext}")
    return doc, data[end + 8 : end + 8 + buffers[0]["byteLength"]]


def _declare_vertex_strides(doc: dict) -> bool:
    """Describe Blender's tightly packed ARRAY_BUFFERs without rewriting their bytes."""
    views = doc.get("bufferViews", [])
    accessors = doc.get("accessors", [])
    attributes = {index for mesh in doc.get("meshes", []) for primitive in mesh["primitives"]
                  for index in primitive["attributes"].values()}
    references = Counter()
    for accessor in accessors:
        sparse = accessor.get("sparse", {})
        for entry in (accessor, sparse.get("indices", {}), sparse.get("values", {})):
            if "bufferView" in entry:
                references[entry["bufferView"]] += 1
    widths = {5120: 1, 5121: 1, 5122: 2, 5123: 2, 5126: 4}
    components = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}
    changed = False
    for index, accessor in enumerate(accessors):
        if index not in attributes or "sparse" in accessor or accessor.get("byteOffset", 0):
            continue
        slot = accessor.get("bufferView")
        if slot is None or not 0 <= slot < len(views) or references[slot] != 1:
            continue
        view = views[slot]
        if view.get("target") != 34962 or "byteStride" in view:
            continue
        stride = widths.get(accessor["componentType"], 0) * components.get(accessor["type"], 0)
        # Vertex attributes must be four-byte aligned. Never infer padding.
        if stride and stride % 4 == 0 and stride * accessor["count"] == view["byteLength"]:
            view["byteStride"] = stride
            changed = True
    return changed


def _write(doc: dict, binary: bytes | bytearray) -> bytes:
    body = json.dumps(doc, separators=(",", ":")).encode()
    body += b" " * (-len(body) % 4)
    binary = bytes(binary) + b"\0" * (-len(binary) % 4)
    header = struct.pack("<4sIII4s", b"glTF", 2, 28 + len(body) + len(binary), len(body), b"JSON")
    return header + body + struct.pack("<I4s", len(binary), b"BIN\0") + binary


def _extract(data: bytes, folder: Path) -> bytes:
    doc, binary = _read(data)
    changed = _declare_vertex_strides(doc)
    if not doc.get("images"):
        return _write(doc, binary) if changed else data
    views = doc["bufferViews"]

    def payload(index):
        if not 0 <= index < len(views):
            raise ValueError("invalid buffer view")
        view = views[index]
        start, length = view.get("byteOffset", 0), view["byteLength"]
        if view["buffer"] != 0 or start < 0 or length <= 0 or start + length > len(binary):
            raise ValueError("buffer view outside binary chunk")
        return binary[start : start + length]

    image_views = set()
    for image in doc["images"]:
        if "uri" in image or "bufferView" not in image:
            raise ValueError("expected embedded images")
        index = image.pop("bufferView")
        content = payload(index)
        image_views.add(index)
        if image.get("mimeType") == "image/png" and content.startswith(b"\x89PNG\r\n\x1a\n"):
            suffix = ".png"
        elif image.get("mimeType") == "image/jpeg" and content.startswith(b"\xff\xd8\xff"):
            suffix = ".jpg"
        else:
            raise ValueError("expected PNG or JPEG content matching the declared type")
        name = hashlib.sha256(content).hexdigest() + suffix
        image["uri"] = "Textures/" + name
        path = folder / "Textures" / name
        if not path.exists():
            path.write_bytes(content)

    # Blender interleaves image and geometry views. Re-align retained views
    # without touching attribute, index, animation or skin data.
    compact = bytearray()
    kept = []
    remap = {}
    for index, view in enumerate(views):
        if index in image_views:
            continue
        chunk = payload(index)
        remap[index] = len(kept)
        kept.append({**view, "byteOffset": len(compact)})
        compact.extend(chunk)
        compact.extend(b"\0" * (-len(compact) % 4))
    for accessor in doc["accessors"]:
        sparse = accessor.get("sparse", {})
        for entry in (accessor, sparse.get("indices", {}), sparse.get("values", {})):
            if "bufferView" in entry:
                if entry["bufferView"] not in remap:
                    raise ValueError("accessor references an image or missing view")
                entry["bufferView"] = remap[entry["bufferView"]]
    doc["bufferViews"] = kept
    doc["buffers"][0]["byteLength"] = len(compact)
    return _write(doc, compact)


def pack(inputs: list[Path], destination: Path) -> dict[str, int]:
    """Write to a new or empty external folder. Returns counts and file sizes in bytes."""
    if not inputs or any(path.suffix.lower() != ".glb" for path in inputs):
        raise ValueError("select one or more .glb files")
    if len({path.name.casefold() for path in inputs}) != len(inputs):
        raise ValueError("duplicate GLB filename")
    target = destination.resolve()
    if any((d / "project.godot").exists() for d in (target, *target.parents)):
        raise ValueError("keep the review outside the game project")
    if target.exists() and (not target.is_dir() or any(target.iterdir())):
        raise ValueError("expected a new or empty destination")
    target.parent.mkdir(parents=True, exist_ok=True)
    original = 0
    with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
        folder = Path(tmp) / "models"
        textures = folder / "Textures"
        textures.mkdir(parents=True)
        for source in inputs:
            data = source.read_bytes()
            original += len(data)
            try:
                (folder / source.name).write_bytes(_extract(data, folder))
            except (KeyError, TypeError, ValueError) as error:
                raise ValueError(f"{source.name}: {error}") from error
        count = len(list(textures.iterdir()))
        packed = sum(p.stat().st_size for p in folder.rglob("*") if p.is_file())
        if target.exists():
            target.rmdir()  # Windows can only rename onto an absent directory.
        folder.rename(target)
    return {"models": len(inputs), "textures": count, "input_bytes": original, "output_bytes": packed}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inputs", type=Path, nargs="+")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    try:
        print(json.dumps(pack(args.inputs, args.out)))
    except (OSError, ValueError) as error:
        parser.error(str(error))
