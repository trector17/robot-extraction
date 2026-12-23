class_name CompassStrip
extends Control
## C105 (improvements H51): compass strip + off-screen chevrons for a run.
##
## Strip (top centre, the top slot): a heading tape that turns with
## the camera. N / NE / E ... letters and ticks on top, a row of marker icons
## under them for live exits, tracked objectives (pinned raid events: vault,
## bounty, courier uplink, hauler, last lift), pinged loot (survey reveals,
## locked-crate beacons, mapped dig sites), your lost wreck (C57) and threats
## (Echo-pinged / revealed bots, mag storms). The marker closest to dead
## ahead gets its name and distance on the strip's bottom line.
##
## Chevrons: priority targets (nearest live exit in your zone, your wreck,
## tracked objectives) that are off screen get a chevron on an ellipse around
## the reticle, pointing the way to turn, with the distance under it. The
## ellipse keeps them clear of the corner minimap and the side panels (C16).
##
## Lives on the HUD layer (so HUD opacity applies and the inventory / loot
## windows cover it). The raid clock panel (while shown), the boss bar and the
## HOT ZONE tag stack under it through strip_bottom() and stack_top(). Settings > Interface: "show_compass", "edge_chevrons".
## Tuning: data/compass.json.

const CFG_PATH := "res://data/compass.json"
const DEFAULTS := {
	"strip_width": 520.0, "span_deg": 180.0, "focus_deg": 8.0, "crate_range": 160.0,
	"loot_max": 5, "threat_max": 6, "chevron_max": 4,
	"chevron_rx": 0.32, "chevron_ry": 0.34, "chevron_fov_margin": 0.9,
}
const H := 54.0
const GAP := 6.0
const TOP := 12.0
const SIDE_CLEAR := 438.0   # the objective block reaches 430 px in from the right edge
const MIN_WIDTH := 240.0
const CARDINALS := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
const C_FRAME := Color(0.55, 0.95, 1.0)
const C_TICK := Color(0.75, 0.9, 0.92)
const C_NORTH := Color(1.0, 0.85, 0.4)
const C_EXIT := Color(0.2, 1.0, 0.4)
const C_EXIT_CLOSING := Color(1.0, 0.8, 0.15)
const C_EXIT_CALLING := Color(1.0, 0.65, 0.1)
const C_EXIT_LOCKED := Color(0.3, 0.75, 1.0)
const C_LOOT := Color(1.0, 0.65, 0.15)
const C_THREAT := Color(1.0, 0.28, 0.22)
const C_RIVAL := Color(1.0, 0.3, 1.0)

static var _cfg: Dictionary = {}

var world: Node = null
var hud: Node = null
var _font: Font
var _t: float = 0.0
var _markers: Array = []
var _heading: float = 0.0     # degrees, 0 = north (-Z), 90 = east (+X)
var _half_fov: float = 40.0   # degrees, horizontal
var _chevrons: Array = []     # [{marker, rel}] drawn this frame (tests read it)
# Per-frame work is kept cheap: the marker list (group scans) is rebuilt a few
# times a second, in between the markers are only re-measured from where the
# player is now, and the canvas is rebuilt only when the picture changed.
const SLOW_PERIOD := 0.15
var _slow_t: float = 0.0
var _strip_c: bool = true     # cached settings (re-read every SLOW_PERIOD)
var _chev_c: bool = true
var _marker_sig: int = 0
var _marker_ver: int = 0
var _drawn_key: Array = []
var _view_key: Array = []
var _pp := Vector2.ZERO       # player ground position this frame


static func attach(w: Node) -> CompassStrip:
	var h: Variant = w.get("hud")
	if not (h is CanvasLayer):
		return null
	var c := CompassStrip.new()
	c.name = "CompassStrip"
	c.world = w
	c.hud = h
	(h as Node).add_child(c)
	var a: Variant = (h as Node).get("_hud_alpha")
	if a != null:
		c.modulate.a = float(a)
	return c


