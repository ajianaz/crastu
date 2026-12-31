#!/bin/sh
# The merge gate. Checks out HEAD into a temporary worktree and runs every check there, so a file
# that was never committed fails here. Ends with "LOCAL GATES PASSED <sha8>" or a non-zero exit.
# Usage: sh scripts/ci/local-gates.sh [--in-place]   (--in-place: CI, which has a clean checkout)
set -eu
root=$(git rev-parse --show-toplevel)
sha=$(git -C "$root" rev-parse --short=8 HEAD)
# Tests open sockets below TMPDIR, and macOS allows 103 bytes for the whole path: its own default,
# /var/folders/..., is too long. The real path, because /tmp is a link there.
TMPDIR=$(cd /tmp && pwd -P)
export TMPDIR
if [ "${1:-}" = --in-place ]; then
    cd "$root"
    logs=$(mktemp -d)
    trap 'rm -rf "$logs"' EXIT
else
    if [ -n "$(git -C "$root" status --porcelain)" ]; then
        echo "local-gates: commit or stash first; the gate tests HEAD only" >&2
        exit 1
    fi
    logs=$(mktemp -d)
    trap 'cd "$root"; git worktree remove --force "$logs/tree" 2>/dev/null || true; rm -rf "$logs"' EXIT
    git -C "$root" worktree add -q --detach "$logs/tree" HEAD
    cd "$logs/tree"
fi
export NO_COLOR=1

# Native libraries are pinned and cached outside the checkout, so this is quick after the first run.
if [ -f scripts/fetch-native.sh ]; then
    sh scripts/fetch-native.sh
fi

steps=""
run() { # run NAME COMMAND...: in the background, output kept for a failure
    name=$1; shift
    steps="$steps $name"
    ( if "$@" > "$logs/$name.log" 2>&1; then echo ok; else echo fail; fi > "$logs/$name.result" ) &
}
blood check > "$logs/check.log" 2>&1 || { cat "$logs/check.log"; echo "FAILED: check"; exit 1; }
echo "ok: check"
run lint blood lint
# Tests with the tag "ffmpeg" run a program that Crastu does not ship. pkg/media looks in the same places.
ffmpeg=""
for place in /usr/local/bin /usr/bin /opt/homebrew/bin /opt/local/bin; do
    if [ -x "$place/ffmpeg" ] && [ -x "$place/ffprobe" ]; then ffmpeg=$place; break; fi
done
if [ -n "$ffmpeg" ]; then run test blood test --skip-tag pace; else run test blood test --skip-tag ffmpeg --skip-tag pace; fi
run rules sh scripts/ci/rules.sh
run messages sh scripts/ci/check-messages.sh
if [ "$(uname -s)" = Darwin ] && [ -f scripts/bundle-mac.sh ]; then
    run bundle sh scripts/bundle-mac.sh --smoke
fi
wait
# It measures time, so nothing else of the gate may run next to it.
if [ -n "$ffmpeg" ]; then run pace blood test apps/crastu --tag pace; fi
wait
bad=0
for name in $steps; do
    if [ "$(cat "$logs/$name.result")" = ok ]; then
        # The counts show what really ran: a skipped macOS test must not look like a passed one.
        echo "ok: $name$(grep -oE 'listed=.*' "$logs/$name.log" | tail -1 | sed 's/^/ /')"
    else
        cat "$logs/$name.log"
        echo "FAILED: $name"
        bad=1
    fi
done
[ "$bad" = 0 ] || exit 1
[ "$(uname -s)" = Darwin ] || echo "not run here: macOS shims and app bundle (the macos job runs them)"
[ -n "$ffmpeg" ] || echo "SKIPPED: the tests tagged ffmpeg and pace, there is no ffmpeg and ffprobe here"
echo "LOCAL GATES PASSED $sha"
