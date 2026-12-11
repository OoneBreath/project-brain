"""_compact — shared logic for the dual-format index (ETAP 1).

index.md is the SINGLE SOURCE OF TRUTH (human-readable, hand-edited).
index.compact is GENERATED one-way from it (md -> compact, never the reverse) and
is what an agent reads at session start — same information, far fewer tokens.

This module is the one place the compact format is defined, imported by both
`brain-compact` (writes it) and `brain-check` (verifies it is up to date). Keeping
the renderer in one module is what stops the writer and the checker from drifting.

No third-party dependencies — Python 3 stdlib only.
"""
import os
import re
import tempfile

VALID_STATUS = ["verified", "done", "in-progress", "failed", "superseded"]

# md status word -> compact code. ✓ is split into ✓v/✓d because index.md uses one ✓
# glyph for both "verified" and "done"; the legend documents the suffix.
STATUS_CODE = {
    "verified": "✓v",
    "done": "✓d",
    "in-progress": "⚠",
    "failed": "✗",
    "superseded": "⨯",
}

PEOPLE_STATUS = ["active", "prospect", "paused", "closed"]   # relationship state, not work state

HEADER_LINES = [
    "# Project Brain — compact index · generated from index.md · DO NOT EDIT",
    '# legend: "<P> <name>  <stack·tags>" then one line/topic: "<topic> <status> <date> <vN>"',
    "#   status: ✓v=verified ✓d=done ⚠=in-progress ✗=failed ⨯=superseded",
    "#   pointer = projects/<name>/<topic>.md  (inline only when it differs)",
    "#   tiers:  P+ = HOT (active, full)  ·  P = WARM  ·  COLD (archived) omitted — read on demand",
    "#   collapsed (past 15 projects, or to fit the size budget): P <name> <stack> · N topics, last <date> [· !N]",
    "#     its topics, resume and the N hard rules not shown: projects/<name>/_index.compact — read it before acting",
    "#   a project's finished topics collapse past 15: '+K more, oldest <date>' (⚠ always kept)",
    "#   ! <rule> = HARD RULE, never violate (brain-wide on top, or under a project) · ~ = session resume",
    "#   ✓v? / ✓d? = code under the topic's anchors changed after it was verified: re-verify before trusting",
    "#   @ <name> <status> <date> = person (people/<name>.md) · status: active|prospect|paused|closed",
]

# Anchor drift marker inside an index.md status bracket: "[✓ verified 2026-05-12 · v2 · drift 2026-06-01]".
DRIFT_RE = re.compile(r"\bdrift\s+(\d{4}-\d{2}-\d{2})")

# index.compact must fit at session start: brain-inject keeps its whole text under
# _trust.INJECT_BUDGET (9,900 UTF-16 units, below Claude Code's 10,000-character hook limit) and adds a
# short preamble, so the map itself gets this much. Over it, the map renders less detail (levels below)
# instead of being cut; the detail of a collapsed project is in its own generated project index.
COMPACT_BUDGET = 9300
PROJECT_INDEX = "_index.compact"   # projects/<name>/_index.compact — generated, one per project
PROJECT_INDEX_HEAD = "# Project Brain — project index"
_SAFE_NAME = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]*$")

HOT_MAX = 3            # at most this many projects are HOT (always full in compact)
PROJECT_THRESHOLD = 15  # above this many ACTIVE projects, WARM collapses to keep compact small
TOPIC_THRESHOLD = 15    # above this many topics in ONE project, finished topics start collapsing
                        # (same number brain-check warns "consider consolidating" at — one
                        # canonical threshold instead of two independently-defined 15s)


def find_brain(arg):
    """Resolve a .project-brain dir from a path, a workspace containing one, or cwd."""
    cand = arg or "."
    if os.path.basename(os.path.normpath(cand)) == ".project-brain" and os.path.isdir(cand):
        return cand
    pb = os.path.join(cand, ".project-brain")
    if os.path.isdir(pb):
        return pb
    if os.path.isfile(os.path.join(cand, "index.md")):
        return cand
    return None


