class_name CasinoBlackjack
extends RefCounted
## Blackjack logic, no UI. 6-deck shoe reshuffled at 75% penetration
## (checked before each round), dealer stands on all 17s (S17), blackjack
## pays 3:2, double on any first two cards, split once on pairs (split aces
## get one card each). Dealer peeks for blackjack.
##
## Cards are ints 0..51: rank = c % 13 (0 = A, 1..8 = 2..9, 9 = 10, 10 J, 11 Q, 12 K),
## suit = c / 13 (0 spades, 1 hearts, 2 diamonds, 3 clubs).
##
## Chips flow: start_round(bet) takes the stake, double/split take one more
## stake each (check needs_stake()), and when phase becomes DONE results[]
## holds per-hand {"outcome", "stake", "payout"} where payout is the total
## returned (stake included).

enum Phase { BETTING, PLAYER, DONE }

const DECKS := 6
const PENETRATION := 0.75
const RANKS: Array[String] = ["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"]
const BETS: Array[int] = [10, 25, 50, 100]

var rng := RandomNumberGenerator.new()
var shoe: Array[int] = []
var shoe_pos: int = 0
var forced: Array[int] = []      # test hook: cards drawn first, in order
var reshuffles: int = 0

var phase: Phase = Phase.BETTING
var dealer: Array[int] = []
var hands: Array = []            # [{cards: Array[int], bet: int, doubled: bool, done: bool, split: bool}]
var active: int = 0
var results: Array = []
var has_split: bool = false


func _init(seed_value: int = -1) -> void:
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	shuffle()


# ------------------------------------------------------------ card helpers
static func rank_of(c: int) -> int:
	return c % 13


static func suit_of(c: int) -> int:
	return (c / 13) % 4


static func card_points(c: int) -> int:
	var r := rank_of(c)
	if r == 0:
		return 11
	return mini(r + 1, 10)


static func rank_text(c: int) -> String:
	return RANKS[rank_of(c)]


static func is_red(c: int) -> bool:
	var s := suit_of(c)
	return s == 1 or s == 2


## Makes a card from a rank (0 = A .. 12 = K) and suit.
static func card(rank: int, suit: int = 0) -> int:
	return suit * 13 + rank


## {"total": int, "soft": bool}. Soft = an ace is still counted as 11.
static func hand_value(cards: Array[int]) -> Dictionary:
	var total := 0
	var aces := 0
	for c in cards:
		total += card_points(c)
		if rank_of(c) == 0:
			aces += 1
	while total > 21 and aces > 0:
		total -= 10
		aces -= 1
	return {"total": total, "soft": aces > 0}


static func total_of(cards: Array[int]) -> int:
	return int(hand_value(cards)["total"])


static func is_blackjack(cards: Array[int]) -> bool:
	return cards.size() == 2 and total_of(cards) == 21


## Dealer S17 rule: hit below 17, stand on any 17 (soft included).
static func dealer_should_hit(cards: Array[int]) -> bool:
	return total_of(cards) < 17


