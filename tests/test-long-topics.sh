#!/usr/bin/env bash
# Over-long topics (2.8.2): up to LONG_FOLD (5) are listed one per line; past that they fold into one
# warning naming the three longest, and --report lists every one under it. Temporary HOME.
set -euo pipefail

SKILL="$(cd "$(dirname "${BASH_SOURCE[0]}")/../skills/project-brain" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME"

fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

ws="$TMP/ws"; B="$ws/.project-brain"
make_brain() {  # $1 = how many long topics; topic i gets 40+i body lines
  rm -rf "$B"; mkdir -p "$B/projects/acme"
  printf '# Project Brain — index\n\n## acme  (Go)\n' > "$B/index.md"
  for i in $(seq 1 "$1"); do
    printf -- '- t%s → topic %s  [✓ verified 2026-01-10 · v1] → projects/acme/t%s.md\n' "$i" "$i" "$i" >> "$B/index.md"
    { printf -- '---\nproject: acme\ntopic: t%s\nstatus: verified\nversion: 1\n---\n' "$i"
      for l in $(seq 1 $((40 + i))); do echo "line $l of a topic that is longer than it should be"; done; } > "$B/projects/acme/t$i.md"
  done
  python3 "$SKILL/brain-compact" "$ws" >/dev/null
}

make_brain 3
out="$(python3 "$SKILL/brain-check" "$ws" 2>&1 || true)"
if [ "$(printf '%s\n' "$out" | grep -c 'body lines (>40) — too long')" -eq 3 ]; then ok "a few long topics: one line each"; else bad "few: $out"; fi
if printf '%s' "$out" | grep -q "topics over 40 body lines"; then bad "a few long topics were folded"; else ok "a few long topics: no fold"; fi

make_brain 8
out="$(python3 "$SKILL/brain-check" "$ws" 2>&1 || true)"
if [ "$(printf '%s\n' "$out" | grep -c 'body lines')" -eq 1 ]; then ok "many long topics: one line"; else bad "many: $(printf '%s\n' "$out" | grep -c 'body lines') lines"; fi
if printf '%s' "$out" | grep -q "8 topics over 40 body lines — longest: projects/acme/t8.md (48), projects/acme/t7.md (47), projects/acme/t6.md (46)"; then
  ok "fold names the count and the three longest"; else bad "fold text: $(printf '%s\n' "$out" | grep 'topics over')"; fi
if printf '%s' "$out" | grep -q "Brain OK — 8 topic file(s), 1 warning(s)"; then ok "the fold counts as one warning"; else bad "footer: $(printf '%s\n' "$out" | tail -1)"; fi
rep="$(python3 "$SKILL/brain-check" "$ws" --report 2>&1 || true)"
n="$(printf '%s\n' "$rep" | grep -cE '^        projects/acme/t[0-9]+\.md: [0-9]+ body lines$' || true)"
if [ "$n" -eq 8 ]; then ok "--report lists every long topic under the fold"; else bad "--report listed $n"; fi

exit $fail