def read_text(path):
    with open(path, encoding="utf-8") as fh:
        return fh.read()


_BRACKET_RE = re.compile(r"\[([^\[\]]*)\]")


def status_bracket(line, words=None):
    """The status bracket of an index line, as a match (group 1 = its text).

    It is the LAST [...] that holds a status word or a date, not the first [...] on the line:
    descriptions can contain brackets of their own ("plaintext [Security] password", a
    "[[wiki-link]]"), and taking the first one dropped the topic's status, date and version.
    """
    words = VALID_STATUS if words is None else words
    found = list(_BRACKET_RE.finditer(line))
    for m in reversed(found):
        b = m.group(1)
        if re.search(r"\d{4}-\d{2}-\d{2}", b) or any(re.search(r"\b" + re.escape(w) + r"\b", b) for w in words):
            return m
    return found[-1] if found else None


def _status_of(bracket):
    for s in VALID_STATUS:
        if s in bracket:
            return s
    return None


def parse_index(text):
    """Parse index.md into [{name, stack:[...], topics:[{slug,status,date,ver,pointer}]}]."""
    projects = []
    cur = None
    for line in text.splitlines():
        # an H1 heading (e.g. "# People") ends the project area, so its "- " lines aren't
        # swallowed as topics of the last project. "## " project headers are handled below.
        if re.match(r"^#(?!#)\s", line):
            cur = None
            continue
        m = re.match(r"^##\s+(.*)$", line)
        if m:
            head = m.group(1).strip()
            # optional trailing tier markers, e.g. "## billing (Go) {hot}" or "{archived}", and the
            # folders the project lives in, relative to the workspace: "{dir: billing-api, apps/billing}"
            markers = set()
            dirs = []
            for grp in re.findall(r"\{([^}]*)\}", head):
                mdir = re.match(r"^\s*dir\s*:(.*)$", grp, re.I)
                if mdir:  # folder names keep their case and are never read as tier markers
                    dirs.extend(d.strip() for d in mdir.group(1).split(",") if d.strip())
                    continue
                markers.update(t.lower() for t in re.split(r"[,\s]+", grp.strip()) if t)
            head = re.sub(r"\s*\{[^}]*\}", "", head).strip()
            mp = re.match(r"^(.*?)\s*\((.*)\)\s*$", head)
            if mp:
                name = mp.group(1).strip()
                stack = [p.strip() for p in re.split(r"·", mp.group(2)) if p.strip()]
            else:
                name, stack = head, []
            cur = {
                "name": name,
                "stack": stack,
                "topics": [],
                "resume": None,
                "resumes": [],
                "never": [],
                "dirs": dirs,
                "hot": "hot" in markers,
                "archived": "archived" in markers or name.startswith("_"),
            }
            projects.append(cur)
            continue
        if cur is None:
            continue
        ls = line.strip()
        if ls.startswith("> resume"):  # one-line session summary: done/next/blocker + date
            cur["resume"] = ls[len("> resume"):].strip()
            cur["resumes"].append(cur["resume"])
            continue
        if re.match(r"^!\s*never\b", ls, re.I):  # hard rule scoped to this project
            cur["never"].append(_never_text(ls))
            continue
        if not ls.startswith("-"):
            continue
        body = ls[1:].strip()
        if not body or body.startswith("("):  # "(no topics yet)" placeholder
            continue
        slug = re.split(r"→", body)[0].strip()
        slug = slug.split()[0] if slug.split() else slug
        status = date = ver = pointer = drift = None
        mb = status_bracket(body)
        if mb:
            bracket = mb.group(1)
            status = STATUS_CODE.get(_status_of(bracket))
            mdr = DRIFT_RE.search(bracket)  # "· drift YYYY-MM-DD", written only by brain-check --fix
            drift = mdr.group(1) if mdr else None
            md = re.search(r"\d{4}-\d{2}-\d{2}", bracket)
            date = md.group(0) if md else None
            mv = re.search(r"\bv(\d+)\b", bracket)
            ver = "v" + mv.group(1) if mv else None
        mptr = re.search(r"(projects/\S+\.md)", body)
        if mptr:
            pointer = mptr.group(1)
        cur["topics"].append(
            {"slug": slug, "status": status, "date": date, "ver": ver, "pointer": pointer, "drift": drift}
        )
    return projects


