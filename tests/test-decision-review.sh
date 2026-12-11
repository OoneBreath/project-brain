#!/usr/bin/env bash
# Decision reviews (2.8): a decision line with "· expect: … · check YYYY-MM-DD" is due once the date has
# passed with no "→ <date> held|missed|mixed: …"; brain-check warns (and groups it under --report),
# flags malformed lines, keeps plain decisions untouched, and brain-inject names the due logs at
# session start — counts and paths only, never the decision text. 2.8.1: near-miss formats (· Check, · check:,
# * / + list items) still come up for review; only a dated held|missed|mixed closes one, read after the check
# date; fenced examples are skipped; brain-check and brain-inject agree on the count. Temporary HOME.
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
2026-01: capital > x — y · expect: z · Check $past
2026-01: colon > x — y · expect: z · check: $past
* 2026-01: star > x — y · expect: z · check $past
2026-01: nodate > x — y · expect: z · check $past → missed: 3/120
2026-01: typo > x — y · expect: z · check $past → $past hled: fine
2026-01: cutover → 2026-12-20 planned > x — y · expect: z · check $past
2026-01: arrow in a plain decision → 2026-12-20 planned > x — no check, must stay silent
2026-01: badoutdate > x — y · expect: z · check $past → 2020-13-45 held: fine
2026-01: early > x — y · expect: z · check 2020-06-01 → 2020-01-01 held: fine
2026-01: ahead > x — y · expect: z · check $past → 2099-01-01 held: fine
2026-01: loose > x — y — expect: z — check $past
2026-01: ascii > x — y · expect: z · check $past -> $past held: fine
2026-01: Upper > x — y · EXPECT: z · CHECK $past → $past Held: fine
\`\`\`
2026-01: fenced example > x — y · expect: z · check $past
\`\`\`
Dec 2026: undated > x — y · expect: z · check $past
> e.g. 2026-01: quoted > x — y · expect: z · check $past
MD
cat > "$ws/.project-brain/decisions.md" <<MD
2026-01: EU hosting > US — contract · expect: passes the audit · check $past
MD
python3 "$SKILL/brain-compact" "$ws" >/dev/null

out="$(python3 "$SKILL/brain-check" "$ws" 2>&1 || true)"
due_n="$(printf '%s\n' "$out" | grep -c 'decision-due' || true)"
if [ "$due_n" -eq 10 ]; then ok "ten decisions due (project + brain-wide)"; else bad "expected 10 due, got $due_n"; printf '%s\n' "$out"; fi
if printf '%s' "$out" | grep -q '_decisions.md:3: decision-due'; then ok "due line points at file:line"; else bad "due without file:line"; fi
if printf '%s' "$out" | grep -q 'decisions.md:1: decision-due'; then ok "brain-wide log checked"; else bad "brain-wide log not checked"; fi
if printf '%s' "$out" | grep -q "_decisions.md:2:"; then bad "plain decision flagged"; else ok "plain decision untouched"; fi
if printf '%s' "$out" | grep -q "_decisions.md:4:"; then bad "future check flagged"; else ok "future check not due"; fi
if printf '%s' "$out" | grep -q "_decisions.md:5:"; then bad "decision with outcome flagged"; else ok "outcome closes the review"; fi
if printf '%s' "$out" | grep -q "_decisions.md:6: decision check '2020-13-45' is not a YYYY-MM-DD date"; then ok "bad check date flagged"; else bad "bad check date not flagged"; fi
if printf '%s' "$out" | grep -q "_decisions.md:7: decision outcome 'maybe' not recognised"; then ok "unknown outcome word flagged"; else bad "unknown outcome not flagged"; fi
if printf '%s' "$out" | grep -q "_decisions.md:8: decision has a check date but no \`expect:\`"; then ok "check without expect flagged"; else bad "check without expect not flagged"; fi
if printf '%s' "$out" | grep -q "_decisions.md:9:"; then bad "format note read as a decision"; else ok "format note / header lines ignored"; fi
# 2.8.1 — near misses still come up for review, and only a dated held|missed|mixed closes one
has() { printf '%s' "$out" | grep -qF -- "$1"; }
due_at() { has "_decisions.md:$1: decision-due"; }
if due_at 7; then ok "unknown outcome word leaves the decision due"; else bad "'maybe' closed the review"; fi
if due_at 10; then ok "'· Check' (capital) is read"; else bad "'· Check' silently ignored"; fi
if due_at 11; then ok "'· check:' (colon) is read"; else bad "'· check:' silently ignored"; fi
if due_at 12; then ok "'* YYYY-MM' list item is a decision"; else bad "'*' list item silently ignored"; fi
if due_at 13 && has "_decisions.md:13: decision outcome has no date"; then ok "outcome without a date: due + flagged"; else bad "outcome without a date"; fi
if due_at 14 && has "_decisions.md:14: decision outcome 'hled' not recognised"; then ok "outcome typo: due + flagged"; else bad "outcome typo"; fi
if due_at 15 && ! has "'planned'"; then ok "arrow in the decision text is not an outcome"; else bad "arrow before the check read as an outcome"; fi
if has "_decisions.md:16:"; then bad "plain decision with an arrow flagged"; else ok "plain decision with an arrow untouched"; fi
if due_at 17 && has "_decisions.md:17: decision outcome date '2020-13-45' is not a real YYYY-MM-DD date"; then ok "impossible outcome date: due + flagged"; else bad "impossible outcome date"; fi
if ! due_at 18 && has "_decisions.md:18: decision outcome dated 2020-01-01, before its check date 2020-06-01"; then ok "outcome before its check: closed + flagged"; else bad "outcome before its check"; fi
if ! due_at 19 && has "_decisions.md:19: decision outcome dated 2099-01-01, in the future"; then ok "outcome dated in the future: flagged"; else bad "future outcome"; fi
if ! due_at 20 && has "_decisions.md:20: decision mentions a check date but not as"; then ok "check date without '·' flagged"; else bad "loose check date not flagged"; fi
if has "_decisions.md:21:"; then bad "'->' outcome not accepted"; else ok "'->' accepted for '→'"; fi
if has "_decisions.md:22:"; then bad "upper-case EXPECT/CHECK/Held not accepted"; else ok "case-insensitive expect / check / outcome"; fi
if has "_decisions.md:24:"; then bad "fenced example read as a decision"; else ok "fenced code block skipped"; fi
if has "_decisions.md:26: decision line has a check date but does not start with YYYY-MM"; then ok "check date on an undated line flagged"; else bad "undated line with a check date silent"; fi
if has "_decisions.md:27:"; then bad "quoted example flagged"; else ok "quoted example ignored"; fi
if printf '%s' "$out" | grep -q "Brain OK"; then ok "warnings only, brain still OK"; else bad "decision checks turned into errors"; fi

rep="$(python3 "$SKILL/brain-check" "$ws" --report 2>&1 || true)"
if printf '%s' "$rep" | grep -q "Decisions due for review"; then ok "--report has a decisions section"; else bad "--report section missing"; fi

# session start: a reminder with counts and paths, never the decision text
"$SKILL/brain-trust" "$ws" --yes >/dev/null
ctx="$(CLAUDE_PROJECT_DIR="$ws" "$SKILL/brain-inject" | python3 -c 'import json,sys; print(json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"])')"
if printf '%s' "$ctx" | grep -q "Decisions due for review: 10 "; then ok "inject: same count as brain-check"; else bad "inject: count differs from brain-check"; printf '%s\n' "$ctx" | grep "Decisions due" || true; fi
if printf '%s' "$ctx" | grep -q "projects/acme/_decisions.md (9)"; then ok "inject: names the log"; else bad "inject: log not named"; fi
if printf '%s' "$ctx" | grep -q "SECRETWORD"; then bad "inject: decision text leaked"; else ok "inject: decision text not injected"; fi
first="$(printf '%s\n' "$ctx" | head -1)"
case "$first" in "Project Brain index for this workspace"*) ok "inject: preamble still first" ;; *) bad "inject: preamble moved" ;; esac

# nothing due -> no reminder
cat > "$ws/.project-brain/projects/acme/_decisions.md" <<MD
2026-01: plain decision > other — no check
2026-01: a > x — y · expect: z · Check $past → $past held: fine
2026-01: b > x — y · expect: z · check: $past -> $past Missed: 2%
* 2026-01: c > x — y · expect: z · check $past → $past mixed: half
2026-01: d > x — y · expect: z · check $future
MD
cat > "$ws/.project-brain/decisions.md" <<MD
2026-01: EU hosting > US — contract · expect: passes the audit · check $past → $past held: passed
MD
ctx="$(CLAUDE_PROJECT_DIR="$ws" "$SKILL/brain-inject" | python3 -c 'import json,sys; print(json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"])')"
if printf '%s' "$ctx" | grep -q "Decisions due"; then bad "reminder after outcomes were written"; else ok "no reminder once every review has an outcome"; fi
out="$(python3 "$SKILL/brain-check" "$ws" 2>&1 || true)"
if printf '%s' "$out" | grep -q 'decision-due'; then bad "still due after outcomes"; else ok "brain-check clears once reviewed"; fi

exit $fail
