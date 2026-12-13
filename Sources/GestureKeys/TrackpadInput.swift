import AppKit
import GestureCore
import TrackpadBridge

struct FingerGapCalibration {
    let measuredMM: Int

    var limitMM: Int {
        let range = TrackpadSession.fingerGapRangeMM
        return min(range.upperBound, max(range.lowerBound, measuredMM + 3))
    }
}

/// One deliberate, stationary two-finger hold. Discard the samples on lift.
private struct FingerGapMeasurement {
    private var start: (time: Double, a: TrackpadContact, b: TrackpadContact)?
    private var samples: [Double] = []
    private var invalid = false
    private var lastPairTime: Double?

    mutating func sample(_ contacts: [TrackpadContact], time: Double, aspect: Double, height: Double, pressed: Bool) {
        if contacts.count < 2 && start == nil { return }
        if pressed || contacts.count > 2 { invalid = true }
        guard contacts.count == 2, !invalid else { return }
        let (a, b) = contacts[0].id < contacts[1].id ? (contacts[0], contacts[1]) : (contacts[1], contacts[0])
        func mm(_ p: TrackpadContact, _ q: TrackpadContact) -> Double {
            hypot((p.point.x - q.point.x) * aspect, p.point.y - q.point.y) * height
        }
        let gap = mm(a, b)
        guard (9...28).contains(gap) else { invalid = true; return }
        if let start {
            guard start.a.id == a.id, start.b.id == b.id, mm(a, start.a) <= 3, mm(b, start.b) <= 3 else {
                invalid = true
                return
            }
        } else { start = (time, a, b) }
        lastPairTime = time
        if samples.count < 128 { samples.append(gap) }
    }

    var attempted: Bool { start != nil || invalid }
    var calibration: FingerGapCalibration? {
        guard !invalid, let start, let lastPairTime, lastPairTime - start.time >= 0.4, samples.count >= 5 else { return nil }
        let median = samples.sorted()[samples.count / 2]
        return FingerGapCalibration(measuredMM: Int(median.rounded()))
    }
}

/// Main-thread lifecycle and recognition. Device callbacks copy their short-lived frame before returning.
@MainActor
final class TrackpadInput {
    enum Status { case idle, listening, noDevice, unsupported }
    enum TrailUpdate { case points([StrokePoint]), finished, cancelled }
    private(set) var status = Status.idle
    private var retryAt: TimeInterval?
    private var retryDelay: TimeInterval = 1
    private var generation = 0
    private var session = TrackpadSession()
    private var epoch: UInt64 = 0
    private var changedAt = ProcessInfo.processInfo.systemUptime
    var hasActiveTouch: Bool { !session.isIdle }
    var scrollGate: TrackpadScrollGate?
    private var contactID: Double?
    private var rightButtonDown = false
    private var mouseOwnsTouch = false
    var allowDrawing = false
    var twoFingerSwipes = Set<TrackpadGesture>()
    var onStroke: ((TrackpadStroke) -> Void)?
    private var measurement = FingerGapMeasurement()
    var onFingerGapMeasured: ((FingerGapCalibration?) -> Void)? {
        didSet { measurement = FingerGapMeasurement() }
    }
    var onTrail: ((TrailUpdate) -> Void)?
    private var trailSwipes = Set<TrackpadGesture>()
    private var showsDrawingTrail = false
    private var trailPointer: NSPoint?
    private var trailProjection: (origin: StrokePoint, scale: Double)?
    private var lastTrailFrame: (time: Double, count: Int)?

    weak var editorCanvas: StrokeCanvasView?
    private weak var recordingCanvas: StrokeCanvasView?
    func isRecording(on canvas: StrokeCanvasView) -> Bool { recordingCanvas === canvas }
    private var rejectionTimes: [TrackpadSession.DrawingRejection: TimeInterval] = [:]

    // A consumed right down may never appear in combinedSessionState. Keep the
    // entire contact sequence cancelled even if up arrives before the last frame.
    func rightButtonChanged(_ down: Bool) {
        rightButtonDown = down
        guard down else { return }
        if !session.isIdle { mouseOwnsTouch = true }
        recordingCanvas?.clearTrackpadInk()
        endTrail(.cancelled)
    }

