#!/usr/bin/env bash
# brain-autocompact and brain-nudge for a session started in a repo BELOW the brain (2.7.1):
# autocompact goes by the edited file's path (so it always worked there), nudge now finds the nearest
# brain above the session's folder, like brain-inject. Nudge state goes to a temporary TMPDIR.
set -euo pipefail

SKILL="$(cd "$(dirname "${BASH_SOURCE[0]}")/../skills/project-brain" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export TMPDIR="$TMP/tmpdir"; mkdir -p "$TMPDIR"

fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

ws="$TMP/ws"
mkdir -p "$ws/.project-brain/projects/acme" "$ws/acme/src"
cat > "$ws/.project-brain/index.md" <<'MD'
# Project Brain — index

## acme  (Go)
- cache → notes  [✓ done 2026-01-10 · v1] → projects/acme/cache.md
MD

# autocompact: an edit of the brain's index.md from a session in acme/src regenerates both indexes
payload="$(printf '{"tool_input":{"file_path":"%s"}}' "$ws/.project-brain/index.md")"
(cd "$ws/acme/src" && printf '%s' "$payload" | CLAUDE_PROJECT_DIR="$ws/acme/src" python3 "$SKILL/brain-autocompact")
if [ -f "$ws/.project-brain/index.compact" ] && [ -f "$ws/.project-brain/projects/acme/_index.compact" ]; then
  ok "autocompact from a folder below: index.compact + project index written"; else bad "autocompact from below wrote nothing"; fi
rm -f "$ws/.project-brain/index.compact"
printf '{"tool_input":{"file_path":"%s"}}' "$ws/acme/src/index.md" | python3 "$SKILL/brain-autocompact"
if [ ! -f "$ws/.project-brain/index.compact" ]; then ok "autocompact ignores an index.md outside .project-brain"; else bad "autocompact fired for another index.md"; fi

# nudge: work in a git repo below the brain, newer than index.md -> one nudge, then quiet
git -C "$ws/acme" init -q
sleep 1
echo 'package main' > "$ws/acme/src/main.go"
out="$(CLAUDE_PROJECT_DIR="$ws/acme" bash "$SKILL/brain-nudge")"
if printf '%s' "$out" | grep -q "hasn’t been updated yet"; then ok "nudge from a repo below the brain"; else bad "no nudge from below (got: $out)"; fi
out="$(CLAUDE_PROJECT_DIR="$ws/acme" bash "$SKILL/brain-nudge")"
if [ -z "$out" ]; then ok "nudge throttled the second time"; else bad "nudge repeated"; fi
sleep 1
printf -- '- auth → notes  [⚠ in-progress 2026-01-11] → projects/acme/auth.md\n' >> "$ws/.project-brain/index.md"
out="$(CLAUDE_PROJECT_DIR="$ws/acme" bash "$SKILL/brain-nudge")"
if [ -z "$out" ]; then ok "no nudge after the brain was saved"; else bad "nudge after a save"; fi

# nudge: no brain anywhere above -> silent
mkdir -p "$TMP/elsewhere/repo"; git -C "$TMP/elsewhere/repo" init -q; echo x > "$TMP/elsewhere/repo/f"
out="$(CLAUDE_PROJECT_DIR="$TMP/elsewhere/repo" bash "$SKILL/brain-nudge")"
if [ -z "$out" ]; then ok "nudge silent with no brain above"; else bad "nudge without a brain"; fi

exit "$fail"
