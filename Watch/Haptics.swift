import WatchKit

/// Wrist taps for the rest timer and ticked sets.
enum Haptics {
    enum Kind { case success, click, stop, record }

    @MainActor
    static func play(_ kind: Kind) {
        let type: WKHapticType = switch kind {
        case .success: .success
        case .click: .click
        case .stop: .stop
        case .record: .notification
        }
        WKInterfaceDevice.current().play(type)
    }
}
