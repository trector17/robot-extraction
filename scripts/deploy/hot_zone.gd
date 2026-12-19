class_name HotZone
extends Node
## C62 (improvements H7): high alert pays out.
## EnemyDirector flips the yard into a HOT ZONE when the alert passes
## hot_zone.enter_pct (data/maps.json) and back when it decays below
## exit_pct. While hot, Scrap from containers and wrecks pays scrap_mult
## (LootInteract.give_drops, PlayerRobot wreck salvage) and kills and
## searches earn xp_mult XP (RunTracker "HOT ZONE bonus" debrief line).
##
## This node is the deployment side: the HUD strip under the robot health
## silhouette (alert meter, the payout while hot), the banner and the log
## lines. The maps draw the hot zone itself (Minimap._draw_hot_zone).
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


## HUD strip directly under the robot health silhouette panel on the left
## (Tyler 12/18: "move these alerts to be below the robot health
## silhouette"). It follows that panel's live rect, so it moves with it;
## without one (bare test HUDs) it falls back to the old spot under the raid
## clock. Cold: a small alert meter once the alert climbs, so the player learns
## where HOT starts and what it pays. Hot: a hazard-striped HOT ZONE plate
## with the payout, pulsing (steady with Reduce flashing).
class Badge:
	extends Control

	const W := 420.0           # RaidClockWidget.W
	const H := 36.0
	const TOP := 100.0         # under the raid clock (12 + 82 + 6)
	const BOSS_TOP := 194.0    # under the boss bar (BossBar.TOP + H + 6)
	const SHOW_PCT := 20.0     # cold meter appears at this alert
	const GAP := 8.0           # space under the silhouette panel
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
		offset_left = -W * 0.5
		offset_right = W * 0.5
		_place(TOP)

	func _place(top: float) -> void:
		offset_top = top
		offset_bottom = top + H

	func showing() -> bool:
		return director != null and is_instance_valid(director) and (director.hot_zone or director.alert_percent() >= SHOW_PCT)

	func _process(delta: float) -> void:
		_t += delta
		visible = showing()
		if not visible:
			return
		if not _place_under_silhouette():
			var boss := get_parent().get_node_or_null("BossBar") as Control if get_parent() else null
			_place(boss.offset_bottom + CompassStrip.GAP if boss != null and boss.visible else CompassStrip.stack_top(get_parent()))  # C105 (216: stack under the compass)
		queue_redraw()

	## The HUD panel that holds the damage silhouette (Hud.silhouette's
	## ancestor that is a direct child of the HUD), or null.
	func silhouette_panel() -> Control:
		var hud := get_parent()
		if hud == null:
			return null
		var sil: Variant = hud.get("silhouette")
		if not (sil is Control) or not is_instance_valid(sil):
			return null
		var n: Node = sil
		while n != null and n.get_parent() != hud:
			n = n.get_parent()
		return n as Control

	## Tyler 12/18: sits GAP px under the silhouette panel, left edges
	## lined up. Returns false when there is no panel to follow.
	func _place_under_silhouette() -> bool:
		var panel := silhouette_panel()
		if panel == null or not panel.visible:
			return false
		var hud := get_parent() as Control
		var r := panel.get_global_rect()
		var origin := hud.get_global_rect().position if hud else Vector2.ZERO
		set_anchors_preset(Control.PRESET_TOP_LEFT)
		offset_left = r.position.x - origin.x
		offset_right = offset_left + W
		offset_top = r.end.y - origin.y + GAP
		offset_bottom = offset_top + H
		return true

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
		bg.bg_color = Color(0.16, 0.04, 0.02, 0.82) if hot else Color(0.02, 0.05, 0.07, 0.72)
		bg.border_color = Color(col, 0.9)
		bg.set_border_width_all(2)
		bg.set_corner_radius_all(5)
		draw_style_box(bg, Rect2(Vector2.ZERO, Vector2(W, H)))
		var pay := HotZone.payout_text(cfg)
		if hot:
			# Hazard-striped end caps (the stripes crawl unless steady).
			var off := 0.0 if steady else fmod(_t * 12.0, 12.0)
			for x0 in [4.0, W - 4.0 - 26.0]:
				_stripes(Rect2(x0, 4, 26, H - 11), off)
			_text(Vector2(40, 25), "HOT ZONE", 21, col)
			_text(Vector2(160, 24), pay, 15, C_EMBER)
			_text(Vector2(W - 38 - 50, 24), "%d%%" % int(pct), 14, Color(1, 0.9, 0.8, 0.9), HORIZONTAL_ALIGNMENT_RIGHT, 50)
		else:
			_text(Vector2(12, 23), "ALERT %d%%" % int(pct), 16, col)
			_text(Vector2(112, 22), "HOT ZONE at %d%% pays %s" % [int(cfg["enter_pct"]), pay], 13, Color(0.8, 0.85, 0.88))
		# Alert meter on the bottom edge, with the HOT mark (the cool-off
		# mark while hot).
		var bar := Rect2(8, H - 6, W - 16, 3)
		draw_rect(bar, Color(0, 0, 0, 0.6))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(pct / 100.0, 0.0, 1.0), bar.size.y)), col)
		var mark: float = float(cfg["exit_pct"]) if hot else float(cfg["enter_pct"])
		var mx := bar.position.x + bar.size.x * mark / 100.0
		draw_line(Vector2(mx, bar.position.y - 3), Vector2(mx, bar.end.y + 1), Color(1, 1, 1, 0.85), 2.0)

	func _stripes(r: Rect2, off: float) -> void:
		draw_rect(r, C_EMBER)
		var x := r.position.x - r.size.y - 12.0 + off
		while x < r.end.x:
			var pts := PackedVector2Array([Vector2(x, r.end.y), Vector2(x + r.size.y, r.position.y), Vector2(x + r.size.y + 6.0, r.position.y), Vector2(x + 6.0, r.end.y)])
			for i in pts.size():
				pts[i].x = clampf(pts[i].x, r.position.x, r.end.x)
			draw_colored_polygon(pts, C_STRIPE)
			x += 12.0

	func _text(at: Vector2, s: String, size: int, c: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
		draw_string_outline(_font, at, s, align, width, size, 4, Color(0, 0, 0, 0.85))
		draw_string(_font, at, s, align, width, size, c)
