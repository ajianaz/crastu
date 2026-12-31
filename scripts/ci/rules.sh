#!/bin/sh
# Repository rules for the Blood workspace: file size, layers, colour and font literals.
set -u
bad=0
fail() { echo "rules: $1"; bad=1; }
files=$(git ls-files 'pkg/*' 'native/*' 'apps/*' | grep -E '\.(blood|c|h|m)$' || true)
for f in $files; do
    lines=$(wc -l < "$f")
    [ "$lines" -le 500 ] || fail "$f has $lines lines (limit 500): split it"
done
# deps_of MANIFEST: the names in its deps, without its own name.
deps_of() { grep -oE 'Dep \{ *name: "[^"]+"' "$1" | sed 's/.*"\([^"]*\)"/\1/'; }
features="dictation voice clipper timeline ingest proxy mix"
for m in $(git ls-files 'pkg/*package.blood' 'native/*package.blood'); do
    dir=$(dirname "$m"); own=$(basename "$dir")
    for d in $(deps_of "$m"); do
        case "$d" in ui|ui.*) case "$dir" in
            pkg/design|pkg/views|pkg/views/demo) ;;
            *) fail "$m: only pkg/design, pkg/views and apps may depend on $d" ;;
        esac ;; esac
        for a in $features; do for b in $features; do
            if [ "$own" = "$a" ] && [ "$d" = "$b" ] && [ "$a/$b" != clipper/timeline ]; then
                fail "$m: feature $a must not depend on feature $b"
            fi
        done; done
    done
    grep -qE '^ *caps:' "$m" || fail "$m: declare caps"
done
literals=$(git ls-files 'apps/*.blood' 'pkg/views/*.blood' | grep -v _tests.blood | xargs -r grep -nE 'Color\.(rgb|rgba|hex)|0x[0-9A-Fa-f]{6,8}' || true)
[ -z "$literals" ] || fail "colours belong in pkg/design:
$literals"
# The names of the font families as labels of the setting are fine; a page takes its fonts from design.
fonts=$(git ls-files 'apps/crastu/*.blood' 'pkg/views/*.blood' | grep -v _tests.blood | xargs -r grep -nE 'FACE_[A-Z]|(size_pt|line_height|letter_spacing|scale): *[0-9]|Font\.[a-z_]+\([^)]*[0-9]' || true)
[ -z "$fonts" ] || fail "fonts and their sizes belong in pkg/design:
$fonts"
# GPUI belongs to the frozen Rust version only.
gpui=$(git grep -il gpui -- pkg native 'apps/*.blood' workspace.blood package.lock scripts ':!scripts/ci/rules.sh' || true)
[ -z "$gpui" ] || fail "GPUI is not used in the Blood version: $gpui"
# Offline: what may reach the network, and that the rule still catches what it is for.
sh scripts/ci/network-rule.sh --self-test || bad=1
sh scripts/ci/network-rule.sh || bad=1
exit "$bad"
