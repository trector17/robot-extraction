class_name Grammar
extends RefCounted
## Small copy helpers for names dropped into sentences (playtest 1, LOW text):
## "the The Crucible" and "a Arc Cutter" came from "the %s" / "a %s" with data
## names. Use Grammar.the_(name) / Grammar.a_(name) instead of a fixed article.


## "the Red Yard", but "The Crucible" stays as it is (no "the The Crucible").
## cap = true starts the result with a capital ("The Red Yard").
static func the_(noun: String, cap: bool = false) -> String:
	var n := noun.strip_edges()
	if n.to_lower().begins_with("the "):
		return ("The " if cap else "the ") + n.substr(4)
	return ("The " if cap else "the ") + n


## "a Steel Crate", "an Arc Cutter", "an Encrypted Crate". Names that already
## carry an article ("The Crucible") are left alone.
static func a_(noun: String, cap: bool = false) -> String:
	var n := noun.strip_edges()
	if n.to_lower().begins_with("the "):
		return the_(n, cap)
	var art := "an" if _vowel_sound(n) else "a"
	if cap:
		art = art.capitalize()
	return "%s %s" % [art, n]


static func _vowel_sound(n: String) -> bool:
	if n == "":
		return false
	var low := n.to_lower()
	# Spelled-with-a-vowel words that start with a consonant sound.
	for w in ["uni", "use", "usu", "one", "eu"]:
		if low.begins_with(w):
			return false
	return "aeiou".contains(low[0])
