class_name ExtractStreak
extends RefCounted
## Extract streak (C58). Every successful extract in a row adds one to the
## streak; the next extract pays a bonus of step x min(streak, max_steps) on
## run XP and on the Scrap it banks. A severed link (death, quit, crash)
## resets it. Junkyard bot runs risk nothing, so they never build, pay or
## reset it. Tuning: data/progression.json "extract_streak".
## State lives in Progression.lifetime ("extract_streak", "best_streak") and
## saves with it.


static func cfg() -> Dictionary:
	return Progression.data().get("extract_streak", {})


static func current() -> int:
	return int(Progression.lifetime.get("extract_streak", 0))


static func best() -> int:
	return int(Progression.lifetime.get("best_streak", 0))


static func max_steps() -> int:
	return maxi(0, int(cfg().get("max_steps", 5)))


## Bonus steps a streak of n pays on the next extract.
static func steps(n: int = -1) -> int:
	return mini(current() if n < 0 else n, max_steps())


## Extra XP share (0.15 = +15%) for a streak of n.
static func xp_bonus(n: int = -1) -> float:
	return float(cfg().get("xp_step", 0.05)) * steps(n)


## Extra Scrap share for a streak of n.
static func scrap_bonus(n: int = -1) -> float:
	return float(cfg().get("scrap_step", 0.05)) * steps(n)


static func ignores(junk: bool) -> bool:
	return junk and bool(cfg().get("ignore_junk", true))


## Settles the streak at run end and returns what happened:
## {before, after, best, xp_bonus, scrap_bonus, lost, junk}. The bonuses are
## the shares this run earns (0 unless a non-junk extract on a streak).
static func settle(extracted: bool, junk: bool) -> Dictionary:
	var before := current()
	var out := {"before": before, "after": before, "xp_bonus": 0.0, "scrap_bonus": 0.0, "lost": 0, "junk": false}
	if ignores(junk):
		out["junk"] = true
	elif extracted:
		out["xp_bonus"] = xp_bonus(before)
		out["scrap_bonus"] = scrap_bonus(before)
		out["after"] = before + 1
	else:
		out["after"] = 0
		out["lost"] = before
	Progression.lifetime["extract_streak"] = int(out["after"])
	Progression.lifetime["best_streak"] = maxi(best(), int(out["after"]))
	out["best"] = best()
	return out


## Extra Scrap for a haul of `scrap` with a settled streak result.
static func scrap_extra(scrap: int, res: Dictionary) -> int:
	return int(round(scrap * float(res.get("scrap_bonus", 0.0))))


## Short text for the mech bay pill and the deploy log.
static func status_text() -> String:
	var n := current()
	if n <= 0:
		return "STREAK 0: extract to start one"
	var cap := " (max)" if n >= max_steps() else ""
	return "STREAK %d: next extract +%d%% XP & Scrap%s" % [n, int(round(xp_bonus(n) * 100.0)), cap]


## Compact pill label for the mech bay's reason line, e.g. "STREAK 2 +10%".
static func short_text() -> String:
	var n := current()
	if n <= 0:
		return "STREAK 0"
	return "STREAK %d +%d%%" % [n, int(round(xp_bonus(n) * 100.0))]


static func tooltip() -> String:
	var step := int(round(float(cfg().get("xp_step", 0.05)) * 100.0))
	return "Extract streak: each extract in a row adds +%d%% XP and Scrap to the next one, up to +%d%%.\nA severed link resets it. Junkyard bot runs don't count either way.\nBest streak: %d." % [step, int(round(xp_bonus(max_steps()) * 100.0)), best()]


## One line for the run-end screen.
static func result_line(res: Dictionary) -> String:
	if res.is_empty():
		return ""
	if bool(res.get("junk", false)):
		return "Extract streak %d: on hold (junkyard bot runs don't count)" % int(res.get("after", 0))
	if int(res.get("lost", 0)) > 0:
		return "Extract streak lost (was %d)" % int(res["lost"])
	var after := int(res.get("after", 0))
	if after <= 0:
		return ""
	return "Extract streak %d: next extract +%d%% XP & Scrap" % [after, int(round(xp_bonus(after) * 100.0))]
