extends Node
## C50 sound pass: audio can't be screenshotted, so this renders the
## procedural sounds to WAV files for listening, plus a short "tour" mix
## (hub -> Outer Yard -> Red Yard), then boots the real game (non-headless,
## so SoundKit synthesises and plays through whatever driver exists) and
## prints what SoundKit is doing in the hub and the yard.
##   xvfb-run -a godot --path . --rendering-driver opengl3 res://tests/c50_audio_render.tscn -- --out=/tmp/c50 --soundkit-live

const SR := SoundSynth.SR
const MainScene := preload("res://scenes/main.tscn")

var out := "/tmp/c50"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()


func _run() -> void:
	_save("c50-ui-hover-click-confirm-back-deny", _seq(["ui_hover", "ui_click", "ui_confirm", "ui_back", "ui_deny"], 0.35))
	_save("c50-loot-tiers-junk-to-mystic", _seq(["loot_0", "loot_1", "loot_2", "loot_3", "loot_4", "loot_5"], 0.9))
	_save("c50-extract-call-extracted-severed", _seq(["extract_start", "extract_done", "link_severed"], 2.0))
	_save("c50-gate-seal-unseal", _seq(["gate_seal", "gate_unseal"], 1.7))
	_save("c50-ability-gadget", _seq(["ability", "gadget"], 0.9))
	_save("c50-footsteps-biped-quad-spider", _steps())
	_save("c50-thunder-near-far", _seq(["thunder_near", "thunder_far"], 3.8))
	for bed in ["wind", "hum", "crowd", "rain"]:
		_save("c50-bed-" + bed, _loop(bed, 8.0, 0.8))
	_save("c50-music-calm-pad", _loop("music_pad", 16.0, 0.8))
	_save("c50-music-pad-plus-tension", _mix([[_loop("music_pad", 16.0, 0.6), 0.0], [_loop("music_tension", 16.0, 0.55), 0.0]], 16.0))
	_save("c50-tour-hub-yard-redyard", _tour())
	await _live()
	get_tree().quit()


# ------------------------------------------------------------ offline mix
func _snd(n: String) -> PackedFloat32Array:
	var a := SoundSynth.render(n)
	if SoundSynth.rate_of(n) != SR:   # upsample the pad (linear)
		var r := float(SoundSynth.rate_of(n)) / SR
		var b := PackedFloat32Array()
		b.resize(int(a.size() / r))
		for i in b.size():
			var x := i * r
			var j := int(x)
			b[i] = lerpf(a[j], a[mini(j + 1, a.size() - 1)], x - j)
		return b
	return a


func _seq(names: Array, gap: float) -> PackedFloat32Array:
	var parts: Array = []
	var t := 0.1
	for n in names:
		parts.append([_scale(_snd(n), 0.9), t])
		t += gap
	return _mix(parts, t + 1.0)


func _steps() -> PackedFloat32Array:
	var parts: Array = []
	var t := 0.1
	for kind in [["step_biped", 0.45], ["step_quad", 0.32], ["step_spider", 0.12]]:
		var a := _snd(String(kind[0]))
		for i in (6 if kind[0] != "step_spider" else 16):
			parts.append([a, t])
			t += float(kind[1])
		t += 0.6
	return _mix(parts, t)


func _loop(n: String, seconds: float, gain: float) -> PackedFloat32Array:
	var a := _snd(n)
	var b := PackedFloat32Array()
	b.resize(int(seconds * SR))
	for i in b.size():
		b[i] = a[i % a.size()] * gain
	return b


func _scale(a: PackedFloat32Array, g: float) -> PackedFloat32Array:
	for i in a.size():
		a[i] *= g
	return a


## parts: [[samples, start_seconds], ...]
func _mix(parts: Array, seconds: float) -> PackedFloat32Array:
	var o := PackedFloat32Array()
	o.resize(int(seconds * SR))
	for p in parts:
		var a: PackedFloat32Array = p[0]
		var s := int(float(p[1]) * SR)
		for i in a.size():
			if s + i >= o.size():
				break
			o[s + i] += a[i]
	for i in o.size():
		o[i] = clampf(o[i], -1.0, 1.0)
	return o


