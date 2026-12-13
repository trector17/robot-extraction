class_name PlazaDialogue
extends RefCounted
## Conversation trees for the plaza's named NPCs, plus the little bits of
## memory that make them feel like they know you (visit count, callsign,
## your last run, your arena / arcade / casino record).
##
## A tree is {node_id: {"lines": [...], "options": [[label, goto], ...]}}.
## "start" is used on a first visit, "back" on later visits (it may contain
## %s for the callsign). goto "bye" plays the bye lines and ends the talk.
## An option list may include ["...", "memory"]: the NPC comments on your
## record instead (see memory_line).

const TREES := {
	"Old Sprocket": {
		"start": {"lines": ["Hm? A new face. Sit a while, kid. Forty years linking into bots and I still get the shakes before a drop.", "Good. Means you're alive."],
			"options": [["Any tips?", "tips"], ["Who's the statue?", "statue"], ["Bye", "bye"]]},
		"back": {"lines": ["%s! Still breathing, I see. Good."],
			"options": [["Any tips?", "tips"], ["How did I do?", "memory"], ["Bye", "bye"]]},
		"tips": {"lines": ["Your link rig is in your Base. Sit in it to build your bot and deploy to the Yard.", "Out there nothing you carry is yours until you extract. Die with a full hold and it's all gone."],
			"options": [["Who's the statue?", "statue"], ["What's new?", "news"], ["Bye", "bye"]]},
		# Pilots without a home base (see node()): they link in from the public Pilot Bay.
		"tips_starter": {"lines": ["No Base yet? Then you link in from the Pilot Bay, south-east of here. Follow the cyan arrows down the lane and sit in any free pod.", "Out there nothing you carry is yours until you extract. And mind the raid clock: the Outer Yard beacons go dark one by one."],
			"options": [["Who's the statue?", "statue"], ["What's new?", "news"], ["Bye", "bye"]]},
		"statue": {"lines": ["Brass Tusk. I was in the stands the night it went forty-nil.", "Never lost a part. Not one bolt. They don't build pilots like Varga anymore."],
			"options": [["Any tips?", "tips"], ["What's new?", "news"], ["Bye", "bye"]]},
		"news": {"lines": ["New? The rust gets in deeper every year. That's new.", "And the kids keep getting braver. Or dumber. Hard to tell from here."],
			"options": [["Any tips?", "tips"], ["Bye", "bye"]]},
		"bye": {"lines": ["Bring it home. All of it."]},
	},
	"Mira": {
		"start": {"lines": ["Hey, rookie. Mira. I fix what you break, for a price.", "Mostly I fix what other people break. You look careful. Ish."],
			"options": [["Any tips?", "tips"], ["What's new?", "news"], ["Bye", "bye"]]},
		"back": {"lines": ["Oh hey, %s. Come to show me what you broke?"],
			"options": [["How did I do?", "memory"], ["Any tips?", "tips"], ["Bye", "bye"]]},
		"tips": {"lines": ["Broke? Take the junkyard bot. It's free, every time. Lose it out there and nobody cries.", "Cut limbs off wrecks instead of blasting them to slag. Intact parts sell for real money."],
			"options": [["Power tips?", "power"], ["What's new?", "news"], ["Bye", "bye"]]},
		"power": {"lines": ["Watch your power and weight budgets in the rig. An overloaded core is a dead core.", "And vent before you overheat, not after. After is too late."],
			"options": [["What's new?", "news"], ["Bye", "bye"]]},
		"news": {"lines": ["Vendor Row got a crate of servo joints. Half of them are fake.", "I can tell which half. That's why they pay me."],
			"options": [["Any tips?", "tips"], ["Bye", "bye"]]},
		"bye": {"lines": ["Try not to come back in pieces."]},
	},
	"Lucky Lou": {
		"start": {"lines": ["Psst. Pilot. You look like someone who knows a winner when they see one.", "Name's Lou. Lucky Lou. The luck is mostly other people's."],
			"options": [["How do Chips work?", "chips"], ["Got a hot tip?", "tip"], ["Bye", "bye"]]},
		"back": {"lines": ["My favourite customer! %s, right? Never forget a face with Credits on it."],
			"options": [["How am I doing?", "memory"], ["Got a hot tip?", "tip"], ["Bye", "bye"]]},
		"chips": {"lines": ["The Lucky Bolt runs on Chips. Buy them with Credits at the cashier. Cash out any time, small fee.", "There's a daily cap on Chip buys. The house likes you coming back tomorrow. So do I."],
			"options": [["Got a hot tip?", "tip"], ["Bye", "bye"]]},
		"tip": {"lines": ["Ring fights never destroy parts, so the bots go all out. Makes for honest odds.", "Mostly. Between us? Bet on the one with the dented shoulder. Dents mean experience."],
			"options": [["How do Chips work?", "chips"], ["Bye", "bye"]]},
		"bye": {"lines": ["Luck be a lady. Or a toaster. Whatever works."]},
	},
	"Wire": {
		"start": {"lines": ["Extra, extra! Read all about it! Oh, a customer. Wire's the name, news is the game."],
			"options": [["What's new?", "news"], ["Any rumours?", "rumour"], ["Bye", "bye"]]},
		"back": {"lines": ["%s! My best reader. Only reader. Don't tell the others."],
			"options": [["What's new?", "news"], ["Am I in the news?", "memory"], ["Bye", "bye"]]},
		"news": {"lines": ["Scrap prices up, harvester swarms out by the rail yard!", "Arena's got a fight tonight. Win or lose, every part walks out of the Ring in one piece."],
			"options": [["Any rumours?", "rumour"], ["Bye", "bye"]]},
		"rumour": {"lines": ["Word is the deeper Yard spits out Mystic-tier cores.", "Word is also that nobody comes back from there. Words disagree a lot."],
			"options": [["What's new?", "news"], ["Bye", "bye"]]},
		"bye": {"lines": ["Stay informed! Stay alive! In that order!"]},
	},
	"Dex": {
		"start": {"lines": ["You play? The arcade's right behind me.", "I hold three high scores. Four if you count the broken cabinet."],
			"options": [["How do I get famous?", "fame"], ["What's new?", "news"], ["Bye", "bye"]]},
		"back": {"lines": ["Yo, %s! Back for a rematch?"],
			"options": [["What's my best?", "memory"], ["What's new?", "news"], ["Bye", "bye"]]},
		"fame": {"lines": ["Fame's a rank, and nobody can take it off you. Every rank opens better shelves at Gearhead's.", "Extract from the Yard, and the Red Yard pays best. Win in the Ring. Or wear a really loud jacket."],
			"options": [["What's new?", "news"], ["Bye", "bye"]]},
		"news": {"lines": ["Vendor Row has new paint jobs. I'm saving up for the violet visor.", "Don't tell anyone. It's a whole look. I have a vision."],
			"options": [["How do I get famous?", "fame"], ["Bye", "bye"]]},
		"bye": {"lines": ["Later! Don't touch my high scores."]},
	},
}


