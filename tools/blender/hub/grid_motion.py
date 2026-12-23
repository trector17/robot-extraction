"""Bake the patrol and live-current inspection to ordinary deform joints.

Metres, +Z up, forward -Y. All contacts below are floor-space targets in
frames relative to the start of each take. Export needs no IK constraints.
"""

from math import cos, pi, sin, sqrt, radians as rad

import bpy
from mathutils import Matrix, Vector

V = Vector
X, Y, Z = (V(v) for v in ((1, 0, 0), (0, 1, 0), (0, 0, 1)))
METER = V((-0.316, -0.156, 0.938))
HOLSTER = V((-0.193, -0.161, 1.018))
KIT = V((0.18, -0.115, 1.017))
PROBE = METER + Z * 0.179
TEST_LOOP = V((-0.556, -0.35, 1.32))
LATCH = (98, 130)
STEP = 0.495
PERIOD = 26
FPS = 24
END = 222
SIDES = ((-1, ".R"), (1, ".L"))


def turn(axis, deg):
    return Matrix.Rotation(rad(deg), 3, axis)


def smooth(t):
    t = max(0, min(t, 1))
    return t * t * (3 - 2 * t)


def ramp(t, start, end):
    return smooth((t - start) / (end - start))


def span(t, a, b, c, d):
    return ramp(t, a, b) - ramp(t, c, d)


def strikes(side, patrol):
    """(frame, x, y, toe-out degrees, swing duration).

    Five steps into a wider two-foot stance, then push off with the rear boot.
    """
    result = []
    for step in range(-2, 7 if patrol else 4):
        if (-1) ** step == -side:
            result.append((step * 13, side * 0.096, (0 if patrol else 1.92) - STEP * step, side * 6, 10))
    if patrol:
        return result
    if side == -1:
        result.append((52, -0.174, -0.103, -24, 11))
    else:
        result.append((66, 0.151, 0.098, 7, 11))
    for step in range(7):
        if (-1) ** step == side:
            result.append((170 + step * 13, side * 0.096, -0.58 - STEP * step, side * 6, 11 if not step else 10))
    return result


def foot(t, side, patrol=False):
    contacts = strikes(side, patrol)
    index = next(i for i, event in enumerate(contacts) if event[0] > t)
    a, b = contacts[index - 1 : index + 1]
    lift = b[0] - b[4]
    u = max(0.0, (t - lift) / b[4])
    impact = -9 if patrol or a[0] not in (52, 66) else -4
    pitch = impact * (1 - ramp(t, a[0], a[0] + 3))
    pitch += (24 * ramp(t, lift - 3, lift) + 13 * ramp(u, 0, 0.29)) * (1 - ramp(u, 0.29, 0.83))
    pitch -= (4 if not patrol and b[0] in (52, 66) else 9) * ramp(u, 0.68, 1.0)
    toe = turn(X, pitch)
    az = turn(Z, a[3] + (b[3] - a[3]) * smooth(u))
    p = V((a[1], a[2], 0.129)).lerp(V((b[1], b[2], 0.129)), smooth(u))
    # Roll about the sole instead of rotating around an airborne ankle.
    pivot = V((0, -0.1938, -0.129)) if pitch > 0 else V((0, 0.096, -0.129))
    p += az @ (pivot - toe @ pivot)
    p.z += 0.071 * sin(pi * u) ** 2
    p.x += side * 0.03 * sin(pi * u) ** 2
    if patrol:
        p.y += STEP * t / 13
    return p, az @ toe @ turn(Z, -12 * side)


