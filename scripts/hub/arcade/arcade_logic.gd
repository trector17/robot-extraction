extends RefCounted
## Neon Nook Arcade rules and bookkeeping (no rendering): play cost,
## tickets, per-game top-5 high-score tables, the prize counter and the
## claw machine. Everything persists through HubState:
##   flags["arcade_tickets"]  int
##   flags["arcade_scores"]   {game_id: [{"name": String, "score": int}, ...]} (top 5, best first)
##   flags["arcade_prizes"]   [String] novelty items won
##   stats["arcade_best"]     best score in any game
##   stats["arcade_plays"]    games played

const PLAY_COST := 5
const TABLE_SIZE := 5

const GAME_ORDER: Array[String] = ["stacker", "rivet", "core"]
const GAMES := {
	"stacker": {
		"title": "SCRAP STACKER", "color": Color(1.0, 0.55, 0.15), "tickets_per_point": 3,
		"help": "A bar of scrap slides back and forth. SPACE drops it onto the stack. Any overhang is cut off, and the bar speeds up. Miss the stack and it's over. Score = height.",
		"npc_scale": 4,
	},
	"rivet": {
		"title": "RIVET RUSH", "color": Color(0.35, 1.0, 0.55), "tickets_per_point": 2,
		"help": "Steer your bot with ARROWS / WASD. Grab rivets, dodge the patrol drones (they speed up). 45 seconds on the clock. Score = rivets.",
		"npc_scale": 5,
	},
	"core": {
		"title": "CORE BREACH", "color": Color(0.95, 0.35, 1.0), "tickets_per_point": 1,
		"help": "The needle sweeps the dial. Hit SPACE while it's inside the green zone. Hits chain a combo multiplier (up to x8), the zone shrinks. A miss costs a life; 3 lives.",
		"npc_scale": 8,
	},
}

const NPC_NAMES: Array[String] = [
	"Gearjaw", "Mira-7", "Socket", "Old Rusty", "Vex", "Kilowatt", "Pip", "Torque",
	"Nyx", "Brassbones", "Flux", "Juno", "Scrapper Sal", "Diode", "Halcyon", "Ratchet",
]

## Prize counter. kind: credits | fame | item.
const PRIZES: Array[Dictionary] = [
	{"id": "credits", "name": "10 Credits", "cost": 100, "kind": "credits", "amount": 10},
	{"id": "fame", "name": "+3 Fame (signed poster, 1 a day)", "cost": 150, "kind": "fame", "amount": 3},
	{"id": "duck", "name": "Rubber Rivet Duck", "cost": 40, "kind": "item"},
	{"id": "keychain", "name": "Neon Gear Keychain", "cost": 80, "kind": "item"},
	{"id": "plush", "name": "Mini Mech Plush", "cost": 200, "kind": "item"},
	{"id": "lamp", "name": "Lava Core Desk Lamp", "cost": 350, "kind": "item"},
	{"id": "trophy", "name": "Golden Wrench Trophy", "cost": 600, "kind": "item"},
]

## Claw machine: a straight luck game with the odds printed on the glass.
const CLAW_COST := 10
const CLAW_WIN_CHANCE := 0.25
const CLAW_PAYOUT := 30         # Credits on a win (average return 75%)
const CLAW_PLUSHES: Array[String] = ["Pink Servo Bunny", "Tiny Tank Bear", "Glow Octo-Drone", "Sleepy Scrap Cat"]


static func game_title(game: String) -> String:
	return String((GAMES[game] as Dictionary)["title"])


static func game_color(game: String) -> Color:
	return (GAMES[game] as Dictionary)["color"]


# ---------------------------------------------------------------- credits
## Charges one play. Returns false (and charges nothing) if broke.
static func charge_play() -> bool:
	return HubState.change("credits", -PLAY_COST, "arcade_play")


# ---------------------------------------------------------------- tickets
static func tickets_for(game: String, score: int) -> int:
	return maxi(0, score) * int((GAMES[game] as Dictionary)["tickets_per_point"])


static func tickets() -> int:
	return int(HubState.flags.get("arcade_tickets", 0))


static func add_tickets(n: int) -> void:
	HubState.flags["arcade_tickets"] = maxi(0, tickets() + n)
	HubState.save_game()


static func prize(id: String) -> Dictionary:
	for p in PRIZES:
		if String(p["id"]) == id:
			return p
	return {}


static func owned_items() -> Array:
	if not HubState.flags.has("arcade_prizes"):
		HubState.flags["arcade_prizes"] = []
	return HubState.flags["arcade_prizes"]


