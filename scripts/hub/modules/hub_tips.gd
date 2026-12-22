extends Node3D
## C25: first-time tips in the hub, told in-world instead of as popups. The
## Pilot Bay PA speaks through its horn speakers (speech bubble + a "[PA]"
## toast, like its ambient announcements); the venues use their own voices
## (Vendor Row tannoy, Ring announcer, casino cashier) in the toast stack.
## Each line plays once per pilot (FieldTips seen flags in the raid save).

const POLL := 1.0
const GAP := 9.0          # seconds between two tip lines
const FIRST_DELAY := 5.0  # let the arrival toasts read first
const SECONDS := 9.0

## id -> [voice, zone ("" = anywhere), line]. %d in hub_crates = crate count.
const LINES := {
	"hub_manual": ["PA", "", "New pilots: press Esc any time for the Field Manual. It covers crates, keys, heat, holds, digging, Fame and the Red Yard rules."],
	"hub_crates": ["PA", "pilot_bay", "Pilot, you have %d locked crate%s in your vault. The crate counter on our north wall cracks any tier for a fee, much less if you carry a tool that fits."],
	"hub_sell": ["PA", "", "Haul banked. Gearhead's on Vendor Row pays full price for parts and valuables: follow the amber floor line from the Plaza directory."],
	"hub_vendors": ["Vendor Row tannoy", "vendors", "Sarge's Quartermaster stocks Recall Tags, crate tools, Cipher Cores, Null Shards, room keys, the Spade Edge digging mod and three rotating mods a day. More stock opens as your Fame rank climbs."],
	"hub_fame": ["Ring announcer", "arena", "Fame is a rank, never spent! Earn it extracting, winning in here and with the arcade's daily poster. Higher ranks open Ring divisions, Gearhead's top tiers and Sarge's best crates."],
	"hub_casino": ["Cashier", "casino", "Chips only at the tables, pilot. Buy them with Credits here at the cage, up to 2,000 a day."],
}
const ORDER := ["hub_crates", "hub_sell", "hub_vendors", "hub_fame", "hub_casino", "hub_manual"]

var hub: Hub
var _poll_t: float = FIRST_DELAY
var _gap_t: float = 0.0
var said: Array[String] = []   # lines spoken this visit (tests)


func setup(p_hub: Hub) -> void:
	hub = p_hub
	name = "HubTips"


func _process(delta: float) -> void:
	if hub == null or hub.pilot == null:
		return
	_gap_t -= delta
	_poll_t -= delta
	if _poll_t > 0.0 or _gap_t > 0.0:
		return
	_poll_t = POLL
	if hub.is_panel_open() or hub.is_focused() or not hub.pilot.controls_enabled:
		return
	var zone := hub.zone_at(hub.pilot.global_position)
	for id in ORDER:
		if FieldTips.is_seen(id) or not _due(String(id), zone):
			continue
		say(String(id))
		return


func _due(id: String, zone: String) -> bool:
	var want := String(LINES[id][1])
	if want != "" and want != zone:
		return false
	match id:
		"hub_manual":
			return FirstRun.is_done("link")   # the first thing a new pilot hears is the way to the mech bay, not the manual
		"hub_crates":
			return not LootVault.vault.is_empty()
		"hub_sell":
			return GameState.extracts > 0
	return true


## Speaks a tip line now and marks it seen. Returns the text ("" if unknown).
func say(id: String) -> String:
	if not LINES.has(id):
		return ""
	var row: Array = LINES[id]
	var text := String(row[2])
	if id == "hub_crates":
		var n := LootVault.vault.size()
		text = text % [n, "" if n == 1 else "s"]
	FieldTips.mark(id)
	GameState.save_game()
	said.append(id)
	_gap_t = GAP
	var voice := String(row[0])
	if voice == "PA" and hub.zone_at(hub.pilot.global_position) == "pilot_bay":
		var bay: Node = hub.module("pilot_bay")
		if bay and bay.get("speakers") is Array:
			for s in bay.get("speakers"):
				HubFX.say(s, "PA: " + text, SECONDS, 0.55, Color(1.0, 0.92, 0.7))
	hub.toast("[%s] %s" % [voice, text], SECONDS)
	return text
