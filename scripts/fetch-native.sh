#!/bin/sh
# Puts the pinned sherpa-onnx headers and libraries for this machine into native/sherpa/vendor.
# Verified copies live in a cache outside the checkout, so a new worktree only copies files.
# Usage: sh scripts/fetch-native.sh [--test-model]
#   --test-model   also puts Whisper tiny (110 MB download) into native/sherpa/test-model
# Several worktrees may run this at once: every step works in its own temporary folder and ends
# with the rename of a file.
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

# cached NAME PLATFORM PATH...: makes sure the cache holds a tar file with these paths of the pinned
# archive, and sets $tarball to it. It only appears after the archive passed the SHA-256 check.
# The cache holds files and no folders, because only a file can be replaced in one step.
cached() {
    name=$1; on=$2; shift 2
    tarball=$cache/$name-$(pin "$name" "$on" version)-$on-$(echo "$key" | cut -c1-12).tar
    [ ! -f "$tarball" ] || return 0
    mkdir -p "$cache"
    tmp=$(mktemp -d "$cache/tmp.XXXXXX")
    url=$(pin "$name" "$on" url)
    echo "fetch-native: downloading $name for $on" >&2
    curl -fsSL --retry 3 -o "$tmp/archive" "$url"
    verify "$tmp/archive" "$(pin "$name" "$on" sha256)" "$name"
    mkdir "$tmp/all" "$tmp/out"
    tar -xjf "$tmp/archive" -C "$tmp/all"
    for path in "$@"; do
        mkdir -p "$tmp/out/$(dirname "$path")"
        cp -R "$tmp/all"/*/"$path" "$tmp/out/$path"
    done
    if [ "$name" = sherpa-onnx ]; then
        verify "$tmp/out/$(pin onnxruntime "$on" file)" "$(pin onnxruntime "$on" sha256)" onnxruntime
    fi
    COPYFILE_DISABLE=1 tar -cf "$tmp/new.tar" -C "$tmp/out" "$@"
    mv -f "$tmp/new.tar" "$tarball"
    rm -rf "$tmp"
    tmp=""
}

# vendored NAME PLATFORM TARGET PATH...: a copy of the cached paths in the git-ignored TARGET.
# Each file is renamed into place and TARGET/.pin comes last. It holds the hash of the pinned
# archive and the wanted paths, so a change of either refreshes the cache and the copy.
vendored() {
    name=$1; on=$2; target=$3; shift 3
    sha=$(pin "$name" "$on" sha256)
    key=$(echo "$sha $*" | sha256_of -)
    [ "$(cat "$target/.pin" 2>/dev/null || true)" != "$key" ] || return 0
    cached "$name" "$on" "$@"
    tmp=$(mktemp -d "$target.tmp.XXXXXX")
    tar -xf "$tarball" -C "$tmp"
    echo "$key" > "$tmp/.pin"
    (cd "$tmp" && find . -type f ! -path ./.pin; echo ./.pin) | while read -r file; do
        mkdir -p "$target/$(dirname "$file")"
        mv -f "$tmp/$file" "$target/$file"
    done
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
