#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
: "${TMPDIR:?set TMPDIR to a scratch directory}"
run=$(mktemp -d "$TMPDIR/hud-offline.XXXXXXXX")
trap 'rm -f "$run/basic" "$run/policy" "$run/source" "$run/replay" "$run/names"; rmdir "$run"' EXIT
build() { ${CC:-cc} -std=c11 -O2 -Wall -Wextra -Werror -pedantic ${CFLAGS:-} "$1" -o "$run/$2"; }
build tests/cmu-hud-scheduler-tests.c basic
build tests/policy-tests.c policy
build tests/source-tests.c source
build tests/replay.c replay
build tests/names.c names
"$run/basic"
"$run/policy"
"$run/source"
for f in tests/fixtures/083116.rx tests/fixtures/100134.rx tests/fixtures/165621.rx; do
    printf '%s ' "$f"
    "$run/replay" < "$f"
done
if [ "$#" -gt 0 ]; then python3 tests/check_names.py "$run/names" "$@"; fi