# ----------------------------------------------------------------- tuning
static func cfg() -> Dictionary:
	if _cfg.is_empty():
		_cfg = DEFAULTS.duplicate()
		if FileAccess.file_exists(CFG_PATH):
			var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(CFG_PATH))
			if d is Dictionary:
				for k in d:
					if not String(k).begins_with("_"):
						_cfg[k] = d[k]
	return _cfg


static func num(key: String) -> float:
	return float(cfg().get(key, DEFAULTS.get(key, 0)))


static func setting(key: String) -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var s: Node = tree.root.get_node_or_null("/root/Settings") if tree != null else null
	if s == null:
		return true
	var v: Variant = s.call("get_value", key)
	return true if v == null else bool(v)


# ------------------------------------------------------------ pure maths
## Camera / robot yaw (radians, Godot Y rotation) -> compass heading in
## degrees. Forward for yaw y is (-sin y, -cos y) on XZ, so heading = -y.
static func heading_from_yaw(yaw: float) -> float:
	return fposmod(rad_to_deg(-yaw), 360.0)


## Bearing (degrees, 0 = north / -Z, 90 = east / +X) of a ground-plane offset.
static func bearing_of(rel_xz: Vector2) -> float:
	return fposmod(rad_to_deg(atan2(rel_xz.x, -rel_xz.y)), 360.0)


## Signed turn from the heading to a bearing, -180..180 (+ = to the right).
static func rel_angle(bearing: float, heading: float) -> float:
	return wrapf(bearing - heading, -180.0, 180.0)


## X on a strip `width` px wide showing `span` degrees for a relative angle.
static func strip_x(rel: float, width: float, span: float) -> float:
	return width * 0.5 + rel / (span * 0.5) * width * 0.5


## Chevron spot on the ellipse around `centre` for a relative angle
## (0 = up / ahead, 90 = right, 180 = down / behind).
static func chevron_pos(rel: float, centre: Vector2, radii: Vector2) -> Vector2:
	var a := deg_to_rad(rel)
	return centre + Vector2(sin(a) * radii.x, -cos(a) * radii.y)


## True when a target at `rel` degrees is outside the camera's view.
static func off_screen(rel: float, half_fov: float) -> bool:
	return absf(rel) > half_fov * num("chevron_fov_margin")


## Horizontal half field of view in degrees for a camera on a viewport.
static func half_hfov(cam: Camera3D, vp_size: Vector2) -> float:
	if cam == null or vp_size.y <= 0.0:
		return 40.0
	var aspect := vp_size.x / vp_size.y
	var v := deg_to_rad(cam.fov) * 0.5
	if cam.keep_aspect == Camera3D.KEEP_WIDTH:
		return cam.fov * 0.5
	return rad_to_deg(atan(tan(v) * aspect))


## Top edge for what comes right under the strip (the raid clock panel): the
## top slot itself while the strip is off.
static func strip_bottom(parent: Node) -> float:
	var c := parent.get_node_or_null("CompassStrip") as CompassStrip if parent != null else null
	if c == null or not c.visible or not c.strip_on():
		return TOP
	return TOP + H + GAP


## Top edge for widgets under the strip and, while it shows, the raid clock
## panel (boss bar, HOT ZONE tag).
static func stack_top(parent: Node) -> float:
	var top := strip_bottom(parent)
	var clock := parent.get_node_or_null("RaidClockWidget") as Control if parent != null else null
	if clock != null and clock.visible:
		top += clock.size.y + GAP
	return top


## Top edge under everything in the top-centre stack (the handler radio).
static func stack_end(parent: Node) -> float:
	var top := stack_top(parent)
	for n in ["BossBar", "HotZoneBadge"]:
		var c := parent.get_node_or_null(n) as Control if parent != null else null
		if c != null and c.visible:
			top = maxf(top, c.offset_bottom + GAP)
	return top


