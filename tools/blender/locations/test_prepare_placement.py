"""Exercise the boundary between the phase 3 audit and off-screen captures."""
import hashlib
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from prepare_placement import create, overview, select


class PlacementTests(unittest.TestCase):
    def setUp(self):
        self.candidate = {"anchor": [-14, 0, -25], "pilot_clear": True, "hits": [],
                          "conflicts": [], "exclusions": [], "floor": [],
                          "entry": {"width": 2.4}, "after": {"width": 2.0}}
        self.port = {"status": "candidate", "yaw_degrees": -90, "offset": [-1, 0, 1],
                     "source": "port2", "candidate": self.candidate}
        self.search = {"port": self.port, "yard": {"status": "missing"},
                       "annex": {"status": "exhausted"}}
        self.row = {"seed": 9137, "search": self.search, "port": {"anchor": [19, 0, -23]}}
        self.report = {"starter": [1.9, 2.05, 1.5], "samples": [self.row]}

    def test_relocate_and_skip(self):
        result = select(self.report, 9137)
        self.assertEqual(set(result["poses"]), {"port"})
        self.assertEqual(result["poses"]["port"], {
            "original": [19, 0, -23], "source": "port2", "anchor": [-14, 0, -25],
            "offset": [-1, 0, 1], "yaw": -90})
        self.search["port"]["status"] = "exhausted"
        with self.assertRaises(ValueError):
            select(self.report, 9137)

    def test_fixed(self):
        self.search["yard"] = {"status": "fixed"}
        self.row["yard"] = self.candidate
        foundry = select(self.report, 9137)["poses"]["foundry"]
        self.assertEqual(foundry["original"], foundry["anchor"])
        self.assertEqual(foundry["yaw"], 0)
        self.candidate["exclusions"] = ["road"]
        self.search["port"] = {"status": "missing"}
        with self.assertRaises(ValueError):
            select(self.report, 9137)

    def test_unexpected_records(self):
        for record, key, invalid in [
            (self.port, "yaw_degrees", -45), (self.port, "source", "yard"),
            (self.candidate, "hits", ["wall"]), (self.candidate, "entry", {"width": 1.8}),
            (self.candidate, "after", {"width": float("nan")}),
            (self.candidate, "pilot_clear", False), (self.port, "offset", [0, 1, "0"]),
            (self.candidate, "anchor", [float("inf"), 0, 0]),
        ]:
            with self.subTest(key=key), patch.dict(record, {key: invalid}), self.assertRaises(ValueError):
                select(self.report, 9137)

    def test_wrong_or_ambiguous_seed(self):
        for seed in ("9137", 9137.0, True, -1, 2147483648, 42):
            with self.subTest(seed=seed), self.assertRaises(ValueError):
                select(self.report, seed)
        self.report["samples"].append(self.row)
        with self.assertRaises(ValueError):
            select(self.report, 9137)

    def test_combined_camera(self):
        raw = b"original poses"
        camera = {"eye": [-314.111, 6, -101.858], "target": [-305.903, 2.42, -79.305], "vertical_fov": 40}
        both = {"a": "yard", "b": "annex", "lane_cells": 0, "solid_cells": 0, "solid_lane_cells": 0}
        site = {"anchor": [2, 0, 6], "yaw_degrees": 90, "peer_hits": []}
        sample = {"seed": 42, "camera": camera, "pairs": [both], "sites": {"yard": site, "annex": site}}
        joint = {"poses_sha256": hashlib.sha256(raw).hexdigest(), "samples": [sample]}
        pose = {"anchor": [2, 0, 6], "yaw": 90}
        layout = {"seed": 42, "poses": {"annex": pose, "foundry": pose}}
        self.assertEqual(overview(layout, raw, joint),
                         {"eye": camera["eye"], "target": camera["target"], "fov": 40})
        with self.assertRaises(ValueError):
            overview(layout, raw + b" ", joint)
        for record, key, invalid in [
            (sample, "camera", {}), (sample, "pairs", []), (sample, "seed", 41),
            (site, "peer_hits", ["wall"]), (site, "yaw_degrees", 0), (site, "anchor", [1, 0, 6]),
            (both, "solid_cells", 1), (both, "lane_cells", 1), (both, "solid_lane_cells", 1),
            (camera, "eye", [1, float("inf"), 0]), (camera, "eye", camera["target"]),
            (camera, "vertical_fov", float("nan")), (camera, "vertical_fov", 0),
        ]:
            with self.subTest(key=key), patch.dict(record, {key: invalid}), self.assertRaises(ValueError):
                overview(layout, raw, joint)

    def test_staging_is_transactional(self):
        def stage(_source, game, *_args):
            (game / "tests/visual").mkdir(parents=True)
            (game / "review").mkdir()
            (game / filename).write_text(script)

        with tempfile.TemporaryDirectory() as tmp, patch("prepare_capture.stage", side_effect=stage):
            base = Path(tmp)
            report = base / "audit.json"
            report.write_text(json.dumps(self.report))
            out = base / "capture"
            filename = "tests/visual/rustfield_field_review.gd"
            script = "const NEW_SEED := 20417\n"
            with self.assertRaises(ValueError):
                create(base / "source", out, report, 9137)
            self.assertFalse(out.exists())
            script = "const MAP_SEED := 20417\n"
            game = create(base / "source", out, report, 9137)
            self.assertEqual((game / filename).read_text(), "const MAP_SEED := 9137\n")
            self.assertIn("placement.gd", (game / "review/placement.tscn").read_text())
            self.assertEqual(json.loads((game / "review/placement.json").read_text()), select(self.report, 9137))
            with self.assertRaises(FileExistsError):
                create(base / "source", out, report, 9137)


if __name__ == "__main__":
    unittest.main()
