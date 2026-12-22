"""Field-swappable arms. Outlets are the game's unmodified firing
locations, measured at rest in metres and converted to Blender axes.
"""

import json
from pathlib import Path

from weapon_mount import coupling
from workshop import joint

OUTLETS = json.loads(Path(__file__).with_name("outlets.json").read_text())
ROTARY = {"brass_hornet": 0.85, "rivet_storm": 0.5}


def build(p):
    tag = p["id"]
    words = tag.removeprefix("comp_").split("_")
    code = (words[0][0] + words[-1][0] if len(words) > 1 else tag[:2]).upper()
    coupling(f"{code}-{p['tier']}{len(tag)%10}")
    end = OUTLETS[tag]
    if tag not in ROTARY:
        joint("Muzzle", end)
    # The two rotary assemblies attach their muzzle directly to a real tube.
    if p["kind"] == "melee":
        import melee

        melee.build(p, end)
    elif p["model"] in {"flak", "rocket_pod", "missile_pod", "grapple"} or tag == "hook_harpoon":
        import launchers

        launchers.build(p, end)
    elif p["dmg_type"] == "energy" or p["model"] == "beam_cutter":
        import emitters

        emitters.build(p, end)
    else:
        import guns

        guns.build(p, end, ROTARY.get(tag))
