"""Builds a throwaway Swift package from the app's own sources, for Linux. See run.sh."""
import hashlib
import pathlib
import re
import shutil
import struct
import sys

here = pathlib.Path(__file__).resolve().parent
repo = here.parent.parent
app = repo / "MoveAI"
tests = repo / "MoveAITests"
out = pathlib.Path(sys.argv[1])
sources = out / "Sources/MoveAI"
test_sources = out / "Tests/MoveAITests"


def lines(name):
    return [line for line in (here / name).read_text().splitlines() if line and not line.startswith("#")]


def between(text, start, end):
    return text[text.index(start):text.index(end)]


def write(path, text):
    # An unchanged file keeps its date, so that the next run builds only what changed.
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.exists() or path.read_text() != text:
        path.write_text(text)
    written.add(path)


written = set()
modules = sorted(p.name for p in (here / "stubs").iterdir() if p.name != "MoveAI")
for stub in (here / "stubs").rglob("*.swift"):
    write(out / "Sources" / stub.relative_to(here / "stubs"), stub.read_text())

for name in lines("sources.txt"):
    path = app / name
    for file in sorted(path.glob("*.swift")) if path.is_dir() else [path]:
        write(sources / file.name, file.read_text())

# The parts of two Apple-only files that are plain arithmetic.
figure = (app / "Features/Coaching/PoseFigure.swift").read_text()
write(sources / "PoseFigureMath.swift",
      "import CoreGraphics\n" + between(figure, "struct PoseProjection", "/// The body drawn over a video"))
video = (app / "Core/Utilities/VideoProcessingHelpers.swift").read_text()
write(sources / "VideoShape.swift", "import CoreGraphics\nextension VideoProcessingHelpers {\n"
      + between(video, "    public static func displayAspectRatio(naturalSize:", "    /// Displayed width / height of the first video track") + "}\n")

for name in lines("tests.txt"):
    text = (tests / name).read_text()
    if re.search(r"^@MainActor\s*\n(final )?class", text, re.M):
        # XCTest on Linux can't call a main-actor test that isn't async.
        text = re.sub(r"(func test\w+\(\)) (throws )?\{", lambda m: f"{m[1]} async {m[2] or ''}{{", text)
    if name.endswith("PoseCacheManager.swift"):
        # Foundation on Linux already has this, and has no app bundles to search.
        text = text.replace(between(text, "extension CGPoint: Codable", "/// Manages caching"), "")
        text = text.replace("[Bundle.main] + Bundle.allBundles + Bundle.allFrameworks", "[Bundle]()")
    write(test_sources / pathlib.Path(name).name, text)

for old in [*out.glob("Sources/**/*.swift"), *out.glob("Tests/**/*.swift")]:
    if old not in written:
        old.unlink()



def display_shape(movie):
    """Displayed width / height, from the track header of the first track with a picture."""
    def boxes(data):
        at = 0
        while at + 8 <= len(data):
            size, kind = struct.unpack(">I4s", data[at:at + 8])
            head = 8
            if size == 1:
                size, head = struct.unpack(">Q", data[at + 8:at + 16])[0], 16
            if size < head:
                return
            yield kind, data[at + head:at + size]
            at += size

    for track in (body for kind, body in boxes(dict(boxes(movie))[b"moov"]) if kind == b"trak"):
        header = dict(boxes(track))[b"tkhd"][-44:]
        a, b = struct.unpack(">ii", header[:8])
        width, height = struct.unpack(">II", header[36:])
        if width and height:
            return height / width if abs(b) > abs(a) else width / height
    raise ValueError("no picture track")


# The saved poses as they are, and each video as one line of text: its shape and its hash.
data = tests / "TestVideos"
for file in data.rglob("*"):
    target = out / "TestVideos" / file.relative_to(data)
    if file.suffix in (".json", ".csv"):
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(file, target)
    elif file.suffix.lower() == ".mov":
        movie = file.read_bytes()
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(f"{display_shape(movie)} {hashlib.sha256(movie).hexdigest()}")

names = ", ".join(f'"{m}"' for m in modules)
write(out / "Package.swift", f"""// swift-tools-version:5.9
import PackageDescription
let quiet: [SwiftSetting] = [.unsafeFlags(["-suppress-warnings"])]
let apple = [{names}]
let package = Package(name: "MoveAI", targets: apple.map {{ name in
    .target(name: name, dependencies: ["CoreGraphics", "os", "CryptoKit"].contains(name) ? [] : ["CoreGraphics"])
}} + [
    .target(name: "MoveAI", dependencies: apple.map {{ .init(stringLiteral: $0) }}, swiftSettings: quiet),
    .testTarget(name: "MoveAITests", dependencies: ["MoveAI"] + apple.map {{ .init(stringLiteral: $0) }}, swiftSettings: quiet),
])
""")
