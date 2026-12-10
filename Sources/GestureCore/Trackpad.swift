import Foundation

public enum TrackpadGesture: String, Codable, CaseIterable, Sendable {
    case threeLeft, threeRight, threeUp, threeDown
    case fourLeft, fourRight, fourUp, fourDown
    case drawing

    public var title: String {
        switch self {
        case .threeLeft: return L10n.text("三指左滑")
        case .threeRight: return L10n.text("三指右滑")
        case .threeUp: return L10n.text("三指上滑")
        case .threeDown: return L10n.text("三指下滑")
        case .fourLeft: return L10n.text("四指左滑")
        case .fourRight: return L10n.text("四指右滑")
        case .fourUp: return L10n.text("四指上滑")
        case .fourDown: return L10n.text("四指下滑")
        case .drawing: return L10n.text("单指绘图")
        }
    }
}

/// Coordinates span 0...1, with the origin at the top left. IDs live for one touch.
public struct TrackpadContact: Sendable {
    public let id: Int
    public let point: StrokePoint
    public init(_ id: Int, _ x: Double, _ y: Double) {
        self.id = id
        point = StrokePoint(x, y)
    }
}

public enum TrackpadStroke: Equatable {
    case swipe(TrackpadGesture)
    case drawing([StrokePoint])
}

/// One decision at final lift. A change of context or a physical click cancels the entire chord.
public struct TrackpadSession {
    private var began: Double?
    private var epoch: UInt64 = 0
    private var cancelled = false
    private var lifting = false
    private var origins: [Int: StrokePoint] = [:]
    private var latest: [Int: StrokePoint] = [:]
    private var peak = 0
    private var canDraw = false
    private var armed = false
    private var path: [StrokePoint] = []
    public init() {}

    public mutating func update(_ contacts: [TrackpadContact], time: Double, context: UInt64,
                                allowDrawing: Bool, pressed: Bool = false, aspectRatio: Double = 1) -> TrackpadStroke? {
        if began == nil {
            guard !contacts.isEmpty else { return nil }
            began = time
            epoch = context
            canDraw = allowDrawing && contacts.count == 1 && contacts[0].point.y <= 0.15
        }
        let elapsed = time - began!
        if epoch != context || pressed || !(0...4).contains(elapsed) { cancelled = true }
        if contacts.isEmpty {
            defer { self = Self() }
            return cancelled ? nil : result()
        }
        guard !cancelled else { return nil }
        guard contacts.count <= 4, contacts.allSatisfy({ (0...1).contains($0.point.x) && (0...1).contains($0.point.y) }) else {
            cancelled = true
            return nil
        }
        if contacts.count < peak { lifting = true }
        if contacts.count > 1 { canDraw = false }
        for touch in contacts {
            if origins[touch.id] == nil {
                guard !lifting, elapsed <= 0.22 else { cancelled = true; return nil }
                origins[touch.id] = touch.point
            }
        }
        // A replacement finger, or a fifth finger added after one lifted, is a different gesture.
        peak = max(peak, contacts.count)
        guard origins.count == peak else { cancelled = true; return nil }
        if !lifting {
            for touch in contacts { latest[touch.id] = touch.point }
        }
        if canDraw, let touch = contacts.first, let origin = origins[touch.id] {
            if !armed {
                if origin.distance(to: touch.point) > 0.025 { canDraw = false }
                else if elapsed >= 0.4 {
                    armed = true
                    path = [StrokePoint(touch.point.x * 100 * aspectRatio, touch.point.y * 100)]
                }
            } else {
                let p = StrokePoint(touch.point.x * 100 * aspectRatio, touch.point.y * 100)
                if path.last!.distance(to: p) > 0.25 { path.append(p) }
                if path.count > 1024 { cancelled = true }
            }
        }
        return nil
    }

    private func result() -> TrackpadStroke? {
        if peak == 1 {
            guard canDraw, armed, path.count >= 4, let start = path.first,
                  path.contains(where: { start.distance(to: $0) >= 12 }) else { return nil }
            return .drawing(path)
        }
        guard peak == 3 || peak == 4 else { return nil }
        var direction: TrackpadGesture?
        for (id, origin) in origins {
            guard let end = latest[id] else { return nil }
            let dx = end.x - origin.x, dy = end.y - origin.y
            let next: TrackpadGesture
            if abs(dx) >= 0.12 && abs(dx) >= abs(dy) * 1.6 {
                next = dx > 0 ? (peak == 3 ? .threeRight : .fourRight) : (peak == 3 ? .threeLeft : .fourLeft)
            } else if abs(dy) >= 0.12 && abs(dy) >= abs(dx) * 1.6 {
                next = dy > 0 ? (peak == 3 ? .threeDown : .fourDown) : (peak == 3 ? .threeUp : .fourUp)
            } else { return nil }
            if let direction, direction != next { return nil }
            direction = next
        }
        return direction.map(TrackpadStroke.swipe)
    }
}