func _fade(a: PackedFloat32Array, fin: float, fout: float) -> PackedFloat32Array:
	var n := a.size()
	for i in n:
		var t := float(i) / SR
		a[i] *= minf(1.0, t / maxf(fin, 0.001)) * minf(1.0, (float(n - i) / SR) / maxf(fout, 0.001))
	return a


## 24 s: hub (crowd + pad, UI clicks) -> Outer Yard (wind + pad, footsteps,
## loot chimes, thunder) -> Red Yard (gate seal, hum + pad + tension, lift).
func _tour() -> PackedFloat32Array:
	var parts: Array = []
	parts.append([_fade(_loop("crowd", 7.0, 0.35), 1.0, 1.5), 0.0])
	parts.append([_fade(_loop("music_pad", 24.0, 0.3), 2.0, 2.0), 0.0])
	for t in [1.5, 2.2, 3.0]:
		parts.append([_scale(_snd("ui_click"), 0.5), t])
	parts.append([_scale(_snd("ui_confirm"), 0.6), 4.0])
	parts.append([_fade(_loop("wind", 11.0, 0.35), 1.5, 1.5), 6.0])
	var step := _scale(_snd("step_biped"), 0.4)
	var t2 := 6.5
	while t2 < 10.0:
		parts.append([step, t2])
		t2 += 0.45
	for k in 4:
		parts.append([_scale(_snd("loot_%d" % (k + 2)), 0.6), 10.5 + k * 0.6])
	parts.append([_scale(_snd("thunder_near"), 0.6), 13.2])
	parts.append([_scale(_snd("gate_seal"), 0.8), 16.0])
	parts.append([_fade(_loop("hum", 8.0, 0.45), 1.0, 1.0), 16.0])
	parts.append([_fade(_loop("music_tension", 8.0, 0.4), 1.5, 1.0), 16.0])
	parts.append([_scale(_snd("extract_start"), 0.7), 19.5])
	parts.append([_scale(_snd("extract_done"), 0.8), 21.5])
	return _mix(parts, 24.0)


func _save(nm: String, a: PackedFloat32Array) -> void:
	var path := "%s/%s.wav" % [out, nm]
	var err := SoundSynth.to_wav(a, SR, false).save_to_wav(path)
	print("WAV %s %.1fs %s" % [nm, float(a.size()) / SR, "ok" if err == OK else "error %d" % err])


# ------------------------------------------------------------ live game
func _live() -> void:
	GameState.save_path = "user://c50_render_save.json"
	HubState.save_path = "user://c50_render_hub.json"
	LootVault.save_path = "user://c50_render_loot.json"
	GameState.new_game()
	var main := MainScene.instantiate()
	add_child(main)
	await _wait(4.0)
	_report("hub")
	GameState.scene_change_requested.emit("yard")
	await _wait(6.0)
	_report("yard")
	SoundKit.combat_ping()
	await _wait(3.0)
	_report("yard + combat")


func _wait(s: float) -> void:
	var end := Time.get_ticks_msec() + int(s * 1000.0)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame


func _report(label: String) -> void:
	var beds: Array = []
	for b in SoundKit._beds:
		var e: Dictionary = SoundKit._beds[b]
		beds.append("%s lvl=%.2f playing=%s" % [b, float(e["level"]), (e["player"] as AudioStreamPlayer).playing])
	print("LIVE %s: silent=%s context=%s buffers=%d beds=%s pad=%s(%.2f) tension=%.2f->%.2f plays=%s" % [
		label, SoundKit.silent, SoundKit.context, SoundKit.buffers.size(), str(beds),
		SoundKit._pad != null and SoundKit._pad.playing, SoundKit._pad_level, SoundKit._tension_level, SoundKit.tension_target, str(SoundKit.plays)])
