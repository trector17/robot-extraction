extends SceneTree
## Writes every second-pass sound to WAV (for listening outside the game).
## godot --headless --path . --script res://tests/pass2_audio_render.gd -- <out_dir>

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "user://pass2_audio"
	DirAccess.make_dir_recursive_absolute(out)
	for n in SoundSynthExtra.NAMES:
		var w := SoundSynth.make(n)
		w.save_to_wav(out.path_join(n + ".wav"))
	print("wrote %d sounds to %s" % [SoundSynthExtra.NAMES.size(), out])
	quit()
