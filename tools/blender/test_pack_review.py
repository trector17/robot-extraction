"""Test the optional review packer with tiny generated PNG and JPEG models."""

import json
import os
import struct
import subprocess
import tempfile
import unittest
from pathlib import Path

from pack_review import _declare_vertex_strides, _read, _write, pack

HERE = Path(__file__).resolve().parent


def model(image: bytes, kind: str, endpoint=1.0) -> bytes:
    binary = bytearray()
    views = []

    def append(chunk):
        views.append({"buffer": 0, "byteOffset": len(binary), "byteLength": len(chunk)})
        binary.extend(chunk)
        binary.extend(b"\0" * (-len(binary) % 4))

    append(struct.pack("<9f", 0, 0, 0, 1, 0, 0, 0, 1, 0))
    append(image)  # Removing this must also remap the UVs and animation.
    append(struct.pack("<6f", 0, 0, 1, 0, 0, 1))
    append(struct.pack("<2f", 0, 1))
    append(struct.pack("<6f", 0, 0, 0, 0, endpoint, 0))
    doc = {
        "asset": {"version": "2.0"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"name": "Tile", "mesh": 0}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "TEXCOORD_0": 1}, "material": 0}]}],
        "materials": [{"pbrMetallicRoughness": {"baseColorTexture": {"index": 0}}}],
        "textures": [{"source": 0}],
        "images": [{"bufferView": 1, "mimeType": kind}],
        "buffers": [{"byteLength": len(binary)}],
        "bufferViews": views,
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3",
             "min": [0, 0, 0], "max": [1, 1, 0]},
            {"bufferView": 2, "componentType": 5126, "count": 3, "type": "VEC2"},
            {"bufferView": 3, "componentType": 5126, "count": 2, "type": "SCALAR", "min": [0], "max": [1]},
            {"bufferView": 4, "componentType": 5126, "count": 2, "type": "VEC3"},
        ],
        "animations": [{"name": "Lift", "samplers": [{"input": 2, "output": 3}],
                        "channels": [{"sampler": 0, "target": {"node": 0, "path": "translation"}}]}],
    }
    body = json.dumps(doc).encode()
    body += b" " * (-len(body) % 4)
    header = struct.pack("<4sIII4s", b"glTF", 2, 28 + len(body) + len(binary), len(body), b"JSON")
    return header + body + struct.pack("<I4s", len(binary), b"BIN\0") + binary


