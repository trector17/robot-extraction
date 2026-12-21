class_name FieldManual
extends PanelContainer
## C25: the Field Manual page of the pause menu (Esc > Field Manual). Answers
## the playtest's "How do I...?" questions: a list of questions on the left,
## the answer on the right. "Show tips again" clears the first-time tip flags
## (FieldTips) so every in-run card and hub line plays once more.
##
## Facts follow README.md and the data files (loot.json tools, vendors.json
## Quartermaster stock, fame_ranks.json, maps.json raid_clock).

signal back_requested

const Style := preload("res://scripts/garage/garage_style.gd")

## [question, answer (BBCode)]
const ENTRIES := [
	["What do I do first?",
		"Walk to the row of [b]link pods[/b] along the Pilot Bay's south wall and press [b]E[/b] on a free one. The mech bay opens: fit parts, pick a map with [b]MAP[/b], check the strip above [b]LINK IN[/b], then link in.\n\nBroke or nervous? [b]Deploy free Junkyard Bot[/b] in the mech bay costs nothing and never loses anything, but earns [b]half XP[/b] and half raid Fame (no Red Yard bonus)."],
	["Where do crate tools come from?",
		"Tools crack crates and have charges. Each tool fits only its own crate tier, so a rare tool is never spent on a common crate.\n\n• [b]Pry Bar[/b] (Rust crates): every pilot starts with one; craft more for 40 Scrap in the [b]Salvage Bay[/b] (mech bay).\n• [b]Arc Cutter[/b] (Steel crates): buy at the [b]Quartermaster[/b] on Vendor Row (400 Cr) or craft (120 Scrap + 150 Cr).\n• [b]Cipher Spike[/b] / [b]Codebreaker[/b] (Cipher / Encrypted crates): craft in the Salvage Bay with a [b]Cipher Core[/b]. Cores drop from bosses; the Quartermaster sells one a day.\n• [b]Null Key[/b] (Null crates): craft from 2 [b]Null Shards[/b]. Shards drop from bosses, Red Yard caches and high-tier crates; the Quartermaster sells a couple a day."],
	["How do I open a locked crate?",
		"Extract with it: it goes into your crate vault (see it in the Salvage Bay). Then:\n\n• [b]Pilot Bay crate counter[/b] (north wall of the Pilot Bay): the clerk cracks [b]any tier[/b] for a Credits fee. If you carry a tool that fits, he uses one charge of it and the fee drops a lot.\n• [b]Workbench[/b] in your own Base (level 5 home lot): free, with your own tool of equal or higher tier.\n\nIn a run, hold [b]E[/b] to lift a crate. It slows you by its weight (both arms still fire): higher tiers are heavier, and a chassis with more weight capacity hauls them faster (the lift prompt shows the speed cost). [b]G[/b] drops it to fight."],
	["Where do keys come from? (sealed rooms)",
		"Some buildings are [b]sealed[/b] with steel shutters. A tier room opens only with the key of [b]its own tier[/b] ([b]Rust Key[/b] for a Padlocked Storeroom, [b]Brass Key[/b] for a Brass-Bolted Office, then Cipher Keycard, Gilded Key, Ember Sigil). A higher key never fits a lower door, so your rare keys are never spent by mistake. Quest rooms need their own named key.\n\nKeys turn up in containers and crates, and on bosses. The [b]Quartermaster[/b] sells Rust Keys and a Brass Key a day (more at higher Fame). Keys in your stash open rooms from home. Keys you find ride in the cargo bag, and can be stowed in a chassis hold and still work."],
	["How does heat work?",
		"Firing, boosting ([b]Shift[/b]) and dashing ([b]Space[/b], about 22 heat on a light wheeled frame: less on a heavy chassis or hover, more on treads and jets) build heat. At [b]100[/b] the robot overheats and shuts down for a few seconds.\n\nPress [b]R[/b] to vent: you can't fire and you take +25% damage while venting. In [b]Smelter Row[/b] the slag canals and their bridges heat you up and stop you cooling below 40% (55% under the Slag Falls ladle): stay clear to cool. Rain cools you faster, a [b]Cryo Flask[/b] gadget dumps all heat, and heat-tuned cores and perks help. The mech bay shows how long each build can fire both arms before it overheats, and part tooltips show what each weapon, core and chassis does to heat."],
	["Cargo and chassis holds",
		"Press [b]Tab[/b] in a run for your cargo grid. Its size comes from your worn chassis's cargo stat. Parts, valuables and mods each take cells; rotate and rearrange them.\n\nA [b]spare chassis[/b] in your bag is a container: double-click it to open its [b]hold[/b] and pack loot inside. Everything in a hold travels with that chassis (no chassis inside a chassis). In the mech bay those parts show as \"in hold\"; equipping, selling or scrapping the chassis empties the hold into your stash first."],
	["How does digging work?",
		"[b]Disturbed earth[/b] and [b]marked dig sites[/b] hide buried caches. You need a [b]digging arm[/b] or a [b]Spade Edge[/b] mod on an arm (the Quartermaster sells one a day), then hold [b]E[/b] on the mound.\n\nTreasure maps mark their site with an X on the minimap and are spent when you dig it. Unmapped caches only show up close."],
	["What is Fame for?",
		"Fame is a [b]rank you keep[/b], never a currency you spend. You earn it by extracting (Outer Yard 2, Red Yard 6, plus bonuses for harder maps, bosses, rivals and kills, up to 30 a run; half on a Junkyard bot run; nothing on a severed link), in the Ranked Ring, and from one signed arcade poster a day.\n\nRanks: Regular 25, Contender 75, Headliner 175, Legend 350. Each sets your [b]Ring division[/b] and opens more of the hub: higher tiers at Gearhead's, Steel and Cipher crates at the Quartermaster, a daily Null Shard, Brass Key and Recall Tag. Your rank shows under your callsign."],
	["Can I zoom in?",
		"Yes, with a working [b]gun arm[/b] that has a mod in its [b]Optic[/b] socket (Ranging Lens, Steady Gyro, Hunter Optic...). [b]Wheel up[/b] zooms in, [b]wheel down[/b] zooms out, up to 4x. Aim slows down to match. Losing the arm, or opening a window or the map, returns you to the normal view.\n\nMount mods on parts in the mech bay or from the inventory ([b]Tab[/b]). The keys can be changed under Settings > Controls."],
	["The raid clock",
		"Every raid lasts [b]30 minutes[/b] (press [b]Left Alt[/b] to see the clock and the exits under the compass for 10 seconds; on a pad, hold [b]L3[/b]; it also pops up by itself for the last 30 seconds). Closings and the last minutes are also called out on screen. The three Outer Yard beacons close for good at [b]20, 15 and 10 minutes[/b] left, in a random order each run, each with a 60 s warning.\n\nWith all three dark, only [b]Red Yard lifts[/b] get you out. At 2:00 the link starts failing; at [b]0:00[/b] it is severed and the zone's death rule applies. A lift call that can't land before 0:00 is refused."],
	["The Red Yard rule",
		"The Red Yard (north) has elites, rival pilots, a boss and the best crates. Its gates are [b]one way[/b]: hold [b]E[/b] to unseal one, and once you're 3 m past the shutter you're committed.\n\nThe only way out is a [b]Red Yard lift[/b]: stand on one to fire a flare everyone sees; it opens after 60 s and stays 30 s. [b]Die in there[/b] and you lose your haul [b]and your equipped parts[/b], except the ones carrying a Recall Tag.\n\nSome rival pilots are [b]Jackpot[/b] carriers (a gold glint on their back). Their wreck gets a [b]gold beacon[/b] and holds a rich part: strip it before you lift out."],
	["What is a Recall Tag?",
		"A Recall Tag keeps [b]one equipped part[/b] if your link is severed in the Red Yard. Every Red Yard gives you 1 free tag, and spare tags you own add to it (up to 2 spares).\n\nChoose which parts they keep with [b]TAG[/b] on a build slot in the mech bay (untagged, they keep your best parts). Spares come from the Quartermaster (a few a day), bosses and Red Yard caches."],
	["Why can't I fit this part? (jury-rig)",
		"Your assembly frame caps part tiers: the Pilot Bay's shared frame fits up to [b]Standard[/b]; a home Base's Robot Assembly fits Refined, and later marks fit Elite and Legendary, then Mystic.\n\nA part [b]one tier[/b] above your frame shows its lock: click it twice to [b]jury-rig[/b] it. It fits, but each fit costs some Scrap, its affixes are off, its condition is capped and it wears faster. Two tiers above won't fit at all."],
	["Which map? (rating, entry fee)",
		"The [b]map card[/b] in the mech bay (button [b]MAP[/b]) compares your build's [b]rating[/b] with the map's recommended one: green is ready, amber is close, red means expect to die fast. Rustfield recommends 5, Smelter Row 10.\n\nSome maps charge an [b]entry fee[/b] at LINK IN (Smelter Row: 120 Cr); short on Credits, LINK IN stays blocked. Rustfield and the free Junkyard bot never charge. [b]Smelter Row[/b] also has furnace heat (see heat)."],
	["Credits, Scrap, Chips, tickets",
		"• [b]Credits[/b]: the main money. Sell at [b]Gearhead's[/b] on Vendor Row (full price) or the Salvage Bay (60%). Buys parts, gadgets, fees, Ring entries and home lots.\n• [b]Scrap[/b]: from raids (wrecks) and breaking parts down. Pays for crafting, repairs and tools; trade it at the Scrap Exchange. Repairs, refining and fusing better parts also cost [b]Credits[/b].\n• [b]Chips[/b]: casino only. Buy them with Credits at the cashier, up to 2,000 a day.\n• [b]Tickets[/b]: won in the arcade, spent at its prize counter.\n• [b]Fame[/b] is a rank, not money.\n\nThere is no real money anywhere."],
	["What happens if I die or quit?",
		"[b]Outer Yard[/b]: you lose the haul and your gadget belt; your equipped parts come home worn.\n[b]Red Yard[/b]: you also lose your equipped parts, except Recall-Tagged ones.\n[b]Junkyard bot[/b]: never loses anything (it earns half XP and half Fame instead).\n\nQuitting to desktop, closing the window or a crash mid-run counts as a severed link with the same rule. The pause menu warns you first."],
]

