extends Node
## Overworld state: the pilot's profile (look + callsign) and the hub wallet
## (Credits, Chips, Fame) with a small ledger. Kept apart from GameState so
## the overworld and the raid code can change without touching each other.
## Saved to user://scrapline_hub.json after every change.
##
## Every currency change goes through change() with a reason code, as the
## design doc asks ("one server-side ledger with a reason code").

signal wallet_changed
signal profile_changed
## Fame crossed a rank threshold (FameRank, decision D6). rank = new index.
signal fame_rank_up(rank: int)

const DEFAULT_SAVE_PATH := "user://scrapline_hub.json"
## 2 (2026-12-19): Elite slotted in as rarity tier 4, so item tiers saved
## as numbers move up one (old 4 Legendary -> 5, old 5 Mystic -> 6).
const SAVE_VERSION := 2
const START_CREDITS := 750
const LEDGER_MAX := 200

## Casino rules from the design doc. Real-money purchase of Chips is an open
## decision for Tyler: nothing here touches real money.
const CHIP_PRICE := 1            # Credits per Chip
const DAILY_CHIP_CAP := 2000     # Chips buyable per play-day
const CASHOUT_FEE := 0.10        # Chips -> Credits keeps 90%

const BODY_TYPES: Array[String] = ["Slim", "Average", "Broad"]
const SKIN_TONES: Array[Color] = [
	Color(0.98, 0.84, 0.72), Color(0.92, 0.72, 0.56), Color(0.80, 0.58, 0.42),
	Color(0.62, 0.42, 0.28), Color(0.45, 0.30, 0.20), Color(0.30, 0.20, 0.14),
]
const JACKET_COLORS: Array[Color] = [
	Color(0.85, 0.45, 0.12), Color(0.15, 0.35, 0.75), Color(0.70, 0.12, 0.15), Color(0.18, 0.55, 0.30),
	Color(0.20, 0.20, 0.22), Color(0.85, 0.85, 0.80), Color(0.50, 0.25, 0.65), Color(0.90, 0.75, 0.15),
]
const HEADSET_STYLES: Array[String] = ["Visor", "Goggles", "Halo", "Crown"]
const VISOR_COLORS: Array[Color] = [
	Color(0.2, 0.9, 1.0), Color(1.0, 0.3, 0.2), Color(0.4, 1.0, 0.3), Color(1.0, 0.8, 0.1),
	Color(0.9, 0.3, 1.0), Color(1.0, 1.0, 1.0), Color(1.0, 0.5, 0.0), Color(0.3, 0.4, 1.0),
]

var save_path: String = DEFAULT_SAVE_PATH
var profile: Dictionary = {}
var credits: int = 0
var chips: int = 0
var fame: int = 0
var ledger: Array = []           # [{t, cur, delta, reason}]
var chips_bought_today: int = 0
var chip_day: String = ""
var flags: Dictionary = {}       # free-form progress flags for hub modules
var stats: Dictionary = {}       # free-form counters for hub modules


func _ready() -> void:
	save_path = SaveProfile.path_for(DEFAULT_SAVE_PATH)  # economy profile (scripts/dev/save_profile.gd)
	load_game()


# ---------------------------------------------------------------- profile
static func default_profile() -> Dictionary:
	return {
		"callsign": "Rookie",
		"body": 1,
		"skin": 2,
		"jacket": 0,
		"headset": 0,
		"visor": 0,
		# Extra look options (PilotModel.HAIR_STYLES / OUTFITS / ...).
		"hair": 7,   # Swept, the hair the assembled pilot has (PilotModel.HAIR_STYLES)
		"hair_color": 1,
		"pants": 0,
		"outfit": 0,
		"accessory": 0,
		"facial": 0,
		"created": false,
	}


func set_profile(p: Dictionary) -> void:
	var d := default_profile()
	for k in d:
		profile[k] = p.get(k, profile.get(k, d[k]))
	profile["callsign"] = clean_callsign(String(profile["callsign"]))
	save_game()
	profile_changed.emit()


static func clean_callsign(s: String) -> String:
	s = s.strip_edges()
	if s.length() > 16:
		s = s.substr(0, 16)
	if s.length() < 3:
		s = "Rookie"
	return s


func skin_color() -> Color:
	return SKIN_TONES[clampi(int(profile.get("skin", 0)), 0, SKIN_TONES.size() - 1)]


func jacket_color() -> Color:
	return JACKET_COLORS[clampi(int(profile.get("jacket", 0)), 0, JACKET_COLORS.size() - 1)]


func visor_color() -> Color:
	return VISOR_COLORS[clampi(int(profile.get("visor", 0)), 0, VISOR_COLORS.size() - 1)]


# ----------------------------------------------------------------- wallet
func balance(cur: String) -> int:
	match cur:
		"credits": return credits
		"chips": return chips
		"fame": return fame
		"scrap": return GameState.scrap
	return 0


func can_afford(cur: String, amount: int) -> bool:
	return balance(cur) >= amount