    func invalidate(newDevice: Bool = false) {
        scrollGate?.invalidate(newDevice: newDevice)
        recordingCanvas?.clearTrackpadInk()
        recordingCanvas = nil
        trailPointer = nil
        endTrail(.cancelled)
        epoch &+= 1
        changedAt = ProcessInfo.processInfo.systemUptime
    }

    func configureTrail(swipes: Set<TrackpadGesture>, drawing: Bool) {
        guard swipes != trailSwipes || drawing != showsDrawingTrail else { return }
        trailSwipes = swipes
        showsDrawingTrail = drawing
        endTrail(.cancelled)
    }

    func start(now: TimeInterval = ProcessInfo.processInfo.systemUptime,
               connect: (@escaping GKFrameHandler) -> GKTrackpadStatus = GKStartTrackpad) {
        // Wake can precede the built-in device. AppModel's regular permission refresh
        // calls start again while input is wanted, including without a foreground change.
        guard status == .idle || retryAt.map({ now >= $0 }) == true else { return }
        generation += 1
        let token = generation
        // The C bridge serializes callbacks. Sample the pointer at touchdown, before the
        // main queue can see a later pointer position inside the canvas.
        var deviceContactID: Double?
        var gapAtTouchdown = TrackpadSession.defaultFingerGapMM
        var previousCount = 0
        let scroll = scrollGate
        let result = connect { [weak self] buffer, count, time, aspectRatio, heightMM in
            let touches = UnsafeBufferPointer(start: buffer, count: Int(count)).map {
                TrackpadContact(Int($0.id), Double($0.x), Double($0.y))
            }
            let touchdownPointer = count > 0 && deviceContactID == nil ? NSEvent.mouseLocation : nil
            if deviceContactID == nil, count > 0 {
                deviceContactID = time
                gapAtTouchdown = scroll?.maximumFingerGapMM ?? TrackpadSession.defaultFingerGapMM
            }
            let gap = gapAtTouchdown
            if let id = deviceContactID, previousCount < 2, count == 2 {
                if TrackpadSession.fingersAreClose(touches, aspectRatio: aspectRatio, heightMM: heightMM, maximumGapMM: gap) { scroll?.begin(id) }
                else { scroll?.beginScroll(id) }
            }
            previousCount = Int(count)
            if count == 0 { deviceContactID = nil }
            let arrived = ProcessInfo.processInfo.systemUptime
            let pressed = CGEventSource.buttonState(.combinedSessionState, button: .left)
                || CGEventSource.buttonState(.combinedSessionState, button: .right)
                || CGEventSource.buttonState(.hidSystemState, button: .right)
            DispatchQueue.main.async {
                guard let self, self.generation == token, self.status == .listening else { return }
                let stale = arrived < self.changedAt || ProcessInfo.processInfo.systemUptime - arrived > 0.3
                self.receive(touches, time: time, pressed: pressed || stale, aspectRatio: aspectRatio, pointer: touchdownPointer,
                             heightMM: heightMM, maximumGapMM: gap)
            }
        }
        let previous = status
        switch result {
        case GKReady: status = .listening
        case GKNoDevice: status = .noDevice
        default: status = .unsupported
        }
        if result == GKNoDevice || result == GKStartFailed {
            retryAt = now + retryDelay
            retryDelay = min(30, retryDelay * 2)
        } else {
            retryAt = nil
        }
        if status != previous {
            diagnostics.record("trackpad.source", ["status": String(describing: status)])
        }
    }

