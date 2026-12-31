#!/bin/sh
# Installs the pinned Blood compiler into $1 and checks its SHA-256.
set -eu
dir=$1; version=0.0.28
case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) name=linux-x86_64; sum=6722f48ec0407017595c0539682077132385607710f1657e3766884a6483365b ;;
    Darwin-arm64) name=macos-arm64; sum=67037f4b13d6e8eacfd9f320dac2a02f9f6fe393263bed06d02ba281db2d9ee1 ;;
    *) echo "install-blood: no pinned build for this machine" >&2; exit 1 ;;
esac
mkdir -p "$dir"
file="$dir/blood.tar.gz"
curl -fsSL --retry 3 -o "$file" "https://github.com/anomalyco/blood/releases/download/v$version/blood-$version-$name.tar.gz"
if command -v sha256sum >/dev/null; then got=$(sha256sum "$file"); else got=$(shasum -a 256 "$file"); fi
[ "${got%% *}" = "$sum" ] || { echo "install-blood: wrong checksum" >&2; exit 1; }
tar -xzf "$file" -C "$dir"
rm "$file"
