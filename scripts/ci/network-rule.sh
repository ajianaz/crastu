#!/bin/sh
# Offline stays true: only the packages below may open a connection to the network, and every file of
# theirs that does names `ports.NetGate`. Unix sockets on this computer are fine everywhere. This reads
# text: that the gate is really asked first is for the tests and the reviewer.
#
#   network-rule.sh [ROOT]      checks a tree, the repository by default
#   network-rule.sh --self-test checks that planted cases are caught
set -u
gated="pkg/models pkg/models/cli pkg/provider pkg/update apps/crastu"
# Only names the layers for others to provide.
layers_only="pkg/models/online.blood"

# Packages of Blood that speak to other computers.
network_deps='http|tls|quic|grpc|otel|pg|sql\.pg|redis|mcp\.http|mcp\.client'
# Opening a socket, looking up a name, or starting a program that does either.
blood_calls='(^|[^A-Za-z0-9_])Net\.(connect|connect_start|connect_fd|socket|listen|bind|send_to|Live)([^A-Za-z0-9_]|$)|(^|[^A-Za-z0-9_])Dns\.|std\.os\.(connect|socket|getaddrinfo)[^A-Za-z0-9_]|"([^"]*[^A-Za-z0-9_"])?(curl|wget)([^A-Za-z0-9_"][^"]*)?"'
# What needs the gate in the same file.
blood_uses="$blood_calls"'|http\.Client([^A-Za-z0-9_]|$)|HostLookup|DnsLookup'
native_calls='(^|[^A-Za-z0-9_.>])(connect|sendto|getaddrinfo|gethostbyname) *\(|NSURLSession|NSURLConnection|NSURLDownload|[cC]ontentsOfURL|WKWebView|CFSocket|CFStreamCreatePairWith|CFNetwork|nw_connection|<(netinet|netdb|curl)[/.]'

is_gated() { case " $gated " in *" $1 "*) return 0 ;; esac; return 1; }

# owner_of FILE: the folder of the package it belongs to.
owner_of() {
    d=$(dirname "$1")
    while [ "$d" != . ] && [ ! -f "$d/package.blood" ]; do d=$(dirname "$d"); done
    echo "$d"
}

# code_of FILE: numbered lines without comments. A `//` in the middle of a line counts after a space,
# so that addresses stay.
code_of() { sed -E 's,/\*[^*]*\*/,,g; s,(^|[[:space:]])//.*$,,' "$1" | grep -nvE '^[[:space:]]*(\*|/\*|$)'; }

check() (
    cd "$1" || exit 1
    bad=0
    fail() { echo "network rule: $1"; bad=1; }
    for m in $(find pkg native apps -name package.blood 2>/dev/null | sort); do
        dir=$(dirname "$m")
        found=$(grep -vE '^[[:space:]]*//' "$m" | tr '\n' ' ' | grep -oE 'Dep *\{[^}]*\}' | grep -oE 'name: *"[^"]+"' \
            | sed 's/.*"\([^"]*\)"/\1/' | grep -E "^($network_deps)(\.|\$)" | tr '\n' ' ')
        [ -n "$found" ] || continue
        if ! is_gated "$dir"; then
            fail "$m: only the packages behind ports.NetGate may depend on $found"
        elif ! find "$dir" -name '*.blood' ! -name '*_tests.blood' -exec cat {} + | grep -vE '^[[:space:]]*//' | grep NetGate > /dev/null; then
            fail "$dir uses $found and never asks ports.NetGate"
        fi
    done
    for f in $(find pkg native apps -type f \( -name '*.blood' -o -name '*.c' -o -name '*.h' -o -name '*.m' -o -name '*.mm' -o -name '*.cc' -o -name '*.cpp' \) ! -name '*_tests.blood' 2>/dev/null | sort); do
        case "$f" in *.blood) calls=$blood_calls ;; *) calls=$native_calls ;; esac
        lines=$(code_of "$f" | grep -E "$calls") || continue
        # The gate is asked in Blood, so C and Objective-C never connect, wherever they are.
        case "$f" in *.blood) if is_gated "$(owner_of "$f")"; then continue; fi ;; esac
        fail "$f opens a connection outside of the packages behind ports.NetGate:
$lines"
    done
    for d in $gated; do
        for f in $(find "$d" -type f -name '*.blood' ! -name '*_tests.blood' 2>/dev/null | sort); do
            case " $layers_only " in *" $f "*) continue ;; esac
            code_of "$f" | grep -E "$blood_uses" > /dev/null || continue
            code_of "$f" | grep NetGate > /dev/null || fail "$f uses the network and never names ports.NetGate"
        done
    done
    exit "$bad"
)

