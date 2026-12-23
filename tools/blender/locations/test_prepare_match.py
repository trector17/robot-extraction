"""Test lens matching and isolation without starting Blender or Godot."""
import json
import math
from pathlib import Path
import tempfile
from types import SimpleNamespace as Bag
import unittest
from unittest.mock import patch

from prepare_match import lens, stage_match


class MatchTests(unittest.TestCase):
    def setUp(self):
        self.camera = Bag(type="PERSP", sensor_fit="HORIZONTAL", lens=72, sensor_width=36, shift_x=0, shift_y=0)
        self.render = Bag(pixel_aspect_x=1, pixel_aspect_y=1, resolution_percentage=100, use_border=False,
                          resolution_x=2400, resolution_y=1350)
        self.scene = Bag(render=self.render, camera=Bag(type="CAMERA", data=self.camera))

    def test_physical_focal_length(self):
        for width, height, focal in ((2400, 1350, 72), (2160, 1440, 66), (900, 1200, 35)):
            self.render.resolution_x, self.render.resolution_y, self.camera.lens = width, height, focal
            data = lens(self.scene)
            self.assertEqual((data["width"], data["height"]), (width, height))
            pixels = height / (2 * math.tan(math.radians(data["vertical_fov"]) * 0.5))
            self.assertAlmostEqual(pixels, width * focal / 36)

    def test_reject_different_projection(self):
        for owner, key, value in ((self.camera, "type", "ORTHO"), (self.camera, "sensor_fit", "VERTICAL"),
                                  (self.camera, "shift_x", 0.1), (self.camera, "shift_y", 0.2),
                                  (self.render, "pixel_aspect_y", 1.5), (self.render, "use_border", True),
                                  (self.render, "resolution_percentage", 50), (self.scene, "camera", None)):
            with self.subTest(key=key), patch.object(owner, key, value), self.assertRaises(ValueError):
                lens(self.scene)

    def test_stage_only_requested_models(self):
        for name, site, extended in (("crew", "hub", False), ("pod", "hub", True), ("lift", "rustfield", True)):
            with self.subTest(name=name), tempfile.TemporaryDirectory() as root:
                stage = Path(root)
                data = {"studio": name, **lens(self.scene)}
                with patch("prepare_capture.stage") as prepare:
                    prepare.side_effect = lambda source, path, *_: (path / "review").mkdir(parents=True)
                    game = stage_match(stage / "source", stage / "out", data)
                    self.assertEqual(prepare.call_args.args[2:], (site, "Linux", True, extended))
                review = game / "review"
                self.assertTrue((review / "match.gd").is_file())
                self.assertIn("res://review/match.gd", (review / "match.tscn").read_text(encoding="utf8"))
                self.assertEqual(json.loads((review / "camera.json").read_text(encoding="utf8")), data)

    def test_reject_unknown_studio(self):
        with self.assertRaises(ValueError):
            stage_match(Path(), Path(), {"studio": "other"})

    def test_bad_camera_leaves_no_output(self):
        with tempfile.TemporaryDirectory() as root, patch("prepare_capture.stage") as prepare:
            prepare.side_effect = lambda source, path, *_: (path / "review").mkdir(parents=True)
            base = Path(root)
            with self.assertRaises(ValueError):
                stage_match(base / "source", base / "out", {"studio": "crew", "vertical_fov": math.nan})
            self.assertFalse((base / "out").exists())


if __name__ == "__main__":
    unittest.main()
