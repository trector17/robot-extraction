extends Node3D
## C95 (H39): Fame changes the hub. Adds the crowd's reactions to your
## Fame rank (FameCrowd: looks, waves, pointing, whispers, cheers and
## autograph seekers) and the VIP rope by the Lucky Bolt (VipLounge).
## Tuning: "hub" in data/hub/fame_ranks.json.

var hub: Hub
var crowd_fx: FameCrowd
var lounge: VipLounge


func setup(p_hub: Hub) -> void:
	hub = p_hub
	lounge = VipLounge.new()
	add_child(lounge)
	lounge.build(hub)
	crowd_fx = FameCrowd.new()
	crowd_fx.hub = hub
	add_child(crowd_fx)
	# Modules load alphabetically: plaza_life (the crowd) comes after us.
	_bind.call_deferred()


func _bind() -> void:
	var pl := hub.module("plaza_life")
	var crowd: PlazaCrowd = pl.get("crowd") if pl else null
	if crowd == null:
		return
	crowd_fx.crowd = crowd
	lounge.add_obstacles(crowd)