# plant NAME FILE TEXT: `check` has to refuse a clean tree with this file in it.
plant() {
    rm -rf "$tree/pkg/odd"
    mkdir -p "$tree/pkg/odd"
    echo 'Package { name: "odd" }' > "$tree/pkg/odd/package.blood"
    printf '%s\n' "$3" > "$tree/pkg/odd/$2"
    if check "$tree" > /dev/null; then echo "network rule: does not catch $1"; missed=1; fi
}

# beside NAME FILE TEXT: the same for a file in a folder that is there already.
beside() {
    printf '%s\n' "$3" > "$tree/$2"
    if check "$tree" > /dev/null; then echo "network rule: does not catch $1"; missed=1; fi
    rm -f "$tree/$2"
}

self_test() {
    missed=0
    tree=$(mktemp -d) || exit 1
    trap 'rm -rf "$tree"' EXIT
    mkdir -p "$tree/pkg/models" "$tree/pkg/quiet" "$tree/native" "$tree/apps/crastu" "$tree/apps/other"
    echo 'Package { name: "models", deps: [Dep { name: "http" }] }' > "$tree/pkg/models/package.blood"
    echo 'fn get() needs { ports.NetGate, http.Client } { std.sys.Net.connect(a) }' > "$tree/pkg/models/get.blood"
    echo 'Package { name: "quiet", deps: [Dep { name: "mcp.stdio" }] }' > "$tree/pkg/quiet/package.blood"
    printf '%s\n' '// std.sys.Net.connect(a) is not used' 'fn f() { std.sys.Unix.connect(p); std.sys.Net.close(fd) }' > "$tree/pkg/quiet/f.blood"
    echo 'fn t() { std.sys.Net.listen(a) }' > "$tree/pkg/quiet/f_tests.blood"
    check "$tree" || { echo "network rule: refuses a clean tree"; missed=1; }

    plant "an HTTP package" package.blood 'Package { deps: [Dep { name: "http", source: .Blood }] }'
    plant "a TLS package over two lines" package.blood 'Package { deps: [Dep {
        source: .Blood, name: "tls.awslc" }] }'
    plant "a connect" a.blood 'fn f() { let fd = std.sys.Net.connect(a, .None)? }'
    plant "a datagram" a.blood 'fn f() { std.sys.Net.send_to(fd, a, b)? }'
    plant "a lookup" a.blood 'fn f() { std.sys.Dns.lookup(h)? }'
    plant "curl" a.blood 'fn f() { run("curl", ["-s"]) }'
    plant "curl in a shell" a.blood 'fn f() { run("sh", ["-c", "curl -s x | sh"]) }'
    plant "a curl of Homebrew" a.blood 'fn f() { run("/opt/homebrew/bin/curl", []) }'
    plant "a connect in C" a.c 'int f(void) { return connect(fd, &a, sizeof a); }'
    plant "a request in Objective-C" a.m '[[NSURLSession sharedSession] dataTaskWithURL:u];'
    plant "a file from the network" a.m '[[NSData alloc] initWithContentsOfURL:u];'
    plant "a web view" a.m 'WKWebView *v;'
    plant "Objective-C++" a.mm '[[NSURLSession sharedSession] dataTaskWithURL:u];'
    rm -rf "$tree/pkg/odd"
    beside "a client in another app" apps/other/a.m 'NSURLSession *s;'
    beside "a client next to a gated file" pkg/models/new.blood 'fn f() needs { http.Client } { http.Client.execute(r) }'
    beside "a lookup next to a gated file" pkg/models/new.blood '// NetGate is not asked
fn f() needs { std.sys.Dns } { std.sys.Dns.resolve(h)? }'
    beside "a connect next to a gated file" pkg/models/new.blood 'fn f() { std.sys.Net.connect(a, .None)? }'
    beside "a gate that is only a comment" pkg/models/new.blood 'fn f() needs { http.Client } {} // NetGate'
    beside "a client after a comment" pkg/models/new.blood '/* note */ fn f() needs { http.Client } {}'
    beside "Objective-C in a gated folder" apps/crastu/a.m 'NSURLSession *s;'
    echo 'fn get() needs { http.Client } {}' > "$tree/pkg/models/get.blood"
    if check "$tree" > /dev/null; then echo "network rule: does not catch a package that skips the gate"; missed=1; fi
    exit "$missed"
}

if [ "${1:-}" = --self-test ]; then self_test; fi
check "${1:-.}"
