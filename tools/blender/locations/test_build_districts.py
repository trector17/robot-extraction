"""Exercise district isolation without Blender, a graphics device or an export."""
from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import build_districts as build


class DistrictBuildTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.work = Path(temporary.name).resolve()
        self.source = self.work / "source"
        self.source.mkdir()
        self.models = self.work / "models"
        self.models.mkdir()
        for file in ("project.godot", "export_presets.cfg"):
            shutil.copyfile(build.HERE.parents[2] / file, self.source / file)

    def fill(self, folder, site):
        folder.mkdir(exist_ok=True)
        for name in build.MODELS[site]:
            for suffix in ("", "_lod1", "_lod2"):
                (folder / (name + suffix + ".glb")).write_bytes(b"fixture")

    def snapshot(self, args, **kwargs):
        self.assertEqual(args[:4], ["git", "-C", str(self.source), "archive"])
        self.assertIn("HEAD", args)
        entries = args[args.index("--") + 1:]
        expected = {f"tests/visual/{self.site}_district_review.{ext}" for ext in ("tscn", "gd", "gd.uid")}
        self.assertEqual(set(entries), expected | {"project.godot", "export_presets.cfg", "scripts", "scenes", "art", "data"})
        with zipfile.ZipFile(args[args.index("-o") + 1], "w") as archive:
            for file in ("project.godot", "export_presets.cfg"):
                archive.write(self.source / file, file)
            for file in expected:
                archive.writestr(file, "fixture")

    def test_stages_one_host_and_editor_only_capture(self):
        for site in build.MODELS:
            self.site = site
            with patch.object(build.subprocess, "run", side_effect=self.snapshot):
                game = build.prepare(self.source, site, self.work / site)
            config = (game / "project.godot").read_text()
            self.assertIn('run/main_scene="res://review/district_viewer.tscn"', config)
            self.assertIn(f'config/custom_user_dir_name="Scrapline Review - {build.TITLES[site]}"', config)
            self.assertTrue((game / "review/district_capture.tscn").is_file())
            self.assertFalse((game / "review/viewer.gd").exists())
            self.assertFalse((self.source / "review").exists())

    def test_independent_site_folders_and_full_missing_report(self):
        self.fill(self.models, "rustfield")
        self.assertEqual(len(build.inputs(self.models, "rustfield")), 42)
        self.fill(self.models / "hub", "hub")
        self.assertEqual(len(build.inputs(self.models, "hub")), 51)
        for file in ("station_clock_lod1.glb", "skewer_stand_lod2.glb"):
            (self.models / "hub" / file).unlink()
        (self.models / "hub/pilot.glb").write_bytes(b"")
        with self.assertRaises(FileNotFoundError) as ctx:
            build.prepare(self.source, "hub", self.work / "dist", self.models, export=True)
        self.assertIn("3 of 51", str(ctx.exception))
        for file in ("pilot.glb", "station_clock_lod1.glb", "skewer_stand_lod2.glb"):
            self.assertIn(file, str(ctx.exception))
        self.assertFalse((self.work / "dist").exists())

    def test_existing_files_and_sources_are_protected(self):
        for folder in (self.models, self.source, build.HERE):
            with self.assertRaises(ValueError):
                build.prepare(self.source, "hub", folder / "test", self.models)
        with self.assertRaises(FileExistsError):
            build.prepare(self.source, "hub", self.work)
        out = self.work / "dist"
        out.mkdir()
        existing = out / "Hub Districts.exe"
        existing.write_bytes(b"original")
        with self.assertRaises(FileExistsError):
            build.prepare(self.source, "hub", out, self.models, export=True)
        self.assertEqual(existing.read_bytes(), b"original")

    def test_export_omits_capture_and_keeps_the_other_site(self):
        self.site = "hub"
        self.fill(self.models, self.site)
        out = self.work / "out"
        previous = out / "Models/rustfield"
        previous.mkdir(parents=True)
        (previous / "keep").touch()

        def simulate(engine, root, *args):
            self.assertFalse((root / "review/district_capture.gd").exists())
            if args[0] == "--export-release":
                Path(args[-1]).write_bytes(b"executable")

        def pack(paths, folder):
            self.assertEqual(len(paths), 51)
            folder.mkdir()
            (folder / "pilot.glb").touch()
            return {"models": len(paths)}

        with (patch.object(build.subprocess, "run", side_effect=self.snapshot),
              patch.object(build, "pack", side_effect=pack),
              patch.object(build, "run_engine", side_effect=simulate)):
            target = build.prepare(self.source, self.site, out, self.models, export=True)
        self.assertEqual(target.name, "Hub Districts.exe")
        self.assertTrue((out / "Models/hub/pilot.glb").exists())
        self.assertTrue((previous / "keep").exists())


if __name__ == "__main__":
    unittest.main()
