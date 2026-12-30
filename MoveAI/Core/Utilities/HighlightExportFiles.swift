import Foundation

/// Only the exporter can create one of these. Raw session URLs never enter the cleanup path.
final class HighlightExportFile: Sendable {
    let url: URL

    fileprivate init(_ url: URL) { self.url = url }

    /// A selected activity can fail or be cancelled while the share sheet stays open.
    /// Keep the file in that case so the person can pick another destination.
    func activityDidFinish(hasSelectedActivity: Bool, completed: Bool) {
        if completed || !hasSelectedActivity { finish() }
    }

    /// Safe to call more than once.
    func finish() { HighlightExportFiles.removeRegularFile(url) }

    // Covers export errors, a cancelled handoff and a dismissed/unpresented share sheet.
    deinit { finish() }
}

struct HighlightExportFiles {
    static let shared = HighlightExportFiles(temporaryDirectory: FileManager.default.temporaryDirectory)
    let temporaryDirectory: URL

    private var directory: URL {
        temporaryDirectory.appendingPathComponent("MoveAI-HighlightExports", isDirectory: true)
    }

    func makeExport(for movement: MovementType) throws -> HighlightExportFile {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let name = Self.prefix(for: movement) + UUID().uuidString + ".mp4"
        return HighlightExportFile(directory.appendingPathComponent(name))
    }

    /// Run once at application launch (no live shares yet), and on explicit Delete Everything.
    /// Older releases used the top level of tmp and an eight-character UUID prefix.
    func removeLeftovers() {
        for (folder, legacy) in [(directory, false), (temporaryDirectory, true)] {
            guard let values = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  values.isDirectory == true, values.isSymbolicLink != true,
                  let files = try? FileManager.default.contentsOfDirectory(at: folder,
                      includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else { continue }
            for file in files where Self.matchesExportName(file.lastPathComponent, legacy: legacy) {
                Self.removeRegularFile(file)
            }
        }
    }

    private static func prefix(for movement: MovementType) -> String {
        "MoveAI-" + movement.rawValue.replacingOccurrences(of: "_", with: "-") + "-"
    }

    private static func matchesExportName(_ name: String, legacy: Bool) -> Bool {
        guard name.hasSuffix(".mp4"),
              let start = MovementType.allCases.map({ prefix(for: $0) }).first(where: { name.hasPrefix($0) })
        else { return false }
        let id = String(name.dropFirst(start.count).dropLast(4))
        if legacy {
            return id.utf8.count == 8 && id.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) }
        }
        return UUID(uuidString: id)?.uuidString == id
    }

    fileprivate static func removeRegularFile(_ url: URL) {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink != true else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