# ----------------------------------------------------------------- state
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_font = ThemeDB.fallback_font
	# A settings toggle takes effect next frame, not on the next slow pass.
	var st := get_node_or_null("/root/Settings")
	if st != null and st.has_signal("changed"):
		st.connect("changed", func(_k: String) -> void: _slow_t = 0.0)


func strip_on() -> bool:
	return setting("show_compass")


func chevrons_on() -> bool:
	return setting("edge_chevrons")


func _modal() -> bool:
	return hud != null and is_instance_valid(hud) and hud.has_method("modal_open") and bool(hud.call("modal_open"))


func _process(delta: float) -> void:
	_t += delta
	_slow_t -= delta
	var slow := _slow_t <= 0.0
	if slow:
		_slow_t = SLOW_PERIOD
		_strip_c = strip_on()
		_chev_c = chevrons_on()
	var pl := _player()
	visible = (_strip_c or _chev_c) and pl != null and not _modal()
	if not visible:
		_chevrons.clear()
		_drawn_key = []
		_view_key = []
		return
	if slow:
		_refresh_full()
	else:
		_update_view()
		# Same view and player spot as last frame: markers and chevrons stand.
		_pp = _node_xz_of(pl)
		var vk: Array = [snappedf(_heading, 0.02), snappedf(_pp.x, 0.02), snappedf(_pp.y, 0.02), _half_fov]
		if vk != _view_key:
			_view_key = vk
			_remeasure(_pp)
	var key := _draw_key()
	if key != _drawn_key:
		_drawn_key = key
		queue_redraw()


## Re-reads heading, FOV and markers (the full pass; tests call it too).
func refresh() -> void:
	_strip_c = strip_on()
	_chev_c = chevrons_on()
	_refresh_full()


func _refresh_full() -> void:
	_update_view()
	_markers = collect_markers()
	var sig := _sig_of(_markers)
	if sig != _marker_sig:
		_marker_sig = sig
		_marker_ver += 1
	_chevrons = pick_chevrons(_markers, _heading, _half_fov) if _chev_c else []
	_pp = _player_xz()
	_view_key = [snappedf(_heading, 0.02), snappedf(_pp.x, 0.02), snappedf(_pp.y, 0.02), _half_fov]


## Camera heading and field of view (cheap; every frame).
func _update_view() -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null and cam.is_inside_tree():
		var f := -cam.global_transform.basis.z
		if Vector2(f.x, f.z).length() > 0.05:
			_heading = bearing_of(Vector2(f.x, f.z))
		else:
			_heading = heading_from_yaw(_player_yaw())
		_half_fov = half_hfov(cam, get_viewport_rect().size)
	else:
		_heading = heading_from_yaw(_player_yaw())


## Between full passes: re-measure the cached markers from where the player is
## now and re-pick the chevrons for the current heading.
func _remeasure(pp: Vector2) -> void:
	for m in _markers:
		m["from"] = pp
		m["dist"] = pp.distance_to(m["pos"])
	_chevrons = pick_chevrons(_markers, _heading, _half_fov) if _chev_c else []


## Cheap fingerprint of what the marker list shows (kind, spot, name, colour,
## priority); distances are excluded, they are re-measured every frame.
static func _sig_of(ms: Array) -> int:
	var flat: Array = []
	for m in ms:
		flat.append(m["pos"])
		flat.append(m["kind"])
		flat.append(m["label"])
		flat.append(m["color"])
		flat.append(m["prio"])
	return hash(flat)


## Everything _draw() reads, snapped under a pixel: view, player spot, the
## marker list, the integer distances on the labels, and the two animations
## (chevron pulse, wreck ring) while they exist.
func _draw_key() -> Array:
	var key: Array = [snappedf(_heading, 0.02), snappedf(_pp.x, 0.02), snappedf(_pp.y, 0.02), _half_fov,
		_marker_ver, _strip_c, _chev_c, size, get_viewport_rect().size]
	var wreck := false
	for m in _markers:
		key.append(int(m["dist"]))
		if m["kind"] == "wreck":
			wreck = true
	if wreck:
		key.append(snappedf(fmod(_t * 0.8, 1.0), 0.025))
	if _chev_c and not _chevrons.is_empty() and not A11y.steady():
		key.append(_pulse())
	return key


