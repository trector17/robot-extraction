class_name HotZone
extends Node
## C62 (improvements H7): high alert pays out.
## EnemyDirector flips the yard into a HOT ZONE when the alert passes
## hot_zone.enter_pct (data/maps.json) and back when it decays below
## exit_pct. While hot, Scrap from containers and wrecks pays scrap_mult
## (LootInteract.give_drops, PlayerRobot wreck salvage) and kills and
## searches earn xp_mult XP (RunTracker "HOT ZONE bonus" debrief line).
##
## This node is the deployment side: the HUD tag beside the raid clock
## (alert meter, the payout while hot), the banner and the log lines.
## DeployWorld: HotZone.attach(self) once the director and HUD exist.

var world: Node
var director: EnemyDirector
var badge: Badge


static func attach(w: Node) -> HotZone:
	var d: EnemyDirector = w.get("director")
	var hud: Node = w.get("hud")
	if d == null or hud == null:
		return null
	var hz := HotZone.new()
	hz.name = "HotZone"
	hz.world = w
	hz.director = d
	w.add_child(hz)
	hz.badge = Badge.new()
	hz.badge.name = "HotZoneBadge"
	hz.badge.director = d
	hud.add_child(hz.badge)
	d.hot_zone_changed.connect(hz._on_hot_zone_changed)
	return hz


func _on_hot_zone_changed(on: bool) -> void:
	if world == null or director == null:
		return
	var cfg := director.hot_cfg()
	if on:
		var pay := payout_text(cfg)
		world.call("log_msg", "HOT ZONE: the yard is on high alert. %s until the alert drops below %d%%." % [pay, int(cfg["exit_pct"])])
		if world.has_method("_banner"):
			world.call("_banner", "HOT ZONE\n%s while the alert stays high" % pay, 3.0, 2)
	else:
		world.call("log_msg", "Hot zone cooled off. Payouts back to normal.")


static func payout_text(cfg: Dictionary) -> String:
	return "Scrap x%s · XP x%s" % [_mult(float(cfg.get("scrap_mult", 1.0))), _mult(float(cfg.get("xp_mult", 1.0)))]


static func _mult(v: float) -> String:
	var s := "%.2f" % v
	while s.ends_with("0"):
		s = s.left(s.length() - 1)
	return s.trim_suffix(".")


## HUD tag left of the raid clock. Cold: a small alert meter once the alert
## climbs (so the player learns where HOT starts). Hot: a hazard-striped
## HOT ZONE plate with the payout, pulsing (steady with Reduce flashing).
class Badge:
	extends Control

	const W := 230.0
	const H := 82.0
	const GAP := 12.0
	const CLOCK_HALF := 210.0  # RaidClockWidget.W / 2
	const SHOW_PCT := 20.0     # cold meter appears at this alert
	const C_HOT := Color(1.0, 0.38, 0.12)
	const C_EMBER := Color(1.0, 0.78, 0.2)
	const C_COLD := Color(0.55, 0.95, 1.0)
	const C_STRIPE := Color(0.08, 0.06, 0.04)

	var director: EnemyDirector
	var _font: Font
	var _t: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_font = ThemeDB.fallback_font
		set_anchors_preset(Control.PRESET_CENTER_TOP)
		offset_right = -CLOCK_HALF - GAP
		offset_left = offset_right - W
		offset_top = 12.0
		offset_bottom = 12.0 + H

	func showing() -> bool:
		return director != null and is_instance_valid(director) and (director.hot_zone or director.alert_percent() >= SHOW_PCT)

	func _process(delta: float) -> void:
		_t += delta
		visible = showing()
		if visible:
			queue_redraw()

	func _draw() -> void:
		if not showing() or _font == null:
			return
		var cfg := director.hot_cfg()
		var pct := director.alert_percent()
		var hot := director.hot_zone
		var steady := A11y.steady()
		var pulse := 0.6 if steady else 0.5 + 0.5 * sin(_t * 5.0)
		var col := C_HOT.lerp(C_EMBER, 0.35 * pulse) if hot else C_COLD.lerp(C_EMBER, clampf(pct / float(cfg["enter_pct"]), 0.0, 1.0))
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0.16, 0.04, 0.02, 0.8) if hot else Color(0.02, 0.05, 0.07, 0.72)
		bg.border_color = Color(col, 0.9)
		bg.set_border_width_all(3 if hot else 2)
		bg.set_corner_radius_all(6)
		draw_style_box(bg, Rect2(Vector2.ZERO, Vector2(W, H)))
		if hot:
			# Hazard stripes along the top edge (they crawl unless steady).
			var y0 := 4.0
			var sh := 9.0
			draw_rect(Rect2(4, y0, W - 8, sh), C_EMBER)
			var off := 0.0 if steady else fmod(_t * 14.0, 18.0)
			var x := -18.0 + off
			while x < W:
				var pts := PackedVector2Array([Vector2(x, y0 + sh), Vector2(x + 9, y0), Vector2(x + 18, y0), Vector2(x + 9, y0 + sh)])
				for i in pts.size():
					pts[i].x = clampf(pts[i].x, 4.0, W - 4.0)
				draw_colored_polygon(pts, C_STRIPE)
				x += 18.0
			_text(Vector2(12, 44), "HOT ZONE", 26, col)
			_text(Vector2(W - 12 - 60, 42), "%d%%" % int(pct), 16, Color(1, 0.9, 0.8, 0.9), HORIZONTAL_ALIGNMENT_RIGHT, 60)
			_text(Vector2(12, 66), HotZone.payout_text(cfg), 15, C_EMBER)
		else:
			_text(Vector2(12, 30), "ALERT %d%%" % int(pct), 18, col)
			_text(Vector2(12, 52), "HOT ZONE at %d%%" % int(cfg["enter_pct"]), 13, Color(0.8, 0.85, 0.88))
			_text(Vector2(12, 70), "pays " + HotZone.payout_text(cfg), 12, Color(0.75, 0.75, 0.7))
		# Alert meter on the bottom edge, with the HOT mark (and the cool-off
		# mark while hot).
		var bar := Rect2(10, H - 8, W - 20, 4)
		draw_rect(bar, Color(0, 0, 0, 0.6))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(pct / 100.0, 0.0, 1.0), bar.size.y)), col)
		var mark: float = float(cfg["exit_pct"]) if hot else float(cfg["enter_pct"])
		var mx := bar.position.x + bar.size.x * mark / 100.0
		draw_line(Vector2(mx, bar.position.y - 3), Vector2(mx, bar.end.y + 2), Color(1, 1, 1, 0.85), 2.0)

	func _text(at: Vector2, s: String, size: int, c: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
		draw_string_outline(_font, at, s, align, width, size, 4, Color(0, 0, 0, 0.85))
		draw_string(_font, at, s, align, width, size, c)
