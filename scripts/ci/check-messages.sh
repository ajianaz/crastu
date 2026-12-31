#!/bin/sh
# Every commit that is not on develop yet follows the message standard.
set -eu
base=$(git merge-base origin/develop HEAD 2>/dev/null) || { echo "check-messages: origin/develop is missing; fetch it" >&2; exit 1; }
bad=0
for sha in $(git rev-list "$base..HEAD"); do
    if [ -n "$(git log -1 --format=%B "$sha" | sh scripts/hooks/message-patterns.sh)" ]; then
        echo "check-messages: commit $sha has a line that is not allowed"
        bad=1
    fi
done
exit "$bad"