## Swaps tickets for a prize. Returns {"ok": bool, "msg": String}.
static func redeem(id: String) -> Dictionary:
	var p := prize(id)
	if p.is_empty():
		return {"ok": false, "msg": "No such prize."}
	var cost := int(p["cost"])
	# Fame is earned, not bought (playtest 2, ECON-1): one poster a day.
	if String(p["kind"]) == "fame" and FameRank.arcade_fame_left() <= 0:
		return {"ok": false, "sold_out": true, "msg": "Signed posters are gone for today. Come back tomorrow."}
	if tickets() < cost:
		return {"ok": false, "msg": "Need %d tickets for %s (you have %d)." % [cost, String(p["name"]), tickets()]}
	match String(p["kind"]):
		"credits":
			HubState.change("credits", int(p["amount"]), "arcade_prize")
		"fame":
			FameRank.use_arcade_fame()
			HubState.change("fame", int(p["amount"]), "arcade_prize")
		_:
			owned_items().append(String(p["name"]))
	add_tickets(-cost)
	return {"ok": true, "msg": "Redeemed %d tickets: %s!" % [cost, String(p["name"])]}


# ------------------------------------------------------------ high scores
## Seeded NPC table for a game (same every new save).
static func default_table(game: String) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("neon_nook_" + game)
	var scale := int((GAMES[game] as Dictionary)["npc_scale"])
	var names := NPC_NAMES.duplicate()
	var out: Array = []
	var s := scale * rng.randi_range(5, 7)
	for i in TABLE_SIZE:
		var idx := rng.randi_range(0, names.size() - 1)
		out.append({"name": names[idx], "score": s})
		names.remove_at(idx)
		s = maxi(1, s - rng.randi_range(1, scale))
	return out


## The live table for a game (created on first use).
static func table(game: String) -> Array:
	if not HubState.flags.has("arcade_scores") or typeof(HubState.flags["arcade_scores"]) != TYPE_DICTIONARY:
		HubState.flags["arcade_scores"] = {}
	var all: Dictionary = HubState.flags["arcade_scores"]
	if not all.has(game):
		all[game] = default_table(game)
	return all[game]


## Inserts into a best-first table capped at TABLE_SIZE. Ties keep the older
## entry ahead. Returns the 0-based rank, or -1 if it didn't make the table.
static func insert_score(tbl: Array, player_name: String, score: int) -> int:
	var at := tbl.size()
	for i in tbl.size():
		if score > int((tbl[i] as Dictionary)["score"]):
			at = i
			break
	if at >= TABLE_SIZE:
		return -1
	tbl.insert(at, {"name": player_name, "score": score})
	while tbl.size() > TABLE_SIZE:
		tbl.pop_back()
	return at


## Books a finished game: tickets, high score, stats. Returns
## {"tickets": int, "rank": int (-1 if none), "best": bool}.
static func record_result(game: String, score: int) -> Dictionary:
	var tk := tickets_for(game, score)
	var callsign := String(HubState.profile.get("callsign", "Rookie"))
	var rank := insert_score(table(game), callsign, score)
	var best := int(HubState.stats.get("arcade_best", 0))
	var new_best := score > best
	if new_best:
		HubState.stats["arcade_best"] = best  # make sure the key exists before bumping
		HubState.bump_stat("arcade_best", score - best)
	HubState.bump_stat("arcade_plays")
	if score > 0:
		HubState.bump_stat("arcade_points", score)  # "Score N points in the arcade" contracts
	add_tickets(tk)  # also saves
	return {"tickets": tk, "rank": rank, "best": new_best}


# ------------------------------------------------------------------- claw
## One claw grab. Returns -1 if refused (not enough Credits), 1 on a win
## (pays CLAW_PAYOUT Credits), 0 on a loss.
static func claw_play(rng: RandomNumberGenerator) -> int:
	if not claw_charge():
		return -1
	return 1 if claw_roll(rng) else 0


## The in-world claw splits a grab in two: the coin (charge) and the moment
## the claw closes (roll). Returns false (charging nothing) if broke.
static func claw_charge() -> bool:
	if not HubState.change("credits", -CLAW_COST, "arcade_claw"):
		return false
	HubState.bump_stat("arcade_claw_grabs")
	return true


## Rolls one paid grab at the stated odds; a win pays CLAW_PAYOUT Credits.
static func claw_roll(rng: RandomNumberGenerator) -> bool:
	if rng.randf() < CLAW_WIN_CHANCE:
		HubState.change("credits", CLAW_PAYOUT, "arcade_claw_win")
		return true
	return false


static func claw_odds_text() -> String:
	return "Each grab costs %d Cr. Win chance %d%% (1 in %d). A win pays %d Cr plus a plush. Average return %d%% of what you put in." % [
		CLAW_COST, int(round(CLAW_WIN_CHANCE * 100)), int(round(1.0 / CLAW_WIN_CHANCE)), CLAW_PAYOUT,
		int(round(CLAW_WIN_CHANCE * CLAW_PAYOUT * 100.0 / CLAW_COST))]