class Pack(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="review models ")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.target = self.root / "smaller copy"
        self.project = self.root / "test project"
        self.project.mkdir()
        (self.project / "project.godot").write_text("config_version=5\n")

    def godot(self, script, *args, code=0):
        result = subprocess.run(
            [os.getenv("GODOT", "godot"), "--headless", "--path", self.project, "--script", script, "--", *args],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=60,
        )
        self.assertEqual(result.returncode, code, result.stdout)
        if code == 0:
            self.assertNotIn("ERROR:", result.stdout)
        return result.stdout

    def test_shared_images_and_runtime_import(self):
        writer = self.project / "images.gd"
        writer.write_text("""extends SceneTree
func _initialize():
    var image := Image.create(4, 4, false, Image.FORMAT_RGB8)
    image.fill(Color.TEAL)
    image.save_png("res://tile.png")
    image.save_jpg("res://tile.jpg")
    quit()
""")
        self.godot(writer)
        png = (self.project / "tile.png").read_bytes()
        jpg = (self.project / "tile.jpg").read_bytes()
        originals = [model(png, "image/png"), model(png, "image/png", 2), model(jpg, "image/jpeg")]
        inputs = [self.root / f"tile {i}.glb" for i in range(3)]
        for path, content in zip(inputs, originals, strict=True):
            path.write_bytes(content)
        self.target.mkdir()
        stats = pack(inputs, self.target)
        self.assertEqual(stats["textures"], 2)
        self.assertCountEqual([p.read_bytes() for p in (self.target / "Textures").iterdir()], [png, jpg])
        self.assertEqual([p.read_bytes() for p in inputs], originals)
        check = HERE / "compare_packed.gd"
        report = self.godot(check, self.target, *inputs)
        self.assertEqual(report.count('textures=1 clips=["Lift"]'), 3)
        # Same image and geometry, different animation key.
        (self.target / inputs[0].name).write_bytes((self.target / inputs[1].name).read_bytes())
        self.assertIn("changed clips", self.godot(check, self.target, *inputs, code=1))

    def test_tightly_packed_attributes_survive_image_extraction(self):
        doc, binary = _read(model(b"\x89PNG\r\n\x1a\n", "image/png"))
        for index in (0, 2):
            doc["bufferViews"][index]["target"] = 34962
        tile = self.root / "tile.glb"
        tile.write_bytes(_write(doc, binary))
        pack([tile], self.target)
        packed, data = _read((self.target / tile.name).read_bytes())
        self.assertEqual([v.get("byteStride") for v in packed["bufferViews"]], [12, 8, None, None])
        self.assertEqual(data, binary[:36] + binary[44:])
        self.assertFalse(_declare_vertex_strides(packed))

    def test_textureless_skin_and_existing_interleaved_layout(self):
        doc, binary = _read(model(b"\x89PNG\r\n\x1a\n", "image/png"))
        for key in ("images", "textures", "materials", "animations"):
            del doc[key]
        doc["meshes"][0]["primitives"] = [{"attributes": {"JOINTS_0": 0, "NORMAL": 1}}]
        doc["accessors"] = [
            {"bufferView": 0, "componentType": 5121, "count": 3, "type": "VEC4"},
            {"bufferView": 1, "componentType": 5126, "count": 3, "type": "VEC3"},
        ]
        doc["bufferViews"] = [
            {"buffer": 0, "byteLength": 12, "target": 34962},
            {"buffer": 0, "byteOffset": 12, "byteLength": 48, "target": 34962, "byteStride": 16},
        ]
        tile = self.root / "skin.glb"
        tile.write_bytes(_write(doc, binary))
        pack([tile], self.target)
        result, data = _read((self.target / tile.name).read_bytes())
        self.assertEqual(data, binary)
        self.assertEqual([v.get("byteStride") for v in result["bufferViews"]], [4, 16])

    def test_does_not_guess_ambiguous_vertex_layouts(self):
        for condition in ("shared", "offset", "indices", "sparse", "unknown", "unaligned", "padding"):
            with self.subTest(condition=condition):
                doc, _ = _read(model(b"\x89PNG\r\n\x1a\n", "image/png"))
                a = doc["accessors"][0]
                v = doc["bufferViews"][0]
                v["target"] = 34962
                if condition == "shared":
                    doc["accessors"].append(a.copy())
                elif condition == "offset":
                    a["byteOffset"] = 8
                elif condition == "indices":
                    v["target"] = 34963
                elif condition == "sparse":
                    doc["accessors"][3]["sparse"] = {"values": {"bufferView": 0}}
                elif condition == "unknown":
                    a["type"] = "MAT3"
                elif condition == "unaligned":
                    a["componentType"] = 5123
                    v["byteLength"] = 18
                else:
                    v["byteLength"] = 48
                self.assertFalse(_declare_vertex_strides(doc))
                self.assertNotIn("byteStride", v)

    def test_bad_input_never_publishes_a_partial_set(self):
        tile = self.root / "tile.glb"
        tile.write_bytes(model(b"\x89PNG\r\n\x1a\n", "image/png"))
        bad = self.root / "bad.glb"
        bad.write_bytes(tile.read_bytes()[:-4])
        with self.assertRaisesRegex(ValueError, "invalid GLB header"):
            pack([tile, bad], self.target)
        self.assertFalse(self.target.exists())
        with self.assertRaisesRegex(ValueError, "duplicate"):
            pack([tile, self.root / "TILE.glb"], self.target)
        with self.assertRaisesRegex(ValueError, "outside"):
            pack([tile], self.project / "models")
        with self.assertRaisesRegex(ValueError, "empty"):
            pack([tile], self.root)


if __name__ == "__main__":
    unittest.main()
