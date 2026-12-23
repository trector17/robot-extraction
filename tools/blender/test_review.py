"""Run with Python 3.10+ and the same BLENDER and GODOT settings as review.py."""

import json
import os
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import review

HERE = Path(__file__).resolve().parent


class Pipeline(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = tempfile.TemporaryDirectory(prefix="art test ")
        cls.addClassCleanup(tmp.cleanup)
        cls.root = Path(tmp.name)
        review.run(
            [
                os.getenv("BLENDER", "blender"),
                "-b",
                "-t",
                "1",
                "--factory-startup",
                "--disable-autoexec",
                "--python-exit-code",
                "1",
                "-P",
                HERE / "tests/make_fixture.py",
                "--",
                cls.root,
            ]
        )

    def check_cli(self, name, *options, error=None, dest=None):
        output = dest or self.root / self._testMethodName
        source = self.root / (name + ".blend")
        checksum = review.digest(source)
        proc = subprocess.run(
            [sys.executable, HERE / "review.py", source, "--threads", "1", "--out", output, *options],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(review.digest(source), checksum)
        if error:
            self.assertNotEqual(proc.returncode, 0, proc.stdout)
            self.assertIn(error, proc.stderr)
        else:
            self.assertEqual(proc.returncode, 0, proc.stderr)
        return output

    def test_textured_tris_have_filterable_uvs(self):
        dest = self.check_cli("mapped", "--require-filterable-uvs")
        data = json.loads((dest / "mapped.review.json").read_text())
        self.assertGreater(data["models"][0]["glb"]["textures"], 0)
        for record in data["models"]:
            self.assertEqual(record["godot"]["constant_uv_triangles"], 0)
        self.check_cli("collapsed", "--require-filterable-uvs", error="76 textured triangles have constant UVs",
                       dest=self.root / "rejected")
        dest = self.check_cli("collapsed", dest=self.root / "report")
        data = json.loads((dest / "collapsed.review.json").read_text())
        self.assertEqual(data["models"][0]["godot"]["constant_uv_triangles"], 76)
        self.assertEqual(data["models"][1]["godot"]["constant_uv_triangles"], 0)

    def test_import_render_batching_and_scale(self):
        dest = self.check_cli(
            "two parts",
            "--batch-static",
            "--render-lods",
            "--samples",
            "1",
            "--width",
            "96",
            "--height",
            "64",
        )
        self.assertEqual(
            {f.name for f in dest.iterdir()},
            {
                "two parts.glb",
                "two parts_lod1.glb",
                "two parts.png",
                "two parts_lod1.png",
                "two parts.review.json",
            },
        )
        png = (dest / "two parts.png").read_bytes()
        self.assertNotEqual(png, (dest / "two parts_lod1.png").read_bytes())
        self.assertEqual(png[:8], b"\x89PNG\r\n\x1a\n")
        self.assertEqual(struct.unpack_from(">II", png, 16), (96, 64))
        data = json.loads((dest / "two parts.review.json").read_text())
        self.assertEqual(data["source_sha256"], review.digest(self.root / "two parts.blend"))
        self.assertEqual([m["collection"] for m in data["models"]], ["ASSET", "LOD1"])
        for m, triangles in zip(data["models"], (152, 56), strict=True):
            self.assertEqual(m["source_meshes"], 2)
            self.assertEqual(m["glb"]["sha256"], review.digest(dest / m["file"]))
            self.assertEqual(m["godot"]["mesh_instances"], 1)
            self.assertEqual(m["godot"]["materials"], 1)
            self.assertEqual(m["godot"]["triangles"], triangles)
            self.assertEqual(m["godot"]["size_m"], [1.5, 1.5, 0.5])
            self.assertEqual(m["godot"]["min_y_m"], 0)
        # Truncation must not look like a good export.
        glb = dest / "two parts.glb"
        glb.write_bytes(glb.read_bytes()[:-4])
        with self.assertRaisesRegex(ValueError, "invalid GLB header"):
            review.inspect_glb(glb)

    def test_reject_invalid_assets(self):
        for name, message in [
            ("empty", "collection named ASSET"),
            ("skipped", "consecutive"),
            ("camera", "keep studio objects outside"),
            ("shared", "separate sibling"),
            ("animated", "Static batching needs"),
        ]:
            with self.subTest(name=name):
                dest = self.check_cli(name, "--batch-static", error=message)
                self.assertFalse(list(dest.iterdir()))

    def test_missing_clip_preserves_previous_export(self):
        dest = self.root / "prior"
        dest.mkdir()
        (dest / "two parts.glb").write_bytes(b"previous good model")
        self.check_cli("two parts", "--require-clip", "Missing", dest=dest, error="missing animation")
        self.assertEqual((dest / "two parts.glb").read_bytes(), b"previous good model")
        self.assertEqual(len(list(dest.iterdir())), 1)

    def test_no_import_into_game(self):
        game = self.root / "project"
        game.mkdir()
        (game / "project.godot").touch()
        self.check_cli("two parts", dest=game / "art", error="outside the game project")
        self.assertFalse((game / "art").exists())


if __name__ == "__main__":
    unittest.main()