class Skeleton:
    """World-space orientations converted to local rest-relative quaternions."""

    def __init__(self, rig):
        self.rig = rig
        self.rest = {b.name: b.head_local.copy() for b in rig.data.bones}
        self.parents = {b.name: b.parent.name if b.parent else None for b in rig.data.bones}
        self.bases = {b.name: b.matrix_local.to_3x3() for b in rig.data.bones}
        self.p = {}
        self.d = {}
        self.last = {}

    def joint(self, name):
        parent = self.parents[name]
        return self.p[parent] + self.d[parent] @ (self.rest[name] - self.rest[parent])

    def rotate(self, name, mat):
        self.p[name] = self.joint(name)
        self.d[name] = mat

    def length(self, name, end):
        return (self.rest[end] - self.rest[name]).length

    def reach(self, start, middle, end, target, pole, orientation):
        root = self.joint(start)
        l1, l2 = self.length(start, middle), self.length(middle, end)
        diff = target - root
        direction = diff.normalized()
        dist = min(l1 + l2 - 0.0004, max(diff.length, abs(l1 - l2) + 0.0004))
        along = (l1 * l1 + dist * dist - l2 * l2) / (2 * dist)
        height = sqrt(max(0, l1 * l1 - along * along))
        elbow = root + direction * along + (pole - pole.project(direction)).normalized() * height
        for a, b, aim in ((start, middle, elbow - root), (middle, end, root + direction * dist - elbow)):
            self.rotate(a, (self.rest[b] - self.rest[a]).rotation_difference(aim).to_matrix())
        self.rotate(end, orientation)

    def key(self, frame):
        for name, mat in self.d.items():
            joint = self.rig.pose.bones[name]
            parent = self.parents[name]
            basis = self.bases[name]
            if not parent or name == "Meter":
                offset = self.p[name] - self.rest[name]
                if parent:
                    offset = self.d[parent].transposed() @ (self.p[name] - self.joint(name))
                joint.location = basis.transposed() @ offset
                joint.keyframe_insert(data_path="location", frame=frame)
            if parent:
                mat = self.d[parent].transposed() @ mat
            q = (basis.transposed() @ mat @ basis).to_quaternion()
            if name in self.last and q.dot(self.last[name]) < 0:
                q.negate()
            self.last[name] = q
            joint.rotation_mode = "QUATERNION"
            joint.rotation_quaternion = q
            joint.keyframe_insert(data_path="rotation_quaternion", frame=frame)


def position(t):
    # Hermite braking and push-off preserve the walking speed at either end.
    def brake(u, speed):
        return u * (speed + u * (3 - 2 * speed + (speed - 2) * u))

    if t <= 39:
        return 1.92 + STEP * (0.5 - t / 13)
    if t < 66:
        return 0.6825 * (1 - brake((t - 39) / 27, STEP / 13 * 27 / 0.6825))
    if t < 156:
        return 0
    if t < 183:
        return -0.8275 * (1 - brake((183 - t) / 27, STEP / 13 * 27 / 0.8275))
    return -0.8275 - STEP * (t - 183) / 13


