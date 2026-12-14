extends Node3D
## C100: spawns your equipped companion bot beside the pilot so it trails
## you round the hub (HubCompanion, scripts/companion/hub_companion.gd).
## Nothing spawns when the companion is switched off in the garage.

var bot: HubCompanion


func setup(hub: Hub) -> void:
	bot = HubCompanion.spawn(hub, self)
