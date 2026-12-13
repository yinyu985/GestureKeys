import CoreGraphics
import Foundation
import GestureCore

/// The device callback can arrive before or after the first Quartz scroll event.
/// The event tap must decide synchronously, so neither producer waits for the other.
final class TrackpadScrollGate: @unchecked Sendable {
    private enum State: Equatable {
        case idle, awaitingContacts, holding(Double), scrolling(Double), suppressingTail
    }

    private let lock = NSLock()
    private var enabled = false
    private var fingerGapMM = TrackpadSession.defaultFingerGapMM
    private var committedScrollID: Double?
    private var newestPair: Double = -.infinity
    private var lastNativeDelta = -Double.infinity
    private var state = State.idle
    private var pending: [CGEvent] = []
    private var generation: UInt64 = 0
    private var lastSuppressed: TimeInterval = 0
    private let replay: (CGEvent) -> Void

    init(replay: @escaping (CGEvent) -> Void = { event in
        event.setIntegerValueField(.eventSourceUserData, value: EventEngine.marker)
        event.post(tap: .cgSessionEventTap)
    }) {
        self.replay = replay
    }

    var maximumFingerGapMM: Int {
        lock.lock(); defer { lock.unlock() }
        return fingerGapMM
    }

    func configure(enabled: Bool, maximumGapMM: Int = TrackpadSession.defaultFingerGapMM) {
        lock.lock(); defer { lock.unlock() }
        self.enabled = enabled
        fingerGapMM = maximumGapMM
        if !enabled { lastNativeDelta = -.infinity }
    }

    func invalidate(newDevice: Bool = false) {
        lock.lock(); defer { lock.unlock() }
        lastNativeDelta = -.infinity
        if newDevice { newestPair = -.infinity; committedScrollID = nil }
        switch state {
        case .holding(let id): committedScrollID = id; discardThroughMomentum()
        case .awaitingContacts: discardThroughMomentum()
        case .scrolling: state = .idle
        default: break
        }
    }

    func begin(_ id: Double) {
        lock.lock(); defer { lock.unlock() }
        guard enabled else { return }
        guard id >= newestPair, state != .holding(id), committedScrollID != id else { return }
        newestPair = id
        // If the OS already delivered a direct scroll delta, keep this stroke a scroll.
        if ProcessInfo.processInfo.systemUptime - lastNativeDelta < 0.2 {
            flush(to: .scrolling(id))
            return
        }
        if state != .awaitingContacts { pending.removeAll(keepingCapacity: true) }
        state = .holding(id)
        scheduleTimeout(after: 4.5) { gate in
            gate.committedScrollID = id
            gate.discardThroughMomentum()
        }
    }

    func beginScroll(_ id: Double) {
        lock.lock(); defer { lock.unlock() }
        guard enabled, id > newestPair || state == .holding(id) else { return }
        if case .holding(let previous) = state, previous != id { pending.removeAll(keepingCapacity: true) }
        newestPair = id
        flush(to: .scrolling(id))
    }

    func holdsScroll(for id: Double) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return state == .holding(id)
    }

    /// Returns false once any buffered deltas have been committed to scrolling.
    func finish(_ id: Double, consumeScroll: Bool) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard id >= newestPair else { return false }
        if committedScrollID == id {
            if state == .scrolling(id) { state = .idle }
            lastNativeDelta = -.infinity
            return false
        }
        guard state == .holding(id) else { return true }
        if consumeScroll { discardThroughMomentum() }
        else {
            flush(to: .idle)
            lastNativeDelta = -.infinity
        }
        return true
    }

    private func discardThroughMomentum() {
        if case .holding = state, !pending.isEmpty {
            let unphased = pending.filter {
                $0.getIntegerValueField(.scrollWheelEventScrollPhase) == 0 &&
                $0.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0
            }.count
            diagnostics.record("trackpad.scroll_discarded", ["events": String(pending.count), "unphased": String(unphased)])
        }
        pending.removeAll(keepingCapacity: true)
        generation &+= 1
        state = .suppressingTail
        lastSuppressed = ProcessInfo.processInfo.systemUptime
    }

    private func flush(to next: State) {
        generation &+= 1
        state = next
        if case .scrolling(let id) = next { committedScrollID = id; lastNativeDelta = -.infinity }
        for event in pending {
            if next == .idle { noteNativePhase(event) }
            replay(event)
        }
        pending.removeAll(keepingCapacity: true)
    }

    private func noteNativePhase(_ event: CGEvent) {
        let phase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
        let endMask = Int64(CGScrollPhase.ended.rawValue | CGScrollPhase.cancelled.rawValue)
        if phase & endMask != 0 || event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0 {
            lastNativeDelta = -.infinity
        } else if event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) != 0 ||
                  event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2) != 0 {
            lastNativeDelta = ProcessInfo.processInfo.systemUptime
        }
    }

    private func scheduleTimeout(after interval: TimeInterval, perform: @escaping (TrackpadScrollGate) -> Void) {
        generation &+= 1
        let token = generation
        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + interval) { [weak self] in
            guard let self else { return }
            self.lock.lock(); defer { self.lock.unlock() }
            if self.generation == token { perform(self) }
        }
    }

    func suppress(_ event: CGEvent) -> Bool {
        let phase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
        let momentum = event.getIntegerValueField(.scrollWheelEventMomentumPhase)
        guard phase != 0 || momentum != 0 || event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0 else { return false }
        let begins = phase & Int64(CGScrollPhase.began.rawValue | CGScrollPhase.mayBegin.rawValue) != 0
        lock.lock(); defer { lock.unlock() }
        if state == .suppressingTail {
            let now = ProcessInfo.processInfo.systemUptime
            if momentum != 0 || now - lastSuppressed < 0.65 {
                lastSuppressed = now
                return true
            }
            state = .idle
        }
        // A known wide pair can arrive before Quartz's mayBegin and began events.
        // Keep passing this sequence through until the device reports lift.
        if state == .idle, enabled, momentum == 0,
           begins || ProcessInfo.processInfo.systemUptime - lastNativeDelta >= 0.2 {
            state = .awaitingContacts
            scheduleTimeout(after: 0.048) { $0.flush(to: .idle) }
        }
        switch state {
        case .holding where momentum != 0:
            // Momentum arriving before lift belongs to a previous touch sequence.
            return true
        case .awaitingContacts, .holding:
            guard pending.count < 768, let copy = event.copy() else {
                if case .holding = state { return true }
                flush(to: .idle)
                return false
            }
            pending.append(copy)
            return true
        default:
            if enabled { noteNativePhase(event) }
            return false
        }
    }
}
