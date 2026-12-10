import AppKit
import GestureCore
import TrackpadBridge

/// Main-thread lifecycle and recognition. Device callbacks copy their short-lived frame before returning.
@MainActor
final class TrackpadInput {
    enum Status { case idle, listening, noDevice, unsupported }
    private(set) var status = Status.idle
    private var generation = 0
    private var session = TrackpadSession()
    private var epoch: UInt64 = 0
    private var changedAt = ProcessInfo.processInfo.systemUptime
    var allowDrawing = false
    var onStroke: ((TrackpadStroke) -> Void)?

    func invalidate() {
        epoch &+= 1
        changedAt = ProcessInfo.processInfo.systemUptime
    }

    func start() {
        guard status == .idle else { return }
        let token = generation
        let result = GKStartTrackpad { [weak self] buffer, count, time, aspectRatio in
            let touches = UnsafeBufferPointer(start: buffer, count: Int(count)).map {
                TrackpadContact(Int($0.id), Double($0.x), Double($0.y))
            }
            let arrived = ProcessInfo.processInfo.systemUptime
            let pressed = CGEventSource.buttonState(.combinedSessionState, button: .left)
                || CGEventSource.buttonState(.combinedSessionState, button: .right)
            DispatchQueue.main.async {
                guard let self, self.generation == token, self.status == .listening else { return }
                let stale = arrived < self.changedAt || ProcessInfo.processInfo.systemUptime - arrived > 0.3
                if let stroke = self.session.update(touches, time: time, context: self.epoch,
                                                    allowDrawing: self.allowDrawing, pressed: pressed || stale, aspectRatio: aspectRatio) {
                    self.onStroke?(stroke)
                }
            }
        }
        switch result {
        case GKReady: status = .listening
        case GKNoDevice: status = .noDevice
        default: status = .unsupported
        }
        diagnostics.record("trackpad.source", ["status": String(describing: status)])
    }

    func stop() {
        guard status != .idle else { return }
        generation += 1
        GKStopTrackpad()
        status = .idle
        session = TrackpadSession()
        invalidate()
    }
}

/// These preferences are implementation details of macOS. Missing values are unknown.
struct TrackpadPreferences: Equatable {
    let trackpad: [String: Int]
    let dock: [String: Bool]

    static func read() -> Self {
        let axes = ["TrackpadThreeFingerDrag", "TrackpadThreeFingerHorizSwipeGesture", "TrackpadThreeFingerVertSwipeGesture",
                    "TrackpadFourFingerHorizSwipeGesture", "TrackpadFourFingerVertSwipeGesture"]
        let flags = ["showMissionControlGestureEnabled", "showAppExposeGestureEnabled"]
        func numbers(_ keys: [String], domain: String) -> [String: Int] {
            var result: [String: Int] = [:]
            for key in keys {
                if let number = CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? NSNumber {
                    result[key] = number.intValue
                }
            }
            return result
        }
        return Self(trackpad: numbers(axes, domain: "com.apple.AppleMultitouchTrackpad"),
                    dock: numbers(flags, domain: "com.apple.dock").mapValues { $0 != 0 })
    }

    enum Use: Equatable { case occupied(String), unknown, free }

    func use(of gesture: TrackpadGesture) -> Use {
        guard gesture != .drawing else { return .free }
        let prefix: String
        switch gesture {
        case .threeLeft, .threeRight, .threeUp, .threeDown: prefix = "TrackpadThreeFinger"
        default: prefix = "TrackpadFourFinger"
        }
        if prefix == "TrackpadThreeFinger" {
            guard let drag = trackpad["TrackpadThreeFingerDrag"] else { return .unknown }
            if drag != 0 { return .occupied(L10n.text("三指拖移")) }
        }
        let axis: String, feature: String, enabled: Bool?
        switch gesture {
        case .threeLeft, .threeRight, .fourLeft, .fourRight:
            axis = "Horiz"; feature = L10n.text("切换空间或页面"); enabled = nil
        case .threeUp, .fourUp:
            axis = "Vert"; feature = L10n.text("调度中心"); enabled = dock["showMissionControlGestureEnabled"]
        default:
            axis = "Vert"; feature = L10n.text("显示当前应用的窗口"); enabled = dock["showAppExposeGestureEnabled"]
        }
        guard let value = trackpad[prefix + axis + "SwipeGesture"] else { return .unknown }
        guard (0...2).contains(value) else { return .unknown }
        if value == 0 || enabled == false { return .free }
        // The axis preference can be shared by both vertical directions. Without the per-direction
        // Dock flag we cannot tell which one is enabled.
        if axis == "Vert" && enabled == nil { return .unknown }
        return .occupied(feature)
    }
}
