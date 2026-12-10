import CoreGraphics
import Foundation
import GestureCore
import TrackpadBridge

struct Frame: Codable {
    struct Contact: Codable { let id: Int; let x, y: Double }
    let time, aspect: Double
    let pressed: Bool
    let contacts: [Contact]
}

struct Trial: Codable {
    let expected, observed: String
    let complete: Bool
    var systemResponse: String
    let frames: [Frame]
    var callbackCount: Int?
    var skippedStrokes: Int?
}

struct Report: Codable {
    let macOS: String
    let listenPermission: Bool
    let source: String
    let preferences: [String: Int]
    var trials: [Trial] = []
}

// A trial can contain several pointer movements before the requested chord.
final class Capture {
    struct Sample {
        var frames: [Frame] = []
        var callbacks = 0
        var skipped = 0
    }
    private let lock = NSLock()
    private var collecting = false
    private var minimum = 1
    private var sample = Sample()
    private var current: [Frame] = []
    private var peak = 0, bestPeak = 0
    private var firstTime: Double?

    func begin(minimum: Int) {
        lock.lock(); defer { lock.unlock() }
        self.minimum = minimum
        sample = Sample(); current = []; firstTime = nil
        peak = 0; bestPeak = 0; collecting = true
    }
    func append(_ pointer: UnsafePointer<GKContact>?, _ count: Int32, _ time: Double, _ aspect: Double) {
        lock.lock(); defer { lock.unlock() }
        guard collecting else { return }
        sample.callbacks += 1
        guard count > 0 || firstTime != nil else { return }
        if firstTime == nil { firstTime = time }
        let contacts = UnsafeBufferPointer(start: pointer, count: Int(count)).map {
            Frame.Contact(id: Int($0.id), x: Double($0.x), y: Double($0.y))
        }
        let pressed = CGEventSource.buttonState(.combinedSessionState, button: .left)
            || CGEventSource.buttonState(.combinedSessionState, button: .right)
        current.append(Frame(time: time - firstTime!, aspect: aspect, pressed: pressed, contacts: contacts))
        peak = max(peak, contacts.count)
        guard count == 0 || current.count >= 4096 else { return }
        if peak >= bestPeak {
            bestPeak = peak; sample.frames = current
        }
        if peak >= minimum || current.count >= 4096 { collecting = false }
        else { sample.skipped += 1 }
        current = []; firstTime = nil; peak = 0
    }
    var finished: Bool {
        lock.lock(); defer { lock.unlock() }
        return !collecting
    }
    func end() -> Sample {
        lock.lock(); defer { lock.unlock() }
        collecting = false
        if !current.isEmpty && peak >= bestPeak { sample.frames = current }
        return sample
    }
}

let templates: [Rule] = [("V", ShapePreset.v, false), ("circle", .circle, false), ("circle", .circle, true)].map { name, preset, reverse in
    let points = Shape.preset(preset)
    var rule = Rule(name: name, kind: .trackpad, points: reverse ? Array(points.reversed()) : points,
                    shapeName: preset.rawValue, action: .block)
    rule.padGesture = .drawing
    return rule
}

func recognize(_ frames: [Frame]) -> String {
    guard let last = frames.last else { return "noFrames" }
    guard last.contacts.isEmpty else { return "noLift" }
    var session = TrackpadSession()
    for frame in frames {
        let touches = frame.contacts.map { TrackpadContact($0.id, $0.x, $0.y) }
        switch session.update(touches, time: frame.time, context: 1, allowDrawing: true,
                              pressed: frame.pressed, aspectRatio: frame.aspect) {
        case .swipe(let gesture), .tap(let gesture): return gesture.rawValue
        case .twoFingerDrawing(let points):
            if case .matched(let id, _) = Shape.recognize(points, rules: templates),
               let rule = templates.first(where: { $0.id == id }) { return rule.name }
            return "unmatchedShape"
        case nil: continue
        }
    }
    return "none"
}

func settings() -> [String: Int] {
    let groups = ["com.apple.AppleMultitouchTrackpad": ["TrackpadThreeFingerDrag", "TrackpadThreeFingerHorizSwipeGesture",
                  "TrackpadThreeFingerVertSwipeGesture", "TrackpadFourFingerHorizSwipeGesture", "TrackpadFourFingerVertSwipeGesture"],
                  "com.apple.dock": ["showMissionControlGestureEnabled", "showAppExposeGestureEnabled"]]
    var result: [String: Int] = [:]
    for (domain, keys) in groups {
        for key in keys {
            result[key] = (CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? NSNumber)?.intValue
        }
    }
    return result
}

