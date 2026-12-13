import Foundation

public enum TrackpadGesture: String, Codable, CaseIterable, Sendable {
    case twoLeft, twoRight, twoUp, twoDown, twoDoubleTap
    case threeLeft, threeRight, threeUp, threeDown
    case fourLeft, fourRight, fourUp, fourDown
    case threeDoubleTap, fourDoubleTap, drawing

    public struct Chord: Sendable {
        public let doubleTap, left, right, up, down: TrackpadGesture
        public var options: [TrackpadGesture] { [doubleTap, left, right, up, down] }
    }
    public static let chords = [
        Chord(doubleTap: .twoDoubleTap, left: .twoLeft, right: .twoRight, up: .twoUp, down: .twoDown),
        Chord(doubleTap: .threeDoubleTap, left: .threeLeft, right: .threeRight, up: .threeUp, down: .threeDown),
        Chord(doubleTap: .fourDoubleTap, left: .fourLeft, right: .fourRight, up: .fourUp, down: .fourDown)
    ]
    public static let twoFingerSwipes: Set<Self> = [.twoLeft, .twoRight, .twoUp, .twoDown]

    public var title: String {
        switch self {
        case .twoDoubleTap: return L10n.text("两指双击")
        case .twoLeft: return L10n.text("两指左滑")
        case .twoRight: return L10n.text("两指右滑")
        case .twoUp: return L10n.text("两指上滑")
        case .twoDown: return L10n.text("两指下滑")
        case .threeLeft: return L10n.text("三指左滑")
        case .threeRight: return L10n.text("三指右滑")
        case .threeUp: return L10n.text("三指上滑")
        case .threeDown: return L10n.text("三指下滑")
        case .fourLeft: return L10n.text("四指左滑")
        case .fourRight: return L10n.text("四指右滑")
        case .fourUp: return L10n.text("四指上滑")
        case .fourDown: return L10n.text("四指下滑")
        case .threeDoubleTap: return L10n.text("三指双击")
        case .fourDoubleTap: return L10n.text("四指双击")
        case .drawing: return L10n.text("轨迹绘图")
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
    case tap(TrackpadGesture)
    case twoFingerDrawing([StrokePoint])

    public var discreteGesture: TrackpadGesture? {
        switch self {
        case .swipe(let gesture), .tap(let gesture): return gesture
        case .twoFingerDrawing: return nil
        }
    }
}

/// One decision at final lift. A change of context or a physical click cancels the entire chord.
public struct TrackpadSession {
    // Centre-to-centre distance, independent of the size of the trackpad.
    public static let defaultFingerGapMM = 22
    public static let fingerGapRangeMM = 16...27
    private var maximumDrawingFingerGapMM = defaultFingerGapMM
    private var began: Double?
    private var epoch: UInt64 = 0
    private var surfaceAspect = 1.0
    private var heightMM = 80.0
    private var cancelled = false
    private var lifting = false
    private var origins: [Int: StrokePoint] = [:]
    private var latest: [Int: StrokePoint] = [:]
    private var peak = 0
    private var previousTap: (lift: Double, center: StrokePoint, context: UInt64, fingers: Int)?
    private var stayedStill = true
    private var drawingEnabled = false
    private var onCanvas = false
    private var boundPairSwipes = Set<TrackpadGesture>()
    private var checkingSwipeLead = false
    public private(set) var committedToScroll = false
    private var pairOffset: StrokePoint?
    private var separationChangedAt: Double?
    private var path: [StrokePoint] = []
    private var swipePath: [StrokePoint] = []
    public init() {}

    public var isIdle: Bool { began == nil }
    public var isDrawingWithPair: Bool { pairOffset != nil && !cancelled }
    public static func fingersAreClose(_ contacts: [TrackpadContact], aspectRatio: Double, heightMM: Double = 80,
                                       maximumGapMM: Int = defaultFingerGapMM) -> Bool {
        guard contacts.count == 2 else { return false }
        let a = contacts[0].point, b = contacts[1].point
        let distanceMM = hypot((a.x - b.x) * aspectRatio, a.y - b.y) * heightMM
        // GKContact uses normalized Float coordinates. An exact boundary can
        // shift by one Float step when the two positions are rounded separately.
        let coordinateErrorMM = Double(Float.ulpOfOne) * hypot(aspectRatio, 1) * heightMM
        return distanceMM <= Double(maximumGapMM) + coordinateErrorMM
    }
    /// A reserved two-finger stroke that bends owns its scroll events even if
    /// the drawing is too short, incomplete or unrecognizable.
    public var shouldConsumePairScroll: Bool {
        peak == 2 && Shape.hasPronouncedBend(path, ratio: 0.09, minimum: 1.0)
    }
    public var drawingPoints: [StrokePoint] { !cancelled && pairOffset != nil ? path : [] }

    public func trailPoints(swipes: Set<TrackpadGesture>, allowDrawing: Bool) -> [StrokePoint] {
        guard !cancelled, !stayedStill else { return [] }
        if peak == 2 {
            guard pairOffset != nil else { return [] }
            if shouldConsumePairScroll { return allowDrawing ? path : [] }
        }
        guard !swipes.isEmpty, let direction = swipeDirection(minimumTravel: 0.045),
              swipes.contains(direction) else { return [] }
        return peak == 2 ? path : swipePath
    }
    public enum DrawingRejection: String {
        case fingersTooFarApart, fingersMovedApart, straightOrSmall, cancelled
    }
    private var pairRejection: DrawingRejection?
    public private(set) var lastDrawingRejection: DrawingRejection?

    public mutating func update(_ contacts: [TrackpadContact], time: Double, context: UInt64,
                                allowDrawing: Bool, pressed: Bool = false, aspectRatio: Double = 1,
                                doubleTapInterval: Double = 0.5, recordOnCanvas: Bool = false,
                                twoFingerSwipes: Set<TrackpadGesture> = [],
                                recordSwipeTrail: Bool = false, heightMM: Double = 80,
                                maximumGapMM: Int = defaultFingerGapMM) -> TrackpadStroke? {
        lastDrawingRejection = nil
        if began == nil {
            guard !contacts.isEmpty else { return nil }
            began = time
            epoch = context
            surfaceAspect = (0.8...2.5).contains(aspectRatio) ? aspectRatio : 1
            self.heightMM = heightMM
            maximumDrawingFingerGapMM = maximumGapMM
            drawingEnabled = recordOnCanvas || allowDrawing
            onCanvas = recordOnCanvas
            boundPairSwipes = twoFingerSwipes
            // A close pair may turn after any length of straight travel. Template
            // matching happens at lift and must not decide whether to collect the path.
            checkingSwipeLead = !drawingEnabled && !boundPairSwipes.isEmpty
        }
        let elapsed = time - began!
        if epoch != context || pressed || !(0...4).contains(elapsed) { cancelled = true }
        if contacts.isEmpty {
            var next = Self()
            defer { self = next }
            if peak == 2, !stayedStill {
                let bent = shouldConsumePairScroll
                if drawingEnabled, !cancelled, pairOffset != nil, validDrawing(minimumReach: 6), onCanvas || bent {
                    return .twoFingerDrawing(path)
                }
                if !cancelled, !bent, !onCanvas, pairOffset != nil, !boundPairSwipes.isEmpty,
                   let gesture = swipeDirection(), boundPairSwipes.contains(gesture) { return .swipe(gesture) }
                guard drawingEnabled, !committedToScroll || pairRejection != nil else { return nil }
                if cancelled { next.lastDrawingRejection = .cancelled }
                else if let pairRejection { next.lastDrawingRejection = pairRejection }
                else if !stayedStill { next.lastDrawingRejection = .straightOrSmall }
                return nil
            }
            guard !cancelled else { return nil }
            if (2...4).contains(peak), stayedStill, elapsed <= 0.25 {
                let center = StrokePoint(origins.values.reduce(0) { $0 + $1.x * surfaceAspect } / Double(peak),
                                         origins.values.reduce(0) { $0 + $1.y } / Double(peak))
                if let first = previousTap, first.context == context, first.fingers == peak,
                   began! >= first.lift, time - first.lift <= doubleTapInterval,
                   center.distance(to: first.center) <= 0.12 {
                    return .tap(TrackpadGesture.chords[peak - 2].doubleTap)
                }
                next.previousTap = (time, center, context, peak)
                return nil
            }
            return peak == 2 ? nil : swipeDirection().map(TrackpadStroke.swipe)
        }
        guard !cancelled else { return nil }
        guard contacts.count <= 4, contacts.allSatisfy({ (0...1).contains($0.point.x) && (0...1).contains($0.point.y) }) else {
            cancelled = true
            return nil
        }
        if contacts.count < peak { lifting = true }
        for touch in contacts {
            if let origin = origins[touch.id] {
                if stayedStill && hypot((origin.x - touch.point.x) * surfaceAspect, origin.y - touch.point.y) > 0.035 {
                    stayedStill = false
                }
            } else {
                let joiningPair = peak == 1 && contacts.count == 2 && (drawingEnabled || !boundPairSwipes.isEmpty)
                guard !lifting, elapsed <= (joiningPair ? 0.45 : 0.22) else { cancelled = true; return nil }
                origins[touch.id] = touch.point
            }
        }
        // A replacement finger, or a fifth finger added after one lifted, is a different gesture.
        let joiningPair = peak < 2 && contacts.count == 2
        if contacts.count > peak { swipePath.removeAll(keepingCapacity: true) }
        peak = max(peak, contacts.count)
        guard origins.count == peak else { cancelled = true; return nil }
        if !lifting {
            for touch in contacts { latest[touch.id] = touch.point }
            if recordSwipeTrail, peak >= 3, swipePath.count < 1024 {
                let scale = 100 / Double(peak)
                let center = StrokePoint(contacts.reduce(0) { $0 + $1.point.x } * scale * surfaceAspect,
                                         contacts.reduce(0) { $0 + $1.point.y } * scale)
                if swipePath.last.map({ $0.distance(to: center) > 0.25 }) ?? true { swipePath.append(center) }
            }
        }
        if peak > 2 { pairOffset = nil }
        if (drawingEnabled || !boundPairSwipes.isEmpty), peak == 2, contacts.count == 2 {
            updatePair(contacts, joining: joiningPair, time: time)
        }
        return nil
    }

    private mutating func appendPoint(_ point: StrokePoint) {
        if path.last.map({ $0.distance(to: point) > 0.25 }) ?? true { path.append(point) }
        if path.count > 1024 { cancelled = true }
    }

    private mutating func updatePair(_ contacts: [TrackpadContact], joining: Bool, time: Double) {
        guard joining || pairOffset != nil else { return }
        // Calibration already includes the margin. One out-of-range frame
        // ends eligibility until lift, even if the fingers come back together.
        guard Self.fingersAreClose(contacts, aspectRatio: surfaceAspect, heightMM: heightMM,
                                   maximumGapMM: maximumDrawingFingerGapMM) else {
            pairRejection = joining ? .fingersTooFarApart : .fingersMovedApart
            pairOffset = nil
            committedToScroll = !shouldConsumePairScroll
            return
        }
        guard !lifting else { return }
        // Device frame order may change. Measure the same finger-to-finger vector in physical units.
        let (a, b) = contacts[0].id < contacts[1].id ? (contacts[0].point, contacts[1].point) : (contacts[1].point, contacts[0].point)
        let offset = StrokePoint((b.x - a.x) * surfaceAspect, b.y - a.y)
        if joining { pairOffset = offset }
        guard let initial = pairOffset else { return }
        let tolerance = min(0.16, max(0.10, 0.75 * hypot(initial.x, initial.y)))
        // Only tolerate brief changes of the relative vector within the limit.
        if initial.distance(to: offset) > tolerance {
            if let since = separationChangedAt {
                if time - since >= 0.055 {
                    pairRejection = .fingersMovedApart
                    pairOffset = nil
                    committedToScroll = !shouldConsumePairScroll
                }
            } else { separationChangedAt = time }
            return
        }
        separationChangedAt = nil
        let center = StrokePoint((a.x + b.x) * 50 * surfaceAspect, (a.y + b.y) * 50)
        appendPoint(center)
        guard checkingSwipeLead, let start = path.first,
              start.distance(to: center) * heightMM / 100 >= 6 else { return }
        // Swipe-only bindings can release an unbound vertical scroll before lift.
        checkingSwipeLead = false
        let dy = center.y - start.y
        if abs(center.x - start.x) * 6 <= abs(dy),
           !boundPairSwipes.contains(dy > 0 ? .twoDown : .twoUp), !shouldConsumePairScroll {
            pairOffset = nil
            committedToScroll = true
        }
    }

    private func validDrawing(minimumReach: Double = 12) -> Bool {
        guard path.count >= 3, let first = path.first else { return false }
        return path.contains { first.distance(to: $0) >= minimumReach }
    }

    private func swipeDirection(minimumTravel: Double = 0.12) -> TrackpadGesture? {
        guard (2...4).contains(peak) else { return nil }
        let chord = TrackpadGesture.chords[peak - 2]
        var direction: TrackpadGesture?
        for (id, origin) in origins {
            guard let end = latest[id] else { return nil }
            // Compare length and direction in physical units of trackpad height on both axes.
            let dx = (end.x - origin.x) * surfaceAspect, dy = end.y - origin.y
            let next: TrackpadGesture
            if abs(dx) >= minimumTravel && abs(dx) >= abs(dy) * 1.6 {
                next = dx > 0 ? chord.right : chord.left
            } else if abs(dy) >= minimumTravel && abs(dy) >= abs(dx) * 1.6 {
                next = dy > 0 ? chord.down : chord.up
            } else { return nil }
            if let direction, direction != next { return nil }
            direction = next
        }
        return direction
    }
}
