/// Replace one camera input without losing a working input when the other camera is unavailable.
enum CameraInputSwitch {
    enum Outcome: Equatable { case switched, keptPrevious, noInput }

    static func replace<Input>(
        previous: Input?, candidate: Input?,
        begin: () -> Void, commit: () -> Void,
        remove: (Input) -> Void, canAdd: (Input) -> Bool, add: (Input) -> Void
    ) -> Outcome {
        guard let candidate else { return previous == nil ? .noInput : .keptPrevious }
        begin()
        defer { commit() }
        // AVFoundation may accept the candidate only after the current input is detached.
        if let previous { remove(previous) }
        if canAdd(candidate) {
            add(candidate)
            return .switched
        }
        if let previous, canAdd(previous) {
            add(previous)
            return .keptPrevious
        }
        return .noInput
    }
}
