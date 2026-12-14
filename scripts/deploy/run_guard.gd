class_name RunGuard
extends RefCounted
## Run integrity: a run can only end by extracting or by a severed link.
##
##   - DeployWorld calls GameState.begin_run() once the run starts, which saves
##     an "active_run" record ({map, zone, zone_name, junk, committed_red}).
##     GameState.finish_run() clears it.
##   - Quitting from the pause menu (after a confirm) or closing the window
##     mid-run severs the link right away under the zone's death rule.
##   - If the game dies without a clean quit (crash, kill, power cut), the
##     record is still in the save on the next boot, and GameState applies the
##     same result before the pilot can touch their stash (settle_abandoned_run).
## Death losses (equipped parts minus Recall Tags) are worked out here so the
## live run and the boot-time settle use the same rule.

const MAX_SPARE_RECALL_TAGS := 2
## How far past the gate's wall line the pilot must be before the Red Yard
## counts as entered (shutter depth + robot radius + a margin). Until then you
## can still back out and nothing is committed.
const COMMIT_DEPTH := 3.0
## Risk line for a junkyard bot run (C41): junk parts are never lost.
const JUNK_RISK := "Death here: haul lost · junkyard bot parts are never lost"


## Equipped parts lost to the zone's death rule. Spare Recall Tags
## (LootVault item "recall_tag") add up to MAX_SPARE_RECALL_TAGS extra
## protected parts on top of the zone's free tags; only the spares that
## actually saved a part are used up. Returns {lost: [{slot,id}], spare_used}.
static func death_losses(map_id: String, zone: String, loadout: Dictionary) -> Dictionary:
	var rules: Dictionary = MapDB.death_rules(map_id, zone).duplicate()
	if not bool(rules.get("lose_equipped", false)):
		return {"lost": [], "spare_used": 0}
	var lv := _vault()
	var spare := mini(int(lv.call("item_count", "recall_tag")), MAX_SPARE_RECALL_TAGS) if lv else 0
	var base := int(rules.get("recall_tags", 0))
	rules["recall_tags"] = base + spare
	var picked := _picked_slots()
	var lost := MapDB.equipped_losses(rules, loadout, picked)
	var at_risk := MapDB.equipped_losses({"lose_equipped": true, "recall_tags": 0}, loadout).size()
	var used := clampi(at_risk - lost.size() - base, 0, spare)
	if used > 0 and lv:
		lv.call("add_item", "recall_tag", -used)
	return {"lost": lost, "spare_used": used}


## What death_losses would take right now, without spending anything: for
## the pause menu's quit confirm (C126). [{slot, id, tier}].
static func preview_losses(map_id: String, zone: String, loadout: Dictionary) -> Array:
	var rules: Dictionary = MapDB.death_rules(map_id, zone).duplicate()
	if not bool(rules.get("lose_equipped", false)):
		return []
	rules["recall_tags"] = int(rules.get("recall_tags", 0)) + spare_tags()
	return MapDB.equipped_losses(rules, loadout, _picked_slots())


## Equipped parts a Red Yard death did NOT take (the Recall Tags' saves),
## as "Buzz Saw (Right arm)" (playtest 2 TAGBJ-1). Junk parts aren't listed.
static func saved_names(loadout: Dictionary, lost: Array) -> Array:
	var lost_slots: Array = lost.map(func(e: Dictionary) -> String: return String(e.get("slot", "")))
	var out: Array = []
	for sl in PartDB.SLOTS:
		var id := String(loadout.get(sl, ""))
		if id == "" or lost_slots.has(sl) or bool(PartDB.get_part(id).get("junk", false)):
			continue
		out.append("%s (%s)" % [PartDB.part_name(id), PartDB.SLOT_LABELS.get(sl, sl)])
	return out


## One-line risk summary for a zone, shown before the pilot commits to it
## (gate sign, gate banner, hold prompt) and on the pause menu quit confirm.
## e.g. "Death here: lose equipped parts · 1 Recall Tag"
## A junkyard bot never loses its (junk) parts, so it only risks the haul (C41).
static func risk_line(map_id: String, zone: String, junk: bool = false) -> String:
	if junk:
		return JUNK_RISK
	var rules := MapDB.death_rules(map_id, zone)
	if not bool(rules.get("lose_equipped", false)):
		return "Death here: haul lost, parts come home worn"
	var tags := int(rules.get("recall_tags", 0)) + spare_tags()
	if tags <= 0:
		return "Death here: lose equipped parts"
	return "Death here: lose equipped parts · %d Recall Tag%s%s" % [tags, "" if tags == 1 else "s", tag_note(tags)]


## " (Left Arm, Core)" naming the slots the player's tags are clipped to,
## or "" when none are picked (tags then keep the best parts).
static func tag_note(tags: int) -> String:
	var names: Array = []
	for sl in _picked_slots():
		if names.size() < tags:
			names.append(String(PartDB.SLOT_LABELS.get(sl, sl)))
	return " (%s)" % ", ".join(names) if not names.is_empty() else ""


## What the Recall Tags keep, for log lines: "keeps Left Arm" / "keeps your best part".
static func tag_keeps(tags: int) -> String:
	var note := tag_note(tags)
	if note != "":
		return "keep%s %s" % ["s" if tags == 1 else "", note.strip_edges().trim_prefix("(").trim_suffix(")")]
	return "keep%s your best part%s" % ["s" if tags == 1 else "", "" if tags == 1 else "s"]


static func _picked_slots() -> Array:
	var tree := Engine.get_main_loop() as SceneTree
	var gs := tree.root.get_node_or_null("GameState") if tree else null
	return gs.call("active_recall_slots") if gs else []


## Text for the pause menu's quit confirm, by zone. Junk runs only risk the
## haul; an own bot in the Outer Yard also brings its parts home worn
## (playtest 2 RAID-12: the title shouldn't undersell that).
const QUIT_OUTER := "Quit = haul lost, parts worn"


static func quit_warning(map_id: String, zone: String, junk: bool) -> String:
	var rules := MapDB.death_rules(map_id, zone)
	if junk:
		return "Quit = haul lost"
	if not bool(rules.get("lose_equipped", false)):
		return QUIT_OUTER
	return "Quit = link severed: lose equipped parts"


static func spare_tags() -> int:
	var lv := _vault()
	return mini(int(lv.call("item_count", "recall_tag")), MAX_SPARE_RECALL_TAGS) if lv else 0


## The live deployment (or a live Ranked Ring bout, which has concede()),
## or null outside a run (or once it has ended).
static func live_world(tree: SceneTree) -> Node:
	if tree == null:
		return null
	for n in tree.get_nodes_in_group("yard"):
		if n is DeployWorld and not (n as DeployWorld).run_over:
			return n
		if n.has_method("concede") and not bool(n.get("run_over")):
			return n
	return null


static func _vault() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("LootVault") if tree else null