    func receive(_ touches: [TrackpadContact], time: Double, pressed: Bool, aspectRatio: Double, pointer: NSPoint?,
                 heightMM: Double = 80, maximumGapMM: Int = TrackpadSession.defaultFingerGapMM) {
        if session.isIdle, !touches.isEmpty {
            contactID = time
            trailPointer = pointer
        }
        if rightButtonDown { mouseOwnsTouch = true }
        let measuring = onFingerGapMeasured != nil
        if measuring && !touches.isEmpty {
            measurement.sample(touches, time: time, aspect: aspectRatio, height: heightMM, pressed: pressed || mouseOwnsTouch)
        }
        let wasPair = session.isDrawingWithPair
        let wasScrolling = session.committedToScroll
        let curvedPair = touches.isEmpty && session.shouldConsumePairScroll
        if session.isIdle, (1...2).contains(touches.count), let pointer, let canvas = editorCanvas {
            let inside = canvas.canStartTrackpadDrawing(at: pointer)
            recordingCanvas = inside ? canvas : nil
            canvas.noteScrollOrigin(onCanvas: inside)
        }
        let canvas = recordingCanvas
        let stroke = session.update(touches, time: time, context: epoch, allowDrawing: allowDrawing,
                                    pressed: pressed || mouseOwnsTouch || measuring, aspectRatio: aspectRatio, doubleTapInterval: NSEvent.doubleClickInterval,
                                    recordOnCanvas: canvas != nil, twoFingerSwipes: twoFingerSwipes,
                                    recordSwipeTrail: canvas == nil && !trailSwipes.isEmpty,
                                    heightMM: heightMM, maximumGapMM: maximumGapMM)
        let boundSwipe = stroke?.discreteGesture.map { twoFingerSwipes.contains($0) } ?? false
        var deliverStroke = true
        if let id = contactID {
            if session.committedToScroll && !wasScrolling, canvas == nil {
                scrollGate?.beginScroll(id)
            } else if session.isDrawingWithPair && !wasPair, canvas == nil {
                scrollGate?.begin(id)
            } else if touches.isEmpty || touches.count > 2 {
                deliverStroke = scrollGate?.finish(id, consumeScroll: mouseOwnsTouch || canvas != nil || (allowDrawing && curvedPair) || boundSwipe) ?? true
            }
        }
        if let canvas {
            switch stroke {
            case .twoFingerDrawing(let points):
                canvas.finishTrackpadDrawing(points, aspectRatio: aspectRatio)
            default:
                canvas.showTrackpadDrawing(session.drawingPoints, aspectRatio: aspectRatio)
            }
        }
        if let reason = session.lastDrawingRejection {
            let now = ProcessInfo.processInfo.systemUptime
            if now - (rejectionTimes[reason] ?? -.infinity) >= 30 {
                diagnostics.record("trackpad.drawing_ignored", ["reason": reason.rawValue])
                rejectionTimes[reason] = now
            }
        }
        if touches.isEmpty {
            let rejected = mouseOwnsTouch || pressed
            mouseOwnsTouch = false
            canvas?.noteScrollOrigin(onCanvas: true)
            recordingCanvas = nil
            contactID = nil
            trailPointer = nil
            if trailProjection != nil { endTrail(deliverStroke && stroke != nil ? .finished : .cancelled) }
            if let completion = onFingerGapMeasured, measurement.attempted {
                let calibration = rejected ? nil : measurement.calibration
                onFingerGapMeasured = nil
                completion(calibration)
            }
        } else if canvas == nil, let trailPointer, showsDrawingTrail || !trailSwipes.isEmpty {
            let canDraw = !session.isDrawingWithPair || contactID.map { scrollGate?.holdsScroll(for: $0) ?? true } == true
            let points = canDraw ? session.trailPoints(swipes: trailSwipes, allowDrawing: showsDrawingTrail) : []
            showTrail(points, at: trailPointer, aspectRatio: aspectRatio, time: time)
        }
        if let stroke, canvas == nil, deliverStroke || (stroke.discreteGesture != nil && !boundSwipe) { onStroke?(stroke) }
    }

