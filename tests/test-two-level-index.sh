#!/usr/bin/env bash
# Index in index (2.7): index.compact stays under its size budget by collapsing projects instead of
# being cut, every project gets a generated projects/<name>/_index.compact with ALL its topics, rules
# and latest resume, a hard rule is only hidden from the map when a project index holds it, stale
# project indexes are flagged and regenerated, and a session in a project folder sees that project in
# full. Runs with a temporary HOME so the real trust store is never touched.
set -euo pipefail

SKILL="$(cd "$(dirname "${BASH_SOURCE[0]}")/../skills/project-brain" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME"

fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
u16() { python3 -c 'import sys; print(len(sys.stdin.read().encode("utf-16-le")) // 2)'; }
context() { python3 -c 'import json,sys; print(json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"])'; }

# 1. a small brain: the map is the usual full one, and each project gets its project index
small="$TMP/small"
mkdir -p "$small/.project-brain/projects/acme"
python3 - "$small/.project-brain/index.md" <<'PY'
import sys
lines = ["# Project Brain — index", "", "! never: deploy outside the EU", "",
         "## acme  (Go)", "! never: store PII in Redis",
         "> resume 2026-03-01 · done: cache · next: acme-next · blocker: none"]
lines += ["- t%02d → topic  [✓ done 2026-02-%02d · v1] → projects/acme/t%02d.md" % (i, i, i) for i in range(1, 21)]
lines += ["", "## web  (TS)", "- ui → notes  [⚠ in-progress 2026-03-02] → projects/web/ui.md", ""]
open(sys.argv[1], "w", encoding="utf-8").write("\n".join(lines))
PY
python3 "$SKILL/brain-compact" "$small" >/dev/null
compact="$(cat "$small/.project-brain/index.compact")"
if printf '%s\n' "$compact" | grep -q '^  +5 more, oldest 2026-02-01$'; then ok "small: usual map (topics collapse past 15)"; else bad "small: map changed"; fi
pi="$small/.project-brain/projects/acme/_index.compact"
if [ -f "$pi" ] && [ -f "$small/.project-brain/projects/web/_index.compact" ]; then ok "small: a project index per project"; else bad "small: project index missing"; fi
if [ "$(grep -c '^  t[0-9][0-9] ✓d' "$pi")" = "20" ]; then ok "project index lists every topic"; else bad "project index does not list all 20 topics"; fi
if grep -q '^  ! never: store PII in Redis$' "$pi" && grep -q '^  ~ 2026-03-01 · done: cache · next: acme-next · blocker: none$' "$pi"; then
  ok "project index carries the rules and the latest resume"; else bad "project index lacks rules/resume"; fi
if grep -q '@gen' "$pi"; then bad "project index has a date (would churn)"; else ok "project index has no date"; fi
before="$(python3 -c 'import os,sys; print(os.stat(sys.argv[1]).st_mtime_ns)' "$pi")"
sleep 1; python3 "$SKILL/brain-compact" "$small" >/dev/null
after="$(python3 -c 'import os,sys; print(os.stat(sys.argv[1]).st_mtime_ns)' "$pi")"
if [ "$before" = "$after" ]; then ok "unchanged project index is not rewritten"; else bad "unchanged project index rewritten"; fi

# 2. a big brain: the map fits its budget by collapsing, never by losing a hard rule
big="$TMP/big"
mkdir -p "$big/.project-brain/projects"
python3 - "$big/.project-brain/index.md" <<'PY'
import sys
out = ["# Project Brain — index", "", "! never: deploy outside the EU", ""]
for p in range(60):
    out.append("## proj%02d  (Python · FastAPI · PostgreSQL)" % p)
    out.append("! never: touch the proj%02d production database without a fresh backup first" % p)
    out.append("> resume 2026-0%d-%02d · done: work · next: proj%02d-next · blocker: none" % (1 + p % 9, 1 + p % 28, p))
    for t in range(25):
        out.append("- topic%02d → some fairly long description of what was done here  [✓ verified 2026-0%d-%02d · v%d] → projects/proj%02d/topic%02d.md"
                   % (t, 1 + p % 9, 1 + t, 1 + t % 4, p, t))
    out.append("")
out += ["## odd name  (Go)", "! never: rename the odd-name bucket", "- x → y  [✓ done 2026-01-01] → projects/odd/x.md", ""]
out += ["## ../escape  (Go)", "! never: escape-rule-stays-inline", ""]
open(sys.argv[1], "w", encoding="utf-8").write("\n".join(out))
PY
python3 "$SKILL/brain-compact" "$big" >/dev/null
bc="$(cat "$big/.project-brain/index.compact")"
units="$(printf '%s' "$bc" | u16)"
if [ "$units" -le 9300 ]; then ok "big: map within budget ($units units)"; else bad "big: map over budget ($units units)"; fi
if printf '%s\n' "$bc" | grep -q '^! never: deploy outside the EU$'; then ok "big: brain-wide rule kept"; else bad "big: brain-wide rule lost"; fi
if printf '%s\n' "$bc" | grep -q '^P proj05  Python·FastAPI·PostgreSQL  · 25 topics, last 2026-06-25 · !1$'; then
  ok "big: collapsed line with !N"; else bad "big: no collapsed !N line for proj05"; fi
if grep -q '^  ! never: touch the proj05 production database' "$big/.project-brain/projects/proj05/_index.compact"; then
  ok "big: hidden rule is in the project index"; else bad "big: hidden rule not in the project index"; fi
