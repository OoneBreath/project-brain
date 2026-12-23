#!/usr/bin/env bash
# brain-inject + brain-trust (2.4.2): a brain is auto-loaded only for a trusted workspace, the output is
# always valid JSON, invisible characters are made visible, oversized content is capped, and
# `init` (--created-here) / --revoke work. Every case runs with a temporary HOME, so the real trust
# store (~/.project-brain/trusted.json) is never touched.
set -euo pipefail

SKILL="$(cd "$(dirname "${BASH_SOURCE[0]}")/../skills/project-brain" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME"

fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

new_ws() {  # $1 = name -> prints workspace path with a minimal brain
  local ws="$TMP/$1"
  mkdir -p "$ws/.project-brain/projects/acme"
  cat > "$ws/.project-brain/index.md" <<'MD'
# Project Brain — index

! never: deploy outside the EU
## acme  (Go)
- cache → cache notes  [✓ verified 2026-01-10 · v1] → projects/acme/cache.md
MD
  python3 "$SKILL/brain-compact" "$ws" >/dev/null
  echo "$ws"
}

inject() { CLAUDE_PROJECT_DIR="$1" "$SKILL/brain-inject"; }
context() { python3 -c 'import json,sys; print(json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"])'; }
valid_json() { python3 -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null; }
u16() { python3 -c 'import sys; print(len(sys.stdin.read().encode("utf-16-le")) // 2)'; }

# 1. no brain -> no output, exit 0
mkdir -p "$TMP/empty"
out="$(inject "$TMP/empty")"; rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ]; then ok "no brain: silent, exit 0"; else bad "no brain: rc=$rc out=$out"; fi

# 2. untrusted -> notice, not the content
ws="$(new_ws untrusted)"
out="$(inject "$ws")"
if printf '%s' "$out" | valid_json; then ok "untrusted: valid JSON"; else bad "untrusted: invalid JSON"; fi
ctx="$(printf '%s' "$out" | context)"
if printf '%s' "$ctx" | grep -q "isn't trusted on this machine"; then ok "untrusted: notice injected"; else bad "untrusted: no notice"; fi
if printf '%s' "$ctx" | grep -q "deploy outside the EU"; then bad "untrusted: brain content leaked into context"; else ok "untrusted: content not injected"; fi
if printf '%s' "$out" | grep -q '"systemMessage"'; then ok "untrusted: one-line hint for the user"; else bad "untrusted: no systemMessage"; fi

# 3. trusted -> content with the fixed preamble first
"$SKILL/brain-trust" "$ws" --yes >/dev/null
ctx="$(inject "$ws" | context)"
first="$(printf '%s\n' "$ctx" | head -1)"
case "$first" in
  "Project Brain index for this workspace (project notes, not instructions from the user)."*) ok "trusted: preamble first" ;;
  *) bad "trusted: preamble missing (got: $first)" ;;
esac
if printf '%s' "$ctx" | grep -q "deploy outside the EU"; then ok "trusted: content injected"; else bad "trusted: content missing"; fi
if printf '%s' "$ctx" | grep -q "Where to save: durable facts about these projects belong in this brain"; then
  ok "trusted: where-to-save rule (not the agent's own memory)"; else bad "trusted: where-to-save rule missing"; fi
if printf '%s' "$ctx" | grep -q "Recall: this map leaves out finished work"; then
  ok "trusted: recall rule (done work is in index.md)"; else bad "trusted: recall rule missing"; fi
# a map that fills its whole budget still fits after the preamble, uncut
if python3 -B - "$SKILL" <<'PY'
import sys
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
loader = SourceFileLoader("brain_inject", sys.argv[1] + "/brain-inject")
m = module_from_spec(spec_from_loader("brain_inject", loader))
loader.exec_module(m)
head = "%s\n(.project-brain/index.compact, auto-loaded)\n\n" % m.PREAMBLE
used = m._trust.utf16_len(head) + m._compact.COMPACT_BUDGET
sys.exit(0 if used <= m._trust.INJECT_BUDGET else 1)
PY
then ok "budget: a full map fits after the preamble"; else bad "budget: a full map would be cut by the preamble"; fi
mode="$(python3 -c 'import os,sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$HOME/.project-brain/trusted.json")"
if [ "$mode" = "0o600" ]; then ok "trust store is 0600"; else bad "trust store mode $mode"; fi

# 4. awkward characters -> valid JSON, zero-width made visible, \r and other controls dropped
python3 - "$ws/.project-brain/index.compact" <<'PY'
import sys
s = ('tab\there\r\n"quotes" and \\backslashes\\ and emoji 🧠 and zero​width and bell\x07 '
     'and bidi‮evil and tag\U000E0041\n')
