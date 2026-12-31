#!/usr/bin/env bash
# Shell-only contract test. No Swift toolchain, Vision, or video files needed.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/moveai-run-clips.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
out="$tmp/output with spaces"
mkdir -p "$out"
cat > "$tmp/worker" <<'STUB'
#!/usr/bin/env bash
set -eu
clip=$3
if [[ $clip == problem ]]; then
    case "${SCENARIO:-ok}" in
        early) echo "reader stopped" >&2; exit 41;;
        partial) echo INCOMPLETE > "$2/$clip.txt"; echo '[1]' > "$2/$clip.json"; exit 42;;
        missing) echo TXT_ONLY > "$2/$clip.txt"; exit 0;;
    esac
fi
echo "complete:$clip" > "$2/$clip.txt"
echo '[]' > "$2/$clip.json"
STUB
chmod +x "$tmp/worker"
run() { bash "$here/run-clips.sh" "$tmp/worker" "$tmp/input" "$out" "$@" > "$tmp/stdout" 2> "$tmp/stderr"; }
for scenario in early partial missing; do
    SCENARIO=ok run problem good
    grep -Fxq 'complete:problem' "$out/problem.txt"
    if SCENARIO="$scenario" run problem good; then echo "unexpected success: $scenario" >&2; exit 1; fi
    [[ ! -e "$out/problem.txt" && ! -e "$out/problem.json" ]]
    grep -Fq 'FAILED problem' "$tmp/stderr"
    if grep -Eq 'complete:problem|INCOMPLETE|TXT_ONLY' "$tmp/stdout"; then exit 1; fi
    grep -Fxq 'complete:good' "$tmp/stdout"
    grep -Fxq 'complete:good' "$out/good.txt"
    [[ -s "$out/good.json" ]]
    if [[ $scenario == early ]]; then grep -Fq 'reader stopped' "$out/problem.progress"; fi
done
SCENARIO=ok run problem good
grep -Fxq 'complete:problem' "$tmp/stdout"
if run good good || run '../outside' || run; then echo "invalid invocation accepted" >&2; exit 1; fi
echo "Passed: successful batch, early/partial/incomplete workers, sibling results, recovery and invalid inputs."
