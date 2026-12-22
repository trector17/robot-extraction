extends RefCounted
## One inspection build per player chassis. These are lists of existing
## catalog ids, never grants, saved builds, balance overrides or unlocks.
## Order follows the PartDB slots, with the starter available for comparison.

const BUILDS := [
	["light_frame", "scrap_visor", "scout_wheels", "scrap_rifle", "buzz_saw", "battery_core", "coolant_logic"],
	["brawler_hull", "brawler_jaw", "walker_legs", "pounder_cannon", "power_fist", "twin_cell", "bulwark_protocol"],
	["kiln_hull", "kiln_crest", "slag_walkers", "pyre_lance", "searing_edge", "furnace_heart", "packmule_firmware"],
	["conductor_frame", "arc_antennae", "strider_legs", "tempest_coil", "brass_hornet", "twin_cell", "overvolt_daemon"],
	["nightglass_hull", "duskcowl_hood", "prowler_stilts", "veilpiercer_rifle", "violet_reaver", "amethyst_coil", "umbral_daemon"],
	["bastion_hull", "bastion_cupola", "bulldozer_tracks", "thunderclap", "mantle_bore", "ouroboros_core", "stonewall_logic"],
	["wardens_aegis", "crown_of_wires", "titan_stride", "last_argument", "wardens_gavel", "eclipse_engine", "warden_protocol"],
	["iron_choir", "oracle_halo", "colossus_walker", "requiem", "ninefold_halo", "sunken_star", "null_saint"],
	["hollow_monolith", "oracle_halo", "seraph_jets", "the_undertow", "grandmother_engine", "eclipse_engine", "oracle_shard"],
	["junk_frame", "junk_bucket", "junk_wheels", "rivet_gun", "pipe_club", "junk_cell", "junk_chip"],
	["scrapper_cage", "bucket_helm", "mudcrawler_treads", "gutter_scattergun", "shock_prod", "rattle_battery", "scav_logic"],
	["tinker_crate", "periscope_mast", "creeper_crawlers", "bolt_burster", "spade_claw", "rattle_battery", "packmule_firmware"],
	["ore_drum", "welder_mask", "cartwheel_bogies", "staple_driver", "grapple_claw", "tin_can_reactor", "scrapper_instinct"],
	["wasp_frame", "marksman_eye", "skate_casters", "longsight_rifle", "seam_cutter", "ion_lattice", "steady_eye"],
	["turtle_dome", "lookout_dome", "tick_rig", "flock_pod", "doublewide_breacher", "redline_core", "packmule_firmware"],
	["gantry_frame", "welder_mask", "kick_jets", "winch_grapple", "gravedigger_claw", "twin_cell", "magpie_logic"],
	["stilt_rig", "periscope_mast", "pogo_struts", "mule_carbine", "triplet_carbine", "overclock_core", "hotfoot"],
	["relay_frame", "compound_eye", "skimmer_skirt", "rattler_smg", "ion_laser", "signal_heart", "ion_whisper"],
	["siege_body", "twin_lens_binoculars", "centipede_rig", "skyburst_quad", "rivet_storm", "ion_lattice", "salvage_savant"],
	["bunker_crate", "stag_skull", "huntsman_stalker", "riot_scattercannon", "augur_drill", "overclock_core", "stonewall_logic"],
	["slag_bulwark", "arc_antennae", "smelter_treads", "slag_mortar", "kiln_mother", "crucible_heart", "packmule_firmware"],
	["razorback_wedge", "nightjar_crest", "lynx_runners", "widowmaker", "searing_edge", "redline_core", "red_mist"],
	["hornet_hull", "nightjar_crest", "grasshopper_jacks", "hailstorm_pod", "vespa_flak_hive", "thunder_dynamo", "signal_ghost"],
	["pagoda_frame", "seer_lantern", "wisp_tripod", "searchlight_focus", "nightfall_maul", "prism_heart", "arcline_daemon"],
	["ribcage_hull", "crosshair_ring", "gyro_monowheel", "wisp_lobber", "maw_scattercannon", "geode_core", "tether_mind"],
	["reliquary_frame", "twin_lens_binoculars", "razorrim_wheels", "stormcaller_spindle", "bloodletter", "stormheart", "hemomancer"],
	["thornback", "war_mask", "mantis_stalkers", "molten_lance", "headsman_axe", "molten_core", "pyre_logic"],
	["vanguard_shell", "bastion_cupola", "maglev_sled", "sunspear", "skyhammer_launcher", "abyss_reactor", "ghost_routine"],
]


static func rig(index: int) -> Dictionary:
	var result := {}
	var ids: Array = BUILDS[posmod(index, BUILDS.size())]
	for i in PartDB.SLOTS.size():
		result[PartDB.SLOTS[i]] = ids[i]
	return result


static func companion(id: String) -> Dictionary:
	var frames := CompanionData.frames()
	var weapons := CompanionData.weapons()
	var index := 0
	for i in frames.size():
		if id in [frames[i].chassis, frames[i].legs] or (i < weapons.size() and id == weapons[i].part):
			index = i
	return CompanionData.loadout_for(frames[index].id, weapons[index % weapons.size()].id)
