#if os(iOS) && DEBUG
import SwiftUI
import UIKit

struct KeyboardDiagnosticsView: View {
    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { notification in
                logKeyboard("keyboard will show", notification: notification)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { notification in
                logKeyboard("keyboard did show", notification: notification)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { notification in
                logKeyboard("keyboard will hide", notification: notification)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { notification in
                logKeyboard("keyboard did hide", notification: notification)
            }
    }

    private func logKeyboard(_ name: String, notification: Notification) {
        #if DEBUG
        let userInfo = notification.userInfo ?? [:]
        let duration = userInfo[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0
        let curve = userInfo[UIResponder.keyboardAnimationCurveUserInfoKey] as? Int ?? -1
        let frame = userInfo[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect ?? .zero
        PerformanceLog.event("\(name) duration=\(duration) curve=\(curve) frame=\(Int(frame.width))x\(Int(frame.height))")
        #endif
    }
}
#endif