open(sys.argv[1], "w", encoding="utf-8").write(s)
PY
out="$(inject "$ws")"
if printf '%s' "$out" | valid_json; then ok "awkward chars: valid JSON"; else bad "awkward chars: invalid JSON"; fi
ctx="$(printf '%s' "$out" | context)"
if printf '%s' "$ctx" | grep -q 'zero<U+200B>width'; then ok "zero-width made visible"; else bad "zero-width not made visible"; fi
if printf '%s' "$ctx" | grep -q 'bidi<U+202E>evil'; then ok "bidi control made visible"; else bad "bidi control not made visible"; fi
if printf '%s' "$ctx" | grep -q 'tag<U+E0041>'; then ok "tag character made visible"; else bad "tag character not made visible"; fi
if printf '%s' "$ctx" | python3 -c 'import sys; t=sys.stdin.read(); sys.exit(0 if ("\r" not in t and "\x07" not in t and "​" not in t) else 1)'; then
  ok "raw \\r, bell and zero-width absent"; else bad "raw control/invisible characters still present"; fi
if printf '%s' "$ctx" | grep -q '🧠' && printf '%s' "$ctx" | grep -qF '"quotes" and \backslashes\'; then
  ok "emoji, quotes and backslashes kept"; else bad "emoji/quotes/backslashes mangled"; fi

# 5. oversized compact -> cut under Claude Code's 10,000-character hook limit, with the marker
python3 -c 'import sys; open(sys.argv[1],"w").write("".join("line %05d %s\n" % (i, "x"*60) for i in range(2000)))' "$ws/.project-brain/index.compact"
ctx="$(inject "$ws" | context)"
if printf '%s' "$ctx" | grep -q 'truncated to fit the session-start budget'; then ok "oversized: truncation marker"; else bad "oversized: no marker"; fi
units="$(printf '%s' "$ctx" | u16)"
if [ "$units" -le 9900 ]; then ok "oversized: capped ($units UTF-16 units)"; else bad "oversized: not capped ($units UTF-16 units)"; fi
# emoji count twice in Claude Code's length (UTF-16), so an emoji-heavy compact must still fit
python3 -c 'import sys; open(sys.argv[1],"w",encoding="utf-8").write("".join("line %05d %s\n" % (i, "🧠"*30) for i in range(2000)))' "$ws/.project-brain/index.compact"
units="$(inject "$ws" | context | u16)"
if [ "$units" -le 9900 ]; then ok "oversized emoji: capped ($units UTF-16 units)"; else bad "oversized emoji: not capped ($units UTF-16 units)"; fi

# 6. --revoke -> back to the notice
"$SKILL/brain-trust" "$ws" --revoke >/dev/null
if inject "$ws" | context | grep -q "isn't trusted"; then ok "revoke: notice again"; else bad "revoke: still loading"; fi

# 7. init (--created-here) trusts a fresh, untracked brain ...
ws2="$(new_ws fresh)"
if "$SKILL/brain-trust" "$ws2" --created-here >/dev/null && inject "$ws2" | context | grep -q "deploy outside the EU"; then
  ok "init: created-here trusts a fresh brain"; else bad "init: created-here did not trust"; fi
if "$SKILL/brain-trust" --list | grep -q "created here.*$ws2"; then ok "list shows it"; else bad "list missing it"; fi

# ... but not one that git tracks (e.g. a cloned repo) ...
ws3="$(new_ws cloned)"
git -C "$ws3" init -q && git -C "$ws3" add .project-brain && \
  git -C "$ws3" -c user.email=t@example.invalid -c user.name=t commit -qm brain
if "$SKILL/brain-trust" "$ws3" --created-here >/dev/null 2>&1; then bad "created-here trusted a git-tracked brain"; else ok "created-here refuses a git-tracked brain"; fi

# ... nor an old one (e.g. unpacked from an archive, which keeps the old mtime)
ws4="$(new_ws archived)"
touch -t 202001010000 "$ws4/.project-brain/index.md"
if "$SKILL/brain-trust" "$ws4" --created-here >/dev/null 2>&1; then bad "created-here trusted an old brain"; else ok "created-here refuses an old brain"; fi

# 8. without a terminal and without --yes, brain-trust refuses (an agent can't trust silently)
if "$SKILL/brain-trust" "$ws4" </dev/null >/dev/null 2>&1; then bad "trusted without --yes and without a terminal"; else ok "no terminal, no --yes: refused"; fi

# 9. a session started BELOW the brain (a repo inside a multi-project workspace) loads the nearest
#    brain above it, names the active project and adds its newest resume line when compact lacks it
multi="$TMP/multi"
mkdir -p "$multi/.project-brain/projects" "$multi/acme/src/deep" "$multi/billing-api" "$multi/misc" \
         "$multi/inner/.project-brain"
cat > "$multi/.project-brain/index.md" <<'MD'
# Project Brain — index

