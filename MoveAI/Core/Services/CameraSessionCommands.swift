import Foundation

/// All changes to the camera graph are submitted on the main actor. An async start or stop
/// holds its place until AVFoundation returns; a later configuration cannot overtake it.
@MainActor
final class CameraSessionCommands {
    private var tail: Task<Void, Never>?
    private let runningQueue = DispatchQueue(label: "MoveAI.camera.running", qos: .userInitiated)

    @discardableResult
    func enqueue(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let previous = tail
        let task = Task { @MainActor in
            await previous?.value
            await operation()
        }
        tail = task
        return task
    }

    /// Read the actual state when the command executes, not when a button is tapped.
    /// Must be awaited inside enqueue, just like configuration. Never blocks the UI thread.
    func setRunning(_ wanted: Bool, isRunning: @escaping @Sendable () -> Bool,
                    start: @escaping @Sendable () -> Void, stop: @escaping @Sendable () -> Void) async -> Bool {
        await withCheckedContinuation { continuation in
            runningQueue.async {
                if wanted != isRunning() {
                    if wanted { start() } else { stop() }
                }
                continuation.resume(returning: isRunning())
            }
        }
    }
}
