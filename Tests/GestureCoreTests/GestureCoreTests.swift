import Foundation
import Carbon
import GestureCore

// Standalone assertion helpers: this machine has Command Line Tools, not XCTest.
private func XCTFail(_ message: String = "Assertion failed", file: StaticString = #filePath, line: UInt = #line) -> Never {
    fputs("FAIL \(file):\(line): \(message)\n", stderr); exit(1)
}
private func XCTAssertTrue(_ value: @autoclosure () -> Bool) { if !value() { XCTFail("Expected true") } }
private func XCTAssertFalse(_ value: @autoclosure () -> Bool) { if value() { XCTFail("Expected false") } }
private func XCTAssertNil<T>(_ value: T?) { if value != nil { XCTFail("Expected nil") } }
private func XCTAssertNotNil<T>(_ value: T?) { if value == nil { XCTFail("Expected non-nil") } }
private func XCTAssertEqual<T: Equatable>(_ a: T, _ b: T) { if a != b { XCTFail("\(a) != \(b)") } }
private func XCTAssertEqual(_ a: Double, _ b: Double, accuracy: Double) { if abs(a - b) > accuracy { XCTFail("\(a) != \(b)") } }
private func XCTAssertGreaterThan(_ a: Double, _ b: Double) { if !(a > b) { XCTFail("\(a) <= \(b)") } }
private func XCTAssertLessThan(_ a: Double, _ b: Double) { if !(a < b) { XCTFail("\(a) >= \(b)") } }
private func XCTAssertThrowsError<T>(_ expression: @autoclosure () throws -> T) {
    do { _ = try expression(); XCTFail("Expected an error") } catch {}
}
private struct XCTSkip: Error { let message: String; init(_ message: String) { self.message = message } }

@main
struct CoreChecks {
    @MainActor static func main() throws {
        let suite = GestureCoreTests()
        let checks: [(String, () throws -> Void)] = [
            ("trackpad swipes, single finger rejection, cancellation and scoped bindings", suite.testTrackpad),
            ("close two-finger drawings and scrolling", suite.testTwoFingerDrawing),
            ("physical finger spacing, scroll and vertical drawing leads", suite.testDrawingIntent),
            ("finger gap limit applies to every frame until lift", suite.testFingerGapLimit),
            ("modifier normalization", suite.testModifiersDropDeviceBits),
            ("side-neutral outputs and migration of saved shortcuts", suite.testModifierOutputs),
            ("safe keyboard triggers", suite.testPlainTypingCannotBeRegistered),
            ("64-point sampling", suite.testNormalizationProduces64Points),
            ("translation and scale", suite.testTranslationAndScaleDoNotChangeShape),
            ("thumbnail fits wide, tall and custom strokes", suite.testThumbnail),
            ("direction discrimination", suite.testDirectionsRemainDistinct),
            ("all preset shapes", suite.testPresetsRecognizeWithoutCrossMatches),
            ("circle direction is independent of the starting point", suite.testCircleDirections),
            ("V presets accept either starting side", suite.testVDirections),
            ("eight corner orders stay distinct", suite.testCornerDirections),
            ("noisy V", suite.testJitteredVMatchesV),
            ("ambiguous rejection", suite.testAmbiguousShapesDoNotExecute),
            ("rejection diagnostics use ranked distances and thresholds", suite.testRecognitionDiagnostics),
            ("invalid paths", suite.testShortAndNonFinitePathsRejected),
            ("app override", suite.testAppOverrideBlocksGlobal),
            ("disabled and unreviewed rules", suite.testDisabledAndReviewRulesExcluded),
            ("conflict detection", suite.testDuplicateHotkeysDetectedButDifferentScopesAllowed),
            ("indexed keyboard, mouse and gesture bindings", suite.testRuleIndex),
            ("config round trip", suite.testConfigurationRoundTripAndDuplicateIDs),
            ("click/drag and timeout", suite.testStrokeDistinguishesClickAndDragAndBoundsDuration),
            ("BAB importer skips unsupported rules", suite.testBABImportKnownKeyboardAndUnknownShape),
            ("default right-click stays native; upward gesture opens Mission Control", suite.testDefaultMissionControl),
            ("legacy placeholder migration", suite.testLegacyMigration),
            ("dated rollover backup", suite.testBackup),
            ("diagnostic log rotation and JSON lines", suite.testDiagnostics),
            ("legacy dated backup migration", suite.testLegacyBackup),
            ("trail cap and icon location compatibility", suite.testPreferences),
            ("appearance compatibility and round trip", suite.testAppearance),
            ("app language follows macOS until explicitly set", suite.testAppLanguage),
            ("update version ordering, signing channels and release validation", suite.testUpdateRelease),
            ("Space defaults, legacy actions and custom system shortcuts", suite.testSpaceShortcuts),
            ("single and double click scope", suite.testClickScopes),
            ("rule library order", suite.testLibraryOrder),
            ("blank rules and preset coverage", suite.testBlankRulesAndActions),
            ("opening links, files and folders", suite.testOpenLocations),
            ("scoped freehand overrides, same-scope ambiguity", suite.testFreehandOverride),
            ("scoped hotkey failure lifetime", suite.testHotKeyFailures),
            ("German and US physical key labels", suite.testLayoutLabels),
            ("export discards inactive targets only", suite.testExportTargets),
            ("large native export restores; foreign limits remain", suite.testLargeExport),
            ("actual user export", suite.testActualUserExportWhenSupplied)
        ]
        var passed = 0
        for (name, check) in checks {
            do { try check(); passed += 1; print("PASS \(name)") }
            catch let skip as XCTSkip { print("SKIP \(name): \(skip.message)") }
        }
        print("\(passed)/\(checks.count) checks passed")
    }
}

final class GestureCoreTests {
    func testUpdateRelease() throws {
        let digest = String(repeating: "ac", count: 32)
        func release(tag: String = "v0.8.10", draft: Bool = false, prerelease: Bool = false,
                     state: String = "uploaded", hash: String? = nil, name: String = "GestureKeys-0.8.10-arm64-self-signed.dmg") throws -> Data {
            try JSONSerialization.data(withJSONObject: [
                "tag_name": tag, "draft": draft, "prerelease": prerelease,
                "assets": [["name": name, "state": state,
                            "size": 1024, "digest": hash ?? "sha256:\(digest)"]]
            ])
        }

        let latest = try release()
        guard case .available(let update) = try UpdateRelease.check(latest, installed: "0.8.9", channel: .selfSigned) else {
            XCTFail("Expected stable numeric upgrade")
        }
        XCTAssertEqual(update.version, "0.8.10")
        XCTAssertEqual(update.downloadURL.absoluteString, "https://github.com/yinyu985/GestureKeys/releases/download/v0.8.10/GestureKeys-0.8.10-arm64-self-signed.dmg")
        XCTAssertEqual(update.size, 1024)
        XCTAssertEqual(update.sha256, digest)
        XCTAssertEqual(try UpdateRelease.check(latest, installed: "0.8.10", channel: .selfSigned), .current)
        XCTAssertEqual(try UpdateRelease.check(latest, installed: "0.9.0", channel: .selfSigned), .current)
        XCTAssertEqual(try UpdateRelease.check(latest, installed: "0.8.9", channel: .developerID), .unavailable("0.8.10"))
        XCTAssertEqual(try UpdateRelease.check(release(name: "GestureKeys-0.8.10-arm64-self-signed.zip"), installed: "0.8.9", channel: .selfSigned), .unavailable("0.8.10"))
        XCTAssertEqual(try UpdateRelease.check(release(state: "new"), installed: "0.8.9", channel: .selfSigned), .unavailable("0.8.10"))
        XCTAssertThrowsError(try UpdateRelease.check(release(draft: true), installed: "0.8.9", channel: .selfSigned))
        XCTAssertThrowsError(try UpdateRelease.check(release(prerelease: true), installed: "0.8.9", channel: .selfSigned))
        XCTAssertThrowsError(try UpdateRelease.check(release(tag: "v0.8.10-beta"), installed: "0.8.9", channel: .selfSigned))
        XCTAssertThrowsError(try UpdateRelease.check(release(hash: "sha256:bad"), installed: "0.8.9", channel: .selfSigned))

        let page = URL(string: "https://github.com/yinyu985/GestureKeys/releases/tag/v0.8.10")!
        XCTAssertEqual(try UpdateRelease.redirectedAsset(at: page, installed: "0.8.9", channel: .selfSigned)?.url, update.downloadURL)
        XCTAssertNil(try UpdateRelease.redirectedAsset(at: page, installed: "0.8.10", channel: .selfSigned))
        XCTAssertThrowsError(try UpdateRelease.redirectedAsset(at: UpdateRelease.latestPage, installed: "0.8.9", channel: .selfSigned))
    }

