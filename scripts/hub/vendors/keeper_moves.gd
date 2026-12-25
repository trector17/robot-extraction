class_name KeeperMoves
extends RefCounted
## How shopkeepers stand and move behind a counter: where each arm and the
## head go for an idle habit or an action, and the things they hold. The
## numbers assume the keeper stands COUNTER_GAP behind the counter's near edge
## with its top at COUNTER_Y, so a resting hand lies on the wood.
##
## Joints are the ones PilotModel hands out. Arm: x swings forward, y sweeps
## the bent forearm sideways, z out from the body. Elbow: how far it bends.

const A := preload("res://scripts/hub/vendors/vendor_art.gd")
const COUNTER_GAP := 0.42
## Upper arm and elbow that lay a hand on the counter top.
const REST_ARM := 0.42
const REST_ELBOW := 1.22
const CARRIED := ["tally", "sarge"]      # models with something in the left hand


## Targets for one moment: {head, torso, arm_r, arm_l, elbow_r, elbow_l,
## grip_r, grip_l}. `tt` is the keeper's own clock.
static func targets(idle: String, action: String, tt: float, carries: bool = false) -> Dictionary:
	var breath := sin(tt * 1.3)
	var p := {
		"head": Vector3(breath * 0.03, sin(tt * 0.6) * 0.42, 0),
		"torso": Vector3(-0.03 + breath * 0.012, sin(tt * 0.5) * 0.06, 0),
		"arm_r": Vector3(REST_ARM, 0.10, 0.04), "elbow_r": REST_ELBOW, "grip_r": -1.0,
		"arm_l": Vector3(REST_ARM, -0.12, -0.04), "elbow_l": REST_ELBOW, "grip_l": -1.0,
	}
	match idle:
		"wipe":    # rag circles over the counter top
			var a := sin(tt * 2.4) * 0.12
			p["arm_r"] = Vector3(REST_ARM + 0.06 + a, 0.08 + cos(tt * 2.4) * 0.30, 0.05)
			p["elbow_r"] = REST_ELBOW - 0.03 - a * 0.9
			p["head"] = Vector3(-0.22, 0.10 + cos(tt * 2.4) * 0.08, 0) if sin(tt * 0.31) > -0.4 else p["head"]
		"tap":     # drums the fingers of one hand
			p["elbow_r"] = REST_ELBOW + 0.05 * absf(sin(tt * 7.0)) * (1.0 if sin(tt * 0.9) > -0.2 else 0.0)
		"count":   # checks a list in the left hand
			p["head"] = Vector3(-0.30, -0.22, 0) if sin(tt * 0.45) > -0.35 else p["head"]
			p["arm_r"] = Vector3(0.44 + sin(tt * 3.1) * 0.03, 0.50 + sin(tt * 1.7) * 0.05, 0.05)
			p["elbow_r"] = 1.63
			p["grip_r"] = -0.5
			if carries:   # the free hand hovers over the list
				p["arm_r"].y -= 0.16
				p["elbow_r"] += 0.10
		"fuss":    # a tailor's hands are never still
			p["arm_r"] = Vector3(0.36, 0.50 + sin(tt * 1.9) * 0.06, 0.05)
			p["arm_l"] = Vector3(0.36, -0.50 + sin(tt * 1.9 + 0.9) * 0.06, -0.05)
			p["elbow_r"] = 1.52 + sin(tt * 1.9) * 0.05
			p["elbow_l"] = 1.46 + sin(tt * 1.9 + 1.4) * 0.05
			p["grip_r"] = -0.4
			p["grip_l"] = -0.4
		"stir":    # a bowl on one palm, chopsticks in the other hand
			p["arm_l"] = Vector3(0.34, -0.42, -0.05)
			p["elbow_l"] = 1.42
			p["grip_l"] = 1.0
			p["arm_r"] = Vector3(0.52 + sin(tt * 4.2) * 0.025, 0.62 + cos(tt * 4.2) * 0.035, 0.12)
			p["elbow_r"] = 1.62
			p["grip_r"] = -0.3
			p["head"] = Vector3(-0.26, 0.05, 0) if sin(tt * 0.4) > -0.5 else p["head"]
	if carries:
		p["arm_l"] = Vector3(0.30, -0.42, -0.05)
		p["elbow_l"] = 1.52 + breath * 0.01
		p["grip_l"] = 0.75
	match action:
		"wave":
			p["arm_r"] = Vector3(0.62, 0.0, 0.66 + sin(tt * 11.0) * 0.07)
			p["elbow_r"] = 2.15
			p["grip_r"] = 1.0
			p["head"] = Vector3(0.04, 0, 0.05)
			p["torso"] = Vector3(-0.02, 0, 0)
		"reach":   # hands something over
			p["arm_r"] = Vector3(0.95, 0.10, 0.0)
			p["elbow_r"] = 0.66
			p["grip_r"] = 1.0
			p["head"] = Vector3(-0.14, 0, 0)
			p["torso"] = Vector3(-0.12, 0, 0)
		"inspect":
			p["arm_r"] = Vector3(0.62 + sin(tt * 3.0) * 0.04, 0.42, 0.05)
			p["elbow_r"] = 1.42
			p["grip_r"] = 0.4
			if not carries:
				p["arm_l"] = Vector3(0.62 - sin(tt * 3.0) * 0.04, -0.42, -0.05)
				p["elbow_l"] = 1.42
				p["grip_l"] = 0.4
			p["head"] = Vector3(-0.28, sin(tt * 1.5) * 0.20, 0)
		"nod":
			p["head"] = Vector3(-0.24 * absf(sin(tt * 7.0)), 0, 0)
		"ladle":
			p["arm_r"] = Vector3(0.95 + sin(tt * 6.0) * 0.12, 0.05 + cos(tt * 6.0) * 0.16, 0.10)
			p["elbow_r"] = 1.05
			p["grip_r"] = -1.0
			p["head"] = Vector3(-0.22, -0.2, 0)
		"pull":
			p["arm_r"] = Vector3(0.75, 0, 0)
			p["elbow_r"] = 0.70
			p["head"] = Vector3(-0.2, 0, 0)
	return p


