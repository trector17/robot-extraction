extends Node
## Loot-side persistent state: the crate Vault, cracking tools and their
## charges, valuables/components, and the current run's non-part haul.
## Parts still live in GameState's stash; Credits live in HubState's
## ledger (when that autoload exists), Scrap in GameState.scrap.
## Saved to its own file so it never collides with GameState's save.

signal changed

const DEFAULT_SAVE_PATH := "user://scrapline_loot.json"
const SAVE_VERSION := 1

var save_path: String = DEFAULT_SAVE_PATH
var vault: Array = []            # [{"uid", "tier"}] locked crates at base
var vault_slots: int = 4
var tools: Dictionary = {}       # tool_id -> Array of remaining charges per copy
var items: Dictionary = {}       # item_id -> count (valuables, components)
var fallback_credits: int = 0    # used only if HubState is missing
var ledger: Array = []           # last 200 [{t, currency, delta, reason}]

# Current run (lost on link severed, banked on extract)
var run_items: Dictionary = {}
var run_crates: Array = []       # [tier, ...]


func _ready() -> void:
	load_game()


# ---------------------------------------------------------------- currency
func credits() -> int:
	var hub := get_node_or_null("/root/HubState")
	if hub and hub.has_method("get_balance"):
		return int(hub.call("get_balance", "credits"))
	if hub and "credits" in hub:
		return int(hub.get("credits"))
	return fallback_credits


## Adds (or with negative delta, spends) a currency. Returns false if the
## player cannot afford a negative change. currency: "credits" or "scrap".
func change(currency: String, delta: int, reason: String) -> bool:
	if delta < 0 and balance(currency) < -delta:
		return false
	match currency:
		"scrap":
			GameState.scrap += delta
			GameState.save_game()
		"credits":
			var hub := get_node_or_null("/root/HubState")
			if hub and hub.has_method("change"):
				hub.call("change", "credits", delta, reason)
			else:
				fallback_credits += delta
	ledger.append({"t": int(Time.get_unix_time_from_system()), "currency": currency, "delta": delta, "reason": reason})
	if ledger.size() > 200:
		ledger = ledger.slice(ledger.size() - 200)
	save_game()
	changed.emit()
	return true


func balance(currency: String) -> int:
	return GameState.scrap if currency == "scrap" else credits()


# --------------------------------------------------------------- run haul
func run_reset() -> void:
	run_items.clear()
	run_crates.clear()


func run_add_item(id: String, n: int = 1) -> void:
	run_items[id] = int(run_items.get(id, 0)) + n


func run_add_crate(tier: int) -> void:
	run_crates.append(tier)


## Called from GameState.finish_run. Returns a short report line.
func bank_run(extracted: bool) -> String:
	var parts_txt: Array[String] = []
	for id in run_items:
		parts_txt.append("%dx %s" % [run_items[id], Loot.item_name(String(id))])
	for t in run_crates:
		parts_txt.append(String(Loot.crate_info(int(t)).get("name", "Crate")))
	var txt := ", ".join(parts_txt)
	var report := ""
	if extracted:
		for id in run_items:
			add_item(String(id), int(run_items[id]))
		var stored := 0
		for t in run_crates:
			if add_crate(int(t)):
				stored += 1
		if txt != "":
			report = " Also banked: %s." % txt
		if stored < run_crates.size():
			report += " Vault full: %d crate(s) left behind." % (run_crates.size() - stored)
	elif txt != "":
		report = " Also lost: %s." % txt
	run_reset()
	save_game()
	changed.emit()
	return report


# ------------------------------------------------------------- vault/tools
func add_crate(tier: int) -> bool:
	if vault.size() >= vault_slots:
		return false
	vault.append({"uid": Loot.new_uid().replace("p_", "c_"), "tier": tier})
	save_game()
	changed.emit()
	return true


func add_item(id: String, n: int = 1) -> void:
	if Loot.item_info(id).get("type", "") == "tool":
		for i in n:
			add_tool(id)
		return
	items[id] = int(items.get(id, 0)) + n
	if int(items[id]) <= 0:
		items.erase(id)


func item_count(id: String) -> int:
	return int(items.get(id, 0))


func add_tool(id: String) -> void:
	var charges := int(Loot.tool_info(id).get("charges", 1))
	if not tools.has(id):
		tools[id] = []
	(tools[id] as Array).append(charges)
	save_game()
	changed.emit()


func tool_charges(id: String) -> int:
	var total := 0
	for c in tools.get(id, []):
		total += int(c)
	return total


## Weakest tool that can open this crate tier (saves good tools).
func best_tool_for(tier: int) -> String:
	var best := ""
	var best_opens := 99
	for id in tools:
		var opens := int(Loot.tool_info(String(id)).get("opens", 0))
		if opens >= tier and tool_charges(String(id)) > 0 and opens < best_opens:
			best = String(id)
			best_opens = opens
	return best


func use_tool_charge(id: String) -> bool:
	var arr: Array = tools.get(id, [])
	for i in arr.size():
		if int(arr[i]) > 0:
			arr[i] = int(arr[i]) - 1
			if int(arr[i]) <= 0:
				arr.remove_at(i)
			if arr.is_empty():
				tools.erase(id)
			save_game()
			return true
	return false


# ------------------------------------------------------------------ saving
func new_game() -> void:
	vault = []
	vault_slots = int(Loot.section("vault").get("start_slots", 4))
	tools = {}
	items = {}
	fallback_credits = 0
	ledger = []
	run_reset()
	for id in Loot.section("tools"):
		for i in int(Loot.tool_info(String(id)).get("starter", 0)):
			if not tools.has(id):
				tools[id] = []
			(tools[id] as Array).append(int(Loot.tool_info(String(id)).get("charges", 1)))
	save_game()


func save_game() -> void:
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		push_error("LootVault: cannot write %s" % save_path)
		return
	f.store_string(JSON.stringify({
		"version": SAVE_VERSION, "vault": vault, "vault_slots": vault_slots, "tools": tools,
		"items": items, "fallback_credits": fallback_credits, "ledger": ledger,
	}, "  "))


func load_game() -> void:
	if not FileAccess.file_exists(save_path):
		new_game()
		return
	var f := FileAccess.open(save_path, FileAccess.READ)
	var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
	if typeof(d) != TYPE_DICTIONARY:
		new_game()
		return
	vault = d.get("vault", [])
	vault_slots = int(d.get("vault_slots", 4))
	tools = d.get("tools", {})
	items = d.get("items", {})
	fallback_credits = int(d.get("fallback_credits", 0))
	ledger = d.get("ledger", [])
	run_reset()
