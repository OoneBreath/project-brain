#!/usr/bin/env bash
# brain-ask: the right passage, an always fresh word list, the same answer with and without the cache,
# and no harm when the cache is damaged or can't be written.
set -euo pipefail
SKILL="$(cd "$(dirname "${BASH_SOURCE[0]}")/../skills/project-brain" && pwd)"
TMP="$(mktemp -d)"
trap 'chmod -R u+w "$TMP"; rm -rf "$TMP"' EXIT
export XDG_CACHE_HOME="$TMP/cache"
fail() { echo "FAIL: $1"; exit 1; }
ask() { python3 "$SKILL/brain-ask" -b "$TMP" "$@"; }
same() { [ "$(ask "$@")" = "$(ask --no-cache "$@")" ] || fail "cache and no cache differ: $*"; }

B="$TMP/.project-brain"
mkdir -p "$B/projects/acme" "$B/projects/other"
printf '# Index\n\n## acme\n- cache → notes [✓ done 2026-01-10 · v1] → projects/acme/cache.md\n' > "$B/index.md"
topic() { printf -- '---\nproject: %s\ntopic: %s\ntags: [redis]\nstatus: %s\nlast_done: 2026-01-10\nversion: 1\n---\n%s\n' "$1" "$2" "$3" "$4" > "$B/projects/$1/$2.md"; }
topic acme cache "done" $'## Invalidation\nStale prices came from the edge cache: purge it after each import.\n\n## Other\nNothing here.'
topic acme mail superseded $'Newsletters go out through the queue.'
topic other cache "done" $'Widgets keep a cache in memory.'

out="$(ask "why were the prices stale")"
grep -q '^projects/acme/cache.md  \[done · 2026-01-10\]' <<<"$out" || fail "topic and state missing: $out"
grep -q '^:10 (Invalidation) Stale prices' <<<"$out" || fail "line, heading or passage wrong: $out"
ls "$XDG_CACHE_HOME"/project-brain/*.db >/dev/null || fail "no cache written"
[ -z "$(find "$B" -name '*.db*')" ] || fail "cache written into the brain"
if grep -aq "edge cache" "$XDG_CACHE_HOME"/project-brain/*.db; then fail "the cache holds text of the notes"; fi
[ "$(python3 -c 'import os,sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$XDG_CACHE_HOME"/project-brain/*.db)" = 0o600 ] || fail "cache readable by others"

# endings and accents
grep -q 'Stale prices' <<<"$(ask price)" || fail "ending not matched"
topic acme pl "done" $'Faktury są wysyłane w piątki.'
grep -q 'Faktury' <<<"$(ask "faktura wysylana")" || fail "accents not matched"

# only one project
if grep -q 'projects/acme' <<<"$(ask -p other cache)"; then fail "-p shows another project"; fi

# changed, new, renamed and deleted files show at once
topic acme cache "done" $'The zeppelin module owns the cache now.'
grep -q 'zeppelin' <<<"$(ask zeppelin)" || fail "a changed file is stale"
grep -q 'no passage' <<<"$(ask invalidation)" || fail "old text still found"
mv "$B/projects/acme/cache.md" "$B/projects/acme/store.md"
grep -q 'projects/acme/store.md' <<<"$(ask zeppelin)" || fail "renamed file not found"
rm "$B/projects/acme/store.md"
grep -q 'no passage' <<<"$(ask zeppelin)" || fail "deleted file still found"
for i in $(seq 1 12); do topic acme busy "done" "Version $i of the kettle notes."; ask kettle >/dev/null; done
grep -q 'Version 12' <<<"$(ask kettle)" || fail "many edits"
same kettle; same "cache memory widget"; same -p acme "queue kettle"

# synonyms belong to the question, not to the cache
grep -q 'no passage' <<<"$(ask kocioł)" || fail "synonym before there is one"
echo "kocioł kettle" > "$B/synonyms.txt"
grep -q 'kettle' <<<"$(ask kocioł)" || fail "synonyms.txt not used"

# invisible characters are shown, a file with a broken byte is read
printf 'A hid\xe2\x80\x8bden teapot \xff here.\n' > "$B/projects/acme/odd.md"
grep -q '<U+200B>' <<<"$(ask teapot)" || fail "invisible character not shown"

# damaged cache, cache that can't be written, several at once
for f in "$XDG_CACHE_HOME"/project-brain/*.db; do head -c 9000 /dev/urandom > "$f"; done
grep -q 'Version 12' <<<"$(ask kettle)" || fail "damaged cache"
echo plain > "$TMP/file"
grep -q 'Version 12' <<<"$(XDG_CACHE_HOME="$TMP/file" ask kettle)" || fail "no cache folder possible"
if [ "$(id -u)" -ne 0 ]; then
  topic acme busy "done" "Version 13 of the kettle notes."
  chmod -R a-w "$XDG_CACHE_HOME"
  grep -q 'Version 13' <<<"$(ask kettle)" || fail "read-only cache"
  chmod -R u+w "$XDG_CACHE_HOME"
fi
rm -rf "$XDG_CACHE_HOME"
for i in 1 2 3 4 5 6; do ask kettle > "$TMP/out$i" & done; wait
for i in 1 2 3 4 5 6; do grep -q 'kettle' "$TMP/out$i" || fail "six at once: $i"; done

# found from a folder below the workspace; --brief; no brain
mkdir -p "$TMP/src/deep"
grep -q kettle <<<"$(cd "$TMP/src/deep" && python3 "$SKILL/brain-ask" kettle)" || fail "brain above not found"
grep -q '^projects/acme/mail.md \[superseded' <<<"$(ask --brief acme/mail)" || fail "--brief"
mkdir "$TMP/empty"
if python3 "$SKILL/brain-ask" -b "$TMP/empty" x 2>/dev/null; then fail "no brain should fail"; fi
echo "✓ test-brain-ask: PASS"
