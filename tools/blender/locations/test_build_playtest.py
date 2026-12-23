"""Exercise the private playtest staging path without exporting or running Godot."""
import hashlib
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import build_playtest as tool
from build_districts import MODELS
from pack_review import _write


class PlaytestTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.folder = Path(scratch.name).resolve()
        self.dist = self.folder / "with spaces"
        self.models = self.dist / "Models"
        self.sources = (self.folder / "field", self.folder / "bay")
        self.uri = "Textures/" + hashlib.sha256(b"external").hexdigest() + ".png"
        glb = _write({"buffers": [{"byteLength": 4}], "meshes": [{}], "images": [{"uri": self.uri}]}, b"mesh")
        for site, names in MODELS.items():
            image = self.models / site / self.uri
            image.parent.mkdir(parents=True)
            image.write_bytes(b"external")
            for name in names:
                for suffix in ("", "_lod1", "_lod2"):
                    (self.models / site / (name + suffix + ".glb")).write_bytes(glb)

    def test_only_hub_can_supply_the_shelf_label_change(self):
        label = "scripts/hub/vendors/broker_counter.gd"
        base, new = {label: "base"}, {label: "shelf"}
        self.assertEqual(tool.overlays([base, base, new])[2], [label])
        with self.assertRaises(ValueError):
            tool.overlays([base, new, base])

    def test_manifest_requires_every_level_and_referenced_image(self):
        files = tool.manifest(self.models)
        self.assertEqual(len(files), 95)
        image = self.models / "hub" / self.uri
        image.write_bytes(b"changed")
        with self.assertRaises(ValueError):
            tool.manifest(self.models)
        image.write_bytes(b"external")
        (self.models / "rustfield/scrap_winch_lod2.glb").unlink()
        with self.assertRaises(FileNotFoundError):
            tool.manifest(self.models)

    def test_unexpected_or_overlapping_edits_fail(self):
        deploy = "scripts/deploy/deploy_world.gd"
        other = "scripts/ui/launch.gd"
        self.assertEqual(tool.overlays([{}, {deploy: "new"}, {}])[1], [deploy])
        for trees in ([{}, {}, {other: "bad"}], [{deploy: "a"}, {deploy: "b"}, {deploy: "c"}],
                      [{deploy: "a"}, {}, {deploy: "a"}], [{}, {deploy: "a"}, {deploy: "b"}]):
            with self.assertRaises(ValueError):
                tool.overlays(trees)

    def test_only_rustfield_can_supply_the_palette_script_and_shader(self):
        palette = {"scripts/deploy/rustfield_palette." + suffix: "new"
                   for suffix in ("gd", "gd.uid", "gdshader", "gdshader.uid")}
        self.assertEqual(tool.overlays([{}, palette, {}])[1], sorted(palette))
        for trees in ([{}, {}, palette], [{}, {**palette, "scripts/deploy/other.gdshader": "new"}, {}]):
            with self.assertRaises(ValueError):
                tool.overlays(trees)

    def test_protect_destination_and_projects(self):
        for path in (*self.sources, self.models, tool.HERE):
            with self.assertRaises(ValueError):
                tool.build(*self.sources, path / "bad", self.models)
        target = self.dist / (tool.TITLE + ".exe")
        target.touch()
        with self.assertRaises(FileExistsError):
            tool.build(*self.sources, self.dist, export=True)
        target.write_bytes(b"previous")
        with self.assertRaises(FileExistsError):
            tool.build(*self.sources, self.dist, export=True)
        self.assertEqual(target.read_bytes(), b"previous")
        (self.dist / "game").mkdir()
        with self.assertRaises(FileExistsError):
            tool.build(*self.sources, self.dist)
        with self.assertRaises(ValueError):
            tool.build(*self.sources, self.folder / "other", self.models, export=True)

    def test_failed_export_keeps_distribution_intact(self):
        with (patch.object(tool, "stage"), patch.object(tool, "run_engine")):
            with self.assertRaises(RuntimeError):
                tool.build(*self.sources, self.dist, export=True)
        self.assertEqual(set(self.dist.iterdir()), {self.models})

    def test_only_staged_game_gets_the_validated_paths(self):
        field = "scripts/deploy/deploy_world.gd"
        hub = "scripts/hub/hub.gd"
        snapshots = [("first", {}), ("second", {field: "new"}), ("third", {hub: "new"})]

        def archive(args, **kwargs):
            sha = args[args.index("--") - 1]
            with zipfile.ZipFile(args[args.index("-o") + 1], "w") as z:
                if sha == "first":
                    for name in ("project.godot", "export_presets.cfg"):
                        z.write(tool.HERE.parents[2] / name, name)
                    z.writestr("scripts/ui/launch.gd", "unchanged")
                elif sha == "second":
                    self.assertEqual(args[-1], field)
                    z.writestr(field, "DistrictPack.requested(map_id, OS.get_cmdline_user_args())")
                else:
                    self.assertEqual(sha, "third")
                    self.assertEqual(args[-1], hub)
                    z.writestr(hub, "for option in OS.get_cmdline_user_args():")

        def simulate(engine, game, *args):
            if args[0] == "--export-release":
                self.assertEqual(args[1], "Windows Desktop")
                Path(args[-1]).write_bytes(b"stub")

        with (patch.object(tool, "snapshot", side_effect=snapshots * 2),
              patch.object(tool.subprocess, "run", side_effect=archive),
              patch.object(tool, "run_engine", side_effect=simulate)):
            game = tool.build(*self.sources, self.folder / "editor", self.models)
            config = (game / "project.godot").read_text()
            self.assertIn('run/main_scene="res://scenes/launch.tscn"', config)
            self.assertIn('config/custom_user_dir_name="Scrapline District Playtest"', config)
            self.assertIn('PlaytestModels="*res://playtest_models.gd"', config)
            self.assertEqual((game / "scripts/ui/launch.gd").read_text(), "unchanged")
            for path in (hub, field):
                self.assertIn("PlaytestModels.options", (game / path).read_text())
            script = (game / "playtest_models.gd").read_text()
            self.assertIn("rustfield/scrap_winch_lod2.glb", script)
            self.assertNotIn(self.models.as_posix(), script)
            self.assertFalse((game / "Models").exists())
            target = tool.build(*self.sources, self.dist, export=True)
            self.assertEqual(target.read_bytes(), b"stub")
            self.assertEqual(set(self.dist.iterdir()), {self.models, target})


if __name__ == "__main__":
    unittest.main()