def _never_text(line):
    """Extract the rule from a `! never: <rule>` line (drop the marker, keep the rule).

    The colon after `never` is optional, and only that colon is part of the marker: a rule like
    `! never commit .env files (see: security.md)` keeps its own later colon intact.
    """
    return re.sub(r"^!\s*never\b\s*:?", "", line.strip(), flags=re.I).strip()


def parse_people(text):
    """Parse the `# People` section of index.md → [{slug, status, date, pointer}].

    People are agreements with humans (client/partner/vendor), catalogued beside projects. They live
    in the index so the compact (a pure function of index.md) can surface them; detail is in people/.
    """
    people = []
    in_people = False
    for line in text.splitlines():
        s = line.strip()
        if re.match(r"^#\s+People\s*$", s, re.I):
            in_people = True
            continue
        if s.startswith("#"):          # any other heading closes the section
            in_people = False
            continue
        if not in_people or not s.startswith("-"):
            continue
        body = s[1:].strip()
        if not body or body.startswith("("):
            continue
        slug = re.split(r"→", body)[0].strip()
        slug = slug.split()[0] if slug.split() else slug
        status = date = pointer = None
        mb = status_bracket(body, PEOPLE_STATUS)
        if mb:
            for st in PEOPLE_STATUS:
                if st in mb.group(1):
                    status = st
                    break
            md = re.search(r"\d{4}-\d{2}-\d{2}", mb.group(1))
            date = md.group(0) if md else None
        mptr = re.search(r"(people/\S+\.md)", body)
        if mptr:
            pointer = mptr.group(1)
        people.append({"slug": slug, "status": status, "date": date, "pointer": pointer})
    return people


def _brain_never(text):
    """Brain-wide hard rules: `! never:` lines that appear before the first project header."""
    rules = []
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("##"):
            break
        if re.match(r"^!\s*never\b", s, re.I):
            rules.append(_never_text(s))
    return rules


def _resume_date(raw):
    """The date token from a `> resume <date> · …` line, or '' if none."""
    if not raw:
        return ""
    m = re.search(r"\b\d{4}-\d{2}-\d{2}\b", raw)
    return m.group(0) if m else ""


def latest_resume(project):
    """The newest `> resume` line of a parsed project (by its date, the first one on a tie), or None.

    A project carries one resume line and older ones move to _session.md, but a brain that kept
    several under one header must not present the oldest as where the work stopped.
    """
    best = None
    for raw in project.get("resumes") or ([project["resume"]] if project.get("resume") else []):
        if best is None or _resume_date(raw) > _resume_date(best):
            best = raw
    return best


def _recency(project):
    """A project's most recent activity = the latest topic OR resume date (ISO sorts lexically).

    The resume line counts too: a project actively being worked on (fresh `> resume`, topic
    not re-dated yet) must not lose its HOT slot to one with a stale-but-later topic date.
    """
    dates = [t["date"] for t in project["topics"] if t["date"]]
    rd = _resume_date(project["resume"])
    if rd:
        dates.append(rd)
    return max(dates) if dates else ""


def _compact_resume(raw):
    """Condense an index.md `> resume <date> · done: … · next: … · blocker: …` line for compact.

    Forward-looking only: keep next/blocker (what a resume needs); drop done unless it is the only
    field. Returns a `~ …` line or None.
    """
    if not raw:
        return None
    date = ""
    fields = {}
    for seg in (s.strip() for s in raw.split("·")):
        if re.match(r"^\d{4}-\d{2}-\d{2}$", seg):
            date = seg
        elif ":" in seg:
            k, _, v = seg.partition(":")
            if v.strip():
                fields[k.strip().lower()] = v.strip()
    parts = [f"{k}: {fields[k]}" for k in ("next", "blocker") if fields.get(k)]
    if not parts and fields.get("done"):
        parts = [f"done: {fields['done']}"]
    out = "~"
    if date:
        out += " " + date
    if parts:
        out += " " + " · ".join(parts)
    return out if out != "~" else None


