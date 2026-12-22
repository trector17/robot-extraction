"""Generate the starter's six GLBs and shared maps. See README.md."""

import sys
from importlib import import_module
from pathlib import Path

sys.dont_write_bytecode = True

sys.path.insert(0, str(Path(__file__).resolve().parent))
import workshop as w

args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
selection = {arg for arg in args if not arg.startswith("-")}
w.OUT.mkdir(parents=True, exist_ok=True)
if "maps" in selection or not selection:
    import coating

    coating.make(w.OUT)

for name in ("scrap_visor", "light_frame", "scout_wheels", "scrap_rifle", "buzz_saw", "battery_core"):
    if not selection or name in selection:
        import_module(name).build()
        w.export(name, "--draft" not in args)