    private func showTrail(_ points: [StrokePoint], at pointer: NSPoint, aspectRatio: Double, time: Double) {
        guard points.count > 1, let start = points.first else {
            if trailProjection != nil { endTrail(.cancelled) }
            return
        }
        if let frame = lastTrailFrame, frame.count == points.count || time - frame.time < 1 / 60.0 { return }
        if trailProjection == nil {
            guard let main = NSScreen.screens.first else { return }
            let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? main
            let frame = screen.frame.insetBy(dx: 18, dy: 18)
            let top = main.frame.maxY - frame.maxY
            let width = 100 * ((0.8...2.5).contains(aspectRatio) ? aspectRatio : 1)
            let scale = min(4, frame.width / width, frame.height / 100)
            // Keep the whole drawing area on the pointer's screen without shifting live ink.
            let x = max(frame.minX, min(frame.maxX - width * scale, pointer.x - start.x * scale))
            let y = max(top, min(top + frame.height - 100 * scale, main.frame.maxY - pointer.y - start.y * scale))
            trailProjection = (StrokePoint(x, y), scale)
        }
        guard let projection = trailProjection else { return }
        lastTrailFrame = (time, points.count)
        onTrail?(.points(points.map {
            StrokePoint(projection.origin.x + $0.x * projection.scale, projection.origin.y + $0.y * projection.scale)
        }))
    }

    private func endTrail(_ update: TrailUpdate) {
        trailProjection = nil
        lastTrailFrame = nil
        onTrail?(update)
    }

    func stop() {
        guard status != .idle else { return }
        generation += 1
        if status == .listening { GKStopTrackpad() }
        retryAt = nil
        retryDelay = 1
        status = .idle
        mouseOwnsTouch = false
        session = TrackpadSession()
        invalidate(newDevice: true)
    }
}

/// These preferences are implementation details of macOS. Missing values are unknown.
struct TrackpadPreferences: Equatable {
    let trackpad: [String: Int]
    let dock: [String: Bool]
    var zoomEnabled: Bool? = nil

    static func read() -> Self {
        let axes = ["TrackpadTwoFingerDoubleTapGesture", "TrackpadThreeFingerTapGesture", "TrackpadThreeFingerDrag", "TrackpadThreeFingerHorizSwipeGesture", "TrackpadThreeFingerVertSwipeGesture",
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
        let zoom = GKTrackpadZoomEnabled()
        return Self(trackpad: numbers(axes, domain: "com.apple.AppleMultitouchTrackpad"),
                    dock: numbers(flags, domain: "com.apple.dock").mapValues { $0 != 0 },
                    zoomEnabled: zoom < 0 ? nil : zoom != 0)
    }

    enum Use: Equatable { case occupied(String), unknown, free }

    func use(of gesture: TrackpadGesture) -> Use {
        guard gesture != .drawing else { return .free }
        if TrackpadGesture.twoFingerSwipes.contains(gesture) { return .free }
        if gesture == .twoDoubleTap {
            guard let zoom = trackpad["TrackpadTwoFingerDoubleTapGesture"] else { return .unknown }
            return zoom == 0 ? .free : .occupied(L10n.text("智能缩放"))
        }
        if gesture == .fourDoubleTap { return .free }
        if gesture == .threeDoubleTap {
            if let lookup = trackpad["TrackpadThreeFingerTapGesture"], lookup != 0 {
                return .occupied(L10n.text("三指轻点查询"))
            }
            if zoomEnabled == true { return .occupied(L10n.text("辅助功能缩放")) }
            return trackpad["TrackpadThreeFingerTapGesture"] == 0 && zoomEnabled == false ? .free : .unknown
        }
        let prefix: String
        switch gesture {
        case .threeLeft, .threeRight, .threeUp, .threeDown: prefix = "TrackpadThreeFinger"
        default: prefix = "TrackpadFourFinger"
        }
        let drag = prefix == "TrackpadThreeFinger" ? trackpad["TrackpadThreeFingerDrag"] : 0
        if let drag, drag != 0 { return .occupied(L10n.text("三指拖移")) }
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
        if value == 0 || enabled == false { return drag == nil ? .unknown : .free }
        // The axis preference can be shared by both vertical directions. Without the per-direction
        // Dock flag we cannot tell which one is enabled.
        if axis == "Vert" && enabled == nil { return .unknown }
        return .occupied(feature)
    }
}
