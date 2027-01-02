import Foundation

/// Camera authorization is not just a Boolean: denied and restricted access
/// cannot be changed by asking the system to show the first-use prompt again.
enum CameraAccess: Equatable {
    case notDetermined, authorized, denied, restricted

    enum Prompt: Equatable { case allow, settings, unavailable }
    var prompt: Prompt? {
        switch self {
        case .notDetermined: return .allow
        case .denied: return .settings
        case .restricted: return .unavailable
        case .authorized: return nil
        }
    }
}

/// Drives permission and visibility independently of AVFoundation. Foreground
/// refreshes never request system permission; only opening or an explicit retry
/// can do that. The hardware changes are queued by CameraService.
struct CameraPermissionFlow {
    enum Action: Equatable { case request, setup, stop }

    private(set) var access: CameraAccess
    private(set) var wantsCamera = false
    private(set) var isRequesting = false

    init(access: CameraAccess) { self.access = access }

    mutating func open(current: CameraAccess) -> Action? {
        wantsCamera = true
        return update(current, mayRequest: true, retrySetup: true)
    }

    mutating func foreground(current: CameraAccess) -> Action? {
        update(current, mayRequest: false, retrySetup: false)
    }

    mutating func authorizationCompleted(current: CameraAccess) -> Action? {
        isRequesting = false
        return update(current, mayRequest: false, retrySetup: false)
    }

    mutating func close() {
        wantsCamera = false
    }

    private mutating func update(_ current: CameraAccess, mayRequest: Bool, retrySetup: Bool) -> Action? {
        let previous = access
        access = current
        guard wantsCamera else { return nil }

        if current == .authorized {
            return previous != .authorized || retrySetup ? .setup : nil
        }
        if previous == .authorized { return .stop }
        if current == .notDetermined && mayRequest && !isRequesting {
            isRequesting = true
            return .request
        }
        return nil
    }
}