func _pulse() -> float:
	return snappedf(0.75 + 0.25 * sin(_t * 5.0), 0.04)  # alpha steps of 0.04 read as a smooth pulse


func heading() -> float:
	return _heading


func markers() -> Array:
	return _markers


func chevrons() -> Array:
	return _chevrons


func strip_rect() -> Rect2:
	var vw := get_viewport_rect().size.x if is_inside_tree() else 1600.0
	# A narrow canvas shortens the tape so it stays clear of the objective block.
	var w := minf(num("strip_width"), maxf(MIN_WIDTH, vw - 2.0 * SIDE_CLEAR))
	return Rect2(Vector2((vw - w) * 0.5, TOP), Vector2(w, H))


# ---------------------------------------------------------------- markers
func _wget(prop: String) -> Variant:
	if world == null or not is_instance_valid(world):
		return null
	return world.get(prop)


func _player() -> Node3D:
	var p: Variant = _wget("player")
	return p if p is Node3D and is_instance_valid(p) else null


func _player_yaw() -> float:
	var p := _player()
	if p == null:
		return 0.0
	var y: Variant = p.get("yaw")
	return float(y) if y != null else p.rotation.y


func _player_xz() -> Vector2:
	return _node_xz_of(_player())


func _node_xz_of(p: Node3D) -> Vector2:
	if p == null:
		return Vector2.ZERO
	var v := p.global_position if p.is_inside_tree() else p.position
	return Vector2(v.x, v.z)


static func _node_xz(n: Variant) -> Variant:
	if not (n is Node3D) or not is_instance_valid(n) or (n as Node).is_queued_for_deletion():
		return null
	var n3 := n as Node3D
	var v := n3.global_position if n3.is_inside_tree() else n3.position
	return Vector2(v.x, v.z)


func _group(g: String) -> Array:
	return get_tree().get_nodes_in_group(g) if is_inside_tree() else []


static func _prop(n: Object, prop: String, default: Variant = null) -> Variant:
	var v: Variant = n.get(prop)
	return default if v == null else v


