import AppKit
import CryptoKit
import GestureCore

@MainActor
final class AppUpdater: ObservableObject {
    enum State {
        case idle, checking, current, checkFailed, downloadFailed, installFailed, unavailable(String)
        case available(UpdateRelease), downloading(UpdateRelease), ready(UpdateRelease), installing(UpdateRelease), unwritable(UpdateRelease)

        var release: UpdateRelease? {
            switch self {
            case .available(let release), .downloading(let release),
                 .ready(let release), .installing(let release), .unwritable(let release): return release
            default: return nil
            }
        }

        var isBusy: Bool {
            switch self {
            case .checking, .downloading, .installing: return true
            default: return false
            }
        }
    }

    private static let automaticKey = "GestureKeysAutomaticallyChecksForUpdates"
    private static let lastCheckKey = "GestureKeysLastUpdateCheck"
    static let didRestartAfterFailedUpdate = CommandLine.arguments.contains("--gesturekeys-update-failed")

    @Published private(set) var state: State = AppUpdater.didRestartAfterFailedUpdate ? .installFailed : .idle
    @Published var checksAutomatically = UserDefaults.standard.object(forKey: automaticKey) as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(checksAutomatically, forKey: Self.automaticKey)
            if checksAutomatically { checkIfDue() }
        }
    }

    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    private let channel = (Bundle.main.object(forInfoDictionaryKey: "GestureKeysUpdateChannel") as? String)
        .flatMap(UpdateRelease.Channel.init(rawValue:))
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 120
        return URLSession(configuration: configuration)
    }()
    private var archive: URL?
    private var timer: Timer?

    var isSupported: Bool { channel != nil }
    var hasUpdate: Bool { state.release != nil }

    func startAutomaticChecks() {
        guard isSupported, timer == nil else { return }
        checkIfDue()
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkIfDue() }
        }
    }

    private func checkIfDue() {
        guard checksAutomatically else { return }
        if case .installFailed = state { return }
        let previous = UserDefaults.standard.double(forKey: Self.lastCheckKey)
        let now = Date().timeIntervalSince1970
        if previous > now || now - previous >= 86400 { check(automatically: true) }
    }

    func check(automatically: Bool = false) {
        guard let channel, !state.isBusy, archive == nil else { return }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)
        let previousState = state
        state = .checking
        Task {
            do {
                switch try await checkLatest(channel: channel) {
                case .current: state = .current
                case .unavailable(let version): state = .unavailable(version)
                case .available(let release): state = .available(release)
                }
            } catch {
                diagnostics.record("update.check_failed", diagnosticError(error))
                state = automatically ? previousState : .checkFailed
            }
        }
    }

    private func checkLatest(channel: UpdateRelease.Channel) async throws -> UpdateRelease.Check {
        var request = URLRequest(url: UpdateRelease.latestURL, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, [403, 429].contains(http.statusCode) {
            // The public REST API shares its anonymous quota across users on the same IP.
            let page = try await head(UpdateRelease.latestPage)
            try Self.validate(page)
            guard let pageURL = page.url else { throw UpdateError.invalidResponse }
            guard let candidate = try UpdateRelease.redirectedAsset(at: pageURL, installed: version, channel: channel) else { return .current }
            let asset = try await head(candidate.url)
            if asset.statusCode == 404 { return .unavailable(candidate.version) }
            try Self.validate(asset)
            guard let length = asset.value(forHTTPHeaderField: "Content-Length"), let size = Int(length), size > 0 else {
                throw UpdateError.invalidResponse
            }
            return .available(UpdateRelease(version: candidate.version, downloadURL: candidate.url, size: size))
        }
        try Self.validate(response)
        return try UpdateRelease.check(data, installed: version, channel: channel)
    }

    private func head(_ url: URL) async throws -> HTTPURLResponse {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "HEAD"
        let (_, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw UpdateError.invalidResponse }
        return http
    }

    func download(_ release: UpdateRelease) {
        guard !state.isBusy, state.release == release else { return }
        state = .downloading(release)
        Task {
            do {
                let (file, response) = try await session.download(from: release.downloadURL)
                defer { try? FileManager.default.removeItem(at: file) }
                try Self.validate(response)
                guard try file.resourceValues(forKeys: [.fileSizeKey]).fileSize == release.size else { throw UpdateError.invalidArchive }
                if let expectedDigest = release.sha256 {
                    let data = try Data(contentsOf: file, options: .mappedIfSafe)
                    let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                    guard digest == expectedDigest else { throw UpdateError.invalidArchive }
                }
                let destination = FileManager.default.temporaryDirectory.appendingPathComponent("GestureKeys-update-\(UUID().uuidString).zip")
                try FileManager.default.moveItem(at: file, to: destination)
                archive = destination
                state = .ready(release)
            } catch {
                diagnostics.record("update.download_failed", diagnosticError(error))
                state = .downloadFailed
            }
        }
    }

    func install(_ release: UpdateRelease) {
        guard !state.isBusy, state.release == release, let archive else { return }
        let installed = Bundle.main.bundleURL.resolvingSymlinksInPath()
        guard FileManager.default.isWritableFile(atPath: installed.deletingLastPathComponent().path) else {
            state = .unwritable(release)
            return
        }
        state = .installing(release)
        Task {
            do {
                try await runInstaller(archive: archive, installed: installed, release: release)
            } catch {
                diagnostics.record("update.install_failed", diagnosticError(error))
                try? FileManager.default.removeItem(at: archive)
                self.archive = nil
                state = .installFailed
            }
        }
    }

    func shutdown() {
        timer?.invalidate()
        if let archive { try? FileManager.default.removeItem(at: archive) }
    }

    private func runInstaller(archive: URL, installed: URL, release: UpdateRelease) async throws {
        guard let script = Bundle.main.url(forResource: "Install-GestureKeys", withExtension: "sh") else {
            throw UpdateError.missingInstaller
        }
        let input = try FileHandle(forReadingFrom: archive)
        defer { try? input.close() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path, "--update", installed.path, version, release.version]
        process.standardInput = input
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { process in
                if process.terminationStatus == 0 { continuation.resume() }
                else { continuation.resume(throwing: UpdateError.installerFailed(process.terminationStatus)) }
            }
            do { try process.run() }
            catch { continuation.resume(throwing: error) }
        }
    }

    private static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw UpdateError.http((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
    }

    private enum UpdateError: Error {
        case http(Int), invalidResponse, invalidArchive, missingInstaller, installerFailed(Int32)
    }
}