## Adds delta (negative to spend) to a currency. Returns false and changes
## nothing if it would go below zero. cur: credits | chips | fame | scrap.
## Fame is a rank you keep (D6): it can only go up, so a negative Fame
## change is refused.
func change(cur: String, delta: int, reason: String) -> bool:
	if delta == 0:
		return true
	if balance(cur) + delta < 0:
		return false
	if cur == "fame" and delta < 0:
		push_warning("HubState: Fame is never spent (%s)" % reason)
		return false
	var rank_before := FameRank.rank(fame) if cur == "fame" else 0
	match cur:
		"credits": credits += delta
		"chips": chips += delta
		"fame": fame += delta
		"scrap":
			GameState.scrap += delta
			GameState.save_game()
		_:
			push_error("HubState: unknown currency %s" % cur)
			return false
	ledger.append({"t": int(Time.get_unix_time_from_system()), "cur": cur, "delta": delta, "reason": reason})
	if ledger.size() > LEDGER_MAX:
		ledger = ledger.slice(ledger.size() - LEDGER_MAX)
	save_game()
	wallet_changed.emit()
	if cur == "fame" and FameRank.rank(fame) > rank_before:
		# Kept until the hub shows the banner: rank-ups from a raid happen
		# while the hub is unloaded (Hub._ready picks it up).
		flags["pending_rank_up"] = FameRank.rank(fame)
		# lowest rank since the last banner, so it lists every unlock
		flags["pending_rank_from"] = mini(int(flags.get("pending_rank_from", rank_before)), rank_before)
		save_game()
		fame_rank_up.emit(FameRank.rank(fame))
	return true


func _roll_day() -> void:
	var today := Time.get_date_string_from_system()
	if chip_day != today:
		chip_day = today
		chips_bought_today = 0


func chips_left_today() -> int:
	_roll_day()
	return maxi(0, DAILY_CHIP_CAP - chips_bought_today)


## Credits -> Chips at the casino cashier. Returns the Chips bought.
func buy_chips(amount: int) -> int:
	_roll_day()
	amount = mini(amount, chips_left_today())
	amount = mini(amount, credits / CHIP_PRICE)
	if amount <= 0:
		return 0
	change("credits", -amount * CHIP_PRICE, "chip_purchase")
	chips_bought_today += amount
	change("chips", amount, "chip_purchase")
	return amount


## Chips -> Credits, minus the cash-out fee. Returns Credits received.
func cash_out_chips(amount: int) -> int:
	amount = mini(amount, chips)
	if amount <= 0:
		return 0
	var got := int(floor(amount * CHIP_PRICE * (1.0 - CASHOUT_FEE)))
	change("chips", -amount, "chip_cashout")
	change("credits", got, "chip_cashout")
	return got


## Sum of ledger deltas for one currency and reason prefix (for summaries).
func ledger_total(cur: String, reason_prefix: String) -> int:
	var t := 0
	for e in ledger:
		if String(e["cur"]) == cur and String(e["reason"]).begins_with(reason_prefix):
			t += int(e["delta"])
	return t


func bump_stat(key: String, by: int = 1) -> void:
	stats[key] = int(stats.get(key, 0)) + by
	save_game()


# ----------------------------------------------------------------- saving
func new_game() -> void:
	profile = default_profile()
	credits = START_CREDITS
	chips = 0
	fame = 0
	ledger = []
	chips_bought_today = 0
	chip_day = ""
	flags = {}
	stats = {}
	save_game()
	profile_changed.emit()
	wallet_changed.emit()


## Save migration for the Elite tier (SAVE_VERSION 2): item rarity tiers
## stored by number move up one from old tier 4 (Legendary -> 5, Mystic ->
## 6). Only the trophy wall's rare pedestals ({tier: part id}) are keyed by
## an item tier; parts, keys and crates are saved by id / crate tier.
static func migrate_elite_tiers(f: Dictionary) -> void:
	var tro: Variant = f.get("trophies")
	if tro is Dictionary and (tro as Dictionary).get("rare") is Dictionary:
		(tro as Dictionary)["rare"] = shift_tier_keys((tro as Dictionary)["rare"])


## {"4": x, "5": y} -> {"5": x, "6": y}: item-tier keys >= 4 move up one.
static func shift_tier_keys(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d:
		var ks := String(k)
		if ks.is_valid_int() and int(ks) >= PartDB.TIER_ELITE:
			out[str(int(ks) + 1)] = d[k]
		else:
			out[k] = d[k]
	return out


func save_game() -> void:
	SafeSave.write_json(save_path, {
		"version": SAVE_VERSION,
		"profile": profile,
		"credits": credits,
		"chips": chips,
		"fame": fame,
		"ledger": ledger,
		"chips_bought_today": chips_bought_today,
		"chip_day": chip_day,
		"flags": flags,
		"stats": stats,
	})
	Milestones.check()  # C89: stats / Fame may have crossed a milestone


func load_game() -> void:
	var data: Variant = SafeSave.read_dict(save_path, "Hub save (credits, fame)")
	if typeof(data) != TYPE_DICTIONARY:
		new_game()
		return
	profile = default_profile()
	var p: Dictionary = data.get("profile", {})
	for k in profile:
		if p.has(k):
			profile[k] = p[k]
	if not p.has("hair_color"):
		# Older saves drew hair as darkened skin: keep the closest swatch.
		profile["hair_color"] = PilotModel.nearest_hair_color(
			SKIN_TONES[clampi(int(profile["skin"]), 0, SKIN_TONES.size() - 1)].darkened(0.6))
	for k in ["body", "skin", "jacket", "headset", "visor"]:
		profile[k] = int(profile[k])
	credits = int(data.get("credits", START_CREDITS))
	chips = int(data.get("chips", 0))
	fame = int(data.get("fame", 0))
	ledger = data.get("ledger", [])
	chips_bought_today = int(data.get("chips_bought_today", 0))
	chip_day = String(data.get("chip_day", ""))
	flags = data.get("flags", {})
	stats = data.get("stats", {})
	if int(data.get("version", 1)) < 2:
		migrate_elite_tiers(flags)