static func has_npc(npc_name: String) -> bool:
	return TREES.has(npc_name)


## A node may have a "<id>_starter" twin for pilots who don't own a home
## base yet (they have no Base and no link rig of their own).
static func node(npc_name: String, id: String) -> Dictionary:
	var tree: Dictionary = TREES.get(npc_name, {})
	if not HomeBase.is_unlocked() and tree.has(id + "_starter"):
		return tree[id + "_starter"]
	return tree.get(id, {})


static func visits(npc_name: String) -> int:
	var met: Dictionary = HubState.flags.get("plaza_met", {})
	return int(met.get(npc_name, 0))


static func remember(npc_name: String) -> void:
	var met: Dictionary = HubState.flags.get("plaza_met", {})
	met[npc_name] = int(met.get(npc_name, 0)) + 1
	HubState.flags["plaza_met"] = met
	HubState.save_game()


static func callsign() -> String:
	return String(HubState.profile.get("callsign", "pilot"))


## Opening lines: the first-visit intro, or a greeting by callsign plus one
## remark about your record if there is something to say.
static func opening(npc_name: String) -> Dictionary:
	var first := visits(npc_name) == 0
	var src := node(npc_name, "start" if first else "back")
	var lines: Array[String] = []
	for l in src.get("lines", []):
		var s := String(l)
		lines.append(s % callsign() if s.contains("%s") else s)
	if not first:
		var rem := memory_line(npc_name)
		if rem != "":
			lines.append(rem)
	return {"lines": lines, "options": src.get("options", [])}


## A remark about the player's record. Each NPC cares about different things.
static func memory_line(npc_name: String) -> String:
	var rep := GameState.last_report
	var run_line := ""
	if GameState.runs > 0 and rep != "":
		if rep.contains("EXTRACTED"):
			run_line = "Heard you made it out of the Yard last run with a full hold. Nice."
		elif rep.contains("LINK SEVERED"):
			run_line = "Heard the Yard ate your bot last run. Happens to everyone. Twice, to me."
	var wins := int(HubState.stats.get("arena_wins", 0))
	var fights := int(HubState.stats.get("arena_fights", 0))
	var best_arcade := int(HubState.stats.get("arcade_best", 0))
	var casino_best := int(HubState.stats.get("casino_biggest_win", 0))
	var hands := int(HubState.stats.get("casino_hands", 0))
	match npc_name:
		"Lucky Lou":
			if casino_best > 0:
				return "Biggest win so far: %d Chips. I saw. Everybody saw. Do it again." % casino_best
			if hands > 0:
				return "%d hands at the Lucky Bolt and no big score yet. It's coming. I can feel it." % hands
		"Dex":
			if best_arcade > 0:
				return "Your best at the cabinets is %d. Cute. Mine's higher." % best_arcade
			return "You haven't even touched a cabinet yet. The arcade's right there!"
		"Wire":
			if fights > 0:
				return "Your Ring record: %d wins from %d fights. That's a headline. Small one." % [wins, fights]
	if run_line != "":
		return run_line
	if fights > 0:
		return "%d fights in the Ring, %d wins. Folks are starting to say your name." % [fights, wins]
	if GameState.runs > 0:
		return "%d runs into the Yard and still standing." % GameState.runs
	if not HomeBase.is_unlocked():
		return "You haven't been out to the Yard yet, have you? Grab a free link pod in the Pilot Bay. Follow the cyan arrows."
	return "You haven't been out to the Yard yet, have you? Your link rig is waiting in your Base."