## Everything the strip shows: [{pos: Vector2 xz, kind, color, label,
## prio: bool (gets a chevron), dist}]. kinds: exit, objective, loot,
## wreck, threat.
func collect_markers() -> Array:
	var out: Array = []
	var pp := _player_xz()
	var zone := String(_wget("player_zone")) if _wget("player_zone") != null else ""
	# Live exits; the nearest one in your zone is the priority target.
	var best := -1
	var best_d := INF
	for n in _group("extracts"):
		var p: Variant = _node_xz(n)
		if p == null:
			continue
		var st := String(_prop(n, "state", "open"))
		if st != "open" and st != "calling" and st != "locked":
			continue
		var col := C_EXIT
		if st == "locked":  # C47 hack / toll / crate-only exit: shown, never the priority target
			col = C_EXIT_LOCKED
		elif st == "calling":
			col = C_EXIT_CALLING
		elif float(_prop(n, "closes_in", -1.0)) >= 0.0:
			col = C_EXIT_CLOSING
		var d := pp.distance_to(p)
		out.append({"pos": p, "kind": "exit", "color": col, "label": RaidClock.short_name(String(_prop(n, "display_name", "Exit"))),
			"prio": false, "dist": d})
		if st != "locked" and (zone == "" or String(_prop(n, "zone", "")) == zone) and d < best_d:
			best_d = d
			best = out.size() - 1
	if best >= 0:
		out[best]["prio"] = true
	# Your lost bot from an earlier run (C57).
	for n in _group(WreckRecovery.GROUP):
		var p: Variant = _node_xz(n)
		if p == null:
			continue
		var sal: Variant = _prop(n, "salvage", [])
		if (sal is Array and not (sal as Array).is_empty()) or int(_prop(n, "salvage_scrap", 0)) > 0:
			out.append({"pos": p, "kind": "wreck", "color": WreckRecovery.COL, "label": "YOUR WRECK", "prio": true, "dist": pp.distance_to(p)})
	# Tracked objectives + survey-pinged loot from raid events.
	var loot: Array = []
	var threats: Array = []
	var ev: Variant = _wget("events")
	if ev is Object and is_instance_valid(ev) and (ev as Object).has_method("markers"):
		for m in ev.call("markers", false):
			if not (m is Dictionary) or not (m.get("pos") is Vector2):
				continue
			var k := String(m.get("kind", ""))
			var p: Vector2 = m["pos"]
			var col: Color = m.get("color", Color.WHITE)
			if k == "reveal":
				loot.append({"pos": p, "kind": "loot", "color": col, "label": "PINGED", "prio": false, "dist": pp.distance_to(p)})
			elif k == "storm":
				threats.append({"pos": p, "kind": "threat", "color": col, "label": String(m.get("label", "STORM")), "prio": false, "dist": pp.distance_to(p)})
			elif bool(m.get("pin", false)) and k != "route_end":
				var lbl := String(m.get("label", ""))
				out.append({"pos": p, "kind": "objective", "color": col, "label": lbl if lbl != "" else k.to_upper(), "prio": true, "dist": pp.distance_to(p)})
	# Locked crates broadcast a beacon; mapped dig sites are always known.
	var cr := num("crate_range")
	for n in _group("locked_crates"):
		var p: Variant = _node_xz(n)
		if p != null and not bool(_prop(n, "carried", false)) and pp.distance_to(p) <= cr:
			loot.append({"pos": p, "kind": "loot", "color": C_LOOT, "label": "CRATE", "prio": false, "dist": pp.distance_to(p)})
	for n in _group("dig_sites"):
		var p: Variant = _node_xz(n)
		if p != null and String(_prop(n, "map_item", "")) != "" and not bool(_prop(n, "is_dug", false)):
			loot.append({"pos": p, "kind": "loot", "color": Loot.tier_color(int(_prop(n, "tier", 2))), "label": "DIG SITE", "prio": false, "dist": pp.distance_to(p)})
	# Threats: bots your Echo Ping tagged, revealed rivals.
	var me := _player()
	# Rivals leave "enemies" for "rivals" (rival_robot.gd), so check both.
	var foes := _group("enemies")
	for n in _group("rivals"):
		if not foes.has(n):
			foes.append(n)
	for n in foes:
		var p: Variant = _node_xz(n)
		if p == null or n == me or bool(_prop(n, "dead", false)):
			continue
		var rival := (n as Node).is_in_group("rivals")
		if CoreAbility.is_pinged(n) or (rival and bool(_prop(n, "revealed", false))):
			threats.append({"pos": p, "kind": "threat", "color": C_RIVAL if rival else C_THREAT, "label": "RIVAL" if rival else "HOSTILE", "prio": false, "dist": pp.distance_to(p)})
	out.append_array(_nearest(loot, int(num("loot_max"))))
	out.append_array(_nearest(threats, int(num("threat_max"))))
	for m in out:
		m["from"] = pp
	return out


static func _nearest(arr: Array, n: int) -> Array:
	arr.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["dist"]) < float(b["dist"]))
	return arr.slice(0, maxi(0, n))


## Off-screen priority markers, nearest first, capped: [{marker, rel}].
static func pick_chevrons(ms: Array, heading_deg: float, half_fov: float) -> Array:
	var out: Array = []
	var pri: Array = []
	for m in ms:
		if bool(m.get("prio", false)):
			pri.append(m)
	pri.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		# Your wreck first, then objectives, then the exit; nearest first within a kind.
		var ra := _kind_rank(String(a["kind"]))
		var rb := _kind_rank(String(b["kind"]))
		return ra < rb if ra != rb else float(a["dist"]) < float(b["dist"]))
	for m in pri:
		var rel := rel_angle(bearing_of((m["pos"] as Vector2) - _origin_of(m)), heading_deg)
		if off_screen(rel, half_fov):
			out.append({"marker": m, "rel": rel})
		if out.size() >= int(num("chevron_max")):
			break
	return out