if printf '%s\n' "$bc" | grep -q 'escape-rule-stays-inline' && printf '%s\n' "$bc" | grep -q 'rename the odd-name bucket'; then
  ok "big: a project without a project index keeps its rules inline"; else bad "big: rule of an unindexable project hidden"; fi
if [ ! -e "$big/escape/_index.compact" ] && [ ! -e "$big/.project-brain/escape" ] && [ ! -d "$big/.project-brain/projects/odd name" ]; then
  ok "big: unsafe project names write nothing"; else bad "big: file written for an unsafe name"; fi
# 14 large projects: few enough that nothing collapses by count, too big for the budget
mid="$TMP/mid"
mkdir -p "$mid/.project-brain/projects"
python3 - "$mid/.project-brain/index.md" <<'PY'
import sys
out = ["# Project Brain — index", ""]
for p in range(14):
    out += ["## mid%02d  (Python)" % p]
    out += ["- a-rather-long-topic-slug-%02d → d  [✓ verified 2026-01-%02d · v1] → projects/mid%02d/a-rather-long-topic-slug-%02d.md"
            % (t, 1 + t, p, t) for t in range(20)]
    out.append("")
open(sys.argv[1], "w", encoding="utf-8").write("\n".join(out))
PY
python3 "$SKILL/brain-compact" "$mid" >/dev/null
if grep -q '^P mid0[0-9]  Python  · 20 topics' "$mid/.project-brain/index.compact"; then ok "mid: over budget -> collapsed by size, not count"; else bad "mid: map not collapsed"; fi
full="$(python3 "$SKILL/brain-export" "$mid" --stdout --max-tokens 100000 2>/dev/null | grep -c '^  a-rather-long-topic-slug-' || true)"
if [ "$full" -ge 210 ]; then ok "export keeps the full map ($full topic lines)"; else bad "export map collapsed ($full topic lines)"; fi

# 3. a session in a project folder of the big brain sees that project in full, within the hook limit
mkdir -p "$big/proj42/src"
"$SKILL/brain-trust" "$big" --yes >/dev/null
out="$(CLAUDE_PROJECT_DIR="$big/proj42/src" "$SKILL/brain-inject")"
ctx="$(printf '%s' "$out" | context)"
units="$(printf '%s' "$ctx" | u16)"
if [ "$units" -le 9900 ]; then ok "inject: within the hook limit ($units units)"; else bad "inject: over the hook limit ($units units)"; fi
if printf '%s\n' "$ctx" | grep -A3 '^P proj42  Python·FastAPI·PostgreSQL$' | grep -q '^  ~ .*proj42-next'; then
  ok "inject: active project in full with its resume"; else bad "inject: active project not expanded"; fi
if printf '%s\n' "$ctx" | grep -q '^  ! never: touch the proj42 production database'; then ok "inject: active project's rules shown"; else bad "inject: active project's rules hidden"; fi
if printf '%s\n' "$ctx" | grep -q 'every topic: projects/proj42/_index.compact'; then ok "inject: points at the project index"; else bad "inject: no pointer to the project index"; fi

# 4. stale project indexes are flagged, regenerated, and removed when their project leaves index.md
printf '# hand-written notes\n' > "$big/.project-brain/projects/proj01/_index.compact"
python3 - "$big/.project-brain/index.md" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p, encoding="utf-8").read()
s = re.sub(r"## proj59 .*?(?=\n## |\Z)", "", s, flags=re.S)
open(p, "w", encoding="utf-8").write(s)
PY
chk="$(python3 "$SKILL/brain-check" "$big" 2>&1 || true)"
if grep -q 'project index .* out of date for: .*proj01.*proj59' <<<"$chk"; then ok "check: stale project indexes flagged"; else bad "check: stale project indexes not flagged"; fi
python3 "$SKILL/brain-check" "$big" --fix >/dev/null 2>&1 || true
if grep -q '^# Project Brain — project index · proj01' "$big/.project-brain/projects/proj01/_index.compact"; then ok "fix: project index regenerated"; else bad "fix: project index not regenerated"; fi
if [ ! -e "$big/.project-brain/projects/proj59/_index.compact" ]; then ok "fix: index of a removed project deleted"; else bad "fix: stale project index kept"; fi
mkdir -p "$big/.project-brain/projects/mine"; printf 'my own notes\n' > "$big/.project-brain/projects/mine/_index.compact"
python3 "$SKILL/brain-compact" "$big" >/dev/null
if [ -f "$big/.project-brain/projects/mine/_index.compact" ]; then ok "a file a person wrote is never removed"; else bad "removed a hand-written file"; fi

# 5. a project folder that is a symlink out of the brain is never written through
outside="$TMP/outside"; mkdir -p "$outside"
rm -rf "$big/.project-brain/projects/proj00"; ln -s "$outside" "$big/.project-brain/projects/proj00"
python3 "$SKILL/brain-compact" "$big" >/dev/null
if [ ! -e "$outside/_index.compact" ]; then ok "symlinked project folder: nothing written outside"; else bad "wrote through a symlinked project folder"; fi
rm "$big/.project-brain/projects/proj00"; mkdir -p "$big/.project-brain/projects/proj00"
printf 'precious\n' > "$outside/target"; ln -s "$outside/target" "$big/.project-brain/projects/proj00/_index.compact"
python3 "$SKILL/brain-compact" "$big" >/dev/null
if [ "$(cat "$outside/target")" = "precious" ]; then ok "symlinked project index: target untouched"; else bad "overwrote a symlink target"; fi

exit "$fail"
