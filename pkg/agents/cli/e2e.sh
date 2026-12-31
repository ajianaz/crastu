#!/bin/sh
# Drives the real program the way an MCP client does: JSON-RPC lines over stdio, with the host
# started by the shim. Usage: sh pkg/agents/cli/e2e.sh   (needs `blood`; about a minute to build)
set -eu
cd "$(git rev-parse --show-toplevel)"
tmp=$(mktemp -d /tmp/ag.XXXXXX)
bin=$tmp/crastu-agents
export CRASTU_SOCKET="$tmp/s.sock" CRASTU_DATA="$tmp/data"
unset CRASTU_AGENT_TOKEN
trap '"$bin" stop >/dev/null 2>&1 || true; rm -rf "$tmp"' EXIT
blood build agents.cli.main -o "$bin" >/dev/null

fail() { echo "FAILED: $1"; exit 1; }
has() { case "$1" in *"$2"*) ;; *) fail "$3: expected '$2' in: $1" ;; esac; }
hasnt() { case "$1" in *"$2"*) fail "$3: did not expect '$2'" ;; esac; }
token_in() { printf '%s\n' "$1" | grep -oE 'crastu_[0-9a-f]{64}' | head -n 1; }
session() { # session TOKEN|- : one client session; prints the answers
    [ "$1" = - ] || export CRASTU_AGENT_TOKEN="$1"
    printf '%s\n' \
        '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"0"}}}' \
        '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
        '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}' \
        '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"project_list","arguments":{}}}' \
        '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"job_cancel","arguments":{"job":"0193a7e2-0000-7000-8000-000000000000"}}}' \
        | "$bin" mcp --agent test-agent
}
answer() { printf '%s\n' "$1" | grep "\"id\":$2}\$" || true; }

added=$("$bin" agents add tole)
token=$(token_in "$added")
[ -n "$token" ] || fail "add prints a token"
hasnt "$("$bin" agents list)" crastu_ "list"
if "$bin" agents add tole >/dev/null 2>&1; then fail "a second add"; fi

out=$(session -)
has "$(answer "$out" 1)" '"serverInfo":{"name":"crastu"' "handshake"
has "$(answer "$out" 2)" '"job_cancel"' "tool list"
has "$(answer "$out" 3)" '"text":"[]"' "unpaired read"
has "$(answer "$out" 4)" 'needs approval' "unpaired change"
out=$(session "$token")
has "$(answer "$out" 3)" '"text":"[]"' "paired read"
has "$(answer "$out" 4)" 'needs approval' "paired change"
for wrong in crastu_nope ""; do
    out=$(session "$wrong")
    has "$(answer "$out" 3)" 'not valid' "wrong token"
done

rotated=$(token_in "$("$bin" agents rotate tole)")
has "$(session "$token")" 'not valid' "rotated token"
out=$(session "$rotated")
has "$(answer "$out" 3)" '"text":"[]"' "new token"
"$bin" agents revoke tole >/dev/null
has "$(session "$rotated")" 'revoked' "revoked token"

if "$bin" host 2>/dev/null; then fail "a second host"; fi
if grep -rqF "${token#crastu_}" "$tmp/data" || grep -rqF "${rotated#crastu_}" "$tmp/data"; then
    fail "a token is on disk"
fi

# A host that is killed leaves its socket behind; the next shim replaces it. This one is started
# with a token around, which the host must not inherit.
pid=$(pgrep -f "^$bin host\$")
kill -9 "$pid"
[ -S "$CRASTU_SOCKET" ] || fail "a killed host leaves its socket"
out=$(session "$rotated")
has "$out" 'revoked' "a restarted host still knows the agents"
pid=$(pgrep -f "^$bin host\$")
if [ -r "/proc/$pid/environ" ] && grep -q CRASTU_AGENT_TOKEN "/proc/$pid/environ"; then
    fail "the host inherited the token"
fi

# Another user's directory and a socket that another user planted. Only root can set this up.
if [ "$(id -u)" = 0 ] && command -v python3 >/dev/null; then
    planted=$(mktemp -d /tmp/agp.XXXXXX)
    chmod 755 "$tmp" "$planted"
    chown nobody "$planted"
    for name in s.sock ./s.sock "$planted/s.sock"; do
        out=$(cd "$planted" && CRASTU_SOCKET=$name "$bin" host 2>&1) && fail "a host in another user's directory"
        has "$out" 'belongs to another user' "socket $name"
    done
    python3 -I - "$planted/s.sock" "$planted/got" <<'PY' &
import os, pwd, socket, sys
os.setuid(pwd.getpwnam("nobody").pw_uid)
s = socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); os.chmod(sys.argv[1], 0o666); s.listen(4); s.settimeout(20)
got = b""
c, _ = s.accept(); c.settimeout(5)
try:
    while (part := c.recv(65536)): got += part
except OSError: pass
open(sys.argv[2], "wb").write(b"got:" + got)
PY
    thief=$!
    for _ in 1 2 3 4 5 6 7 8 9 10; do [ -S "$planted/s.sock" ] && break; sleep 0.3; done
    CRASTU_SOCKET="$planted/s.sock" CRASTU_AGENT_TOKEN="$token" "$bin" stop >/dev/null 2>&1 && fail "stop at a planted socket"
    wait "$thief"
    [ "$(cat "$planted/got")" = got: ] || fail "something was sent to a planted socket"
    rm -rf "$planted"
fi

"$bin" stop
if "$bin" stop 2>/dev/null; then fail "a second stop"; fi
[ ! -e "$CRASTU_SOCKET" ] || fail "stop removes the socket"
echo "E2E PASSED"