static func _kind_rank(k: String) -> int:
	return {"wreck": 0, "exit": 1, "objective": 2}.get(k, 3)


## Markers carry the player position they were measured from.
static func _origin_of(m: Dictionary) -> Vector2:
	return m.get("from", Vector2.ZERO)


# ------------------------------------------------------------------ draw
func _draw() -> void:
	if _font == null:
		return
	var pp := _player_xz()
	if _strip_c:
		_draw_strip(pp)
	if _chev_c:
		_draw_chevrons()


func _draw_strip(pp: Vector2) -> void:
	var r := strip_rect()
	var w := r.size.x
	var span := num("span_deg")
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.02, 0.05, 0.07, 0.72)
	bg.border_color = Color(C_FRAME, 0.55)
	bg.set_border_width_all(2)
	bg.set_corner_radius_all(6)
	draw_style_box(bg, r)
	var o := r.position
	# Ticks every 15 degrees, letters every 45.
	var first := int(floor((_heading - span * 0.5) / 15.0)) * 15
	var d := first
	while d <= _heading + span * 0.5 + 15.0:
		var rel := rel_angle(float(d), _heading)
		var x := strip_x(rel, w, span)
		if x >= 6.0 and x <= w - 6.0:
			var deg := posmod(d, 360)
			var major := deg % 45 == 0
			var fade := 1.0 - absf(rel) / (span * 0.5) * 0.6
			draw_line(o + Vector2(x, 2), o + Vector2(x, 9.0 if major else 6.0), Color(C_TICK, 0.8 * fade), 2.0 if major else 1.0)
			if major:
				var lbl: String = CARDINALS[deg / 45]
				var col := C_NORTH if deg == 0 else Color(C_TICK, fade)
				_text(o + Vector2(x - 20, 24), lbl, 15 if lbl.length() == 1 else 13, col, HORIZONTAL_ALIGNMENT_CENTER, 40)
		d += 15
	# Centre notch (where you're facing).
	var cx := o.x + w * 0.5
	draw_colored_polygon(PackedVector2Array([Vector2(cx - 6, o.y), Vector2(cx + 6, o.y), Vector2(cx, o.y + 7)]), C_FRAME)
	# Marker icons: priority last so they sit on top.
	var focus: Dictionary = {}
	var focus_rel := num("focus_deg")
	var order := _markers.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["prio"]) < int(b["prio"]))
	for m in order:
		var rel := rel_angle(bearing_of((m["pos"] as Vector2) - pp), _heading)
		var x := strip_x(rel, w, span)
		var edge := x < 10.0 or x > w - 10.0
		if edge and not bool(m["prio"]):
			continue
		x = clampf(x, 10.0, w - 10.0)
		_draw_icon(o + Vector2(x, 33), m, 0.55 if edge else 1.0)
		if edge:
			var s := signf(rel)
			var tip := o + Vector2(x + s * 9.0, 33)
			draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-s * 5, -4), tip + Vector2(-s * 5, 4)]), Color(m["color"], 0.8))
		elif absf(rel) <= focus_rel and (focus.is_empty() or absf(rel) < float(focus["rel"]) or (bool(m["prio"]) and not bool(focus["m"]["prio"]))):
			focus = {"m": m, "rel": absf(rel)}
	if not focus.is_empty():
		var fm: Dictionary = focus["m"]
		_text(o + Vector2(0, H - 5), "%s · %dm" % [String(fm["label"]), int(fm["dist"])], 13, Color(fm["color"]).lerp(Color.WHITE, 0.3), HORIZONTAL_ALIGNMENT_CENTER, w)