def pose(rig, t, clip):
    patrol = clip == "Line_Walk"
    idle = clip == "Off_Duty"
    cycle = t * 2 * pi / 144
    frame = t
    if idle:
        t = 71
    phase = t * pi / 13
    if t > 150:
        phase = (t - 157) * pi / 13
    stride = 1 if patrol else 1 - span(t, 41, 66, 155, 176)
    inspect = 0 if patrol else span(t, 52, 84, 141, 166)
    engage = 0 if patrol else span(t, 67, 90, 135, 156)
    latch = 0 if patrol else span(t, 90, LATCH[0], LATCH[1], 137)
    breath = sin(phase * 0.25) if not patrol else 0
    read_panel = 0 if patrol else span(t, 100, 110, 115, 123)
    confirm = 0 if patrol else span(t, 118, 123, 124, 128)
    sway = -stride * sin(phase - 0.2)
    if idle:
        breath = sin(cycle * 2)
        sway = sin(cycle)
        inspect = engage = 0.0
    stride_yaw = 5.8 * cos(phase) * stride
    floor = {s: foot(t, s, patrol) for s, _ in SIDES}

    hip = turn(Z, stride_yaw - 7 * inspect) @ turn(Y, -3.0 * sway + 1.7 * engage)
    center = V(
        (
            0.012 + 0.028 * sway - 0.055 * inspect,
            (0 if patrol else position(t)) - 0.019 * engage,
            0.873 - 0.038 * cos(phase - 0.22) ** 2 * stride - 0.052 * engage + 0.026 * latch,
        )
    )
    # Shorten the stride vertically at double support, never lengthen the legs.
    for side, suffix in SIDES:
        thigh, shin, boot = [name + suffix for name in ("Thigh", "Shin", "Boot")]
        reach = rig.length(thigh, shin) + rig.length(shin, boot) - 0.004
        offset = hip @ (rig.rest[thigh] - rig.rest["Hips"])
        ankle = floor[side][0]
        xy = (center + offset - ankle).xy
        center.z = min(center.z, ankle.z + sqrt(reach**2 - xy.length_squared) - offset.z)
    if idle:
        center.z += 0.003 * breath
    rig.p["Hips"] = center
    rig.d["Hips"] = hip
    for side, suffix in SIDES:
        point, roll = floor[side]
        knee = V((side * 0.15 - 0.27 * inspect, -1, 0))
        rig.reach("Thigh" + suffix, "Shin" + suffix, "Boot" + suffix, point, knee, roll)

    rig.rotate(
        "Spine", turn(Z, -stride_yaw / 4 - 17 * inspect) @ turn(X, 4 + 7 * inspect) @ turn(Y, sway - 3 * engage)
    )
    chest = turn(Z, -stride_yaw - 28 * inspect) @ turn(X, 6 + 8 * inspect + breath) @ turn(Y, sway - 6 * engage)
    rig.rotate("Chest", chest)
    look = 0 if patrol else span(t, 27, 62, 147, 167)
    if idle:
        look = 0.35 * sin(cycle)
    head = (
        turn(Z, -2 * cos(phase) * stride - 44 * look - 22 * read_panel)
        @ turn(X, 4 + 21 * engage - 20 * read_panel + 5 * confirm + 0.85 * breath)
        @ turn(Y, sway + 4 * engage)
    )
    rig.rotate("Head", head)
    # Counter-swing the empty hands, with a short delay from shoulder to wrist.
    for name, bend, delay in (("UpperArm.L", -17, 0), ("Forearm.L", -21, 0.32), ("Hand.L", -20, 0.48)):
        rig.rotate(
            name,
            turn(Z, -18 * inspect)
            @ turn(X, bend * cos(phase - delay) * stride - 9 * inspect + breath)
            @ turn(Y, 3 + 3 * inspect),
        )

    # Draw the instrument from the belt, clear the cable from below, seat
    # the fork and hold it steady. Reverse in order before releasing the grip.
    using = not (idle or patrol)
    catch = span(t, 43, 61, 155, 172) if using else 0
    grip = span(t, 59, 66, 152, 158) if using else 0
    lift = span(t, 66, 74, 144, 152) if using else 0
    arc = span(t, 66, 79, 136, 152) if using else 0
    extend = span(t, 73, 90, 137, 146) if using else 0
    seat = center + hip @ (HOLSTER - rig.rest["Hips"])
    seat_rot = hip @ turn(Z, -24)
    device = seat_rot.to_quaternion().slerp(turn(Z, -10).to_quaternion(), extend).to_matrix()
    cradle = seat - X * (0.025 * lift) - Y * (0.074 * arc) + Z * (0.097 * lift)
    placed = TEST_LOOP - device @ (PROBE - METER) - Z * (0.106 * (1 - latch))
    rig.p["Meter"] = cradle.lerp(placed, extend)
    rig.d["Meter"] = device

    for name, bend, delay in (("UpperArm.R", 17, 0), ("Forearm.R", 21, 0.32), ("Hand.R", 20, 0.48)):
        angle = bend * cos(phase - delay) * stride + breath
        rig.rotate(name, turn(X, angle + (74 if name == "Hand.R" else 0)) @ turn(Y, -3))
    wrist = rig.p["Meter"] - device @ (METER - rig.rest["Hand.R"])
    if catch:
        neutral = {n: rig.d[n] for n in ("UpperArm.R", "Forearm.R", "Hand.R")}
        rig.reach("UpperArm.R", "Forearm.R", "Hand.R", wrist, V((-0.86, 1, -0.33)), device)
        for name, free in neutral.items():
            rig.rotate(name, free.to_quaternion().slerp(rig.d[name].to_quaternion(), catch).to_matrix())
    rig.rotate("Fingers.R", rig.d["Hand.R"] @ turn(Z, -52 * (1 - grip)))
    rig.rotate("Thumb.R", rig.d["Hand.R"] @ turn(Z, 27 * (1 - grip)))
    # The fuse pouch lags the belt on each step and settles after braking.
    rig.rotate("FuseKit", hip @ turn(X, 9 * sin(phase - 0.41) * stride + 3 * breath) @ turn(Y, 2.5 * sway))
    rig.key(frame)


def bake(rig):
    actions = []
    for name, end in (("Grid_Rounds", END), ("Line_Walk", PERIOD), ("Off_Duty", 144)):
        action = bpy.data.actions.new(name)
        action.use_fake_user = True
        rig.animation_data_create().action = action
        skeleton = Skeleton(rig)
        for t in range(end + 1):
            pose(skeleton, t, name)
        for curve in action.fcurves:
            for key in curve.keyframe_points:
                key.interpolation = "LINEAR"
        actions.append(action)
    return actions
