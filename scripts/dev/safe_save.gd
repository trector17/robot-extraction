class_name SafeSave
## Crash-safe save files (C35). Every save the game writes goes through here:
##
##   write_json(path, data)  writes path.tmp, copies the old file to path.bak
##                           (the previous good save), then renames path.tmp
##                           over path. A crash mid-write leaves the old save
##                           (or its .bak) untouched.
##   read_dict(path)         returns the save as a Dictionary, or null when
##                           there is none. If the main file is missing or
##                           can't be parsed it falls back to path.tmp (a
##                           finished write that crashed before the swap) and
##                           then path.bak, and queues a notice for the player.
##
## The hub shows queued notices as toasts (take_notices()); they are also
## printed as warnings so the log has them.

const TMP := ".tmp"
const BAK := ".bak"
const CORRUPT := ".corrupt"

## Player-facing lines about restored saves, waiting to be shown.
static var notices: Array[String] = []
## Main files that were found damaged on load: the next write must not
## rotate them over the good .bak.
static var _bad_main: Dictionary = {}


## Writes data as JSON (pretty-printed with indent) through a temp file and
## an atomic rename. Returns false if nothing could be written.
static func write_json(path: String, data: Variant, indent: String = "  ", sort_keys: bool = true) -> bool:
	return write_text(path, JSON.stringify(data, indent, sort_keys))


static func write_text(path: String, text: String) -> bool:
	var tmp := path + TMP
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("SafeSave: cannot write %s (%s)" % [tmp, error_string(FileAccess.get_open_error())])
		return false
	f.store_string(text)
	f.flush()
	var err := f.get_error()
	f.close()
	if err != OK:
		push_error("SafeSave: write to %s failed (%s)" % [tmp, error_string(err)])
		DirAccess.remove_absolute(tmp)
		return false
	if FileAccess.file_exists(path):
		if _bad_main.has(path):
			# The main file is the damaged one: keep the good .bak, drop it.
			DirAccess.remove_absolute(path)
		elif DirAccess.copy_absolute(path, path + BAK) != OK:
			# Copy, not move: the main file stays in place until the swap.
			push_warning("SafeSave: could not keep a backup of %s" % path)
	_bad_main.erase(path)
	err = DirAccess.rename_absolute(tmp, path)
	if err != OK:
		push_error("SafeSave: could not swap %s into place (%s)" % [tmp, error_string(err)])
		return false
	return true


## The save at path as a Dictionary, or null if there is no usable save.
## label names the file in the player notice (e.g. "Pilot save").
static func read_dict(path: String, label: String = "") -> Variant:
	var name := label if label != "" else path.get_file()
	var main_exists := FileAccess.file_exists(path)
	if main_exists:
		var d: Variant = _parse(path)
		if d is Dictionary:
			return d
	# Main missing or damaged: newest complete copy first.
	for suffix in ([TMP, BAK] if not main_exists else [BAK]):
		var d: Variant = _parse(path + suffix)
		if d is Dictionary:
			if main_exists:
				_bad_main[path] = true
				_keep_corrupt(path)
			elif suffix == TMP:
				_promote_tmp(path)
			_notice("%s was %s: restored from the last good backup." % [name, "damaged" if main_exists else "missing"])
			return d
	if main_exists:
		_bad_main[path] = true
		_keep_corrupt(path)
		_notice("%s was damaged and had no backup: starting fresh (the damaged file is kept as %s)." % [name, path.get_file() + CORRUPT])
	return null


## Returns and clears the queued player notices.
static func take_notices() -> Array[String]:
	var out := notices.duplicate()
	notices.clear()
	return out


## Removes path and its .tmp/.bak/.corrupt siblings (tests, profile resets).
static func remove_all(path: String) -> void:
	for p in [path, path + TMP, path + BAK, path + CORRUPT]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	_bad_main.erase(path)


static func _parse(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var text := FileAccess.get_file_as_string(path)
	if text.strip_edges() == "":
		return null
	var j := JSON.new()
	if j.parse(text) != OK:
		return null
	return j.data


## A recovered .tmp is the only copy of the save: move it into place now,
## so the next write (which reuses .tmp) can't truncate it, and so it gets
## rotated into .bak like any other main file.
static func _promote_tmp(path: String) -> void:
	var tmp := path + TMP
	if DirAccess.rename_absolute(tmp, path) == OK:
		return
	if DirAccess.copy_absolute(tmp, path) != OK:
		push_warning("SafeSave: could not move recovered %s into place" % tmp)


static func _keep_corrupt(path: String) -> void:
	DirAccess.copy_absolute(path, path + CORRUPT)


static func _notice(text: String) -> void:
	push_warning("SafeSave: " + text)
	notices.append(text)
