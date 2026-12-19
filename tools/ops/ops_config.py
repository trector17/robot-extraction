"""Configuration: defaults < tools/ops/ops_config.json < CLI flags."""
import os

from ops_common import HERE, IS_WINDOWS, checkout_of_script, detect_root, read_json

DEFAULTS = {
    "host": "127.0.0.1",
    "port": 8765,
    "root": None,            # auto: parent of the checkout containing this script
    "main_dir": "Source",    # main checkout folder name inside ROOT
    "main_branch": "main",
    "godot": None,           # auto per platform
    "user_dir": None,        # auto: %APPDATA%/Scrapline Foundry
    "game_pck": "Scrapline.pck",
    "export_preset": "Windows Desktop",
    "git_interval": 15.0,    # seconds between git polls
    "files_interval": 10.0,  # seconds between mtime scans of checkouts
    "fast_interval": 2.0,    # pck / lock / activity log polling
    "active_minutes": 10,
    "stale_hours": 24,
    "test_timeout": 180,
    "max_export_jobs": 1,
    "max_godot_jobs": 2,
    "github_repo": None,     # auto: origin remote of the main checkout ("owner/repo")
    "github_token": None,    # optional; else GITHUB_TOKEN / GH_TOKEN env
    "github_interval": 90.0, # seconds; 3 calls/poll, ETag 304s don't count
    "github": True,          # set false to turn GitHub lanes off
}


def default_godot():
    if IS_WINDOWS:
        return os.path.join(os.environ.get("USERPROFILE", "C:\\Users\\Public"),
                            "Desktop", "Godot_v4.8-stable_win64.exe")
    return os.path.expanduser("~/godot/Godot_v4.8-stable_linux.x86_64")


def default_user_dir():
    if IS_WINDOWS:
        return os.path.join(os.environ.get("APPDATA", ""), "Scrapline Foundry")
    return os.path.expanduser("~/.local/share/Scrapline Foundry")


def load_config(overrides=None, config_path=None):
    cfg = dict(DEFAULTS)
    path = config_path or os.path.join(HERE, "ops_config.json")
    file_cfg = read_json(path, {}) or {}
    if isinstance(file_cfg, dict):
        cfg.update({k: v for k, v in file_cfg.items() if v is not None})
    for k, v in (overrides or {}).items():
        if v is not None:
            cfg[k] = v
    if not cfg["root"]:
        cfg["root"] = detect_root()
    cfg["root"] = os.path.abspath(cfg["root"])
    # A plain clone (no ROOT/Source layout, e.g. a GitHub Desktop clone): treat
    # the checkout that holds this script as the main checkout.
    if not os.path.isdir(os.path.join(cfg["root"], cfg["main_dir"])):
        co = checkout_of_script()
        if os.path.dirname(co) == cfg["root"] and os.path.isdir(co):
            cfg["main_dir"] = os.path.basename(co)
    if not cfg["github_token"]:
        cfg["github_token"] = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if not cfg["godot"]:
        cfg["godot"] = default_godot()
        # Honour Playtest.bat's godot-path.txt override if present.
        for base in (os.path.join(cfg["root"], cfg["main_dir"]),):
            txt = os.path.join(base, "godot-path.txt")
            if os.path.isfile(txt):
                try:
                    with open(txt, encoding="utf-8") as f:
                        line = f.readline().strip().strip('"')
                    if line:
                        cfg["godot"] = line
                except OSError:
                    pass
    if not cfg["user_dir"]:
        cfg["user_dir"] = default_user_dir()
    cfg["port"] = int(cfg["port"])
    return cfg