def assign_tiers(projects):
    """Annotate each project with 'recency' and 'tier' (HOT | WARM | COLD). Deterministic.

    COLD  = archived ({archived} marker or a name starting with '_') — never in compact.
    HOT   = up to HOT_MAX active projects: {hot}-pinned first, then the most recently active.
    WARM  = the remaining active projects.
    """
    for p in projects:
        p["recency"] = _recency(p)
    active = [p for p in projects if not p["archived"]]
    pinned = [p for p in active if p["hot"]]
    rest = [p for p in active if not p["hot"]]
    # recency desc, name asc as a stable tiebreak — order of index.md must not change the tiers
    rest = sorted(sorted(rest, key=lambda p: p["name"]), key=lambda p: p["recency"], reverse=True)
    hot_ids = {id(p) for p in (pinned + rest)[:HOT_MAX]}
    for p in projects:
        if p["archived"]:
            p["tier"] = "COLD"
        elif id(p) in hot_ids:
            p["tier"] = "HOT"
        else:
            p["tier"] = "WARM"
    return projects


def _brain_updated(projects):
    """Newest activity anywhere in the brain (latest topic or resume date) — the delta-load signal."""
    dates = []
    for p in projects:
        if p["recency"]:
            dates.append(p["recency"])
        rd = _resume_date(p["resume"])
        if rd:
            dates.append(rd)
    return max(dates) if dates else ""


def _tier_topics(topics):
    """Split a project's topics into (shown, collapse_line) once it passes TOPIC_THRESHOLD.

    `⚠ in-progress` topics are always shown in full — never hidden, whatever the count. The
    remaining budget (THRESHOLD - open count, floored at 0) goes to the most-recently-dated
    finished topics (✓v/✓d/✗/⨯; undated ones sort last); the rest collapse into one summary
    line. Below the threshold, every topic is shown and collapse_line is None — unchanged
    behavior for the vast majority of brains. Shown topics keep their original index.md order.
    """
    if len(topics) <= TOPIC_THRESHOLD:
        return topics, None
    open_t = [t for t in topics if t["status"] == "⚠"]
    closed_t = [t for t in topics if t["status"] != "⚠"]
    budget = max(TOPIC_THRESHOLD - len(open_t), 0)
    closed_sorted = sorted(closed_t, key=lambda t: t["date"] or "", reverse=True)
    keep_ids = {id(t) for t in open_t} | {id(t) for t in closed_sorted[:budget]}
    shown = [t for t in topics if id(t) in keep_ids]
    collapsed = [t for t in closed_sorted[budget:]]
    if not collapsed:
        return shown, None
    dated = sorted(t["date"] for t in collapsed if t["date"])
    tail = f", oldest {dated[0]}" if dated else ""
    return shown, f"  +{len(collapsed)} more{tail}"


def utf16_len(text):
    """Length in UTF-16 code units, the unit Claude Code counts (an emoji counts as two)."""
    return len(text.encode("utf-16-le")) // 2


def has_project_index(name):
    """True if a project of this name gets a projects/<name>/_index.compact (a plain folder name)."""
    return bool(_SAFE_NAME.match(name)) and ".." not in name


def _topic_line(project, t):
    parts = [t["slug"]]
    for key in ("status", "date", "ver"):
        if t[key]:
            drifted = key == "status" and t.get("drift") and t[key] in ("✓v", "✓d")
            parts.append(t[key] + ("?" if drifted else ""))
    default = f"projects/{project['name']}/{t['slug']}.md"
    if t["pointer"] and t["pointer"] != default:
        parts.append(t["pointer"])
    return "  " + " ".join(parts)


def _head(p, marker):
    head = marker + " " + p["name"]
    if p["stack"]:
        head += "  " + "·".join(p["stack"])
    return head


