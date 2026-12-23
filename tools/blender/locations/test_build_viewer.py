"""Exercise the viewer's disposable project boundary without generating a game build."""
from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import build_viewer as review
from prepare_capture import prepare


class ExportTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.work = Path(tmp.name).resolve()
        self.source = self.work / "source"
        self.models = self.work / "models"
        self.source.mkdir()
        self.models.mkdir()
        for filename in ("project.godot", "export_presets.cfg"):
            shutil.copyfile(review.HERE.parents[2] / filename, self.source / filename)
        for stem in review.ART["hub"] + review.EXTRAS["hub"]:
            for level in ("", "_lod1", "_lod2"):
                (self.models / (stem + level + ".glb")).touch()

    def test_isolated_review_profile(self):
        original = (self.source / "project.godot").read_bytes()
        for site in review.ART:
            folder = self.work / site
            shutil.copytree(self.source, folder)
            review.configure(folder, site, "Windows Desktop")
            config = (folder / "project.godot").read_text()
            self.assertIn('run/main_scene="res://review/viewer.tscn"', config)
            self.assertIn('config/use_custom_user_dir=true', config)
            name = "Scrapline Art Review - " + review.PRODUCT[site]
            self.assertIn(f'config/custom_user_dir_name="{name}"', config)
            self.assertNotIn('config/custom_user_dir_name="Scrapline Foundry"', config)
            self.assertTrue((folder / "review" / "viewer.gd").is_file())
            self.assertTrue((folder / "review" / "camera_take.gd").is_file())
            self.assertTrue((folder / "review" / "field_performance.gd").is_file())
            for script in review.RENDERING:
                self.assertEqual((folder / script).read_bytes(), (review.HERE.parents[2] / script).read_bytes())
            self.assertFalse((folder / "review/capture.gd").exists())
            preset = (folder / "export_presets.cfg").read_text()
            self.assertIn('name="Art Review"', preset)
            self.assertIn('binary_format/embed_pck=true', preset)
            self.assertNotIn("Scrapline.exe", preset)
        self.assertEqual((self.source / "project.godot").read_bytes(), original)

    def test_reject_ambiguous_settings(self):
        for bad in ("", "config/name=1\nconfig/name=2"):
            with self.assertRaises(ValueError):
                review.setting(bad, "config/name", '"Other"')

    def test_reject_missing_lod(self):
        self.assertEqual(len(review.inputs(self.models, "hub", False)), 6)
        self.assertEqual(len(review.inputs(self.models, "hub", True)), 15)
        (self.models / "shift_tech_lod1.glb").unlink()
        with self.assertRaises(FileNotFoundError):
            review.inputs(self.models, "hub", False)

    def test_reject_output_in_source(self):
        for root in (self.source, self.models):
            with self.assertRaises(ValueError):
                review.export(self.source, self.models, "hub", root / "build", "Linux", "godot")

    def test_existing_review_is_preserved(self):
        output = self.work / "out"
        output.mkdir()
        previous = output / "Pilot Bay.exe"
        previous.write_bytes(b"unchanged")
        with self.assertRaises(FileExistsError):
            review.export(self.source, self.models, "hub", output, "Windows Desktop", "godot")
        self.assertEqual(previous.read_bytes(), b"unchanged")

    def test_snapshot_is_scoped(self):
        def snapshot(args, **_kwargs):
            self.assertEqual(args[:4], ["git", "-C", str(self.source), "archive"])
            included = args[args.index("--") + 1:]
            self.assertIn("tests/visual/hub_field_review.tscn", included)
            self.assertIn("tests/visual/grid_field_review.gd", included)
            self.assertIn("tests/visual/pilot_field_review.gd", included)
            self.assertIn("tests/visual/bay_route_review.tscn", included)
            self.assertIn("tests/visual/pilot_appearance.gd", included)
            allowed = ("hub_field_review", "pilot_appearance", *review.SCENES["hub"])
            for path in included:
                self.assertTrue(path in ("project.godot", "export_presets.cfg", "scripts", "scenes", "art", "data")
                                or path.startswith(tuple(f"tests/visual/{stem}." for stem in allowed)))
            with zipfile.ZipFile(args[args.index("-o") + 1], "w") as archive:
                for filename in ("project.godot", "export_presets.cfg"):
                    archive.write(self.source / filename, filename)
        with patch.object(review.subprocess, "run", side_effect=snapshot):
            review.stage(self.source, self.work / "game", "hub", "Linux", True)
        self.assertNotIn("review", [item.name for item in self.source.iterdir()])

    def test_opt_in_mechanisms(self):
        for site, (scene, models) in review.MECHANISMS.items():
            folder = self.work / (site + "-models")
            folder.mkdir()
            for name in review.ART[site] + review.EXTRAS[site] + tuple(models):
                for suffix in ("", "_lod1", "_lod2"):
                    (folder / (name + suffix + ".glb")).touch()
            if site == "rustfield":
                (folder / "apron.png").touch()
            with self.assertRaises(ValueError):
                review.inputs(folder, site, False, True)
            core = review.inputs(folder, site, True)
            all_files = review.inputs(folder, site, True, True)
            self.assertEqual(len(all_files), len(core) + 6)
            self.assertEqual(set(all_files) - set(core),
                             {folder / (name + suffix + ".glb") for name in models
                              for suffix in ("", "_lod1", "_lod2")})
            (folder / (models[0] + "_lod2.glb")).unlink()
            with self.assertRaises(FileNotFoundError):
                review.inputs(folder, site, True, True)
            self.assertEqual(review.inputs(folder, site, True), core)
            self.assertNotIn(scene, review.SCENES[site])

    def test_mechanism_snapshot(self):
        def snapshot(args, **_kwargs):
            included = args[args.index("--") + 1:]
            for suffix in ("gd", "gd.uid", "tscn"):
                self.assertIn("tests/visual/pod_field_review." + suffix, included)
            self.assertNotIn("tests/visual/lift_field_review.gd", included)
            with zipfile.ZipFile(args[args.index("-o") + 1], "w") as archive:
                for filename in ("project.godot", "export_presets.cfg"):
                    archive.write(self.source / filename, filename)
        with patch.object(review.subprocess, "run", side_effect=snapshot):
            prepare(self.source, self.work / "with-pod", "hub", mechanisms=True)

    def test_port_uses_all_three_levels_and_apron(self):
        for stem in review.ART["rustfield"] + review.EXTRAS["rustfield"]:
            for suffix in ("", "_lod1", "_lod2"):
                (self.models / (stem + suffix + ".glb")).touch()
        self.assertEqual(len(review.inputs(self.models, "rustfield", False)), 9)
        with self.assertRaises(FileNotFoundError):
            review.inputs(self.models, "rustfield", True)
        (self.models / "apron.png").touch()
        extended = review.inputs(self.models, "rustfield", True)
        self.assertEqual(len(extended), 25)
        self.assertIn(self.models / "foundry_annex_lod2.glb", extended)

    def test_another_project_is_never_an_output(self):
        (self.work / "project.godot").touch()
        with self.assertRaises(ValueError):
            review.export(self.source, self.models, "hub", self.work / "nested", "Linux", "godot")

    def test_existing_snapshot_is_never_replaced(self):
        previous = self.work / "resources.zip"
        previous.write_bytes(b"unchanged")
        with self.assertRaises(FileExistsError):
            review.stage(self.source, self.work / "export", "hub", "Linux")
        self.assertEqual(previous.read_bytes(), b"unchanged")

    def test_safe_capture_destination(self):
        for destination in (self.work, self.source / "temp"):
            with self.assertRaises((ValueError, FileExistsError)):
                prepare(self.source, destination, "hub")
        self.assertFalse((self.source / "temp").exists())

    def test_capture_scripts_stay_in_a_disposable_project(self):
        def stage(_source, game, _site, _platform, _extended, _mechanisms):
            (game / "review").mkdir(parents=True)
            (game.parent / "resources.zip").write_bytes(b"temporary")

        with patch("prepare_capture.stage", side_effect=stage):
            game = prepare(self.source, self.work / "external", "rustfield")
        for filename in ("capture.tscn", "capture.gd"):
            self.assertTrue((game / "review" / filename).is_file())
        self.assertFalse((game.parent / "resources.zip").exists())

    def test_failed_snapshot_can_be_retried(self):
        out = self.work / "capture"
        before = set(self.work.iterdir())

        def fail(_source, game, _site, _platform, _extended, _mechanisms):
            game.mkdir()
            (game.parent / "resources.zip").write_bytes(b"incomplete")
            raise RuntimeError("missing companion scene")

        with patch("prepare_capture.stage", side_effect=fail), self.assertRaises(RuntimeError):
            prepare(self.source, out, "hub")
        self.assertEqual(set(self.work.iterdir()), before)

    def test_export_import_errors_fail_closed(self):
        with patch.object(review, "stage"), patch.object(review.subprocess, "run") as run:
            run.return_value.returncode = 0
            run.return_value.stdout = "SCRIPT ERROR: Invalid review scene"
            with self.assertRaises(RuntimeError):
                review.export(self.source, self.models, "hub", self.work / "out", "Linux", "godot")
            self.assertFalse((self.work / "out").exists())


if __name__ == "__main__":
    unittest.main()
