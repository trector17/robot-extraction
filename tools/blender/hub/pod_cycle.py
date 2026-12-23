"""Shared dimensions and time curves for the two halves of Pod 05.
All measurements use the same floor origin, metres, +Z up, -Y forward.
"""

from grid_mesh import V, turn
from grid_motion import ramp, span

FPS = 24
LAST = 240
ACTION = "Pod_Link"
LEVELS = ("ASSET", "LOD1", "LOD2")
HIP = V((0.012, 0.09, 0.759))
HINGE = V((0, 0.74, 1.934))
GIMBAL = V((0, 0.341, 1.808))
JACK = V((0, 0.818, 1.709))
PIN = V((0, 0.491, 1.872))
LENS = V((0, 0.318, 1.568))
KEY = V((0.353, -0.228, 0.9714))
KEY_TRAVEL = 0.010
PAD_PITCH = -17


def ankle(s):
    return V((s * 0.195, -0.395, 0.385))


def footrest(s):
    return turn(PAD_PITCH, z=6 * s)


def wrist(s):
    return V((s * 0.365, -0.056 if s > 0 else -0.046, 1.009))


def hand(s):
    return turn(y=-s * 79) @ turn(x=-70)


def ease(t, a, b):
    """Smootherstep. No abrupt stop or acceleration at the end of travel."""
    u = min(1.0, max(0.0, (t - a) / (b - a)))
    return u**3 * (10 + u * (6 * u - 15))


def enter(t):
    return span(t, 34, 39, 44, 49)


def release(t):
    return span(t, 153, 159, 164, 169)


def pressure(t):
    return enter(t) + release(t)


def engagement(t):
    return ease(t, 48, 95) - ease(t, 168, 214)


def lock(t):
    return ease(t, 85, 99) - ease(t, 162, 173)


def arm(t):
    # Powered twin swing arms, with a short slow final approach to the stops.
    return turn(-72 * (1 - engagement(t)))


def hood(t):
    # The shorter crown follows on its own trunnions.
    return turn(-35 * (1 - engagement(t)) - 5 * (1 - lock(t)))


def gimbal(t):
    return HINGE + arm(t) @ (GIMBAL - HINGE)


def pin(t):
    return HINGE + arm(t) @ (PIN - HINGE)


def lens_center(t):
    return gimbal(t) + hood(t) @ (LENS - GIMBAL)


def scan(t):
    # The reader parks behind a side bezel, sweeps the smoked lens and
    # returns to its bay before the hood lifts.
    return -59 + 118 * (ease(t, 96, 122) - ease(t, 126, 155))


def level(t, index):
    start = 44 + index * 10
    end = 179 - index * 3
    return ramp(t, start, start + 3) - ramp(t, end, end + 3)


def animate(rig, action):
    anim = rig.animation_data_create()
    anim.action = action
    action.use_fake_user = True


def finish(action, filename):
    import bpy

    for curve in action.fcurves:
        for key in curve.keyframe_points:
            key.interpolation = "LINEAR"
    scene = bpy.context.scene
    scene.frame_start, scene.frame_end, scene.render.fps = 0, LAST, FPS
    scene.frame_set(0)
    bpy.context.view_layer.update()
    bpy.data.orphans_purge(do_recursive=True)
    filename.parent.mkdir(parents=True, exist_ok=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(filename.resolve()), compress=True)