# Detail levels, tried in order until the map fits its budget (the expanded project is always full):
#   0  HOT and WARM in full (WARM collapses past PROJECT_THRESHOLD active projects) — the usual map
#   1  WARM collapsed to one line, hard rules still inline
#   2  HOT collapsed too, keeping its resume line
#   3  every project one line; its hard rules become "· !N" and live in its project index
LEVELS = 4


def _render(projects, people, text, gen_date, level, expand):
    active = [p for p in projects if p["tier"] != "COLD"]
    collapse_warm = len(active) > PROJECT_THRESHOLD or level >= 1

    out = list(HEADER_LINES)
    meta = "@src index.md"
    if gen_date:
        meta += f"  @gen {gen_date}"
    updated_dates = [d for d in [_brain_updated(projects)] if d]
    updated_dates += [pe["date"] for pe in people if pe["date"]]
    if updated_dates:
        meta += f"  @updated {max(updated_dates)}"
    out.append(meta)
    out.append("")
    # brain-wide hard rules first — they bind every project, so they lead the compact at every level
    for rule in _brain_never(text):
        out.append(f"! never: {rule}")
    for p in projects:
        expanded = expand is not None and p["name"] == expand
        if p["tier"] == "COLD" and not expanded:
            continue  # archived: read on demand, never weigh on the eager budget
        head = _head(p, "P+" if p["tier"] == "HOT" else "P")
        full = expanded or (p["tier"] == "HOT" and level <= 1) or (p["tier"] == "WARM" and not collapse_warm)
        if not full:
            n = len(p["topics"])
            tail = f"  · {n} topic{'' if n == 1 else 's'}"
            if p["recency"]:
                tail += f", last {p['recency']}"
            hide_rules = level >= 3 and p["never"] and has_project_index(p["name"])
            if hide_rules:  # only when a project index holds them: a hard rule is never just dropped
                tail += f" · !{len(p['never'])}"
            out.append(head + tail)
            if not hide_rules:
                for rule in p["never"]:  # hard rules surface even when the project is collapsed
                    out.append(f"  ! never: {rule}")
            if p["tier"] == "HOT" and level == 2:
                rs = _compact_resume(latest_resume(p))
                if rs:
                    out.append("  " + rs)
            continue
        out.append(head)
        for rule in p["never"]:
            out.append(f"  ! never: {rule}")
        if p["tier"] == "HOT" or expanded:  # "where we left off": HOT projects and the session's own one
            rs = _compact_resume(latest_resume(p))
            if rs:
                out.append("  " + rs)
        if not p["topics"]:
            out.append("  -")
            continue
        shown, collapse_line = _tier_topics(p["topics"])
        for t in shown:
            out.append(_topic_line(p, t))
        if collapse_line:
            out.append(collapse_line)

    # people — agreements with humans, catalogued beside projects (detail in people/<slug>.md)
    if people:
        out.append("@people")
        for person in people:
            parts = [person["slug"]]
            for key in ("status", "date"):
                if person[key]:
                    parts.append(person[key])
            default = f"people/{person['slug']}.md"
            if person["pointer"] and person["pointer"] != default:
                parts.append(person["pointer"])
            out.append("@ " + " ".join(parts))
    return "\n".join(out) + "\n"


def render_compact(text, gen_date=None, budget=COMPACT_BUDGET, expand=None):
    """Render index.md text into the compact representation (deterministic, tier-aware).

    Tries the detail levels in order and returns the first rendering that fits `budget` (UTF-16 code
    units; None = always level 0, the full map). `expand` names a project that is always shown in
    full with its resume line, whatever the level — the active project of a session.
    """
    projects = parse_index(text)
    assign_tiers(projects)
    people = parse_people(text)
    out = ""
    for level in range(LEVELS):
        out = _render(projects, people, text, gen_date, level, expand)
        if budget is None or utf16_len(out) <= budget:
            break
    return out  # may still be over budget (many brain-wide rules): the loader cuts it with a marker