# ------------------------------------------------------------------ shoe
func shuffle() -> void:
	shoe.clear()
	for d in DECKS:
		for c in 52:
			shoe.append(c)
	for i in range(shoe.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := shoe[i]
		shoe[i] = shoe[j]
		shoe[j] = tmp
	shoe_pos = 0
	reshuffles += 1


func needs_reshuffle() -> bool:
	return shoe_pos >= int(shoe.size() * PENETRATION)


func cards_left() -> int:
	return shoe.size() - shoe_pos


func draw() -> int:
	if not forced.is_empty():
		return forced.pop_front()
	if shoe_pos >= shoe.size():
		shuffle()
	var c := shoe[shoe_pos]
	shoe_pos += 1
	return c


# ------------------------------------------------------------------ round
## Deals a new round. Returns false if not in a state to deal.
func start_round(bet: int) -> bool:
	if phase == Phase.PLAYER or bet <= 0:
		return false
	if needs_reshuffle():
		shuffle()
	results = []
	has_split = false
	dealer = []
	var first: Array[int] = []
	hands = [{"cards": first, "bet": bet, "doubled": false, "done": false, "split": false}]
	active = 0
	var pc: Array[int] = hands[0]["cards"]
	pc.append(draw())
	dealer.append(draw())
	pc.append(draw())
	dealer.append(draw())
	phase = Phase.PLAYER
	if is_blackjack(dealer) or is_blackjack(pc):
		_finish()
	return true


func current_hand() -> Dictionary:
	if active < hands.size():
		return hands[active]
	return {}


func current_cards() -> Array[int]:
	var h := current_hand()
	if h.is_empty():
		var none: Array[int] = []
		return none
	return h["cards"]


func can_hit() -> bool:
	return phase == Phase.PLAYER


func can_double() -> bool:
	if phase != Phase.PLAYER:
		return false
	var h := current_hand()
	var cards: Array[int] = h["cards"]
	if cards.size() != 2:
		return false
	return not (bool(h["split"]) and rank_of(cards[0]) == 0)


func can_split() -> bool:
	if phase != Phase.PLAYER or has_split:
		return false
	var cards := current_cards()
	return cards.size() == 2 and card_points(cards[0]) == card_points(cards[1]) and rank_of(cards[0]) == rank_of(cards[1])


## Extra stake that double/split would take now (the current hand's bet).
func needs_stake() -> int:
	var h := current_hand()
	return int(h.get("bet", 0))


func hit() -> void:
	if not can_hit():
		return
	var cards := current_cards()
	cards.append(draw())
	if total_of(cards) >= 21:
		_next_hand()


func stand() -> void:
	if phase != Phase.PLAYER:
		return
	_next_hand()


func double_down() -> bool:
	if not can_double():
		return false
	var h := current_hand()
	h["bet"] = int(h["bet"]) * 2
	h["doubled"] = true
	var cards: Array[int] = h["cards"]
	cards.append(draw())
	_next_hand()
	return true


func split() -> bool:
	if not can_split():
		return false
	has_split = true
	var h := current_hand()
	var cards: Array[int] = h["cards"]
	var a: Array[int] = [cards[0]]
	var b: Array[int] = [cards[1]]
	var bet := int(h["bet"])
	hands = [
		{"cards": a, "bet": bet, "doubled": false, "done": false, "split": true},
		{"cards": b, "bet": bet, "doubled": false, "done": false, "split": true},
	]
	a.append(draw())
	b.append(draw())
	active = 0
	if rank_of(a[0]) == 0:
		# Split aces: one card each, no further action.
		hands[0]["done"] = true
		hands[1]["done"] = true
		_finish()
	elif total_of(a) >= 21:
		_next_hand()
	return true


func _next_hand() -> void:
	hands[active]["done"] = true
	active += 1
	while active < hands.size():
		var cards: Array[int] = hands[active]["cards"]
		if total_of(cards) < 21:
			return
		hands[active]["done"] = true
		active += 1
	_finish()


func _finish() -> void:
	# Dealer plays only if some player hand is still live (not bust).
	var live := false
	for h in hands:
		var cards: Array[int] = h["cards"]
		if total_of(cards) <= 21:
			live = true
	var natural_round := hands.size() == 1 and (is_blackjack(dealer) or is_blackjack(hands[0]["cards"]))
	if live and not natural_round:
		while dealer_should_hit(dealer):
			dealer.append(draw())
	results = []
	for h in hands:
		results.append(settle_hand(h["cards"], int(h["bet"]), dealer, bool(h["split"])))
	phase = Phase.DONE


## Settles one hand against a finished dealer hand.
## Returns {"outcome": blackjack|win|push|lose|bust, "stake", "payout"}.
static func settle_hand(cards: Array[int], bet: int, dealer_cards: Array[int], from_split: bool = false) -> Dictionary:
	var pt := total_of(cards)
	var dt := total_of(dealer_cards)
	var p_bj := is_blackjack(cards) and not from_split
	var d_bj := is_blackjack(dealer_cards)
	var outcome := "lose"
	var payout := 0
	if pt > 21:
		outcome = "bust"
	elif p_bj and d_bj:
		outcome = "push"
		payout = bet
	elif p_bj:
		outcome = "blackjack"
		payout = bet + blackjack_bonus(bet)
	elif d_bj:
		outcome = "lose"
	elif dt > 21 or pt > dt:
		outcome = "win"
		payout = bet * 2
	elif pt == dt:
		outcome = "push"
		payout = bet
	return {"outcome": outcome, "stake": bet, "payout": payout}


## 3:2 winnings on a blackjack, rounded up to a whole Chip.
static func blackjack_bonus(bet: int) -> int:
	return int(ceil(bet * 1.5))


func total_stake() -> int:
	var t := 0
	for r in results:
		t += int(r["stake"])
	return t


func total_payout() -> int:
	var t := 0
	for r in results:
		t += int(r["payout"])
	return t
