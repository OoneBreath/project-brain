#!/usr/bin/env bash
# One version everywhere a reader sees it: plugin.json, SKILL.md, the README badge and the newest
# CHANGELOG entry. The badge once stayed at 2.9.0 for three releases.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

plugin="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1], encoding="utf-8"))["version"])' \
  "$ROOT/.claude-plugin/plugin.json")"
skill="$(sed -n 's/^version: *//p' "$ROOT/skills/project-brain/SKILL.md" | head -n 1)"
badge="$(grep -o 'badge/version-[0-9][0-9.]*-' "$ROOT/README.md" | head -n 1 | sed 's/badge\/version-//; s/-$//')"
changelog="$(grep -o '^## \[[0-9][0-9.]*\]' "$ROOT/CHANGELOG.md" | head -n 1 | tr -d '#[] ')"

echo "plugin.json=$plugin SKILL.md=$skill README badge=$badge CHANGELOG=$changelog"
for v in "$skill" "$badge" "$changelog"; do
  [ "$v" = "$plugin" ] || { echo "✗ versions differ"; exit 1; }
done
echo "✓ test-version-consistency: PASS"
