#!/usr/bin/env bash
# brain-export redaction: secret values must not survive into the export in
# any common layout — plain, JSON-quoted key/value, a quoted value with
# spaces, or an Authorization scheme followed by its credential.
set -euo pipefail

SKILL="$(cd "$(dirname "${BASH_SOURCE[0]}")/../skills/project-brain" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

BRAIN="$TMP/.project-brain"
mkdir -p "$BRAIN/projects/demo"

cat > "$BRAIN/index.md" <<'EOF'
# Project Brain — index

## demo  (Python)
- auth → login notes  [⚠ in-progress 2026-12-01] → projects/demo/auth.md
EOF

cat > "$BRAIN/projects/demo/auth.md" <<'EOF'
---
project: demo
topic: auth
status: in-progress
---
Plain form: password=PlainSecret123
JSON form: {"password": "JsonSecret456", "api_key": "JsonKey789"}
Header form: Authorization: Bearer BearerSecret012
Basic form: Authorization: Basic BasicSecret345
Quoted with space: password="two words secret"
Bare scheme: the request sends Bearer abcd1234efgh5678 to the API
Prose with the word: he was the bearer of bad news again.
Ordinary prose stays: the cache warms up before the morning deploy.
EOF

fail() { echo "✗ $1"; exit 1; }

out="$(python3 "$SKILL/brain-export" "$TMP" --stdout 2>&1)" || fail "brain-export errored: $out"

for leaked in PlainSecret123 JsonSecret456 JsonKey789 BearerSecret012 \
              BasicSecret345 "two words secret" "words secret" abcd1234efgh5678; do
  case "$out" in
    *"$leaked"*) fail "secret leaked into export: $leaked" ;;
  esac
done

echo "$out" | grep -q '\[redacted\]' || fail "expected [redacted] markers in export"
echo "$out" | grep -q "cache warms up" || fail "ordinary prose should survive redaction"
echo "$out" | grep -q "bearer of bad news" || fail "\"bearer\" in prose should survive redaction"

# Every run reminds the person to read the export before sharing it (stderr, both modes).
note="$(python3 "$SKILL/brain-export" "$TMP" --stdout 2>&1 >/dev/null)"
case "$note" in *"before you paste or share it"*) ;; *) fail "--stdout run should print the review reminder on stderr" ;; esac
note="$(python3 "$SKILL/brain-export" "$TMP" 2>&1 >/dev/null)"
case "$note" in *"before you paste or share it"*) ;; *) fail "file run should print the review reminder on stderr" ;; esac
[ -f "$BRAIN/context-export.md" ] || fail "file run should write context-export.md"

# --include-infra is the explicit opt-out and keeps the values.
out="$(python3 "$SKILL/brain-export" "$TMP" --stdout --include-infra 2>&1)" \
  || fail "brain-export --include-infra errored: $out"
echo "$out" | grep -q "JsonSecret456" || fail "--include-infra should keep values"

echo "✓ test-brain-export-redact: PASS"
