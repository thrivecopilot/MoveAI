#!/usr/bin/env bash
# Run the built analyzer on each clip. Only completed workers publish a report.
set -euo pipefail
worker=$1 videos=$2 results=$3; shift 3
[[ $# -gt 0 ]] || { echo "No clip IDs supplied" >&2; exit 2; }
seen=" "
for id in "$@"; do
    case "$id" in ''|*[!A-Za-z0-9_-]*) echo "Invalid clip ID: $id" >&2; exit 2;; esac
    case "$seen" in *" $id "*) echo "Duplicate clip ID: $id" >&2; exit 2;; esac
    seen="$seen$id "
done

mkdir -p "$results"
stage=$(mktemp -d "$results/.pending.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
# The analyzer writes its text and JSON incrementally. Keep them out of the
# published location until it exits cleanly; do not leave a previous success
# in that location if the current request fails.
for id in "$@"; do rm -f -- "$results/$id.txt" "$results/$id.json"; done

failed=0
# Three at a time. Pass the ID as an argument instead of inserting it into the script.
printf '%s\n' "$@" | xargs -P 3 -I '{}' sh -c '
    if "$1" "$2" "$3" "$4" > "$5/$4.log" 2> "$5/$4.progress"; then
        : > "$3/$4.ok"
    else
        exit 1
    fi
' _ "$worker" "$videos" "$stage" '{}' "$results" || failed=1

echo "RESULTS"
for id in "$@"; do
    if [[ -f "$stage/$id.ok" && -s "$stage/$id.txt" && -s "$stage/$id.json" ]]; then
        mv -- "$stage/$id.json" "$results/$id.json"
        mv -- "$stage/$id.txt" "$results/$id.txt"
        cat "$results/$id.txt"
        echo
    else
        echo "FAILED $id: no complete result. See $results/$id.progress" >&2
        if [[ -f "$results/$id.progress" ]]; then tail -n 3 "$results/$id.progress" >&2; fi
        failed=1
    fi
done
exit "$failed"