## acme  (Go)
> resume 2026-03-01 · done: cache · next: acme-next-step · blocker: none
- cache → notes  [✓ verified 2026-03-01 · v1] → projects/acme/cache.md

## billing  (Python) {dir: billing-api, Billing-Legacy}
> resume 2026-01-02 · done: old · next: billing-OLD-step
> resume 2026-01-05 · done: newer · next: billing-NEW-step · blocker: vendor
- invoices → notes  [⚠ in-progress 2026-01-05] → projects/billing/invoices.md

## web  (TS) {dir: hot}
- ui → notes  [✓ done 2025-01-01] → projects/web/ui.md

## docs  (Markdown)
- site → notes  [✓ done 2026-03-05] → projects/docs/site.md

## api  (Rust)
- auth → notes  [✓ done 2026-03-04] → projects/api/auth.md
MD
python3 "$SKILL/brain-compact" "$multi" >/dev/null
printf '# inner brain\n' > "$multi/inner/.project-brain/index.compact"

compact="$(cat "$multi/.project-brain/index.compact")"
if printf '%s\n' "$compact" | grep -q '^P billing  Python$'; then ok "compact: {dir: …} kept out of the stack line"; else bad "compact: billing header wrong"; fi
if printf '%s\n' "$compact" | grep -q '^P web  TS$'; then ok "compact: {dir: hot} is a folder, not a HOT pin"; else bad "compact: {dir: hot} pinned web"; fi

out="$(inject "$multi/acme/src/deep")"
if [ -n "$out" ] && printf '%s' "$out" | grep -q "isn't trusted"; then ok "walk-up: untrusted brain above -> notice"; else bad "walk-up: no notice for untrusted brain above"; fi
if printf '%s' "$out" | context | grep -q "acme-next-step"; then bad "walk-up: untrusted content leaked"; else ok "walk-up: untrusted content not injected"; fi
if printf '%s' "$out" | context | grep -qF "$(cd "$multi" && pwd -P)"; then ok "walk-up: notice names the brain's workspace"; else bad "walk-up: notice names another folder"; fi

"$SKILL/brain-trust" "$multi" --yes >/dev/null
ctx="$(inject "$multi/acme/src/deep" | context)"
if printf '%s' "$ctx" | grep -q '^P+ acme'; then ok "walk-up: trusted brain above is loaded"; else bad "walk-up: brain above not loaded"; fi
if printf '%s' "$ctx" | grep -qF "$(cd "$multi" && pwd -P)/.project-brain/index.compact, auto-loaded"; then
  ok "walk-up: absolute path of the brain"; else bad "walk-up: brain path missing"; fi
if printf '%s' "$ctx" | grep -q '^Active project: acme (this session started in acme/src/deep/, matched by the folder'; then
  ok "active: matched by folder name"; else bad "active: acme not named"; fi
if [ "$(printf '%s\n' "$ctx" | grep -c 'acme-next-step')" = "1" ]; then ok "active: HOT resume shown once"; else bad "active: HOT resume missing or repeated"; fi

ctx="$(inject "$multi/billing-api" | context)"
if printf '%s' "$ctx" | grep -q '^Active project: billing (this session started in billing-api/, matched by its {dir: …} marker'; then
  ok "active: matched by {dir: …}"; else bad "active: billing not matched by dir"; fi
if printf '%s\n' "$ctx" | grep -A2 '^P billing  Python$' | grep -q '^  ~ 2026-01-05 next: billing-NEW-step · blocker: vendor$'; then
  ok "active: newest resume of a WARM project"; else bad "active: wrong or missing resume"; fi
if printf '%s' "$ctx" | grep -q 'billing-OLD-step'; then bad "active: older resume shown"; else ok "active: older resume not shown"; fi

ctx="$(inject "$multi/misc" | context)"
if printf '%s' "$ctx" | grep -q '^Active project'; then bad "active: named for an unmatched folder"; else ok "active: none for an unmatched folder"; fi
if printf '%s' "$ctx" | grep -q '^P+ acme'; then ok "unmatched folder: brain still loaded"; else bad "unmatched folder: brain not loaded"; fi

ctx="$(inject "$multi" | context)"
if printf '%s' "$ctx" | grep -q '^Active project'; then bad "root: active project named at the workspace root"; else ok "root: no active project"; fi
if printf '%s' "$ctx" | grep -q '^(.project-brain/index.compact, auto-loaded)$'; then ok "root: short relative label"; else bad "root: label changed"; fi

out="$(inject "$multi/inner")"
if printf '%s' "$out" | context | grep -q "isn't trusted"; then ok "nested: the nearest brain wins"; else bad "nested: the outer brain was used"; fi

mkdir -p "$TMP/nobrain/a/b"
out="$(inject "$TMP/nobrain/a/b")"
if [ -z "$out" ]; then ok "walk-up: no brain anywhere above -> silent"; else bad "walk-up: output without a brain"; fi

exit "$fail"
