"""Test the production command graph without Blender or a Godot import."""
import io
import shutil
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import produce
from pack_review import _write


class ProductionTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.base = Path(work.name).resolve()
        self.roots = {site: self.base / (site + " checkout") for site in produce.MODELS}
        for site, root in self.roots.items():
            for name in [*produce.RECIPES[site].values(), "district_art/catalog"]:
                path = root / "tools/blender" / site / (name + ".py")
                path.parent.mkdir(parents=True, exist_ok=True)
                path.touch()
        self.out = self.base / "fresh art"
        output = patch("sys.stdout", new_callable=io.StringIO)
        self.log = output.start()
        self.addCleanup(output.stop)

    def test_plan_preserves_source_dependencies_and_export_requirements(self):
        steps = list(produce.plan(self.roots, self.out, "blender", "godot", 1))
        builds = {cmd[-1].stem: cmd for _, cmd, _ in steps if "--output" in cmd}
        self.assertEqual(len(builds), 15)
        self.assertIn("--pallet", builds["salvage_pallet"])
        self.assertNotIn("--pallet", builds["yard_lift"])
        for name, origin in (("pilot", "shift_tech"), ("grid_mechanic", "shift_tech"), ("seated_pilot", "pilot")):
            cmd = builds[name]
            self.assertIn(builds[origin][-1], cmd[:cmd.index("-P")])
            self.assertLess(list(builds).index(origin), list(builds).index(name))
            self.assertIn("--disable-autoexec", cmd)
        catalogs = [cmd[cmd.index("--models") + 1:] for _, cmd, _ in steps if "--models" in cmd]
        self.assertEqual([len(batch) for batch in catalogs], [6, 10])
        self.assertEqual(sum("--sources" in cmd for _, cmd, _ in steps), 2)
        exports = {cmd[2].stem: cmd for _, cmd, _ in steps if "--godot" in cmd}
        self.assertEqual(set(exports), set().union(*produce.MODELS.values()))
        self.assertEqual(len(exports), 31)
        self.assertEqual({k for k, v in exports.items() if "--batch-static" in v},
                         set(produce.RECIPES["rustfield"]) | {"relay_bench"})
        self.assertEqual(sum("--require-filterable-uvs" in cmd for cmd in exports.values()), 18)
        for name in ("seated_pilot", "link_chair"):
            self.assertIn("Pod_Link", exports[name])
            self.assertIn("--require-filterable-uvs", exports[name])
        self.assertEqual(exports["pilot"].count("--require-clip"), 3)
        self.assertIn("Hoist_Travel", exports["bridge_hoist"])

    def test_dry_run_does_not_require_software_or_write_outputs(self):
        with patch.object(produce, "run") as run:
            produce.produce(self.roots, self.out, blender="unavailable", dry_run=True, packed=True)
        run.assert_not_called()
        self.assertIn("31 sources and 93 GLBs", self.log.getvalue())
        self.assertFalse(self.out.exists())

    def test_one_integrated_checkout(self):
        repo = self.base / "integrated"
        for folder in self.roots.values():
            shutil.copytree(folder, repo, dirs_exist_ok=True)
        produce.produce(dict.fromkeys(self.roots, repo), self.out, dry_run=True)
        self.assertIn(str(repo / "tools/blender/hub/district_art/catalog.py"), self.log.getvalue())
        self.assertIn(str(repo / "tools/blender/rustfield/build.py"), self.log.getvalue())

    def test_protect_projects_and_existing_outputs(self):
        self.out.mkdir()
        with self.assertRaises(FileExistsError):
            produce.produce(self.roots, self.out)
        for dest in (self.roots["rustfield"] / "art", produce.HERE / "art"):
            with self.assertRaises(ValueError):
                produce.produce(self.roots, dest)
        with self.assertRaisesRegex(FileNotFoundError, "--hub"):
            produce.produce({**self.roots, "hub": self.base / "missing"}, self.base / "target")

    def simulate(self, cmd):
        if "--sources" in cmd:
            return "checked sources"
        if "--models" in cmd:
            for name in cmd[cmd.index("--models") + 1:]:
                (cmd[cmd.index("--out") + 1] / (name + ".blend")).write_bytes(b"source")
        elif "--output" in cmd:
            cmd[-1].write_bytes(b"source")
        else:
            self.assertTrue(cmd[2].is_file())
            folder = cmd[cmd.index("--out") + 1]
            folder.mkdir(exist_ok=True)
            glb = _write({"buffers": [{"byteLength": 4}]}, b"mesh")
            for suffix in (".glb", "_lod1.glb", "_lod2.glb"):
                (folder / (cmd[2].stem + suffix)).write_bytes(glb)
            (folder / (cmd[2].stem + ".review.json")).write_text("{}")
        return ""

    def test_complete_inventory_and_both_packed_sites(self):
        with patch.object(produce, "run", side_effect=self.simulate), patch.object(produce.shutil, "which", return_value=True):
            produce.produce(self.roots, self.out, packed=True)
        self.assertEqual(len(list((self.out / "sources").glob("*.blend"))), 31)
        self.assertEqual(len(list((self.out / "glb").glob("*.glb"))), 93)
        self.assertEqual(len(list((self.out / "glb").glob("*.review.json"))), 31)
        self.assertEqual(len(produce.inputs(self.out / "Models", "hub")), 51)
        self.assertEqual(len(produce.inputs(self.out / "Models", "rustfield")), 42)

    def test_failed_second_pack_keeps_both_sites_private(self):
        def fail_hub(files, destination):
            if destination.name == "hub":
                raise ValueError("other site failed")
            destination.mkdir(parents=True)
            return {"models": len(files)}

        with (patch.object(produce, "run", side_effect=self.simulate),
              patch.object(produce.shutil, "which", return_value=True),
              patch.object(produce, "pack", side_effect=fail_hub)):
            with self.assertRaisesRegex(ValueError, "other site failed"):
                produce.produce(self.roots, self.out, packed=True)
        self.assertFalse((self.out / "Models").exists())

    def test_incomplete_export_stops_before_packaging(self):
        def missing(cmd):
            log = self.simulate(cmd)
            if "--godot" in cmd:
                (self.out / "glb/yard_lift_lod2.glb").unlink()
            return log

        with patch.object(produce, "run", side_effect=missing), patch.object(produce.shutil, "which", return_value=True):
            with self.assertRaisesRegex(RuntimeError, "yard_lift_lod2.glb"):
                produce.produce(self.roots, self.out, packed=True)
        self.assertFalse((self.out / "Models").exists())


if __name__ == "__main__":
    unittest.main()