func _draw_icon(at: Vector2, m: Dictionary, alpha: float) -> void:
	var col := Color(m["color"], alpha)
	var dark := Color(0, 0, 0, 0.75 * alpha)
	match String(m["kind"]):
		"exit":  # ring with a cross, like the minimap's extract
			draw_circle(at, 7.0, dark)
			draw_arc(at, 5.5, 0, TAU, 16, col, 2.0)
			draw_line(at + Vector2(0, -3), at + Vector2(0, 3), col, 2.0)
			draw_line(at + Vector2(-3, 0), at + Vector2(3, 0), col, 2.0)
		"wreck":  # cyan ring with an X, pulsing
			draw_circle(at, 7.5, dark)
			draw_arc(at, 6.0, 0, TAU, 16, col, 2.0)
			draw_line(at + Vector2(-3.5, -3.5), at + Vector2(3.5, 3.5), col, 2.0)
			draw_line(at + Vector2(-3.5, 3.5), at + Vector2(3.5, -3.5), col, 2.0)
			var p := snappedf(fmod(_t * 0.8, 1.0), 0.025)
			draw_arc(at, 6.0 + p * 6.0, 0, TAU, 16, Color(col, (1.0 - p) * alpha), 1.2)
		"objective":  # diamond
			var r := 6.5
			var pts := PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, 0), at + Vector2(0, r), at + Vector2(-r, 0)])
			draw_colored_polygon(pts, dark)
			var inner := PackedVector2Array([at + Vector2(0, -r + 2), at + Vector2(r - 2, 0), at + Vector2(0, r - 2), at + Vector2(-r + 2, 0)])
			draw_colored_polygon(inner, col)
		"loot":  # small square
			draw_rect(Rect2(at - Vector2(5, 5), Vector2(10, 10)), dark)
			draw_rect(Rect2(at - Vector2(3.5, 3.5), Vector2(7, 7)), col)
		"threat":  # downward triangle
			var pts := PackedVector2Array([at + Vector2(-5.5, -4), at + Vector2(5.5, -4), at + Vector2(0, 5)])
			draw_colored_polygon(pts, col)
			pts.append(pts[0])
			draw_polyline(pts, dark, 1.2)
		_:
			draw_circle(at, 4.0, col)


func _draw_chevrons() -> void:
	var vs := get_viewport_rect().size
	var centre := vs * 0.5
	var radii := Vector2(vs.x * num("chevron_rx"), vs.y * num("chevron_ry"))
	var pulse := _pulse() if not A11y.steady() else 1.0
	for c in _chevrons:
		var m: Dictionary = c["marker"]
		var rel := float(c["rel"])
		var at := chevron_pos(rel, centre, radii)
		var dir := Vector2(sin(deg_to_rad(rel)), -cos(deg_to_rad(rel)))
		var side := dir.orthogonal()
		var col := Color(m["color"], pulse)
		# Two stacked chevrons pointing the way to turn.
		for k in 2:
			var tip := at + dir * (10.0 - k * 9.0)
			var pts := PackedVector2Array([tip - dir * 9.0 + side * 10.0, tip, tip - dir * 9.0 - side * 10.0])
			draw_polyline(pts, Color(0, 0, 0, 0.8), 6.0)
			draw_polyline(pts, Color(col, col.a * (1.0 - k * 0.35)), 3.5)
		var icon := at - dir * 22.0
		_draw_icon(icon, m, 1.0)
		# Label on the side away from the chevron: above the icon when it
		# points down, under it otherwise.
		var tp := icon + Vector2(-70, -12 if dir.y > 0.3 else 24)
		_text(tp, "%s %dm" % [String(m["label"]), int(m["dist"])], 13, Color(m["color"]).lerp(Color.WHITE, 0.35), HORIZONTAL_ALIGNMENT_CENTER, 140)


func _text(pos: Vector2, s: String, size: int, col: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	var fs := UiFont.size(A11y.fs(size))
	draw_string_outline(_font, pos, s, align, width, fs, 4, Color(0, 0, 0, 0.9))
	draw_string(_font, pos, s, align, width, fs, col)
