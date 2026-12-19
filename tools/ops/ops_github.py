"""GitHub lanes: tracks cloud agents through the repo's PRs, pushes and branches.

Cloud agent threads work on their own branches on GitHub and open PRs, so the
local worktree scan can't see them. This polls three cheap endpoints with ETags
(a 304 doesn't count against the rate limit):

  /repos/{repo}/pulls?state=all     -> one lane per open PR + recently merged PRs
  /repos/{repo}/events              -> pushes, PR opens/merges, reviews, comments
  /repos/{repo}/commits?sha=main    -> main's recent commits

Works unauthenticated for a public repo (60 requests/hour, so the default poll is
every 90 s = 3 calls, mostly 304s). Set GITHUB_TOKEN or GH_TOKEN (or
"github_token" in ops_config.json) for 5,000/hour and private repos.
"""
import calendar
import json
import re
import threading
import time
import urllib.error
import urllib.request

API = "https://api.github.com"


def parse_ts(s):
    if not s:
        return 0.0
    try:
        return float(calendar.timegm(time.strptime(s, "%Y-%m-%dT%H:%M:%SZ")))
    except (TypeError, ValueError):
        return 0.0


def repo_from_url(url):
    """'https://github.com/o/r(.git)' or 'git@github.com:o/r.git' -> 'o/r'."""
    if not url:
        return None
    m = re.search(r"github\.com[:/]+([^/\s]+)/([^/\s]+?)(?:\.git)?/?$", url.strip())
    return "%s/%s" % (m.group(1), m.group(2)) if m else None