## Eases the joints toward the targets; blend 1 puts them there at once.
static func apply(parts: Dictionary, p: Dictionary, blend: float) -> void:
	for key: String in ["head", "torso", "arm_r", "arm_l"]:
		var n := parts[key] as Node3D
		n.rotation = n.rotation.lerp(p[key], blend)
	for side: String in ["r", "l"]:
		var e := parts.get("elbow_" + side) as Node3D
		if e == null:
			continue
		e.rotation.x = lerpf(e.rotation.x, p["elbow_" + side], blend)
		var was: float = e.get_meta("grip", 0.0)
		var now := lerpf(was, p["grip_" + side], blend)
		if absf(now - was) > 0.002:
			e.set_meta("grip", now)
			NpcPilot.set_grip(parts, side, now)


## Hangs something in a hand, lying on an upturned palm ("up") or held under
## a hand that faces down.
static func hold(parts: Dictionary, side: String, thing: Node3D, up: bool) -> void:
	var elbow := parts["elbow_" + side] as Node3D
	elbow.add_child(thing)
	thing.position = Vector3(0, -PilotModel.HAND_REACH - 0.05, -0.05 if up else 0.05)
	thing.rotation.x = -PI / 2


## A folded cleaning rag with soft bumps and a hanging corner.
static func rag(color: Color) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 10
	var at := func(i: int, j: int, lift: float) -> Vector3:
		var u := float(i) / n - 0.5
		var v := float(j) / n - 0.5
		var edge := maxf(absf(u), absf(v)) * 2.0
		var y := 0.012 * sin(u * 13.0 + v * 6.0) + 0.009 * sin(v * 17.0 - u * 5.0)
		return Vector3(u * (0.19 + 0.03 * sin(v * 9.0)), (y + 0.012) * (1.0 - edge * edge * 0.75) + lift, v * (0.16 + 0.025 * cos(u * 8.0)))
	for lift: float in [0.006, -0.004]:
		for i in n:
			for j in n:
				var q: Array[Vector3] = [at.call(i, j, lift), at.call(i + 1, j, lift), at.call(i + 1, j + 1, lift), at.call(i, j + 1, lift)]
				for k: int in ([0, 1, 2, 0, 2, 3] if lift > 0 else [0, 2, 1, 0, 3, 2]):
					st.set_uv(Vector2(q[k].x, q[k].z) * 5.0)
					st.add_vertex(q[k])
	st.index()
	st.generate_normals()
	var m := MeshInstance3D.new()
	m.name = "Rag"
	m.mesh = st.commit()
	m.material_override = A.plain(color, 0.95)
	return m
