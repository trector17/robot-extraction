"""Build the 05 link station in its closed bind pose and animate it."""

import argparse
from pathlib import Path
import sys

import bpy

sys.path.insert(0, str(Path(__file__).parent))
from grid_motion import Skeleton
from grid_mesh import I, Y, Z, V, turn
from pod_finish import finishes, Hardware
from pod_hood import swing, reader
from pod_seat import PANEL, armrests, deck, lamp, mast, monitor, upholstery
import pod_cycle as cycle


def skeleton(layer, suffix):
    data = bpy.data.armatures.new("LinkAssembly" + suffix)
    rig = bpy.data.objects.new(data.name, data)
    layer.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")

    def bearing(name, center, parent="Mount"):
        b = data.edit_bones.new(name)
        b.head = center
        b.tail = center + Y * 0.059
        if parent:
            b.parent = data.edit_bones[parent]

    bearing("Mount", V(), None)
    bearing("Boom", cycle.HINGE)
    bearing("Hood", cycle.GIMBAL, "Boom")
    bearing("Sweep", cycle.LENS, "Hood")
    bearing("Barrel", cycle.JACK)
    bearing("Rod", cycle.PIN, "Boom")
    bearing("Input", cycle.KEY)
    for index in range(5):
        bearing(f"Level{index}", lamp(index))
    bpy.ops.object.mode_set(mode="OBJECT")
    rig.select_set(False)
    return rig


def power_cycle(rig):
    s = Skeleton(rig)
    for frame in range(cycle.LAST + 1):
        s.p["Mount"] = s.rest["Mount"]
        s.d["Mount"] = I
        s.rotate("Boom", cycle.arm(frame))
        s.rotate("Hood", cycle.hood(frame))
        s.rotate("Sweep", cycle.hood(frame) @ turn(z=cycle.scan(frame)))
        axis = cycle.PIN - cycle.JACK
        driver = axis.rotation_difference(cycle.pin(frame) - cycle.JACK).to_matrix()
        for name in ("Barrel", "Rod"):
            s.rotate(name, driver)
        offsets = {"Input": -Z * cycle.KEY_TRAVEL * cycle.pressure(frame)}
        for index in range(5):
            offsets[f"Level{index}"] = PANEL @ (-Y * 0.013 * cycle.level(frame, index))
        for name, offset in offsets.items():
            b = rig.pose.bones[name]
            b.location = s.bases[name].transposed() @ offset
            b.keyframe_insert(data_path="location", frame=frame)
        s.key(frame)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1 :])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    action = bpy.data.actions.new(cycle.ACTION)
    materials = finishes()
    for i, name in enumerate(cycle.LEVELS):
        suffix = "" if not i else f"_LOD{i}"
        layer = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(layer)
        rig = skeleton(layer, suffix)
        m = Hardware(i)
        m.joint = "Mount"
        deck(m)
        mast(m)
        upholstery(m)
        armrests(m)
        monitor(m)
        swing(m)
        reader(m)
        m.build(layer, rig, materials, suffix)
        cycle.animate(rig, action)
        if not i:
            power_cycle(rig)
        layer.hide_render = layer.hide_viewport = bool(i)
    cycle.finish(action, args.output)


if __name__ == "__main__":
    main()