class GitHubScanner:
    def __init__(self, repo, token=None, main_branch="main", fetch=None):
        self.repo = repo
        self.token = token
        self.main_branch = main_branch
        self._fetch = fetch or self._http
        self._etags = {}
        self._cache = {}
        self.lock = threading.Lock()
        self.rate = {}
        self.error = None
        self.ts = 0.0
        self.prs = []
        self.events = []
        self.main_commits = []

    # ------------------------------------------------------------ transport
    def _http(self, url, etag=None):
        """-> (status, json_or_None, etag, rate_dict)."""
        req = urllib.request.Request(url, headers={
            "Accept": "application/vnd.github+json",
            "User-Agent": "scrapline-ops-dashboard",
            "X-GitHub-Api-Version": "2022-11-28"})
        if etag:
            req.add_header("If-None-Match", etag)
        if self.token:
            req.add_header("Authorization", "Bearer " + self.token)
        try:
            with urllib.request.urlopen(req, timeout=15) as r:
                body = json.loads(r.read().decode("utf-8") or "null")
                return r.status, body, r.headers.get("ETag"), self._rate(r.headers)
        except urllib.error.HTTPError as e:
            return e.code, None, None, self._rate(e.headers or {})

    @staticmethod
    def _rate(h):
        try:
            return {"remaining": int(h.get("X-RateLimit-Remaining")),
                    "limit": int(h.get("X-RateLimit-Limit")),
                    "reset": int(h.get("X-RateLimit-Reset"))}
        except (TypeError, ValueError):
            return {}

    def _get(self, path):
        url = API + path
        status, body, etag, rate = self._fetch(url, self._etags.get(url))
        if rate:
            self.rate = rate
        if status == 304:
            return self._cache.get(url)
        if status != 200:
            raise RuntimeError("GitHub %s -> HTTP %s" % (path, status))
        if etag:
            self._etags[url] = etag
        self._cache[url] = body
        return body

    # ---------------------------------------------------------------- poll
    def poll(self):
        """Fetch and return a list of new feed events since the last poll."""
        if not self.repo:
            return []
        if self.rate.get("remaining") == 0 and self.rate.get("reset", 0) > time.time():
            self.error = "rate limited until %s" % time.strftime("%H:%M", time.localtime(self.rate["reset"]))
            return []
        r = self.repo
        try:
            prs = self._get("/repos/%s/pulls?state=all&sort=updated&direction=desc&per_page=40" % r) or []
            events = self._get("/repos/%s/events?per_page=60" % r) or []
            commits = self._get("/repos/%s/commits?sha=%s&per_page=12" % (r, self.main_branch)) or []
        except Exception as e:  # network down, proxy, bad repo
            self.error = str(e)[:200]
            return []
        self.error = None
        with self.lock:
            seen = {e["id"] for e in self.events}
            self.prs = prs
            self.events = events
            self.main_commits = commits
            self.ts = time.time()
        first = not seen and not self._had_poll
        self._had_poll = True
        return [] if first else [e for e in self.feed() if e.get("id") not in seen]

    _had_poll = False

    # ------------------------------------------------------------ snapshots
    def feed(self):
        out = []
        with self.lock:
            events = list(self.events)
            titles = {pr.get("number"): pr for pr in self.prs}
        for e in events:
            typ = e.get("type")
            actor = (e.get("actor") or {}).get("login", "?")
            p = e.get("payload") or {}
            ts = parse_ts(e.get("created_at"))
            msg, level, src = None, "info", actor
            if typ == "PushEvent":
                br = (p.get("ref") or "").replace("refs/heads/", "")
                commits = p.get("commits") or []
                if commits:  # older API shape; the current one omits commits
                    n = p.get("size") or len(commits)
                    head = commits[-1]["message"].splitlines()[0]
                    msg = "pushed %s commit%s: %s" % (n, "" if n == 1 else "s", head)
                else:
                    msg = "pushed %s" % (p.get("head") or "")[:7]
                src = br
            elif typ == "PullRequestEvent":
                pr = p.get("pull_request") or {}
                act = p.get("action")
                num = pr.get("number") or p.get("number")
                known = titles.get(num) or {}
                if act == "closed" and (pr.get("merged") or known.get("merged_at")):
                    act, level = "merged", "ok"
                if act in ("opened", "closed", "merged", "reopened", "ready_for_review"):
                    msg = "PR #%s %s: %s" % (num, act.replace("_", " "), pr.get("title") or known.get("title", ""))
                src = (pr.get("head") or {}).get("ref") or (known.get("head") or {}).get("ref") or actor
            elif typ == "PullRequestReviewEvent":
                pr = p.get("pull_request") or {}
                st = (p.get("review") or {}).get("state", "")
                msg = "review %s on PR #%s" % (st.lower(), pr.get("number"))
                level = "ok" if st.lower() == "approved" else "info"
            elif typ in ("IssueCommentEvent", "PullRequestReviewCommentEvent"):
                num = (p.get("issue") or p.get("pull_request") or {}).get("number")
                body = [ln for ln in ((p.get("comment") or {}).get("body") or "").splitlines()
                        if ln.strip() and not ln.lstrip().startswith("<!--")]
                msg = "comment on #%s: %s" % (num, body[0][:120] if body else "")
            elif typ == "CreateEvent" and p.get("ref_type") == "branch":
                msg, src = "branch created", p.get("ref")
            elif typ == "DeleteEvent" and p.get("ref_type") == "branch":
                msg, src = "branch deleted", p.get("ref")
            elif typ == "ReleaseEvent":
                msg = "release %s %s" % ((p.get("release") or {}).get("tag_name"), p.get("action"))
                level = "ok"
            if msg:
                out.append({"id": e.get("id"), "ts": ts, "type": "github", "source": src or "?",
                            "msg": msg, "level": level, "actor": actor})
        return out

    def lanes(self, now=None, active_minutes=10, merged_hours=24):
        """One lane per open PR, per recently merged PR, and per pushed branch
        without a PR (from the events window)."""
        now = now or time.time()
        with self.lock:
            prs = list(self.prs)
            events = list(self.events)
        last_push = {}
        for e in events:
            if e.get("type") != "PushEvent":
                continue
            p = e.get("payload") or {}
            br = (p.get("ref") or "").replace("refs/heads/", "")
            ts = parse_ts(e.get("created_at"))
            commits = p.get("commits") or []
            if br and ts > last_push.get(br, {}).get("ts", 0):
                last_push[br] = {"ts": ts, "msg": commits[-1]["message"].splitlines()[0] if commits
                                 else "pushed " + (p.get("head") or "")[:7],
                                 "actor": (e.get("actor") or {}).get("login")}
        lanes, covered = [], set()
        for pr in prs:
            br = (pr.get("head") or {}).get("ref", "")
            merged_ts = parse_ts(pr.get("merged_at"))
            closed = pr.get("state") == "closed"
            if closed and (not merged_ts or now - merged_ts > merged_hours * 3600):
                continue
            covered.add(br)
            upd = max(parse_ts(pr.get("updated_at")), last_push.get(br, {}).get("ts", 0))
            if merged_ts:
                status = "MERGED"
            elif now - upd <= active_minutes * 60:
                status = "ACTIVE"
            elif closed:
                status = "STALE"
            else:
                status = "IDLE"
            lp = last_push.get(br) or {}
            lanes.append({"kind": "pr", "number": pr.get("number"), "title": pr.get("title", ""),
                          "branch": br, "url": pr.get("html_url"), "draft": bool(pr.get("draft")),
                          "author": (pr.get("user") or {}).get("login"),
                          "status": status, "updated": upd, "merged_at": merged_ts or None,
                          "last_push": lp.get("ts"), "last_push_msg": lp.get("msg")})
        for br, lp in last_push.items():
            if br in covered or br == self.main_branch or now - lp["ts"] > merged_hours * 3600:
                continue
            status = "ACTIVE" if now - lp["ts"] <= active_minutes * 60 else "IDLE"
            lanes.append({"kind": "branch", "number": None, "title": lp["msg"], "branch": br,
                          "url": "https://github.com/%s/tree/%s" % (self.repo, br), "draft": False,
                          "author": lp.get("actor"), "status": status, "updated": lp["ts"],
                          "merged_at": None, "last_push": lp["ts"], "last_push_msg": lp["msg"]})
        order = {"ACTIVE": 0, "IDLE": 1, "MERGED": 2, "STALE": 3}
        lanes.sort(key=lambda l: (order.get(l["status"], 9), -(l["updated"] or 0)))
        return lanes

    def main_log(self):
        with self.lock:
            commits = list(self.main_commits)
        out = []
        for c in commits:
            cm = c.get("commit") or {}
            out.append({"sha": (c.get("sha") or "")[:9],
                        "ts": parse_ts((cm.get("committer") or {}).get("date")),
                        "msg": (cm.get("message") or "").splitlines()[0] if cm.get("message") else ""})
        return out

    def status(self):
        return {"repo": self.repo, "ts": self.ts, "error": self.error, "rate": self.rate,
                "auth": bool(self.token)}
