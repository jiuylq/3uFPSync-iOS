import SwiftUI
import UIKit

/// Haptic feedback kinds used by the app. Mirrors the iOS 17
/// `SensoryFeedback` values we rely on so call sites work on iOS 16 too.
enum HapticFeedbackKind {
    case selection
    case success
    case error
}

extension View {
    /// Plays haptic feedback with `sensoryFeedback` on iOS 17+, and with
    /// UIKit feedback generators on iOS 16.
    @ViewBuilder
    func hapticFeedback(_ feedback: HapticFeedbackKind, trigger: some Equatable) -> some View {
        if #available(iOS 17.0, *) {
            switch feedback {
            case .selection:
                sensoryFeedback(.selection, trigger: trigger)
            case .success:
                sensoryFeedback(.success, trigger: trigger)
            case .error:
                sensoryFeedback(.error, trigger: trigger)
            }
        } else {
            onChange(of: trigger) { _ in
                switch feedback {
                case .selection:
                    UISelectionFeedbackGenerator().selectionChanged()
                case .success:
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                case .error:
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
        }
    }
}
