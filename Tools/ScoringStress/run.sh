#!/usr/bin/env bash
# Runs made-up squats with known answers through the app's SquatAnalyzer. No Xcode or video needed.
#   bash Tools/ScoringStress/run.sh                      the open findings
#   bash Tools/ScoringStress/run.sh path/to/mine.py      your own cases (import synth)
#   WEB_DIR=/path/to/web/checkout bash ...               also run the web engine (needs Node)
# Linux needs a Swift 6 toolchain, or Docker running (uses swift:6.0-noble). A Mac needs its Swift tools.
# It builds from the app's own sources, so it tests whatever branch is checked out.
set -euo pipefail
H="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$H/../.." && pwd)"
export STRESS_OUT="${STRESS_OUT:-${TMPDIR:-/tmp}/scoringstress}"; P="$STRESS_OUT/pkg"; S="$P/Sources/MoveAI"
rm -rf "$S"; mkdir -p "$S"
python3 - "$ROOT" "$S" <<'PY'
import re, sys
root, out = sys.argv[1:]
drop = re.compile(r'^import (CoreGraphics|Vision|UIKit|ImageIO)$', re.M)
for name in open(f'{root}/scripts/linux-squat-tests/files.txt').read().split():
    open(f"{out}/{name.split('/')[-1]}", 'w').write(drop.sub('', open(f'{root}/MoveAI/Core/{name}').read()))
stubs = open(f'{root}/scripts/linux-squat-tests/run.sh').read()
def stub(name): return re.search(name + r"\.swift\" <<'SW'\n(.*?)\nSW\n", stubs, re.S).group(1)
open(f'{out}/VisionStub.swift', 'w').write(stub('VisionStub') + '\n')
open(f'{out}/TransformStub.swift', 'w').write('#if os(Linux)\n' + stub('CGAffineTransformStub') + '\n#endif\n')
video = open(f'{root}/MoveAI/Core/Utilities/VideoProcessingHelpers.swift').read()
a = video.index('    public static func displayAspectRatio(naturalSize:'); b = video.index('    /// Displayed width / height of the first video track')
open(f'{out}/Shape.swift', 'w').write('import Foundation\npublic enum VideoProcessingHelpers {\n' + video[a:b].rstrip() + '\n}\n')
PY
cp "$H/main.swift" "$S/main.swift"
cat > "$P/Package.swift" <<'SW'
// swift-tools-version:5.9
import PackageDescription
let package = Package(name: "MoveAI", targets: [.executableTarget(name: "MoveAI", swiftSettings: [.unsafeFlags(["-suppress-warnings"])])])
SW
if command -v swift >/dev/null; then
  swift build -c release --package-path "$P" >&2
else
  docker run --rm -v "$P":/pkg -w /pkg swift:6.0-noble swift build -c release --static-swift-stdlib >&2
fi
export STRESS_BIN="$P/.build/release/MoveAI"
PYTHONPATH="$H" python3 "${1:-$H/known_issues.py}"
