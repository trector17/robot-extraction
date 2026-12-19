"""Bridge to the in-game DevTools autoload (user dir dev/*.json).

Contract (game side):
  dev/schema.json  {"version":1,"controls":[{key,label,group,type,min,max,step,default,options}], "presets"?:[...]}
  dev/live.json    {"version":1,"ts","pid","fps","frame_ms","scene","values":{},"stats":{}}  every 0.5 s
  dev/inbox.json   {"commands":[{"id","key","value"}|{"id","action"}|{"id","preset"}]}  game reads+deletes
  dev/outbox.jsonl {"id","ok","error","ts"} appended by the game
"""
import collections
import itertools
import os
import threading
import time

from ops_common import read_json, read_jsonl_tail, write_json_atomic

STALE_SECONDS = 3.0


class LiveError(Exception):
    pass


class LiveBridge:
    def __init__(self, user_dir, stale_seconds=STALE_SECONDS):
        self.user_dir = user_dir
        self.dev = os.path.join(user_dir, "dev")
        self.stale = stale_seconds
        self._lock = threading.Lock()
        self._cache = {}
        self._history = collections.deque(maxlen=240)
        self._last_ts = None
        self._seq = itertools.count(1)

    def path(self, name):
        return os.path.join(self.dev, name)

    def _cached(self, name):
        p = self.path(name)
        try:
            st = os.stat(p)
        except OSError:
            self._cache.pop(name, None)
            return None, None
        key = (st.st_mtime_ns, st.st_size)
        hit = self._cache.get(name)
        # Same-size rewrites inside one mtime tick are possible, so only trust
        # the cache for files that have been quiet for 2 s (live.json is tiny).
        if hit and hit[0] == key and time.time() - st.st_mtime > 2.0:
            return hit[1], st.st_mtime
        data = read_json(p, None)
        if data is None and hit:  # partially written; keep last good copy
            return hit[1], st.st_mtime
        self._cache[name] = (key, data)
        return data, st.st_mtime

    def schema(self):
        with self._lock:
            data, _ = self._cached("schema.json")
        return data if isinstance(data, dict) else None

    def state(self, now=None):
        now = now or time.time()
        with self._lock:
            live, mtime = self._cached("live.json")
            schema, _ = self._cached("schema.json")
            if not isinstance(live, dict):
                live = None
            ts = None
            if live:
                try:
                    ts = float(live.get("ts") or mtime)
                except (TypeError, ValueError):
                    ts = mtime
                if ts != self._last_ts:
                    self._last_ts = ts
                    self._history.append({"ts": ts, "fps": live.get("fps"), "frame_ms": live.get("frame_ms")})
            age = (now - ts) if ts else None
            running = age is not None and age <= self.stale
            inbox = read_json(self.path("inbox.json"), None)
            pending = len(inbox.get("commands", [])) if isinstance(inbox, dict) else 0
            outbox = read_jsonl_tail(self.path("outbox.jsonl"), 30)
            return {
                "user_dir": self.user_dir,
                "running": running,
                "age": round(age, 2) if age is not None else None,
                "message": None if running else "Game not running in dev mode (start with --dev)",
                "live": live,
                "schema": schema if isinstance(schema, dict) else None,
                "history": list(self._history)[-120:],
                "inbox_pending": pending,
                "outbox": list(reversed(outbox)),
            }

    # ----------------------------------------------------------- commands
    def validate(self, cmd, schema):
        if not isinstance(cmd, dict):
            raise LiveError("command must be an object")
        controls = {c.get("key"): c for c in (schema or {}).get("controls", []) if isinstance(c, dict)}
        if "preset" in cmd:
            name = str(cmd["preset"])[:64]
            presets = (schema or {}).get("presets")
            if presets is not None and name not in [p if isinstance(p, str) else p.get("name") for p in presets]:
                raise LiveError("unknown preset " + name)
            return {"preset": name}
        if "action" in cmd:
            key = str(cmd["action"])
            c = controls.get(key)
            if schema is None:
                raise LiveError("no schema.json yet - is the game running with --dev?")
            if not c or c.get("type") != "action":
                raise LiveError("unknown action " + key)
            return {"action": key}
        if "key" in cmd:
            if schema is None:
                raise LiveError("no schema.json yet - is the game running with --dev?")
            key = str(cmd["key"])
            c = controls.get(key)
            if not c:
                raise LiveError("unknown control " + key)
            t, v = c.get("type"), cmd.get("value")
            if t == "float":
                try:
                    v = float(v)
                except (TypeError, ValueError):
                    raise LiveError("value for %s must be a number" % key)
                if v != v:
                    raise LiveError("NaN")
                if c.get("min") is not None:
                    v = max(float(c["min"]), v)
                if c.get("max") is not None:
                    v = min(float(c["max"]), v)
            elif t == "bool":
                v = v if isinstance(v, bool) else str(v).lower() in ("1", "true", "on", "yes")
            elif t == "enum":
                opts = c.get("options") or []
                vals = [o.get("value", o.get("label")) if isinstance(o, dict) else o for o in opts]
                if v not in vals:
                    match = [o for o in vals if str(o) == str(v)]
                    if not match:
                        raise LiveError("%r is not an option of %s" % (v, key))
                    v = match[0]
            elif t == "action":
                return {"action": key}
            else:
                raise LiveError("control %s has unsupported type %s" % (key, t))
            return {"key": key, "value": v}
        raise LiveError("command needs key/value, action or preset")

    def send(self, cmds):
        """Validate and merge commands into dev/inbox.json. Returns written commands."""
        if isinstance(cmds, dict):
            cmds = [cmds]
        schema = self.schema()
        clean = []
        for c in cmds:
            v = self.validate(c, schema)
            v["id"] = "ops-%d-%d" % (int(time.time() * 1000), next(self._seq))
            clean.append(v)
        os.makedirs(self.dev, exist_ok=True)
        inbox_path = self.path("inbox.json")
        with self._lock:
            existing = read_json(inbox_path, None)
            pending = existing.get("commands", []) if isinstance(existing, dict) else []
            pending = [p for p in pending if isinstance(p, dict)]
            for c in clean:
                if "key" in c:  # newer value for the same key supersedes the unconsumed one
                    pending = [p for p in pending if p.get("key") != c["key"]]
                pending.append(c)
            write_json_atomic(inbox_path, {"commands": pending})
        return clean
