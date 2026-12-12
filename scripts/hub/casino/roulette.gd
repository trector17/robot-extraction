class_name CasinoRoulette
extends RefCounted
## European single-zero roulette logic. No UI.
## A bet is {"type": String, "arg": int, "amount": int}. Types:
##   straight (arg 0..36, 35:1), red, black, odd, even, low (1-18), high (19-36) (1:1),
##   dozen (arg 0..2 = 1-12, 13-24, 25-36, 2:1), column (arg 0..2 = col 1,2,3, 2:1).
## Column 1 is 1,4,7..34, column 2 is 2,5..35, column 3 is 3,6..36. Zero loses all outside bets.

const WHEEL: Array[int] = [0, 32, 15, 19, 4, 21, 2, 25, 17, 34, 6, 27, 13, 36, 11, 30, 8, 23, 10,
	5, 24, 16, 33, 1, 20, 14, 31, 9, 22, 18, 29, 7, 28, 12, 35, 3, 26]
const REDS: Array[int] = [1, 3, 5, 7, 9, 12, 14, 16, 18, 19, 21, 23, 25, 27, 30, 32, 34, 36]
const BET_TYPES: Array[String] = ["straight", "red", "black", "odd", "even", "low", "high", "dozen", "column"]

var rng := RandomNumberGenerator.new()


func _init(seed_value: int = -1) -> void:
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()


## Returns the winning number (0..36), each pocket equally likely.
func spin() -> int:
	return WHEEL[rng.randi_range(0, WHEEL.size() - 1)]


static func color_of(n: int) -> String:
	if n == 0:
		return "green"
	return "red" if REDS.has(n) else "black"


static func pocket_index(n: int) -> int:
	return WHEEL.find(n)


static func wins(type: String, arg: int, n: int) -> bool:
	match type:
		"straight": return n == arg
	if n == 0:
		return false
	match type:
		"red": return color_of(n) == "red"
		"black": return color_of(n) == "black"
		"odd": return n % 2 == 1
		"even": return n % 2 == 0
		"low": return n <= 18
		"high": return n >= 19
		"dozen": return (n - 1) / 12 == arg
		"column": return (n - 1) % 3 == arg
	return false


## Profit multiple for a winning bet (35 for straight, 2 for dozen/column, 1 otherwise).
static func ratio(type: String) -> int:
	match type:
		"straight": return 35
		"dozen", "column": return 2
	return 1


## Total returned to the player (stake + winnings) for one bet on number n.
static func bet_return(bet: Dictionary, n: int) -> int:
	var amount := int(bet.get("amount", 0))
	if wins(String(bet.get("type", "")), int(bet.get("arg", 0)), n):
		return amount * (ratio(String(bet["type"])) + 1)
	return 0


static func total_return(bets: Array, n: int) -> int:
	var t := 0
	for b in bets:
		t += bet_return(b, n)
	return t


static func total_stake(bets: Array) -> int:
	var t := 0
	for b in bets:
		t += int(b.get("amount", 0))
	return t


static func bet_label(type: String, arg: int) -> String:
	match type:
		"straight": return str(arg)
		"red": return "RED"
		"black": return "BLACK"
		"odd": return "ODD"
		"even": return "EVEN"
		"low": return "1-18"
		"high": return "19-36"
		"dozen": return ["1st 12", "2nd 12", "3rd 12"][clampi(arg, 0, 2)]
		"column": return "Col %d" % (arg + 1)
	return type
