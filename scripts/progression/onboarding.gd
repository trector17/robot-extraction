class_name Onboarding
extends RefCounted
## Progressive reveal for new CAREER pilots (playtester feedback 12/22: the UI
## was too busy at first, mechanics should arrive slowly).
##
## A fresh pilot starts at stage 0 and sees only what the first raid needs:
## the BUILD tab, the short core training (Training), a minimal raid HUD and a
## quiet hub. Each finished raid opens more:
##
##   stage 0  BUILD only
##   stage 1  after the 1st raid: WORKSHOP, INVENTORY, SALVAGE BAY, MISSIONS, saved loadouts, deploy map, stat tiles, bag/streak/recall pills
##   stage 2  after the 2nd raid: PAINT, GADGETS, PILOT (everything)
##
## Training (scripts/progression/training.gd) gives each unlocked tab its
## lesson the first time it is available, so every tab is still taught.
##
## Never applies to:
##   - FREE PLAY (the playtest profile; it is a sandbox with a funded workshop),
##   - a pilot who skipped training,
##   - a save that had already raided when this arrived (kept, with every tab).
## Saved in HubState.flags["onboarding"] = {"v": 1, "all": bool}.

const FLAG := "onboarding"
const ALL := 99
const LAST_STAGE := 2

## Bay tab (garage mode id) -> stage it unlocks at.
const TAB_STAGE := {
	"build": 0,
	"workshop": 1, "inventory": 1, "salvage": 1, "missions": 1,
	"paint": 2, "gadgets": 2, "pilot": 2,
}
## Other early-game panels, same stages.
const PANEL_STAGE := {"loadouts": 1, "deploy_map": 1, "stats": 1, "pills": 1}
const WHEN := {1: "after your first raid", 2: "after your second raid"}


static func _state() -> Dictionary:
	var s: Variant = HubState.flags.get(FLAG)
	if not (s is Dictionary):
		s = {}
		HubState.flags[FLAG] = s
	return s


## True when everything is open and nothing should be held back.
static func everything_open() -> bool:
	return stage() >= ALL


## Current stage: 0, 1, 2, or ALL.
static func stage() -> int:
	if not SaveProfile.is_real():
		return ALL
	var s := _state()
	if not s.has("v"):
		s["v"] = 1
		# A save that had already raided keeps every tab it may be using.
		if GameState.runs > 0 or GameState.extracts > 0:
			s["all"] = true
	if bool(s.get("all", false)) or Training.skipped():
		return ALL
	return mini(GameState.runs, LAST_STAGE)


static func tab_unlocked(mode: String) -> bool:
	return stage() >= int(TAB_STAGE.get(mode, 0))


static func panel_unlocked(panel: String) -> bool:
	return stage() >= int(PANEL_STAGE.get(panel, 0))


## "after your first raid" for a locked tab ("" when open).
static func unlock_note(mode: String) -> String:
	var need := int(TAB_STAGE.get(mode, 0))
	return "" if stage() >= need else String(WHEN.get(need, ""))


## True during a new pilot's very first raid (runs counts finished raids).
static func first_raid() -> bool:
	return stage() < ALL and GameState.runs == 0


## Stage a training mission unlocks at, from its id.
static func mission_stage(id: String) -> int:
	if id in Training.CORE:
		return 0
	match Training.group(id):
		"PAINT", "GADGETS", "PILOT":
			return 2
	return 1
