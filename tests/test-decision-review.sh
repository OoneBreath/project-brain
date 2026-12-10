#!/usr/bin/env bash
# Decision reviews (2.8): a decision line with "· expect: … · check YYYY-MM-DD" is due once the date has
# passed with no "→ <date> held|missed|mixed: …"; brain-check warns (and groups it under --report),
# flags malformed lines, keeps plain decisions untouched, and brain-inject names the due logs at
# session start — counts and paths only, never the decision text. Temporary HOME, real trust store untouched.
set -euo pipefail

SKILL="$(cd "$(dirname "${BASH_SOURCE[0]}")/../skills/project-brain" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME"

fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

ws="$TMP/ws"
mkdir -p "$ws/.project-brain/projects/acme"
cat > "$ws/.project-brain/index.md" <<'MD'
# Project Brain — index

## acme  (Go)
- cache → cache notes  [✓ verified 2026-01-10 · v1] → projects/acme/cache.md
MD
cat > "$ws/.project-brain/projects/acme/cache.md" <<'MD'
---
project: acme
topic: cache
status: verified
version: 1
---
# Cache
Redis in front of the API, 5 min TTL, invalidated on write. Enough text here to not be a thin topic,
so the only warnings this test cares about are the decision ones below and nothing else.
MD
past="2020-01-15"; future="2099-01-15"
cat > "$ws/.project-brain/projects/acme/_decisions.md" <<MD
# Decisions — acme
2026-01: plain decision > other — no check, must stay silent
2026-01: newsletter to old users > ads — SECRETWORD · expect: 10% come back · check $past
2026-01: redis > memcached — speed · expect: p95 < 50 ms · check $future
2026-01: caddy > nginx — simpler · expect: zero TLS tickets · check $past → $past held: none in 3 months
2026-01: weird > x — y · expect: z · check 2020-13-45
2026-01: odd > x — y · expect: z · check $past → $past maybe: unclear
2026-01: lazy > x — y · check $future
> Format: YYYY-MM: <chosen> > <rejected> · expect: <result> · check YYYY-MM-DD → YYYY-MM-DD held|missed|mixed
MD
cat > "$ws/.project-brain/decisions.md" <<MD
2026-01: EU hosting > US — contract · expect: passes the audit · check $past
MD
python3 "$SKILL/brain-compact" "$ws" >/dev/null

out="$(python3 "$SKILL/brain-check" "$ws" 2>&1 || true)"
due_n="$(printf '%s\n' "$out" | grep -c 'decision-due' || true)"
if [ "$due_n" -eq 2 ]; then ok "two decisions due (project + brain-wide)"; else bad "expected 2 due, got $due_n"; printf '%s\n' "$out"; fi
if printf '%s' "$out" | grep -q '_decisions.md:3: decision-due'; then ok "due line points at file:line"; else bad "due without file:line"; fi
if printf '%s' "$out" | grep -q 'decisions.md:1: decision-due'; then ok "brain-wide log checked"; else bad "brain-wide log not checked"; fi
if printf '%s' "$out" | grep -q "_decisions.md:2:"; then bad "plain decision flagged"; else ok "plain decision untouched"; fi
if printf '%s' "$out" | grep -q "_decisions.md:4:"; then bad "future check flagged"; else ok "future check not due"; fi
if printf '%s' "$out" | grep -q "_decisions.md:5:"; then bad "decision with outcome flagged"; else ok "outcome closes the review"; fi
if printf '%s' "$out" | grep -q "_decisions.md:6: decision check '2020-13-45' is not a YYYY-MM-DD date"; then ok "bad check date flagged"; else bad "bad check date not flagged"; fi
if printf '%s' "$out" | grep -q "_decisions.md:7: decision outcome 'maybe' not recognised"; then ok "unknown outcome word flagged"; else bad "unknown outcome not flagged"; fi
if printf '%s' "$out" | grep -q "_decisions.md:8: decision has a check date but no \`expect:\`"; then ok "check without expect flagged"; else bad "check without expect not flagged"; fi
if printf '%s' "$out" | grep -q "_decisions.md:9:"; then bad "format note read as a decision"; else ok "format note / header lines ignored"; fi
if printf '%s' "$out" | grep -q "Brain OK"; then ok "warnings only, brain still OK"; else bad "decision checks turned into errors"; fi

rep="$(python3 "$SKILL/brain-check" "$ws" --report 2>&1 || true)"
if printf '%s' "$rep" | grep -q "Decisions due for review"; then ok "--report has a decisions section"; else bad "--report section missing"; fi

# session start: a reminder with counts and paths, never the decision text
"$SKILL/brain-trust" "$ws" --yes >/dev/null
ctx="$(CLAUDE_PROJECT_DIR="$ws" "$SKILL/brain-inject" | python3 -c 'import json,sys; print(json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"])')"
if printf '%s' "$ctx" | grep -q "Decisions due for review: 2"; then ok "inject: reminder with the count"; else bad "inject: no reminder"; printf '%s\n' "$ctx" | head -5; fi
if printf '%s' "$ctx" | grep -q "projects/acme/_decisions.md (1)"; then ok "inject: names the log"; else bad "inject: log not named"; fi
if printf '%s' "$ctx" | grep -q "SECRETWORD"; then bad "inject: decision text leaked"; else ok "inject: decision text not injected"; fi
first="$(printf '%s\n' "$ctx" | head -1)"
case "$first" in "Project Brain index for this workspace"*) ok "inject: preamble still first" ;; *) bad "inject: preamble moved" ;; esac

# nothing due -> no reminder
sed -i "s/· check $past\$/· check $past → $past missed: 2%/" "$ws/.project-brain/projects/acme/_decisions.md" "$ws/.project-brain/decisions.md"
ctx="$(CLAUDE_PROJECT_DIR="$ws" "$SKILL/brain-inject" | python3 -c 'import json,sys; print(json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"])')"
if printf '%s' "$ctx" | grep -q "Decisions due"; then bad "reminder after outcomes were written"; else ok "no reminder once every review has an outcome"; fi
out="$(python3 "$SKILL/brain-check" "$ws" 2>&1 || true)"
if printf '%s' "$out" | grep -q 'decision-due'; then bad "still due after outcomes"; else ok "brain-check clears once reviewed"; fi

exit $fail
