extends RefCounted
## Stand-ins for the minimap test and screenshot: a fake DeployWorld and
## the group members the minimap reads.


class FakePlayer extends Node3D:
	var yaw: float = 0.0


class FakeBot extends Node3D:
	var dead: bool = false
	var salvage: Array = []
	var salvage_scrap: int = 0
	var display_name: String = "Bot"
	var revealed: bool = false


class FakeExtract extends Node3D:
	var state: String = "open"
	var display_name: String = "Extract"
	var mode: String = "fixed"
	var timer: float = 0.0


class FakeContainer extends Node3D:
	var searched: bool = false


class FakeWeather extends Node:
	var scanner_mult: float = 1.0
	var display_name: String = "Clear"
	var hour: float = 12.0


class FakeDirector extends Node:
	var alert: float = 0.0


class FakeWorld extends Node3D:
	var player: Node3D
	var map_id: String = "rustfield"
	var world_info: Dictionary = {}
	var weather: Node = null
	var director: Node = null


static func sample_info() -> Dictionary:
	var buildings: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 40:
		var c := Vector3(rng.randf_range(-220, 220), 0, rng.randf_range(-220, 220))
		var z := "red" if c.z < -80 else "outer"
		buildings.append({"name": "B%d" % i, "center": c, "size": Vector3(rng.randf_range(8, 22), 6, rng.randf_range(8, 18)),
			"rot": rng.randf_range(-0.6, 0.6), "zone": z, "district": "d"})
	var obstacles: Array = []
	for i in 200:
		obstacles.append({"pos": Vector3(rng.randf_range(-235, 235), 0, rng.randf_range(-235, 235)), "radius": rng.randf_range(0.8, 2.5)})
	return {
		"buildings": buildings,
		"roads": [
			{"from": Vector3(0, 0, 230), "to": Vector3(0, 0, -230), "width": 8.0},
			{"from": Vector3(-230, 0, 20), "to": Vector3(230, 0, 20), "width": 7.0},
			{"from": Vector3(-150, 0, -80), "to": Vector3(150, 0, -150), "width": 6.0},
		],
		"landmarks": [
			{"name": "Scrap Flats", "pos": Vector3(-120, 0, 120), "zone": "outer"},
			{"name": "Pump Works", "pos": Vector3(130, 0, 60), "zone": "outer"},
			{"name": "The Vault", "pos": Vector3(0, 0, -190), "zone": "red"},
		],
		"obstacles": obstacles,
	}
