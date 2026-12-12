class_name CasinoSlots
extends RefCounted
## "Bolt Bandit" three-reel slot logic. No UI. Every reel uses the same
## weighted strip; pays are total return as a multiple of the bet.
## Theoretical RTP is ~93.6% (house edge ~6.4%), see theoretical_rtp().

enum { GEAR, BOLT, CHIP, SKULL, CORE, SEVEN }

const NAMES: Array[String] = ["GEAR", "BOLT", "CHIP", "SKULL", "CORE", "7"]
const COLORS: Array[Color] = [
	Color(0.62, 0.66, 0.72), Color(1.0, 0.85, 0.2), Color(0.4, 0.95, 1.0),
	Color(0.85, 0.85, 0.8), Color(0.75, 0.35, 1.0), Color(1.0, 0.3, 0.25),
]
## Stops per symbol on each reel (32 stops).
const WEIGHTS: Array[int] = [9, 7, 5, 6, 3, 2]
## Three of a kind pays (total return x bet).
const THREE_PAY: Array[int] = [9, 12, 20, 5, 40, 150]
const PAIR_SEVEN := 8
const PAIR_CORE := 5
const PAIR_BOLT := 2
const BETS: Array[int] = [1, 5, 10, 25]

var rng := RandomNumberGenerator.new()


func _init(seed_value: int = -1) -> void:
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()


static func total_weight() -> int:
	var t := 0
	for w in WEIGHTS:
		t += w
	return t


func roll_symbol() -> int:
	var r := rng.randi_range(0, total_weight() - 1)
	for i in WEIGHTS.size():
		if r < WEIGHTS[i]:
			return i
		r -= WEIGHTS[i]
	return GEAR


## Returns three symbol ids.
func spin() -> Array[int]:
	var out: Array[int] = [roll_symbol(), roll_symbol(), roll_symbol()]
	return out


## Total return multiplier for a reel result (0 = loss).
static func multiplier(reels: Array[int]) -> int:
	if reels[0] == reels[1] and reels[1] == reels[2]:
		return THREE_PAY[reels[0]]
	if reels.count(SEVEN) == 2:
		return PAIR_SEVEN
	if reels.count(CORE) == 2:
		return PAIR_CORE
	if reels.count(BOLT) == 2:
		return PAIR_BOLT
	return 0


static func payout(reels: Array[int], bet: int) -> int:
	return multiplier(reels) * bet


static func describe(reels: Array[int]) -> String:
	var m := multiplier(reels)
	if m == 0:
		return "No win"
	if reels[0] == reels[1] and reels[1] == reels[2]:
		return "Triple %s  x%d" % [NAMES[reels[0]], m]
	if reels.count(SEVEN) == 2:
		return "Two 7s  x%d" % m
	if reels.count(CORE) == 2:
		return "Two CORES  x%d" % m
	return "Two BOLTS  x%d" % m


## Exact expected return per unit bet over all reel combinations.
static func theoretical_rtp() -> float:
	var n := float(total_weight())
	var r := 0.0
	for a in 6:
		for b in 6:
			for c in 6:
				var p := WEIGHTS[a] * WEIGHTS[b] * WEIGHTS[c] / (n * n * n)
				var reels: Array[int] = [a, b, c]
				r += p * multiplier(reels)
	return r


## Rows for the pay table display: [label, multiplier].
static func pay_table() -> Array:
	return [
		["7  7  7", THREE_PAY[SEVEN]], ["CORE x3", THREE_PAY[CORE]], ["CHIP x3", THREE_PAY[CHIP]],
		["BOLT x3", THREE_PAY[BOLT]], ["GEAR x3", THREE_PAY[GEAR]], ["SKULL x3", THREE_PAY[SKULL]],
		["any two 7s", PAIR_SEVEN], ["any two CORES", PAIR_CORE], ["any two BOLTS", PAIR_BOLT],
	]
