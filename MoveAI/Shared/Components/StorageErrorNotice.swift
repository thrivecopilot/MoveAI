import SwiftUI

/// A persistent, nonmodal message. A screen or sheet becoming inactive never
/// acknowledges it. The manager is the single source of truth across screens.
private struct StorageErrorNotice: ViewModifier {
    @ObservedObject var sessionManager: SessionManager
    let isVisible: Bool

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            if isVisible && (sessionManager.lastStorageError != nil || sessionManager.nextPendingSave != nil) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Storage problem")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        if let message = sessionManager.lastStorageError {
                            Button("OK") { sessionManager.acknowledgeStorageError(message) }
                                .font(.headline)
                                .frame(minWidth: 44, minHeight: 44)
                                .accessibilityIdentifier("StorageError.dismiss")
                        }
                    }
                    if let message = sessionManager.lastStorageError {
                        Text(message)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("StorageError.message")
                    }
                    if let clip = sessionManager.nextPendingSave {
                        Text("Not fully saved: \(clip.displayName), \(clip.formattedDate). Keep the app open until it saves.")
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("StorageError.pendingClip")
                        Button("Retry Save") { sessionManager.retrySave(for: clip.id) }
                            .font(.headline)
                            .frame(minHeight: 44)
                            .accessibilityLabel("Retry saving \(clip.displayName) from \(clip.formattedDate)")
                            .accessibilityIdentifier("StorageError.retry")
                    }
                }
                .foregroundStyle(CoachTheme.Palette.ink)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(CoachTheme.Palette.tile)
                .overlay(alignment: .bottom) { Rectangle().fill(CoachTheme.Palette.line).frame(height: 1) }
            }
        }
    }
}

extension View {
    /// Use on the visible screen or presentation, outside its existing accessibility root.
    func storageErrorNotice(_ sessionManager: SessionManager, isVisible: Bool = true) -> some View {
        modifier(StorageErrorNotice(sessionManager: sessionManager, isVisible: isVisible))
    }
}