func prompt(_ message: String) -> String? {
    print(message, terminator: " "); fflush(stdout)
    return readLine()?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
}

func run(_ args: [String]) throws -> Int32 {
    if args.count == 2, args[0] == "--replay" {
        let report = try JSONDecoder().decode(Report.self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
        print("录制时的设备状态：\(report.source)，共 \(report.trials.count) 项")
        for trial in report.trials {
            print("预期 \(trial.expected)，原记录 \(trial.observed)，本次回放 \(recognize(trial.frames))，系统响应 \(trial.systemResponse)")
        }
        return 0
    }
    guard args.count == 1 || (args.count == 2 && ["--all", "--three-up"].contains(args[1])), !args[0].hasPrefix("-") else {
        print("用法：GestureTrackpadProbe 报告.json [--all | --three-up] 或 GestureTrackpadProbe --replay 报告.json")
        return 64
    }
    let url = URL(fileURLWithPath: args[0])
    let capture = Capture()
    let status = GKStartTrackpad { capture.append($0, $1, $2, $3) }
    defer { GKStopTrackpad() }
    let source = status == GKReady ? "ready" : status == GKNoDevice ? "noBuiltInTrackpad" : "unsupported"
    var report = Report(macOS: ProcessInfo.processInfo.operatingSystemVersionString,
                        listenPermission: CGPreflightListenEventAccess(), source: source, preferences: settings())
    func save() throws {
        try JSONEncoder().encode(report).write(to: url, options: .atomic)
    }
    try save()
    print("内建触控板：\(source)；报告：\(url.path)")
    guard status == GKReady else { return 2 }
    let quick = [("threeUp", "三指上滑"), ("fourLeft", "四指左滑"),
                 ("none", "在触控板中部用单指连续移动一段距离，然后抬指"),
                 ("V", "双指并拢画一个 V，然后抬起双指")]
    let rest = [("threeLeft", "三指左滑"), ("threeRight", "三指右滑"), ("threeDown", "三指下滑"),
                ("fourUp", "四指上滑"), ("fourDown", "四指下滑"), ("fourRight", "四指右滑"),
                ("circle", "双指并拢画一个圆，然后抬起双指")]
    print("保留当前系统手势设置。测试只记录每笔的指尖位置、手指数和时间，不发送按键。")
    let targetOnly = args.contains("--three-up")
    let steps = targetOnly ? Array(quick.prefix(1)) : quick + (args.contains("--all") ? rest : [])
    for (expected, hint) in steps {
        guard let answer = prompt("\n\(hint)。手指离开触控板后按回车开始（q 结束）。"), answer != "q" else { break }
        let minimum = expected.hasPrefix("three") ? 3 : expected.hasPrefix("four") ? 4 : 1
        capture.begin(minimum: minimum)
        print("采集中：现在请做「\(hint)」并抬指。"); fflush(stdout)
        let until = ProcessInfo.processInfo.systemUptime + (targetOnly ? 45 : 20)
        while !capture.finished && ProcessInfo.processInfo.systemUptime < until {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.025))
        }
        let sample = capture.end()
        let frames = sample.frames
        let observed = recognize(frames)
        let peak = frames.map { $0.contacts.count }.max() ?? 0
        print("预期 \(expected)，识别 \(observed)，峰值 \(peak) 指，\(frames.count) 帧。")
        let trial = Trial(expected: expected, observed: observed, complete: frames.last?.contacts.isEmpty == true,
                          systemResponse: "unknown", frames: frames, callbackCount: sample.callbacks, skippedStrokes: sample.skipped)
        report.trials.append(trial)
        try save() // Preserve the capture even if the terminal closes at the prompt.
        let response = prompt("macOS 同时切桌面、打开调度中心或执行了其他手势吗？y / n / 回车表示不确定。")
        let systemResponse = response == "y" ? "yes" : response == "n" ? "no" : "unknown"
        if systemResponse != "unknown" {
            report.trials[report.trials.count - 1].systemResponse = systemResponse
            try save()
        }
    }
    print("已保存 \(report.trials.count) 项。")
    return 0
}

do {
    exit(try run(Array(CommandLine.arguments.dropFirst())))
} catch {
    fputs("诊断失败：\(error.localizedDescription)\n", stderr)
    exit(1)
}
