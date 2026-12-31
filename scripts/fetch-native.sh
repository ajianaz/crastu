#!/bin/sh
# Puts the pinned sherpa-onnx headers and libraries for this machine into native/sherpa/vendor.
# Verified copies live in a cache outside the checkout, so a new worktree only copies files.
# Usage: sh scripts/fetch-native.sh [--test-model]
#   --test-model   also puts Whisper tiny (110 MB download) into native/sherpa/test-model
# Several worktrees may run this at once: every step works in its own temporary folder and ends
# with a rename.
set -eu
cd "$(dirname "$0")/.."
pins=native/sherpa/pins.json
cache=${CRASTU_NATIVE_CACHE:-$HOME/.cache/crastu/native}

want_model=0
for arg in "$@"; do
    case "$arg" in
        --test-model) want_model=1 ;;
        *) echo "fetch-native: unknown option $arg" >&2; exit 2 ;;
    esac
done

case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) platform=linux-x64 ;;
    Darwin-arm64) platform=osx-arm64 ;;
    *) echo "fetch-native: no pinned sherpa-onnx for $(uname -s) $(uname -m)" >&2; exit 1 ;;
esac

tmp=""
trap '[ -z "$tmp" ] || rm -rf "$tmp"' EXIT
trap 'exit 130' INT TERM

# pin NAME PLATFORM FIELD: one text field of a pin.
pin() {
    value=$(sed -n "/\"name\": \"$1\", \"platform\": \"$2\"/s/.*\"$3\": \"\([^\"]*\)\".*/\1/p" "$pins")
    [ -n "$value" ] || { echo "fetch-native: $pins has no $3 for $1 on $2" >&2; exit 1; }
    echo "$value"
}

sha256_of() {
    if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1
}

verify() { # verify FILE SHA256 LABEL
    got=$(sha256_of "$1")
    [ "$got" = "$2" ] || { echo "fetch-native: $3 has SHA-256 $got, expected $2" >&2; exit 1; }
}

# publish FROM TO: renames a finished folder into place. When another run was first, its copy
# stays; `mv` then put ours inside it, so that is removed.
publish() {
    mv "$1" "$2" 2>/dev/null || [ -d "$2" ]
    rm -rf "$2/$(basename "$1")"
}

# cached NAME PLATFORM PATH...: makes sure the cache holds these paths of the pinned archive, and
# sets $dir to their folder. The folder only appears after its archive passed the SHA-256 check.
cached() {
    name=$1; on=$2; shift 2
    sha=$(pin "$name" "$on" sha256)
    dir=$cache/$name-$(pin "$name" "$on" version)-$on-$(echo "$sha" | cut -c1-12)
    [ ! -d "$dir" ] || return 0
    mkdir -p "$cache"
    tmp=$(mktemp -d "$cache/tmp.XXXXXX")
    url=$(pin "$name" "$on" url)
    echo "fetch-native: downloading $name for $on" >&2
    curl -fsSL --retry 3 -o "$tmp/archive" "$url"
    verify "$tmp/archive" "$sha" "$name"
    mkdir "$tmp/all" "$tmp/out.$$"
    tar -xjf "$tmp/archive" -C "$tmp/all"
    for path in "$@"; do
        mkdir -p "$tmp/out.$$/$(dirname "$path")"
        cp -R "$tmp/all"/*/"$path" "$tmp/out.$$/$path"
    done
    if [ "$name" = sherpa-onnx ]; then
        verify "$tmp/out.$$/$(pin onnxruntime "$on" file)" "$(pin onnxruntime "$on" sha256)" onnxruntime
    fi
    publish "$tmp/out.$$" "$dir"
    rm -rf "$tmp"
    tmp=""
}

# vendored NAME PLATFORM TARGET PATH...: a copy of the cached paths in the git-ignored TARGET.
# TARGET/.pin holds the hash of the archive it came from.
vendored() {
    name=$1; on=$2; target=$3; shift 3
    sha=$(pin "$name" "$on" sha256)
    [ "$(cat "$target/.pin" 2>/dev/null || true)" != "$sha" ] || return 0
    cached "$name" "$on" "$@"
    tmp=$(mktemp -d "$target.tmp.XXXXXX")
    cp -R "$dir" "$tmp/new.$$"
    echo "$sha" > "$tmp/new.$$/.pin"
    [ ! -d "$target" ] || mv "$target" "$tmp/old" 2>/dev/null || true
    publish "$tmp/new.$$" "$target"
    rm -rf "$tmp"
    tmp=""
}

case "$platform" in
    linux-x64) ext=so ;;
    osx-arm64) ext=dylib ;;
esac
vendored sherpa-onnx "$platform" native/sherpa/vendor \
    include/sherpa-onnx/c-api/c-api.h "lib/libsherpa-onnx-c-api.$ext" "lib/libonnxruntime.$ext"
if [ "$want_model" = 1 ]; then
    vendored whisper-tiny-test-model any native/sherpa/test-model \
        tiny-encoder.int8.onnx tiny-decoder.int8.onnx tiny-tokens.txt test_wavs
fi
