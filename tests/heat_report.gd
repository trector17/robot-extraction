extends Node
## Heat balance report (a tool, not a CI suite: no _test in the name). Holds
## the triggers on real robots with the real weapon code and prints, per
## build: heat/s, idle cooling, seconds to redline and to overheat (one arm
## and both), and recovery time from 85 heat. It measures the live
## simulation only, so it also runs on older revisions for a before/after.
##
## Run: godot --headless --path . res://tests/heat_report.tscn

const DT := 1.0 / 60.0
const Builds := preload("res://tests/heat_builds.gd")


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	GameState.save_path = "user://heat_report_game.json"
	print("| build | heat/s both | cooling idle | L arm overheat | R arm overheat | both: redline | both: overheat | 85 to 0 |")
	print("|---|---|---|---|---|---|---|---|")
	for b in Builds.all():
		var ids: Dictionary = b["ids"]
		var insts: Dictionary = b["insts"]
		var l := await Builds.drive(self, ids, insts, ["weapon_l"])
		var r := await Builds.drive(self, ids, insts, ["weapon_r"])
		var both := await Builds.drive(self, ids, insts, ["weapon_l", "weapon_r"])
		print("| %s | %.1f | %.1f | %s | %s | %s | %s | %.1f |" % [b["name"], both["rate"], both["cooling"], _t(l["overheat"]), _t(r["overheat"]), _t(both["redline"]), _t(both["overheat"]), both["recover"]])
	get_tree().quit()


func _t(v: float) -> String:
	return "never" if v < 0.0 else "%.1f" % v