var _answer: RichTextLabel
var _buttons: Array[Button] = []
var _status: Label
var selected: int = 0


func _init() -> void:
	add_theme_stylebox_override("panel", Style.box(Color(0.07, 0.075, 0.09, 0.98), Style.ACCENT_DIM, 1, 8, 22))
	set_anchors_preset(Control.PRESET_CENTER)
	var w := 940.0
	var h := 620.0
	custom_minimum_size = Vector2(w, h)
	offset_left = -w * 0.5
	offset_right = w * 0.5
	offset_top = -h * 0.5
	offset_bottom = h * 0.5
	_build()


func _build() -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var t := Style.label("FIELD MANUAL", 24, Style.ACCENT)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	head.add_child(Style.label("How do I...?", 13, Style.TEXT_DIM))

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	v.add_child(body)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size = Vector2(320, 0)
	body.add_child(sc)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	sc.add_child(list)
	for i in ENTRIES.size():
		var b := Style.button(String(ENTRIES[i][0]), 14)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 34)
		b.clip_text = true
		b.tooltip_text = String(ENTRIES[i][0])
		b.pressed.connect(select.bind(i))
		list.add_child(b)
		_buttons.append(b)
	var ap := PanelContainer.new()
	ap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ap.add_theme_stylebox_override("panel", Style.box(Color(0.04, 0.045, 0.055, 0.95), Style.BORDER, 1, 6, 16))
	body.add_child(ap)
	_answer = RichTextLabel.new()
	_answer.bbcode_enabled = true
	_answer.fit_content = false
	_answer.scroll_active = true
	_answer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_answer.add_theme_font_size_override("normal_font_size", 16)
	_answer.add_theme_font_size_override("bold_font_size", 16)
	_answer.add_theme_color_override("default_color", Style.TEXT)
	ap.add_child(_answer)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	v.add_child(foot)
	var again := Style.button("Show first-time tips again", 14)
	again.tooltip_text = "Every in-run tip card and hub announcement plays once more."
	again.pressed.connect(reset_tips)
	foot.add_child(again)
	_status = Style.label("", 13, Style.TEXT_DIM)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(_status)
	var back := Style.accent_button("Back", 16)
	back.custom_minimum_size = Vector2(140, 40)
	back.pressed.connect(func() -> void: back_requested.emit())
	foot.add_child(back)
	select(0)


## Shows the answer to question `i`.
func select(i: int) -> void:
	selected = clampi(i, 0, ENTRIES.size() - 1)
	for j in _buttons.size():
		_buttons[j].set_pressed_no_signal(j == selected)
	_answer.text = "[font_size=20][color=#ff9e2e]%s[/color][/font_size]\n\n%s" % [ENTRIES[selected][0], ENTRIES[selected][1]]
	_answer.scroll_to_line(0)


## Index of the first question containing `text` (case-insensitive), or -1.
static func find(text: String) -> int:
	for i in ENTRIES.size():
		if String(ENTRIES[i][0]).to_lower().contains(text.to_lower()):
			return i
	return -1


func answer_text() -> String:
	return _answer.get_parsed_text()


func reset_tips() -> void:
	FieldTips.reset()
	GameState.save_game()
	_status.text = "Tips reset: each one shows again the next time you meet it."


func on_shown() -> void:
	_status.text = ""