def render_project_index(project):
    """One project's full index: header, hard rules, latest resume, EVERY topic (no collapsing).

    Deterministic (no date in it), so regenerating it changes nothing unless index.md changed.
    """
    name = project["name"]
    out = [
        f"{PROJECT_INDEX_HEAD} · {name} · generated from index.md · DO NOT EDIT",
        "# same format as index.compact, every topic listed; pointer = projects/<name>/<topic>.md"
        " (inline only when it differs) · ~ = latest session resume (history: _session.md)",
        "@src index.md",
        "",
        _head(project, "P"),
    ]
    for rule in project["never"]:
        out.append(f"  ! never: {rule}")
    latest = latest_resume(project)
    if latest:
        out.append("  ~ " + latest)
    if not project["topics"]:
        out.append("  -")
    for t in project["topics"]:
        out.append(_topic_line(project, t))
    return "\n".join(out) + "\n"


def project_indexes(text):
    """{relative path: content} of every project index index.md calls for."""
    out = {}
    for p in parse_index(text):
        if has_project_index(p["name"]):
            out[os.path.join("projects", p["name"], PROJECT_INDEX)] = render_project_index(p)
    return out


def _is_generated(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            return fh.readline().startswith(PROJECT_INDEX_HEAD)
    except OSError:
        return False


def stale_project_indexes(brain, text):
    """(to_write {path: content}, to_remove [path]) that would bring the project indexes in line."""
    wanted = project_indexes(text)
    to_write = {}
    for rel, content in wanted.items():
        path = os.path.join(brain, rel)
        try:
            current = read_text(path)
        except OSError:
            current = None
        if current != content:
            to_write[path] = content
    to_remove = []
    pdir = os.path.join(brain, "projects")
    if os.path.isdir(pdir):
        for name in sorted(os.listdir(pdir)):
            path = os.path.join(pdir, name, PROJECT_INDEX)
            rel = os.path.join("projects", name, PROJECT_INDEX)
            if rel not in wanted and os.path.isfile(path) and _is_generated(path):
                to_remove.append(path)  # a project that left index.md (never a file a person wrote)
    return to_write, to_remove


def write_indexes(brain, gen_date=None):
    """Write index.compact and bring every project index in line with index.md.

    Returns (compact_text, written, removed): project index files only count when they changed.
    """
    text = read_text(os.path.join(brain, "index.md"))
    compact = render_compact(text, gen_date)
    with open(os.path.join(brain, "index.compact"), "w", encoding="utf-8") as fh:
        fh.write(compact)
    to_write, to_remove = stale_project_indexes(brain, text)
    written = 0
    for path, content in to_write.items():
        if _write_inside(brain, path, content):
            written += 1
    removed = 0
    for path in to_remove:
        if not os.path.islink(path) and _in_projects(brain, os.path.dirname(path)):
            os.unlink(path)
            removed += 1
    return compact, written, removed


def _in_projects(brain, folder):
    """True if `folder` really is under <brain>/projects/ (a symlinked project folder, or a symlinked
    projects/ itself, is not)."""
    root = os.path.join(os.path.realpath(brain), "projects")
    return os.path.realpath(folder).startswith(root + os.sep)


def _write_inside(brain, path, content):
    """Write a generated file without following a symlink out of the brain. Returns bool written."""
    folder = os.path.dirname(path)
    if not _in_projects(brain, folder):
        return False  # a project folder that points elsewhere: never write through it
    os.makedirs(folder, exist_ok=True)
    if os.path.islink(folder) or not _in_projects(brain, folder):
        return False
    fd, tmp = tempfile.mkstemp(dir=folder, prefix=".index-", suffix=".tmp")  # O_EXCL: never a link
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(content)
        os.chmod(tmp, 0o644)
        os.replace(tmp, path)  # replaces a symlink at `path` itself, never the file it points to
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise
    return True


def data_lines(compact_text):
    """The meaningful lines of a compact file: comments (#) and the volatile meta line stripped.

    Used to compare two compact renderings for *content* equality while ignoring the
    legend and the volatile @gen timestamp — so the consistency check is deterministic.
    Only the "@src …" meta line is metadata; "@people" / "@ <slug> …" lines are DATA —
    stripping every "@" line made people changes invisible to the drift check (fixed in 2.1.2).
    """
    return [
        ln for ln in compact_text.splitlines()
        if ln and not ln.startswith("#") and not ln.startswith("@src")
    ]


# --- decision reviews (2.8): a decision that says what it expects is checked against what happened ---
# A decision line may carry an expected outcome and a date to check it, and later the outcome:
#   2026-12: service mail > marketing mail — no consent · expect: ≥10% come back · check 2026-12-10
#   … · check 2026-12-10 → 2026-12-10 missed: 3/120 came back
# A line whose check date has passed with no "→ <date> held|missed|mixed" is due. Lines without a
# check date are plain decisions, exactly as before. brain-check and brain-inject both read the logs
# through review_decisions(), so they always agree on what is due (2.8.1).
DECISION_OUTCOMES = ("held", "missed", "mixed")
# a decision starts with its month, optionally as a list item (-, * or +); headers, notes and format
# examples ("> Format: … · check YYYY-MM-DD") are not decisions
DECISION_START_RE = re.compile(r"^(?:[-*+]\s*)?\d{4}-\d{2}\b")
# "· check 2026-12-10", also "· Check …" and "· check: …" — a near miss must not silently turn the
# review off (2.8.1)
DECISION_CHECK_RE = re.compile(r"·\s*check\b\s*:?\s*([^\s→]+?)(?=\s|→|->|$)", re.I)
DECISION_EXPECT_RE = re.compile(r"·\s*expect\b\s*:", re.I)
# "check <date>" written without the "·" — plain text, so the review would never come
DECISION_LOOSE_CHECK_RE = re.compile(r"\bcheck\b\s*:?\s*\d{4}-\d{1,2}-\d{1,2}", re.I)
# the outcome, read only AFTER the check date (an arrow in the decision's own text is not one);
# "->" is accepted for "→"
DECISION_OUTCOME_RE = re.compile(r"(?:→|->)\s*(?:(\d{4}-\d{1,2}-\d{1,2})\b\s*:?\s*)?([A-Za-z]+)?")


def decision_files(brain):
    """[(relative path, project name or None)] of every decision log: projects/<p>/_decisions.md and
    the brain-wide decisions.md. Archived projects (folders starting with _) are left out."""
    out = []
    pdir = os.path.join(brain, "projects")
    if os.path.isdir(pdir):
        for name in sorted(os.listdir(pdir)):
            if name.startswith("_"):
                continue
            if os.path.isfile(os.path.join(pdir, name, "_decisions.md")):
                out.append((os.path.join("projects", name, "_decisions.md"), name))
    if os.path.isfile(os.path.join(brain, "decisions.md")):
        out.append(("decisions.md", None))
    return out


def parse_decision(line):
    """-> None for anything but a decision line (one starting with YYYY-MM), else a dict:
    check         the raw token after "· check" (validated by the caller), or None
    expect        True when the line has "· expect:"
    arrow         True when an outcome arrow follows the check date
    outcome       the word after the arrow (and its date), lowercased, or None
    outcome_date  the raw date after the arrow, or None
    loose_check   True when the line mentions "check <date>" but not as "· check <date>"."""
    ls = line.strip()
    if not DECISION_START_RE.match(ls):
        return None
    d = {"check": None, "expect": bool(DECISION_EXPECT_RE.search(ls)), "arrow": False,
         "outcome": None, "outcome_date": None, "loose_check": False}
    mc = DECISION_CHECK_RE.search(ls)
    if not mc:
        d["loose_check"] = bool(DECISION_LOOSE_CHECK_RE.search(ls))
        return d
    d["check"] = mc.group(1).rstrip(".,;:")
    tail = ls[mc.end():]
    i = min((j for j in (tail.find("→"), tail.find("->")) if j >= 0), default=-1)
    if i >= 0:
        mo = DECISION_OUTCOME_RE.match(tail, i)
        d["arrow"] = True
        d["outcome_date"] = mo.group(1)
        d["outcome"] = mo.group(2).lower() if mo.group(2) else None
    return d


def _valid_date(s):
    """True for a real calendar date written YYYY-MM-DD (2026-13-45 is not one)."""
    from datetime import datetime
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", s or ""):
        return False
    try:
        datetime.strptime(s, "%Y-%m-%d")
        return True
    except ValueError:
        return False


def _decision_lines(text):
    """(line number, stripped line) of every line outside fenced code blocks (``` / ~~~): a format
    example inside a fence is not a decision."""
    fence = None
    for n, line in enumerate(text.splitlines(), 1):
        ls = line.strip()
        if fence:
            if ls.startswith(fence):
                fence = None
            continue
        if ls.startswith("```") or ls.startswith("~~~"):
            fence = ls[:3]
            continue
        yield n, ls


def review_decisions(brain, today=None):
    """Read every decision log once -> (due, problems).
    due       {relative path: [(line number, check date)]}: a valid check date on or before `today`
              (YYYY-MM-DD, default: the local date) and no valid outcome yet — a dated held|missed|mixed.
              An outcome with a typo, or with no date, leaves the decision due.
    problems  [(relative path, line number or None, message)] for lines that would not work as meant.
    Read-only; an unreadable log is a problem, not a crash."""
    if today is None:
        from datetime import date
        today = date.today().isoformat()
    words = "|".join(DECISION_OUTCOMES)
    due, problems = {}, []
    for rel, _project in decision_files(brain):
        try:
            text = read_text(os.path.join(brain, rel))
        except (OSError, UnicodeDecodeError) as exc:
            problems.append((rel, None, "decision review skipped (%s)" % exc))
            continue
        for n, ls in _decision_lines(text):
            d = parse_decision(ls)
            if d is None:
                # "· check <real date>" on a line that doesn't start with YYYY-MM is never reviewed
                mc = DECISION_CHECK_RE.search(ls)
                if mc and not ls.startswith(">") and _valid_date(mc.group(1).rstrip(".,;:")):
                    problems.append((rel, n, "decision line has a check date but does not start with "
                                             "YYYY-MM, so it is not read as a decision"))
                continue
            if d["loose_check"]:
                problems.append((rel, n, "decision mentions a check date but not as \"· check YYYY-MM-DD\" "
                                         "— it will never come up for review"))
            if not d["check"]:
                continue
            if not _valid_date(d["check"]):
                problems.append((rel, n, "decision check '%s' is not a YYYY-MM-DD date" % d["check"]))
                continue
            if not d["expect"]:
                problems.append((rel, n, "decision has a check date but no `expect:` — nothing to measure against"))
            closed = False
            if d["arrow"]:
                od = d["outcome_date"]
                if od is None:
                    problems.append((rel, n, "decision outcome has no date — write \"→ YYYY-MM-DD %s: "
                                             "<result>\"" % words))
                elif not _valid_date(od):
                    problems.append((rel, n, "decision outcome date '%s' is not a real YYYY-MM-DD date" % od))
                else:
                    if od < d["check"]:
                        problems.append((rel, n, "decision outcome dated %s, before its check date %s"
                                                 % (od, d["check"])))
                    if od > today:
                        problems.append((rel, n, "decision outcome dated %s, in the future — an outcome "
                                                 "is measured, never written ahead" % od))
                if d["outcome"] is None:
                    problems.append((rel, n, "decision outcome has no word (use: %s)"
                                             % " | ".join(DECISION_OUTCOMES)))
                elif d["outcome"] not in DECISION_OUTCOMES:
                    problems.append((rel, n, "decision outcome '%s' not recognised (use: %s)"
                                             % (d["outcome"], " | ".join(DECISION_OUTCOMES))))
                closed = (od is not None and _valid_date(od)
                          and d["outcome"] in DECISION_OUTCOMES)
            if not closed and d["check"] <= today:
                due.setdefault(rel, []).append((n, d["check"]))
    return due, problems


def due_decisions(brain, today=None):
    """{relative path: [(line number, check date)]} of decisions due for review — see review_decisions."""
    return review_decisions(brain, today)[0]