    func testAppLanguage() throws {
        XCTAssertEqual(L10n.text("外观"), AppLanguage.load() == .english ? "Appearance" : "外观")
        let domain = "GestureKeys-Check-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: domain) else { XCTFail("Cannot create test preferences") }
        defer { defaults.removePersistentDomain(forName: domain) }
        let systemLanguages = defaults.stringArray(forKey: "AppleLanguages")
        XCTAssertEqual(AppLanguage.load(from: defaults, preferred: ["en-US", "zh-Hans"]), .english)
        XCTAssertEqual(AppLanguage.load(from: defaults, preferred: ["zh-Hans-CN", "en"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.load(from: defaults, preferred: ["zh-Hant-TW"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.load(from: defaults, preferred: ["fr-FR"]), .english)
        XCTAssertEqual(AppLanguage.load(from: defaults, preferred: []), .english)
        XCTAssertNil(defaults.string(forKey: "GestureKeysInterfaceLanguage"))
        defaults.set("invalid", forKey: "GestureKeysInterfaceLanguage")
        XCTAssertEqual(AppLanguage.load(from: defaults, preferred: ["en"]), .english)
        XCTAssertEqual(AppLanguage.allCases, [.simplifiedChinese, .english])
        for language in AppLanguage.allCases.reversed() {
            language.save(to: defaults)
            XCTAssertEqual(AppLanguage.load(from: defaults, preferred: ["en-US"]), language)
            XCTAssertEqual(AppLanguage.load(from: defaults, preferred: ["zh-Hans-CN"]), language)
            XCTAssertEqual(defaults.stringArray(forKey: "AppleLanguages"), systemLanguages)
        }
    }
    func testModifierOutputs() throws {
        func decode(_ json: String) throws -> Shortcut {
            try JSONDecoder().decode(Shortcut.self, from: Data(json.utf8))
        }
        let pure = try decode(#"{"keyCode":54,"modifiers":1572864,"physicalModifiers":[61,54]}"#)
        XCTAssertEqual(pure.display, "⌥ + ⌘")
        XCTAssertEqual(pure, Shortcut(modifiersOnly: [.option, .command]))
        XCTAssertEqual(pure.modifierSteps!.map(\.key), [58, 55, 55, 58])
        XCTAssertEqual(pure.modifierSteps!.map(\.flags), [0x80020, 0x180028, 0x80020, 0])
        XCTAssertTrue(pure.modifierSteps!.allSatisfy(\.modifier))
        XCTAssertFalse(pure.isSafeTrigger)
        XCTAssertEqual(try decode(#"{"keyCode":59,"modifiers":262144,"physicalModifiers":[62,59]}"#),
                       Shortcut(modifiersOnly: [.control]))
        XCTAssertEqual(Shortcut(62), Shortcut(59))

        let rightControlQ = #"{"keyCode":12,"modifiers":262144,"physicalModifiers":[62]}"#
        let ordinary = try decode(rightControlQ)
        XCTAssertEqual(ordinary, Shortcut(12, 0x40000))
        XCTAssertTrue(ordinary.display.hasPrefix("⌃ + "))
        XCTAssertNil(ordinary.modifierSteps)
        XCTAssertEqual(try decode(#"{"keyCode":12,"modifiers":262144,"physicalModifiers":[59]}"#), ordinary)
        XCTAssertEqual(try JSONDecoder().decode(Shortcut.self, from: JSONEncoder().encode(pure)), pure)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let storage = ConfigStorage(folder.appendingPathComponent("config.json"))
        let configuration = Configuration(rules: [Rule(name: "Screenshot", kind: .gesture, output: ordinary)])
        try storage.save(configuration)
        var json = try JSONSerialization.jsonObject(with: Data(contentsOf: storage.url)) as! [String: Any]
        var rules = json["rules"] as! [[String: Any]]
        rules[0]["outputKey"] = try JSONSerialization.jsonObject(with: Data(rightControlQ.utf8))
        json["rules"] = rules
        let legacyData = try JSONSerialization.data(withJSONObject: json)
        try legacyData.write(to: storage.url)
        let loaded = try storage.load()
        XCTAssertEqual(loaded.configuration, configuration)
        XCTAssertTrue(loaded.needsShortcutMigration)
        try storage.save(loaded.configuration)
        let saved = try storage.load()
        XCTAssertFalse(saved.needsShortcutMigration)
        let backup = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .first { $0.lastPathComponent.hasPrefix("config-backup-") }
        XCTAssertEqual(try backup.map { try Data(contentsOf: $0) }, legacyData)
    }
    func testModifiersDropDeviceBits() {
        XCTAssertEqual(Shortcut(18, 270592), Shortcut(18, 0x40000))
        XCTAssertEqual(Shortcut(18, 270592).display, "⌃ + 1")
    }
    @MainActor func testLayoutLabels() throws {
        // Read installed layouts (including disabled ones); never select an input source.
        func layout(_ name: String) throws -> TISInputSource {
            let filter = [kTISPropertyInputSourceID as String: "com.apple.keylayout.\(name)"] as CFDictionary
            let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource]
            guard let source = sources?.first else { throw XCTSkip("Layout not installed: \(name)") }
            return source
        }
        let keys = [Shortcut(6, 0x100000), Shortcut(16, 0x100000)]
        defer { KeyboardLayoutLabels.refresh() }
        KeyboardLayoutLabels.refresh(from: try layout("German"))
        XCTAssertEqual(keys.map(\.display), ["⌘ + Y", "⌘ + Z"])
        XCTAssertEqual(Shortcut(123, 0x40000).display, "⌃ + ←")
        KeyboardLayoutLabels.refresh(from: try layout("US"))
        XCTAssertEqual(keys.map(\.display), ["⌘ + Z", "⌘ + Y"])
        XCTAssertEqual(keys.map(\.keyCode), [6, 16])
    }
    func testPlainTypingCannotBeRegistered() {
        XCTAssertNotNil(Rule(key: Shortcut(0)).validationError)
        XCTAssertNil(Rule(key: Shortcut(122), action: .copy).validationError)
    }
    func testNormalizationProduces64Points() {
        let p = Shape.normalize(Shape.preset(.v))
        XCTAssertEqual(p?.count, 64)
        XCTAssertEqual(p!.reduce(0) { $0 + $1.x }, 0, accuracy: 0.000001)
    }
    func testTranslationAndScaleDoNotChangeShape() {
        let original = Shape.preset(.c)
        let moved = original.map { StrokePoint($0.x * 3 + 741, $0.y * 3 - 951) }
        XCTAssertLessThan(Shape.distance(Shape.normalize(original)!, Shape.normalize(moved)!), 0.000001)
    }
    func testDirectionsRemainDistinct() {
        let a = Shape.normalize(Shape.preset(.left))!, b = Shape.normalize(Shape.preset(.right))!
        XCTAssertGreaterThan(Shape.distance(a, b), 0.4)
    }
    func testPresetsRecognizeWithoutCrossMatches() {
        for (up, down) in [(ShapePreset.upRight, ShapePreset.downLeft), (.upLeft, .downRight)] {
            XCTAssertTrue(ShapePreset.editorOptions.contains(up) && ShapePreset.editorOptions.contains(down))
            XCTAssertEqual(Shape.preset(up), Array(Shape.preset(down).reversed()))
        }
        let rules = ShapePreset.allCases.map { Rule(name: $0.rawValue, kind: .gesture, points: Shape.preset($0), shapeName: $0.rawValue) }
        for (i, preset) in ShapePreset.allCases.enumerated() {
            guard case .matched(let id, _) = Shape.recognize(Shape.preset(preset), rules: rules) else {
                XCTFail("Failed preset \(preset)")
            }
            XCTAssertEqual(id, rules[i].id)
        }
    }
    func testCornerDirections() {
        let rules = ShapePreset.editorOptions.map {
            Rule(name: $0.rawValue, kind: .gesture, points: Shape.preset($0), shapeName: $0.rawValue)
        }
        let hookedCorner: [StrokePoint] = [.init(0, 0), .init(50, 6), .init(103, 32), .init(55, 106)]
        let strokes: [(ShapePreset, [StrokePoint])] = [
            (.upThenRight, [.init(8, 95), .init(4, 50), .init(9, 6), .init(55, 4), .init(95, 8)]),
            (.upThenLeft, [.init(94, 97), .init(90, 52), .init(93, 6), .init(50, 8), .init(7, 4)]),
            (.rightThenDown, [.init(4, 9), .init(52, 6), .init(93, 11), .init(96, 52), .init(91, 96)]),
            (.leftThenDown, [.init(95, 6), .init(52, 9), .init(8, 4), .init(5, 55), .init(9, 97)]),
            (.downThenLeft, [.init(94, 6), .init(97, 54), .init(92, 97), .init(50, 95), .init(5, 99)]),
            (.l, [.init(6, 4), .init(9, 55), .init(5, 96), .init(52, 98), .init(96, 93)]),
            (.leftThenUp, [.init(96, 95), .init(52, 98), .init(6, 94), .init(9, 50), .init(4, 5)]),
            (.rightThenUp, [.init(5, 96), .init(51, 93), .init(95, 98), .init(98, 52), .init(94, 5)]),
            (.upThenLeft, [.init(160, 95), .init(158, 40), .init(17, 38)]),
            (.rightThenDown, [.init(45, 75), .init(185, 75), .init(184, 135)]),
            (.rightThenDown, hookedCorner),
            (.greater, [.init(55, 75), .init(145, 125), .init(55, 175)]),
            (.right, [.init(9, 15), .init(55, 16), .init(120, 22)])
        ]
        for (preset, points) in strokes {
            guard case let .matched(id, _) = Shape.recognize(points, rules: rules) else { XCTFail("Missed \(preset)") }
            XCTAssertEqual(rules.first { $0.id == id }?.name, preset.rawValue)
        }
        let forwardAndReverseCorner = rules.filter { [ShapePreset.greater.rawValue, ShapePreset.upThenLeft.rawValue].contains($0.shapeName) }
        XCTAssertEqual(Shape.recognize(hookedCorner, rules: forwardAndReverseCorner), .noMatch)
    }
    func testCircleDirections() {
        let otherRules = ShapePreset.editorOptions.filter { $0 != .circle }.map {
            Rule(name: $0.rawValue, kind: .gesture, points: Shape.preset($0), shapeName: $0.rawValue, action: .block)
        }
        let circle = Shape.preset(.circle)
        let clockwise = Rule(name: "Clockwise", kind: .gesture, points: circle, shapeName: "O", action: .block)
        let counterclockwise = Rule(name: "Counterclockwise", kind: .gesture, points: Array(circle.reversed()), shapeName: "O", action: .block)
        let index = RuleIndex(otherRules + [clockwise, counterclockwise])
        XCTAssertFalse(index.hasConflicts)
        XCTAssertTrue(RuleResolver.conflicts([clockwise, counterclockwise]).isEmpty)
        XCTAssertEqual(Shape.circleDirection(of: clockwise.points), .clockwise)
        XCTAssertEqual(Shape.circleDirection(of: counterclockwise.points), .counterclockwise)

        func oval(direction: Double, start: Double, fraction: Double = 1) -> [StrokePoint] {
            (0...40).map { i in
                let angle = start + direction * fraction * Double(i) * .pi / 20
                return StrokePoint(180 + 45 * sin(angle), 240 - 55 * cos(angle))
            }
        }
        let templates = index.scoped(to: "").mouseBindings(for: 1).templates
        for (direction, expected, opposite) in [(1.0, clockwise, counterclockwise), (-1.0, counterclockwise, clockwise)] {
            for start in [0.0, 0.35, .pi / 2, .pi, 4.8] {
                for fraction in [0.94, 1, 1.06] {
                    let stroke = oval(direction: direction, start: start, fraction: fraction)
                    guard case let .matched(id, _) = Shape.recognize(stroke, templates: templates).match else { XCTFail("Missed circle") }
                    XCTAssertEqual(id, expected.id)
                    XCTAssertEqual(Shape.recognize(stroke, rules: otherRules + [opposite]), .noMatch)
                }
            }
            XCTAssertEqual(Shape.recognize(oval(direction: direction, start: 0, fraction: 0.73), rules: [expected]), .noMatch)
        }

        var local = clockwise
        local.id = UUID(); local.bundleID = "test.editor"
        local.points = oval(direction: 1, start: .pi)
        XCTAssertTrue(RuleResolver.sameTrigger(clockwise, local))
        XCTAssertEqual(Set(RuleIndex([clockwise, counterclockwise, local]).scoped(to: local.bundleID)
            .mouseBindings(for: 1).templates.map(\.rule.id)), Set([local.id, counterclockwise.id]))
        let custom = Rule(name: "Freehand", kind: .gesture, points: circle, action: .block)
        XCTAssertEqual(Shape.recognize(circle, rules: otherRules + [custom]), .matched(custom.id, 0))
        XCTAssertEqual(Shape.recognize(Array(custom.points.reversed()), rules: [custom]), .noMatch)
    }
    func testVDirections() {
        XCTAssertFalse(ShapePreset.editorOptions.contains(.check))
        let rules = ShapePreset.editorOptions.map {
            Rule(name: $0.rawValue, kind: .gesture, points: Shape.preset($0), shapeName: $0.rawValue, action: .block)
        }
        let templates = RuleIndex(rules).scoped(to: "").mouseBindings(for: 1).templates
        let examples: [(ShapePreset, [StrokePoint])] = [
            (.v, [.init(4, 5), .init(52, 97), .init(103, 13)]),
            (.caret, [.init(7, 102), .init(46, 4), .init(98, 95)])
        ]
        for (preset, points) in examples {
            let expected = rules.first { $0.shapeName == preset.rawValue }!.id
            for stroke in [points, Array(points.reversed())] {
                guard case let .matched(id, _) = Shape.recognize(stroke, templates: templates).match else {
                    XCTFail("Missed \(preset)")
                }
                XCTAssertEqual(id, expected)
            }
        }
    }
    func testThumbnail() {
        func fit(_ points: [StrokePoint]) -> [StrokePoint] { Shape.thumbnail(points, width: 48, height: 24, padding: 5) }
        let line = fit([StrokePoint(440, 173), StrokePoint(0, 173)])
        XCTAssertEqual(line, [StrokePoint(43, 12), StrokePoint(5, 12)])
        let compressed = Shape.thumbnail([StrokePoint(440, 173), StrokePoint(0, 173)], width: 48, height: 24, padding: 5, maxWidthToHeightRatio: 2)
        XCTAssertEqual(compressed.count, 2)
        XCTAssertTrue(compressed[0].x - compressed[1].x < 26)
        XCTAssertEqual(compressed.map(\.y), [12, 12])
        XCTAssertEqual(fit([StrokePoint(220, 0), StrokePoint(220, 175)]), [StrokePoint(24, 5), StrokePoint(24, 19)])
        let seven = [StrokePoint(8, 30), StrokePoint(86, 30), StrokePoint(44, 108)]
        let preview = fit(seven)
        XCTAssertEqual(preview.count, seven.count)
        XCTAssertEqual(preview[1].x - preview[0].x, preview[2].y - preview[1].y)
        XCTAssertTrue(fit([StrokePoint(1, 1), StrokePoint(1, 1)]).isEmpty)
        XCTAssertTrue(fit([StrokePoint(0, 0), StrokePoint(.infinity, 1)]).isEmpty)
    }
    func testJitteredVMatchesV() {
        let v = Rule(kind: .gesture, points: Shape.preset(.v))
        let noisy = Shape.normalize(Shape.preset(.v))!.enumerated().map { i, p in
            StrokePoint(p.x * 140 + (i % 2 == 0 ? 1 : -1), p.y * 140 + (i % 3 == 0 ? 1 : -1))
        }
        guard case .matched(let id, _) = Shape.recognize(noisy, rules: [v]) else { XCTFail() }
        XCTAssertEqual(id, v.id)
    }
    func testAmbiguousShapesDoNotExecute() {
        let a = Rule(kind: .gesture, points: Shape.preset(.upRight))
        let b = Rule(kind: .gesture, points: Shape.preset(.upRight))
        XCTAssertEqual(Shape.recognize(Shape.preset(.upRight), rules: [a,b]), .ambiguous)
    }
    func testShortAndNonFinitePathsRejected() {
        XCTAssertNil(Shape.normalize([StrokePoint(0,0), StrokePoint(1,1)]))
        XCTAssertNil(Shape.normalize([StrokePoint(.infinity,0), StrokePoint(100,0)]))
        XCTAssertNil(Shape.normalize(Array(repeating: StrokePoint(0,0), count: 5000)))
    }
    func testAppOverrideBlocksGlobal() {
        let global = Rule(name: "Global", key: Shortcut(18,0x40000), action: .pageBack)
        let block = Rule(name: "Finder", key: global.triggerKey, action: .block, bundleID: "com.apple.finder")
        XCTAssertEqual(RuleResolver.scoped([global,block], bundleID: "com.apple.finder").map(\.id), [block.id])
        XCTAssertEqual(RuleResolver.scoped([global,block], bundleID: "com.apple.Safari").map(\.id), [global.id])
    }
    func testFreehandOverride() {
        let up = Shape.preset(.up), freehand = [StrokePoint(35,105), StrokePoint(36,70), StrokePoint(35,20)]
        let global = Rule(kind: .gesture, points: up, shapeName: "↑", action: .missionControl)
        var local = Rule(kind: .gesture, points: freehand, action: .copy, bundleID: "com.apple.Safari")
        func match(_ points: [StrokePoint], _ rules: [Rule], in app: String) -> Shape.Match {
            let expected = Shape.recognize(points, rules: RuleResolver.scoped(rules, bundleID: app))
            let scoped = RuleIndex(rules).scoped(to: app)
            let actual = Shape.recognize(points, templates: scoped.mouseBindings(for: 1).templates).match
            XCTAssertEqual(actual, expected)
            return actual
        }
        for preset in [false, true] {
            if preset { local.points = up; local.shapeName = "↑" }
            for drawn in [up, freehand] {
                guard case .matched(let a, _) = match(drawn, [global, local], in: local.bundleID),
                      case .matched(let b, _) = match(drawn, [global, local], in: "com.apple.finder") else { XCTFail("Missing override") }
                XCTAssertEqual(a, local.id); XCTAssertEqual(b, global.id)
            }
        }
        var other = local; other.id = UUID(); other.points = freehand; other.shapeName = ""
        XCTAssertEqual(match(freehand, [local, other, global], in: local.bundleID), .ambiguous)
        // Midway between two *distinct* directions is not a reason to pick the scoped rule.
        other.points = [StrokePoint(0,100), StrokePoint(30,0)]
        XCTAssertEqual(match([StrokePoint(0,100), StrokePoint(15,0)], [global, other], in: local.bundleID), .ambiguous)
    }
    func testRuleIndex() {
        let safari = "com.apple.Safari", finder = "com.apple.finder"
        let key = Shortcut(18, 0x40000)
        let global = Rule(key: key, action: .copy)
        let override = Rule(key: key, action: .block, bundleID: safari)
        let other = Rule(key: Shortcut(19, 0x40000), action: .paste, bundleID: finder)
        let click = Rule(kind: .click, button: 3, action: .copy)
        var double = Rule(kind: .click, button: 3, action: .paste, bundleID: safari)
        double.clickCount = 2
        let stroke = Rule(kind: .gesture, button: 3, points: Shape.preset(.up), action: .copy)
        let invalid = Rule(kind: .gesture, button: 3, action: .copy)
        let disabled = Rule(key: key, action: .paste, enabled: false)
        let rules = [global, click, other, stroke, double, override, invalid, disabled]
        let index = RuleIndex(rules)
        XCTAssertTrue(index.hasEnabledRules)
        XCTAssertFalse(index.hasConflicts)
        XCTAssertEqual(index.activeKeyboardRules, [global, other, override])
        for app in ["", safari, finder, "example.Other"] {
            let scope = index.scoped(to: app)
            let expected = RuleResolver.scoped(rules, bundleID: app)
            let keys = expected.filter { $0.kind == .keyboard }
            XCTAssertEqual(scope.keyboardRules, keys)
            XCTAssertEqual(scope.shortcuts, Set(keys.compactMap(\.triggerKey)))
            XCTAssertEqual(scope.keyboardRule(for: key), keys.first { $0.triggerKey == key })
            for button in 1...7 {
                let mouse = expected.filter { $0.kind != .keyboard && $0.mouseButton == button }
                let bindings = scope.mouseBindings(for: button)
                XCTAssertEqual(bindings.count, mouse.count)
                XCTAssertEqual(bindings.singleClick, mouse.first { $0.kind == .click && $0.clickCount == 1 })
                XCTAssertEqual(bindings.doubleClick, mouse.first { $0.kind == .click && $0.clickCount == 2 })
                XCTAssertEqual(bindings.templates.map(\.rule), mouse.filter { $0.kind == .gesture })
            }
        }
        XCTAssertFalse(RuleIndex([invalid, disabled]).hasEnabledRules)
        let duplicate = Rule(key: key, action: .paste)
        XCTAssertTrue(RuleIndex(rules + [duplicate]).hasConflicts)
        let duplicateClick = Rule(kind: .click, button: 3, action: .undo)
        let conflicting = RuleIndex([stroke, click, duplicateClick])
        let bindings = conflicting.scoped(to: safari).mouseBindings(for: 3)
        XCTAssertTrue(conflicting.hasConflicts)
        XCTAssertEqual(bindings.count, 3)
        XCTAssertEqual(bindings.singleClick, click)
        let oldScope = index.scoped(to: safari)
        XCTAssertEqual(RuleIndex([global]).scoped(to: safari).keyboardRule(for: key), global)
        XCTAssertEqual(oldScope.keyboardRule(for: key), override)
    }
    func testHotKeyFailures() {
        let safari = "com.apple.Safari", one = Shortcut(18, 0x40000), two = Shortcut(19, 0x40000)
        let a = Rule(key: one, action: .copy, bundleID: safari), b = Rule(key: two, action: .paste, bundleID: safari)
        let finder = Rule(key: two, action: .copy, bundleID: "com.apple.finder"), rules = [a,b,finder]
        var failures = HotKeyFailures()
        failures.update(rules: rules, attempted: [a,b], rejected: [one,two])
        failures.update(rules: rules, attempted: [], rejected: [])  // return to settings
        failures.update(rules: rules, attempted: [finder], rejected: [])
        XCTAssertEqual(failures.shortcuts, [one,two])
        failures.update(rules: rules, attempted: [a,b], rejected: [two])  // real retry of a
        XCTAssertEqual(failures.shortcuts, [two])
        var disabled = b; disabled.enabled = false
        failures.update(rules: [a,disabled,finder], attempted: [], rejected: [])
        XCTAssertTrue(failures.shortcuts.isEmpty)
        failures.update(rules: rules, attempted: [b], rejected: [two])
        failures.update(rules: [a,finder], attempted: [], rejected: [])  // deleted
        XCTAssertTrue(failures.shortcuts.isEmpty)
    }
    func testDisabledAndReviewRulesExcluded() {
        var rule = Rule(key: Shortcut(18,0x40000), action: .pageBack); rule.needsReview = true
        XCTAssertTrue(RuleResolver.scoped([rule], bundleID: "app").isEmpty)
        rule.needsReview = false; rule.enabled = false
        XCTAssertTrue(RuleResolver.scoped([rule], bundleID: "app").isEmpty)
    }
    func testDuplicateHotkeysDetectedButDifferentScopesAllowed() {
        let a = Rule(key: Shortcut(18,0x40000), action: .pageBack), b = Rule(key: Shortcut(18,0x40000), action: .copy)
        XCTAssertEqual(RuleResolver.conflicts([a,b]).count, 1)
        var scoped = b; scoped.bundleID = "com.apple.finder"
        XCTAssertTrue(RuleResolver.conflicts([a,scoped]).isEmpty)
    }
    func testConfigurationRoundTripAndDuplicateIDs() throws {
        let initial = Configuration.defaults
        let data = try JSONEncoder().encode(initial)
        XCTAssertEqual(try JSONDecoder().decode(Configuration.self, from: data), initial)
        try initial.validate()
        var duplicate = initial; duplicate.rules.append(duplicate.rules[0])
        XCTAssertThrowsError(try duplicate.validate())
    }
    func testStrokeDistinguishesClickAndDragAndBoundsDuration() {
        var session = StrokeSession(start: StrokePoint(0,0), time: 0)
        for i in 0..<8 { XCTAssertTrue(session.append(StrokePoint(i.isMultiple(of: 2) ? 1 : -1, 0), time: 0.01 * Double(i))) }
        XCTAssertTrue(session.append(StrokePoint(2,0), time: 0.1)); XCTAssertFalse(session.isDrag)
        XCTAssertTrue(session.append(StrokePoint(40,0), time: 0.2)); XCTAssertTrue(session.isDrag)
        XCTAssertTrue(session.append(StrokePoint(0,0), time: 0.3)); XCTAssertTrue(session.isDrag)
        XCTAssertFalse(session.append(StrokePoint(80,0), time: 11))
    }
    func testBABImportKnownKeyboardAndUnknownShape() throws {
        let root: [String:Any] = ["ruleOfKeyboard": [["AppName":"All Applications", "All Rules":[
            ["Enable":"1", "Gesture":["keyCode":18, "modifierFlags":270592], "Action":["ActionType":"Preset", "Action":"Page Back"]]
        ]]], "ruleOfNormalMouse": [["AppName":"All Applications", "All Rules":[
            ["Enable":"1", "Gesture":" IOf2Key", "Action":["ActionType":"Preset", "Action":"Mission Control"]]
        ]]]]
        let data = try NSKeyedArchiver.archivedData(withRootObject: root, requiringSecureCoding: true)
        let result = try BABImport.read(data)
        XCTAssertEqual(result.configuration.rules.count, 1)
        XCTAssertEqual(result.configuration.rules[0].triggerKey, Shortcut(18, 0x40000))
        XCTAssertEqual(result.configuration.rules[0].action, .pageBack)
        XCTAssertEqual(result.warnings, [L10n.text("已跳过 %1$@ 条不支持的规则。", "1")])
    }
    func testDefaultMissionControl() {
        let rules = RuleResolver.scoped(Configuration.defaults.rules, bundleID: "com.apple.finder").filter { $0.mouseButton == 1 }
        XCTAssertFalse(rules.contains { $0.kind == .click })
        guard case .matched(let id, _) = Shape.recognize([StrokePoint(20, 90), StrokePoint(20, 10)], rules: rules.filter { $0.kind == .gesture }) else { XCTFail("Upward gesture did not match") }
        XCTAssertEqual(rules.first { $0.id == id }?.action, .missionControl)
        let custom = Rule(kind: .gesture, points: Shape.preset(.up), action: .copy)
        var config = Configuration(rules: [custom]); config.addDefaultMissionControlGestureIfMissing()
        XCTAssertEqual(config.rules, [custom])
        var freehand = custom; freehand.points = [StrokePoint(35,105), StrokePoint(36,70), StrokePoint(35,20)]
        config = Configuration(rules: [freehand]); config.addDefaultMissionControlGestureIfMissing()
        XCTAssertEqual(config.rules, [freehand])  // migration must not make a user's own global ↑ ambiguous
        var full = Configuration(rules: (0..<Configuration.maxRules).map { Rule(name: "Rule \($0)", enabled: false) })
        full.addDefaultMissionControlGestureIfMissing(); XCTAssertEqual(full.rules.count, Configuration.maxRules)
    }
    func testLegacyMigration() {
        let kept = Rule(name: "User rule", enabled: false)
        let placeholder = Rule(name: "Old placeholder", kind: .gesture, enabled: false, needsReview: true)
        var config = Configuration(rules: [kept, placeholder])
        config.removeLegacyPlaceholders()
        config.addDefaultMissionControlGestureIfMissing()
        config.addDefaultMissionControlGestureIfMissing()
        XCTAssertEqual(config.rules.count, 2)
        XCTAssertEqual(config.rules[0], kept)
        XCTAssertEqual(config.rules[1].kind, .gesture)
        XCTAssertEqual(config.rules[1].points, Shape.preset(.up))
        XCTAssertEqual(config.rules[1].mouseButton, 1)
        XCTAssertEqual(config.rules[1].action, .missionControl)
        XCTAssertTrue(config.rules[1].enabled)
    }
    func testDiagnostics() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = DiagnosticLog(folder: folder, maxBytes: 880, archives: 2)
        for n in 0..<35 { log.record("test.line", ["n": String(n), "sample": "a\nb"]) }
        log.flush()
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.map(\.lastPathComponent).sorted(), ["GestureKeys.1.log", "GestureKeys.2.log", "GestureKeys.log"])
        var seen: [Int] = []
        for file in files.sorted(by: { a, b in
            let order = ["GestureKeys.2.log", "GestureKeys.1.log", "GestureKeys.log"]
            return order.firstIndex(of: a.lastPathComponent)! < order.firstIndex(of: b.lastPathComponent)!
        }) {
            let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
            XCTAssertEqual(permissions?.intValue, 0o600)
            let bytes = try Data(contentsOf: file)
            XCTAssertTrue(bytes.count <= 880)
            for line in bytes.split(separator: 0x0a) {
                let item = try JSONSerialization.jsonObject(with: Data(line)) as! [String: Any]
                XCTAssertEqual(item["session"] as? String, log.session)
                XCTAssertNotNil(item["time"] as? String)
                XCTAssertEqual(item["event"] as? String, "test.line")
                let fields = item["fields"] as! [String: String]
                XCTAssertEqual(fields["sample"], "a\nb")
                seen.append(Int(fields["n"]!)!)
            }
        }
        XCTAssertEqual(seen.last, 34)
        XCTAssertEqual(seen, Array((35 - seen.count)..<35))
    }
    func testBackup() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let storage = ConfigStorage(folder.appendingPathComponent("config.json"))
        func backups() throws -> [URL] {
            try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix("config-backup-") }
        }
        let first = Configuration.defaults
        try storage.save(first)
        let initially = try backups(); XCTAssertTrue(initially.isEmpty)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: storage.url.path)
        XCTAssertEqual(storage.savedAt, date)
        let expected = folder.appendingPathComponent(ConfigStorage.datedName("config-backup-", date: date))
        var second = first; second.showTrail = false
        try storage.save(second); try storage.save(second)
        XCTAssertEqual(try backups().map(\.lastPathComponent), [expected.lastPathComponent])
        XCTAssertEqual(try JSONDecoder().decode(Configuration.self, from: Data(contentsOf: expected)), first)
        let manual = folder.appendingPathComponent("config-before-import-test.json")
        try Data().write(to: manual)
        var third = second; third.trailStyle.width = 7
        try storage.save(third)
        let remaining = try backups()
        XCTAssertEqual(remaining.count, 1)
        guard let backup = remaining.first else { throw CocoaError(.fileNoSuchFile) }
        XCTAssertEqual(try JSONDecoder().decode(Configuration.self, from: Data(contentsOf: backup)), second)
        XCTAssertEqual(try JSONDecoder().decode(Configuration.self, from: Data(contentsOf: storage.url)), third)
        XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: backup.path)[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertTrue(FileManager.default.fileExists(atPath: manual.path))
    }
    func testLegacyBackup() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let storage = ConfigStorage(folder.appendingPathComponent("config.json"))
        try storage.save(Configuration.defaults)
        let legacy = folder.appendingPathComponent("config.previous.json")
        let bytes = try ConfigStorage.encode(Configuration(rules: []))
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try bytes.write(to: legacy)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: legacy.path)
        try storage.migrateLegacyBackup(); try storage.migrateLegacyBackup()
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.path))
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(ConfigStorage.datedName("config-backup-", date: date))), bytes)
        XCTAssertEqual(try JSONDecoder().decode(Configuration.self, from: Data(contentsOf: storage.url)).rules.count, 11)
    }
    func testSpaceShortcuts() throws {
        let left = try JSONDecoder().decode(ActionKind.self, from: Data(#""previousDesktop""#.utf8))
        let right = try JSONDecoder().decode(ActionKind.self, from: Data(#""nextDesktop""#.utf8))
        XCTAssertEqual(left.standardShortcut, Shortcut(123, 0x40000))
        XCTAssertEqual(right.standardShortcut, Shortcut(124, 0x40000))
        XCTAssertTrue(left.switchesSpace && right.switchesSpace)
        let oldName = Rule(name: "上一个桌面", action: left)
        XCTAssertEqual(oldName.displayName, left.title)
        XCTAssertEqual(oldName.name, "上一个桌面")
        XCTAssertTrue(oldName.action.isSystemShortcut)
        XCTAssertEqual(Rule(name: "my rule", action: left).displayName, "my rule")
        let rule = Rule(name: "Custom previous Space", output: Shortcut(123, 0x20000))
        let data = try ConfigStorage.encode(Configuration(rules: [rule]))
        let saved = try JSONDecoder().decode(Configuration.self, from: data)
        XCTAssertTrue(saved.rules[0].action.isSystemShortcut)
        XCTAssertEqual(saved.rules[0].shortcutToSend, Shortcut(123, 0x20000))
        XCTAssertFalse(ActionKind.pageBack.isSystemShortcut)
    }
    func testAppearance() throws {
        let legacy = Data(#"{"version":1,"rules":[],"showTrail":true}"#.utf8)
        var config = try JSONDecoder().decode(Configuration.self, from: legacy)
        XCTAssertEqual(config.appearance, .system)
        XCTAssertNil(config.storedAppearance)
        for appearance in AppAppearance.allCases {
            config.appearance = appearance
            let saved = try JSONDecoder().decode(Configuration.self, from: ConfigStorage.encode(config))
            XCTAssertEqual(saved.appearance, appearance)
        }
        config.appearance = .system
        XCTAssertNil(config.storedAppearance)
    }
    func testPreferences() throws {
        let oldTrail = Data(#"{"red":0.2,"green":0.4,"blue":0.8,"width":8}"#.utf8)
        let previous = try JSONDecoder().decode(TrailStyle.self, from: oldTrail)
        XCTAssertEqual(previous.effect, .line)
        XCTAssertEqual(previous.width, 8)
        XCTAssertEqual(previous.tint, TrailTint(0.2, 0.4, 0.8))
        var styled = Configuration.defaults
        styled.trailStyle = previous
        for effect in TrailEffect.allCases {
            styled.trailStyle.effect = effect
            let saved = try JSONDecoder().decode(Configuration.self, from: ConfigStorage.encode(styled))
            XCTAssertEqual(saved.trailStyle.effect, effect)
            XCTAssertEqual(saved.trailStyle.width, 5)
        }
        let effects = TrailEffect.allCases.filter { $0 != .line }
        let colors = effects.indices.map { TrailTint(Double($0) / Double(effects.count), 0.23, 0.5) }
        for (effect, color) in zip(effects, colors) {
            styled.trailStyle.effect = effect
            styled.trailStyle.tint = color
        }
        styled.trailStyle.effect = .line
        XCTAssertEqual(styled.trailStyle.tint, previous.tint)
        styled = try JSONDecoder().decode(Configuration.self, from: ConfigStorage.encode(styled))
        for (effect, color) in zip(effects, colors) {
            styled.trailStyle.effect = effect
            XCTAssertEqual(styled.trailStyle.tint, color)
        }

        var legacy = Configuration.defaults
        legacy.trailStyle.width = 12
        let decoded = try JSONDecoder().decode(Configuration.self, from: ConfigStorage.encode(legacy))
        XCTAssertEqual(decoded.trailStyle.width, 5)
        XCTAssertEqual(decoded.iconLocation, .menuBar)
        legacy.trailStyle.width = 13
        XCTAssertNil(try? legacy.validate())
        for location in IconLocation.allCases {
            var config = Configuration.defaults; config.iconLocation = location
            XCTAssertEqual(try JSONDecoder().decode(Configuration.self, from: ConfigStorage.encode(config)).iconLocation, location)
        }
    }
    func testClickScopes() {
        let single = Rule(kind: .click, action: .missionControl)
        var double = Rule(kind: .click, action: .closeTab); double.clickCount = 2
        var scoped = double; scoped.id = UUID(); scoped.bundleID = "com.apple.finder"
        XCTAssertTrue(RuleResolver.conflicts([single, double]).isEmpty)
        XCTAssertEqual(Set(RuleResolver.scoped([single, double, scoped], bundleID: scoped.bundleID).map(\.id)), Set([single.id, scoped.id]))
    }
    func testLibraryOrder() {
        let right = Rule(kind: .gesture, action: .copy)
        let side = Rule(kind: .click, button: 4, action: .paste)
        let middle = Rule(kind: .click, button: 2, action: .copy)
        let rightClick = Rule(kind: .click, action: .closeTab)
        let four = Rule(key: Shortcut(21, 0x40000), action: .pageBottom)
        let one = Rule(key: Shortcut(18, 0x40000), action: .pageBack)
        let commandOne = Rule(key: Shortcut(18, 0x100000), action: .openFinder)
        let rules = [side, right, commandOne, middle, four, rightClick, one]
        XCTAssertEqual(RuleResolver.libraryOrder(rules, keyboard: false).map(\.id), [right.id, rightClick.id, middle.id, side.id])
        XCTAssertEqual(RuleResolver.libraryOrder(rules, keyboard: true).map(\.id), [one.id, four.id, commandOne.id])
        var two = Rule(kind: .trackpad, action: .copy); two.padGesture = .twoLeft
        var three = Rule(kind: .trackpad, action: .copy); three.padGesture = .threeUp
        var threeAgain = Rule(kind: .trackpad, action: .paste); threeAgain.padGesture = .threeUp
        var fourTap = Rule(kind: .trackpad, action: .copy); fourTap.padGesture = .fourDoubleTap
        var drawing = Rule(kind: .trackpad, action: .copy); drawing.padGesture = .drawing
        let original = [drawing, three, fourTap, two, threeAgain, right]
        XCTAssertEqual(RuleResolver.trackpadLibraryOrder(original).map(\.id), [two.id, three.id, threeAgain.id, fourTap.id, drawing.id])
        XCTAssertEqual(original.map(\.id), [drawing.id, three.id, fourTap.id, two.id, threeAgain.id, right.id])
    }
    func testBlankRulesAndActions() {
        let rule = Rule(name: "", button: 0, action: .unassigned)
        XCTAssertTrue(rule.enabled); XCTAssertNil(rule.triggerKey); XCTAssertNil(rule.outputKey)
        XCTAssertTrue(rule.points.isEmpty); XCTAssertNotNil(rule.validationError)
        let groups = ActionKind.groups.flatMap { $0.1 }
        XCTAssertEqual(groups.count, Set(groups).count)
        let legacy: [ActionKind] = [.block, .appWindows, .screenshot]
        XCTAssertEqual(Set(groups + [.unassigned] + legacy), Set(ActionKind.allCases))
        for action in legacy {
            XCTAssertFalse(groups.contains(action))
            let fixtures = Configuration(rules: [Rule(kind: .click, action: action)])
            XCTAssertEqual(try? JSONDecoder().decode(Configuration.self, from: ConfigStorage.encode(fixtures)), fixtures)
            XCTAssertNil(fixtures.rules.first?.validationError)
        }
        for action in [.newTab, .closeTab, .reopenTab, .nextTab, .previousTab] as [ActionKind] {
            XCTAssertTrue(groups.contains(action))
            XCTAssertNotNil(action.standardShortcut)
        }
        // Control-Tab is the tab shortcut browsers document, so the fixed actions must send it.
        XCTAssertEqual(ActionKind.nextTab.standardShortcut, Shortcut(48, 0x40000))
        XCTAssertEqual(ActionKind.previousTab.standardShortcut, Shortcut(48, 0x60000))
        // Dictation invokes the foreground Edit menu through Accessibility.
        for action in groups where ![.shortcut, .openApplication, .openLink, .openFileOrFolder, .dictation].contains(action) {
            XCTAssertTrue(action.standardShortcut != nil || action.systemAppPath != nil)
        }
    }
    func testOpenLocations() throws {
        var unnamed = Rule(kind: .click, action: .minimizeWindow)
        XCTAssertNil(unnamed.validationError)
        XCTAssertEqual(unnamed.displayName, ActionKind.minimizeWindow.title)
        unnamed.name = "  My remark  "
        XCTAssertEqual(unnamed.displayName, "My remark")
        XCTAssertEqual(unnamed.actionDescription, ActionKind.minimizeWindow.title)
        let restored = try JSONDecoder().decode(Rule.self, from: JSONEncoder().encode(unnamed))
        XCTAssertEqual(restored.name, unnamed.name)
        var shortcut = Rule(kind: .click, action: .shortcut, output: Shortcut(12, 0x100000))
        XCTAssertEqual(shortcut.actionDescription, "\(ActionKind.shortcut.title) | ⌘ + Q")
        shortcut.action = .openApplication
        shortcut.appPath = "/Applications/RustDesk.app"
        XCTAssertEqual(shortcut.actionDescription, "\(ActionKind.openApplication.title) | RustDesk")
        var link = Rule(name: "Docs", kind: .click, action: .openLink)
        XCTAssertNotNil(link.validationError)
        for input in ["example.com", "https:///no-host", "http://exa mple.com", "file:///tmp/test", "javascript:alert(1)", "https://user:secret@example.com"] {
            link.linkAddress = input
            XCTAssertNil(link.locationToOpen)
            XCTAssertNotNil(link.validationError)
        }
        link.linkAddress = "  https://example.com/path?q=test&mode=2#guide  "
        XCTAssertEqual(link.locationToOpen?.absoluteString, "https://example.com/path?q=test&mode=2#guide")
        XCTAssertNil(link.validationError)
        XCTAssertEqual(link.actionDescription, "\(ActionKind.openLink.title) | example.com")
        XCTAssertNotNil(Rule.webURL("http://127.0.0.1:8080"))
        var item = Rule(name: "Project files", kind: .click, action: .openFileOrFolder)
        for path in ["", "./folder", "~/Downloads", "/tmp/not\0allowed"] {
            item.fileOrFolderPath = path
            XCTAssertNil(item.locationToOpen)
            XCTAssertNotNil(item.validationError)
        }
        for path in ["/tmp/项目文件", "/tmp/Project files/Notes.txt"] {
            item.fileOrFolderPath = path
            XCTAssertEqual(item.locationToOpen?.path, path)
            XCTAssertNil(item.validationError)
        }
        var app = Rule(name: "Finder", kind: .click, action: .openApplication)
        app.appPath = "/System/Library/CoreServices/Finder.app"
        XCTAssertNil(app.locationToOpen)
        let config = Configuration(rules: [link, item, app])
        XCTAssertEqual(try JSONDecoder().decode(Configuration.self, from: ConfigStorage.encode(config)), config)
    }
    func testExportTargets() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        var rule = Rule(name: "Keep my name", kind: .click, output: Shortcut(18,0x40000), note: "Keep my note")
        rule.linkAddress = "https://example.invalid/?token=test-private"; rule.appPath = "/Test.app"; rule.fileOrFolderPath = "/tmp/test-path"
        for action in [ActionKind.copy, .openLink, .openApplication, .openFileOrFolder, .shortcut] {
            rule.action = action
            try ConfigStorage.export(Configuration(rules: [rule]), to: url)
            let (restored, warnings) = try ConfigStorage.importFile(at: url)
            XCTAssertTrue(warnings.isEmpty)
            let saved = restored.rules[0]
            XCTAssertEqual(saved.linkAddress, action == .openLink ? rule.linkAddress : nil)
            XCTAssertEqual(saved.fileOrFolderPath, action == .openFileOrFolder ? rule.fileOrFolderPath : nil)
            XCTAssertEqual(saved.appPath, action == .openApplication ? rule.appPath : "")
            XCTAssertEqual(saved.outputKey, action == .shortcut ? rule.outputKey : nil)
            XCTAssertEqual(saved.id, rule.id); XCTAssertEqual(saved.name, rule.name); XCTAssertEqual(saved.note, rule.note)
            XCTAssertEqual(try String(contentsOf: url, encoding: .utf8).contains("test-private"), action == .openLink)
        }
    }
    func testLargeExport() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let json = folder.appendingPathComponent("rules.json"), bab = folder.appendingPathComponent("rules.BABPreset")
        let points = (0..<1_500).map { StrokePoint(42, Double($0) / 8) }
        let config = Configuration(rules: (0..<60).map { Rule(kind: .gesture, points: points, action: .copy, bundleID: "test.app\($0)") })
        try ConfigStorage.export(config, to: json)
        let bytes = try json.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        XCTAssertTrue(bytes > 4_000_000)
        let (restored, warnings) = try ConfigStorage.importFile(at: json)
        XCTAssertTrue(restored == config && warnings.isEmpty)
        // Sparse files: verify both size guards without allocating giant archives or decoding them.
        for (url, size, message) in [(bab, 4_000_001, L10n.text("预设文件超过 4 MB。")),
                                     (json, 256_000_001, L10n.text("配置文件超过 %1$@ MB。", "256"))] {
            try Data().write(to: url)
            let handle = try FileHandle(forWritingTo: url)
            try handle.truncate(atOffset: UInt64(size)); try handle.close()
            do { _ = try ConfigStorage.importFile(at: url); XCTFail("Oversize import succeeded") }
            catch let error as ConfigError { XCTAssertEqual(error.localizedDescription, message) }
        }
    }
    func testActualUserExportWhenSupplied() throws {
        guard let path = ProcessInfo.processInfo.environment["BAB_INPUT"] else { throw XCTSkip("No local export supplied") }
        let result = try BABImport.read(from: URL(fileURLWithPath: path))
        XCTAssertFalse(result.configuration.rules.isEmpty)
        XCTAssertTrue(result.configuration.rules.allSatisfy { $0.validationError == nil })
        XCTAssertEqual(try JSONDecoder().decode(Configuration.self, from: ConfigStorage.encode(result.configuration)), result.configuration)
    }
}

extension GestureCoreTests {
    func testDrawingIntent() {
        func drawing(_ preset: ShapePreset, app: String = "") -> Rule {
            var r = Rule(kind: .trackpad, points: Shape.preset(preset), shapeName: preset.rawValue, action: .copy, bundleID: app)
            r.padGesture = .drawing
            return r
        }
        let browser = RuleIndex([drawing(.v), drawing(.two)]).scoped(to: "test.browser")
        XCTAssertTrue(browser.padShapes.contains(where: \.supportsTwoFingerDrawing))

        for height in [80.44, 99.0] {
            let aspect = 1.48
            func contacts(_ gap: Double, _ x: Double, _ y: Double) -> [TrackpadContact] {
                let radius = gap / (2 * height * aspect)
                return [TrackpadContact(1, x - radius, y), TrackpadContact(2, x + radius, y)]
            }
            var s = TrackpadSession()
            func move(_ gap: Double, _ x: Double, _ y: Double, _ t: Double,
                      canvas: Bool = false, swipes: Set<TrackpadGesture> = [], drawingEnabled: Bool = true) {
                XCTAssertNil(s.update(contacts(gap, x, y), time: t, context: 0, allowDrawing: drawingEnabled,
                                      aspectRatio: aspect, recordOnCanvas: canvas, twoFingerSwipes: swipes,
                                      heightMM: height))
            }
            func lift() -> TrackpadStroke? { s.update([], time: 1, context: 0, allowDrawing: true) }
            let relaxedPair = contacts(21, 0.4, 0.3)
            XCTAssertTrue(TrackpadSession.fingersAreClose(relaxedPair, aspectRatio: aspect, heightMM: height))
            XCTAssertFalse(TrackpadSession.fingersAreClose(relaxedPair, aspectRatio: aspect, heightMM: height, maximumGapMM: 18))
            XCTAssertTrue(TrackpadSession.fingersAreClose(contacts(25, 0.4, 0.3), aspectRatio: aspect, heightMM: height, maximumGapMM: 26))
            for limit in [18, 22, 26] {
                _ = s.update(relaxedPair, time: 0, context: 0, allowDrawing: true, aspectRatio: aspect,
                             heightMM: height, maximumGapMM: limit)
                move(21, 0.5, 0.6, 0.2)
                move(21, 0.6, 0.3, 0.4)
                XCTAssertEqual(lift() != nil, limit >= 21)
            }
            for gap in [22.5, 25.0, 28.0] {
                XCTAssertFalse(TrackpadSession.fingersAreClose(contacts(gap, 0.4, 0.3), aspectRatio: aspect, heightMM: height))
                for canvas in [false, true] {
                    move(gap, 0.3, 0.3, 0, canvas: canvas)
                    move(16, 0.4, 0.6, 0.2)
                    move(16, 0.5, 0.3, 0.4)
                    XCTAssertTrue(s.committedToScroll && s.drawingPoints.isEmpty && !s.shouldConsumePairScroll)
                    XCTAssertTrue(s.trailPoints(swipes: [], allowDrawing: true).isEmpty)
                    XCTAssertNil(lift())
                }
            }
            // Keep the whole vertical lead even when only V and 2 are configured.
            for (sign, side, shape) in [(1.0, -1.0, ShapePreset.downThenLeft), (1, 1, .l),
                                        (-1, -1, .upThenLeft), (-1, 1, .upThenRight)] {
                for limit in [25, 26] {
                    let y = 0.5 - sign * 0.2
                    let gap = Double(limit - 7)
                    _ = s.update(contacts(gap, 0.5, y), time: 0, context: 0, allowDrawing: true,
                                 aspectRatio: aspect, heightMM: height, maximumGapMM: limit)
                    move(gap, 0.5, y + sign * 0.08, 0.1)
                    move(gap, 0.5, y + sign * 0.4, 0.6)
                    XCTAssertFalse(s.committedToScroll)
                    XCTAssertTrue(s.trailPoints(swipes: [], allowDrawing: true).isEmpty)
                    move(gap, 0.5 + side * 0.4 / aspect, y + sign * 0.4, 0.9)
                    XCTAssertTrue(s.shouldConsumePairScroll)
                    XCTAssertEqual(s.trailPoints(swipes: [], allowDrawing: true).count, 4)
                    guard case .twoFingerDrawing(let path) = lift(), path.count == 4 else { XCTFail("Lost vertical lead") }
                    XCTAssertEqual(Shape.recognize(path, templates: browser.padShapes).match, .noMatch)
                    let corner = drawing(shape)
                    guard case .matched(let id, _) = Shape.recognize(path, rules: [corner]), id == corner.id else {
                        XCTFail("Wrong corner after vertical lead")
                    }
                }
            }
            move(18, 0.5, 0.2, 0, swipes: [.twoRight], drawingEnabled: false)
            move(18, 0.5, 0.35, 0.1)
            XCTAssertTrue(s.committedToScroll)
            XCTAssertNil(lift())
            move(18, 0.5, 0.2, 0, canvas: true, drawingEnabled: false)
            move(18, 0.5, 0.6, 0.6)
            move(18, 0.75, 0.6, 0.9)
            guard case .twoFingerDrawing = lift() else { XCTFail("Lost canvas L") }
            move(16, 0.3, 0.3, 0, swipes: [.twoDown])
            move(16, 0.3, 0.6, 0.3)
            XCTAssertEqual(lift(), .swipe(.twoDown))
            move(16, 0.3, 0.3, 0)
            move(16, 0.4, 0.6, 0.2)
            move(16, 0.5, 0.3, 0.4)
            XCTAssertTrue(s.shouldConsumePairScroll)
            guard case .twoFingerDrawing = lift() else { XCTFail("Lost V") }
            move(16, 0.3, 0.3, 0)
            move(25, 0.3, 0.4, 0.1)
            move(25, 0.3, 0.5, 0.2)
            XCTAssertTrue(s.committedToScroll)
            move(16, 0.6, 0.5, 0.4)
            XCTAssertNil(lift())
        }
    }

    func testFingerGapLimit() {
        let width = 118.97, height = 80.44
        var session = TrackpadSession()
        func move(_ i: Int, _ gap: Double, limit: Int = 22, straight: Bool = false) {
            let x = 0.35 + (straight ? 0 : Double(max(i - 5, 0)) * 0.06)
            let y = 0.2 + Double(min(i, 5)) * 0.06
            // Round each position independently, as in GKContact.
            let radius = gap / (2 * width)
            let contacts = [TrackpadContact(1, Double(Float(x - radius)), y),
                            TrackpadContact(2, Double(Float(x + radius)), y)]
            XCTAssertNil(session.update(contacts, time: Double(i) * 0.01, context: 0, allowDrawing: true,
                                        aspectRatio: width / height, twoFingerSwipes: [.twoDown],
                                        heightMM: height, maximumGapMM: limit))
        }
        func lift() -> TrackpadStroke? { session.update([], time: 0.2, context: 0, allowDrawing: true) }
        for gap in [19.0, 20, 22, 22.01, 23, 24] {
            for i in 0...10 { move(i, gap) }
            XCTAssertEqual(lift() != nil, gap <= 22)
        }
        for breach in [0, 2, 8, 10] {
            for i in 0...10 {
                // Changing preferences during the stroke must not relax its limit.
                move(i, i == breach ? 24 : 19, limit: i == 0 ? 22 : 26)
                if i >= breach {
                    XCTAssertFalse(session.isDrawingWithPair)
                    XCTAssertTrue(session.drawingPoints.isEmpty)
                    XCTAssertTrue(session.trailPoints(swipes: [.twoDown], allowDrawing: true).isEmpty)
                    XCTAssertEqual(session.committedToScroll, breach <= 5)
                }
            }
            XCTAssertNil(lift())
            XCTAssertEqual(session.lastDrawingRejection, breach == 0 ? .fingersTooFarApart : .fingersMovedApart)
        }
        for i in 0...5 { move(i, i == 3 ? 24 : 19, straight: true) }
        XCTAssertNil(lift())
        for i in 0...5 { move(i, 24, limit: 24, straight: true) }
        XCTAssertEqual(lift(), .swipe(.twoDown))
    }

    func testTwoFingerDrawing() {
        let arc = Shape.preset(.c).map { StrokePoint(0.48 + $0.x / 450, 0.3 + $0.y / 320) }
        func replay(_ path: [StrokePoint], gap: Double = 0.13, change: Double = 0, click: Bool = false,
                    rotate: Bool = false, enabled: Bool = true, interrupted: Bool = false) -> TrackpadStroke? {
            var session = TrackpadSession()
            let first = path[0]
            _ = session.update([TrackpadContact(3, first.x - gap / 2, first.y)], time: 0, context: 1, allowDrawing: enabled, aspectRatio: 1.48)
            for (i, p) in path.enumerated() {
                let dx = gap + change * Double(i) / Double(path.count - 1)
                let dy = rotate ? 0.17 * Double(i) / Double(path.count - 1) : 0
                let a = TrackpadContact(3, p.x - dx / 2, p.y - dy), b = TrackpadContact(8, p.x + dx / 2, p.y + dy)
                XCTAssertNil(session.update(i.isMultiple(of: 2) ? [a,b] : [b,a], time: 0.02 + Double(i) * 0.01,
                                            context: 1, allowDrawing: enabled, pressed: click && i == 2, aspectRatio: 1.48))
            }
            let end = 0.04 + Double(path.count) * 0.01
            _ = session.update([TrackpadContact(8, first.x, first.y)], time: end, context: 1, allowDrawing: enabled)
            return session.update([], time: end + 0.02, context: interrupted ? 2 : 1, allowDrawing: enabled)
        }
        let corners: [ShapePreset] = [.upThenLeft, .upThenRight, .downThenLeft, .l, .leftThenUp, .leftThenDown, .rightThenUp, .rightThenDown]
        let cornerRules = corners.map { preset -> Rule in
            var rule = Rule(kind: .trackpad, points: Shape.preset(preset), shapeName: preset.rawValue, action: .block)
            rule.padGesture = .drawing
            return rule
        }
        for (preset, rule) in zip(corners, cornerRules) {
            let vertices = Shape.preset(preset).map { StrokePoint(0.36 + $0.x / 500, 0.32 + $0.y / 350) }
            let path = (0..<2).flatMap { segment in
                (0..<10).map { i in
                    let t = Double(i) / 10
                    return StrokePoint(vertices[segment].x * (1 - t) + vertices[segment + 1].x * t,
                                       vertices[segment].y * (1 - t) + vertices[segment + 1].y * t)
                }
            } + [vertices[2]]
            guard case .twoFingerDrawing(let stroke) = replay(path),
                  case .matched(let id, _) = Shape.recognize(stroke, rules: cornerRules), id == rule.id
            else { XCTFail("Two-finger corner did not match \(preset)") }
        }
        guard case .twoFingerDrawing(let points) = replay(arc) else { XCTFail("Paired C with staggered touchdown and lift") }
        XCTAssertEqual(points.count, arc.count)
        var c = Rule(kind: .trackpad, points: Shape.preset(.c), action: .block)
        c.padGesture = .drawing
        guard case .matched(let id, _) = Shape.recognize(points, rules: [c]) else { XCTFail("Pair midpoint must match saved freehand C") }
        XCTAssertEqual(id, c.id)
        let savedC = (0...80).map { i -> StrokePoint in
            let angle = (-32.0 - Double(i) * 296 / 80) * .pi / 180
            return StrokePoint(60 + 51 * cos(angle), 58 + 47 * sin(angle))
        }
        c.points = savedC
        for range in [10...72, 19...67, 0...56, 22...80] {
            guard case .matched(let match, _) = Shape.recognize(Array(savedC[range]), rules: [c]) else {
                XCTFail("Open C with trimmed ends should match an existing freehand binding")
            }
            XCTAssertEqual(match, c.id)
        }
        for other in [ShapePreset.circle, .v, .less, .down, .l] {
            XCTAssertEqual(Shape.recognize(Shape.preset(other), rules: [c]), .noMatch)
        }
        guard case .matched(let backward, _) = Shape.recognize(Array(savedC.reversed()), rules: [c]), backward == c.id
        else { XCTFail("A C can start at the lower tip") }
        var reverseC = c
        reverseC.id = UUID()
        reverseC.points = Array(savedC.reversed())
        guard case .matched(let reverseID, _) = Shape.recognize(Array(savedC[19...67].reversed()), rules: [reverseC])
        else { XCTFail("Reverse-recorded C should tolerate the same open ends") }
        XCTAssertEqual(reverseID, reverseC.id)
        for (points, expected) in [(savedC, c.id), (Array(savedC.reversed()), reverseC.id)] {
            guard case .matched(let id, _) = Shape.recognize(points, rules: [c, reverseC]), id == expected
            else { XCTFail("Respect separately recorded C directions") }
        }
        let almostClosedC = (0...50).map { i -> StrokePoint in
            let angle = (-14.0 - 332.0 * Double(i) / 50) * .pi / 180
            return StrokePoint(50 + 50 * cos(angle), 50 + 47 * sin(angle))
        }
        guard case .matched(let id, _) = Shape.recognize(almostClosedC, rules: [c]), id == c.id
        else { XCTFail("A C with a small opening on its right still matches") }

        for (sweep, width, tilt) in [(100.0, 0.70, 0.0), (133, 0.55, -0.43), (175, 0.85, 0.50)] {
            let roughC = (0...49).map { i -> StrokePoint in
                let angle = (.pi / 180) * (180 + sweep * (0.5 - pow(Double(i) / 49, 1.25)))
                let x = width * cos(angle) + 0.015 * sin(Double(i) * 1.7), y = sin(angle)
                return StrokePoint(0.53 + 0.13 * (x * cos(tilt) - y * sin(tilt)),
                                   0.54 + 0.19 * (x * sin(tilt) + y * cos(tilt)))
            }
            guard case .twoFingerDrawing(let roughPoints) = replay(roughC),
                  case .matched(let matched, _) = Shape.recognize(roughPoints, rules: [c]) else {
                XCTFail("A short, narrow or tilted C without neat tips should still match")
            }
            XCTAssertEqual(matched, c.id)
        }
        let shallowScroll = (0...30).map { i -> StrokePoint in
            let t = Double(i) / 30
            return StrokePoint(0.53 - 0.007 * sin(.pi * t), 0.33 + 0.30 * t)
        }
        XCTAssertNil(replay(shallowScroll))
        let rightArc = savedC.map { StrokePoint(120 - $0.x, $0.y) }
        XCTAssertEqual(Shape.recognize(rightArc, rules: [c]), .noMatch)
        var seven = Rule(kind: .trackpad, points: Shape.preset(.seven), action: .block)
        seven.padGesture = .drawing
        guard case .matched(let sevenID, _) = Shape.recognize(seven.points, rules: [c, seven]), sevenID == seven.id
        else { XCTFail("C tolerance must preserve the 7 binding") }
        // One finger has already begun to move when the second lands. A transient
        // wobble within the gap limit must not cancel an otherwise coherent pair.
        var latePair = TrackpadSession()
        _ = latePair.update([TrackpadContact(3, 0.40, 0.29)], time: 0, context: 1, allowDrawing: true)
        _ = latePair.update([TrackpadContact(3, 0.49, 0.32)], time: 0.12, context: 1, allowDrawing: true)
        for (i, point) in arc.enumerated() {
            let gap = i == 10 ? 0.26 : 0.12
            _ = latePair.update([TrackpadContact(3, point.x-gap/2, point.y), TrackpadContact(8, point.x+gap/2, point.y)],
                                time: 0.27 + Double(i)*0.01, context: 1, allowDrawing: true, aspectRatio: 1.48)
        }
        guard case .twoFingerDrawing = latePair.update([], time: 0.70, context: 1, allowDrawing: true)
        else { XCTFail("Late second finger and brief finger slip should still draw") }

        for delta in [(0.0,0.3), (0.3,0), (0.25,0.25), (-0.15,-0.3)] {
            let scroll = (0...20).map { i in StrokePoint(0.5 + delta.0 * Double(i) / 20, 0.45 + delta.1 * Double(i) / 20) }
            XCTAssertNil(replay(scroll))
            XCTAssertNil(replay(scroll + scroll.reversed()))
        }
        XCTAssertNil(replay(arc, gap: 0.35))
        XCTAssertNil(replay(arc, change: 0.15))
        XCTAssertNil(replay(arc, rotate: true))
        XCTAssertNil(replay(arc, click: true))
        XCTAssertNil(replay(arc, enabled: false))
        XCTAssertNil(replay(arc, interrupted: true))
    }

    func testTrackpad() {
        func touches(_ n: Int, _ dx: Double = 0, _ dy: Double = 0) -> [TrackpadContact] {
            (0..<n).map { TrackpadContact($0, 0.3 + Double($0) * 0.05 + dx, 0.45 + dy) }
        }
        for n in [1, 2, 3, 4, 5] {
            for (dx, dy, three, four) in [(0.2, 0.0, TrackpadGesture.threeRight, TrackpadGesture.fourRight),
                                            (-0.2, 0, .threeLeft, .fourLeft), (0, -0.2, .threeUp, .fourUp),
                                            (0, 0.2, .threeDown, .fourDown)] {
                var s = TrackpadSession()
                for count in 1...n {
                    XCTAssertNil(s.update(touches(count), time: Double(count) * 0.01, context: 1, allowDrawing: true))
                }
                XCTAssertNil(s.update(touches(n, dx, dy), time: 0.2, context: 1, allowDrawing: true))
                if n > 1 { XCTAssertNil(s.update(touches(1, dx, dy), time: 0.25, context: 1, allowDrawing: true)) }
                let end = s.update([], time: 0.3, context: 1, allowDrawing: true)
                XCTAssertEqual(end, n == 3 ? .swipe(three) : n == 4 ? .swipe(four) : nil)
                XCTAssertNil(s.update([], time: 0.4, context: 1, allowDrawing: true))
            }
        }
        for (x,y,context,pressed) in [(0.02, 0.0, UInt64(1), false), (0.2, 0.2, 1, false),
                                       (0.2, 0, 2, false), (0.2, 0, 1, true)] {
            var s = TrackpadSession()
            _ = s.update(touches(3), time: 1, context: 1, allowDrawing: false)
            _ = s.update(touches(3,x,y), time: 1.2, context: context, allowDrawing: false, pressed: pressed)
            XCTAssertNil(s.update([], time: 1.4, context: context, allowDrawing: false))
        }
        func tap(_ session: inout TrackpadSession, _ n: Int, at time: Double, dx: Double = 0,
                 moved: Double = 0, pressed: Bool = false, context: UInt64 = 1) -> TrackpadStroke? {
            _ = session.update(touches(1, dx), time: time, context: context, allowDrawing: false)
            _ = session.update(touches(n, dx), time: time + 0.02, context: context, allowDrawing: false, pressed: pressed)
            _ = session.update(touches(n, dx + moved), time: time + 0.04, context: context, allowDrawing: false)
            _ = session.update(touches(1, dx), time: time + 0.06, context: context, allowDrawing: false)
            return session.update([], time: time + 0.08, context: context, allowDrawing: false)
        }
        var pair = TrackpadSession()
        XCTAssertNil(tap(&pair, 3, at: 0))
        XCTAssertEqual(tap(&pair, 3, at: 0.22, dx: 0.015), .tap(.threeDoubleTap))
        XCTAssertNil(tap(&pair, 3, at: 0.42))
        var fourPair = TrackpadSession()
        XCTAssertNil(tap(&fourPair, 4, at: 0))
        XCTAssertEqual(tap(&fourPair, 4, at: 0.22), .tap(.fourDoubleTap))
        XCTAssertNil(tap(&fourPair, 4, at: 0.45))
        XCTAssertNil(tap(&fourPair, 3, at: 0.65))
        var twoPair = TrackpadSession()
        XCTAssertNil(tap(&twoPair, 2, at: 0))
        XCTAssertEqual(tap(&twoPair, 2, at: 0.22), .tap(.twoDoubleTap))
        for (dx, dy, gesture) in [(0.20, 0.0, TrackpadGesture.twoRight), (-0.20, 0.0, .twoLeft),
                                   (0.0, -0.20, .twoUp), (0.0, 0.20, .twoDown)] {
            for bound: Set<TrackpadGesture> in [[], [gesture]] {
                var session = TrackpadSession()
                _ = session.update(touches(2), time: 0, context: 0, allowDrawing: true, twoFingerSwipes: bound)
                _ = session.update(touches(2, dx, dy), time: 0.2, context: 0, allowDrawing: true, twoFingerSwipes: bound)
                XCTAssertEqual(session.trailPoints(swipes: bound, allowDrawing: true).count, bound.isEmpty ? 0 : 2)
                XCTAssertEqual(session.update([], time: 0.3, context: 0, allowDrawing: false, twoFingerSwipes: bound),
                               bound.isEmpty ? nil : .swipe(gesture))
            }
        }
        var liveDrawing = TrackpadSession()
        _ = liveDrawing.update(touches(2), time: 0, context: 1, allowDrawing: true)
        _ = liveDrawing.update(touches(2, 0.10, 0.15), time: 0.1, context: 1, allowDrawing: true)
        XCTAssertTrue(liveDrawing.trailPoints(swipes: [], allowDrawing: true).isEmpty)
        _ = liveDrawing.update(touches(2, 0.20, 0), time: 0.2, context: 1, allowDrawing: true)
        XCTAssertEqual(liveDrawing.trailPoints(swipes: [], allowDrawing: true), liveDrawing.drawingPoints)
        XCTAssertEqual(liveDrawing.drawingPoints.count, 3)
        XCTAssertTrue(liveDrawing.trailPoints(swipes: [], allowDrawing: false).isEmpty)
        _ = liveDrawing.update(touches(2, 0.20, 0), time: 0.25, context: 2, allowDrawing: true)
        XCTAssertTrue(liveDrawing.trailPoints(swipes: [], allowDrawing: true).isEmpty)
        for (count, start, dx, moved, pressed, epoch) in [
            (2, 0.2, 0.0, 0.0, false, UInt64(1)), (4, 0.2, 0, 0, false, 1),
            (3, 0.8, 0, 0, false, 1), (3, 0.2, 0.2, 0, false, 1),
            (3, 0.2, 0, 0.08, false, 1), (3, 0.2, 0, 0, true, 1), (3, 0.2, 0, 0, false, 2)
        ] {
            var session = TrackpadSession()
            XCTAssertNil(tap(&session, 3, at: 0))
            XCTAssertNil(tap(&session, count, at: start, dx: dx, moved: moved, pressed: pressed, context: epoch))
        }
        // A 0.14-height swipe spans less than 0.10 of the width on a MacBook trackpad.
        for n in [3, 4] {
            for (dx, dy, expected) in [(0.14, 0.0, n == 3 ? TrackpadGesture.threeRight : .fourRight),
                                       (-0.14, 0.0, n == 3 ? .threeLeft : .fourLeft),
                                       (0, 0.14, n == 3 ? .threeDown : .fourDown),
                                       (0, -0.14, n == 3 ? .threeUp : .fourUp)] {
                var session = TrackpadSession()
                _ = session.update(touches(n), time: 0, context: 1, allowDrawing: false, aspectRatio: 1.48, recordSwipeTrail: true)
                XCTAssertTrue(session.trailPoints(swipes: [expected], allowDrawing: false).isEmpty)
                _ = session.update(touches(n, dx / 1.48, dy), time: 0.2, context: 1, allowDrawing: false, aspectRatio: 1.48, recordSwipeTrail: true)
                let trail = session.trailPoints(swipes: [expected], allowDrawing: false)
                XCTAssertEqual(trail.count, 2)
                if let first = trail.first, let last = trail.last {
                    XCTAssertTrue(abs(last.x - first.x - dx * 100) < 0.01)
                    XCTAssertTrue(abs(last.y - first.y - dy * 100) < 0.01)
                }
                XCTAssertTrue(session.trailPoints(swipes: [], allowDrawing: false).isEmpty)
                XCTAssertEqual(session.update([], time: 0.3, context: 1, allowDrawing: false), .swipe(expected))
                XCTAssertTrue(session.trailPoints(swipes: [expected], allowDrawing: false).isEmpty)
            }
        }
        let template = Shape.preset(.v)
        var drawing = Rule(name: "V", kind: .trackpad, points: template, shapeName: "V", action: .dictation)
        drawing.padGesture = .drawing
        // A single finger must never draw, even after a long dwell or on the editor canvas.
        for canvas in [false, true] {
            for dwell in [0.02, 0.5, 1.0] {
                var session = TrackpadSession()
                let path = [StrokePoint(0.3,0.1), StrokePoint(0.4,0.3), StrokePoint(0.5,0.5), StrokePoint(0.7,0.1)]
                _ = session.update([TrackpadContact(9, path[0].x, path[0].y)], time: 0, context: 0, allowDrawing: true, recordOnCanvas: canvas)
                for (i, point) in path.enumerated() {
                    XCTAssertNil(session.update([TrackpadContact(9, point.x, point.y)], time: dwell + Double(i) * 0.02, context: 0, allowDrawing: true, recordOnCanvas: canvas))
                    XCTAssertTrue(session.drawingPoints.isEmpty)
                }
                XCTAssertNil(session.update([], time: dwell + 0.2, context: 0, allowDrawing: true, recordOnCanvas: canvas))
            }
        }
        var plain = Rule(kind: .trackpad, action: .nextDesktop)
        plain.padGesture = .threeRight
        var selected = plain
        selected.id = UUID(); selected.action = .paste; selected.requiresTextSelection = true
        var local = plain
        local.id = UUID(); local.bundleID = "test.editor"; local.action = .pressReturn
        let rules = [plain, selected, local, drawing]
        let index = RuleIndex(rules)
        XCTAssertFalse(index.hasConflicts)
        let scoped = index.scoped(to: "test.editor")
        XCTAssertEqual(scoped.padSwipes[.threeRight], local)
        XCTAssertEqual(scoped.selectionSwipes[.threeRight], selected)
        XCTAssertEqual(scoped.padShapes.first?.rule, drawing)
        XCTAssertEqual(scoped.mouseBindings(for: 1).count, 0)
        XCTAssertTrue(RuleResolver.libraryOrder(rules, keyboard: false).isEmpty)
        XCTAssertEqual(try? JSONDecoder().decode([Rule].self, from: JSONEncoder().encode(rules)), rules)
    }
}
