import Foundation

public struct UpdateRelease: Equatable {
    public enum Channel: String {
        case selfSigned = "self-signed"
        case developerID = "release"
    }

    public enum Check: Equatable {
        case current
        case unavailable(String)
        case available(UpdateRelease)
    }

    public static let latestURL = URL(string: "https://api.github.com/repos/yinyu985/GestureKeys/releases/latest")!
    public static let projectURL = URL(string: "https://github.com/yinyu985/GestureKeys")!
    public static let latestPage = projectURL.appendingPathComponent("releases/latest")
    public let version: String
    public let downloadURL: URL
    public let size: Int
    public let sha256: String?

    public init(version: String, downloadURL: URL, size: Int, sha256: String? = nil) {
        self.version = version
        self.downloadURL = downloadURL
        self.size = size
        self.sha256 = sha256
    }

    public static func check(_ data: Data, installed: String, channel: Channel) throws -> Check {
        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        guard !release.draft, !release.prerelease else { throw InvalidRelease() }
        guard let candidate = try newerAsset(tag: release.tag_name, installed: installed, channel: channel) else { return .current }
        guard let asset = release.assets.first(where: { $0.name == candidate.url.lastPathComponent && $0.state == "uploaded" }) else {
            return .unavailable(candidate.version)
        }
        guard asset.size > 0, let digest = asset.digest, digest.hasPrefix("sha256:") else { throw InvalidRelease() }
        let hash = digest.dropFirst("sha256:".count)
        guard hash.utf8.count == 64, hash.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw InvalidRelease()
        }
        return .available(UpdateRelease(version: candidate.version, downloadURL: candidate.url, size: asset.size, sha256: String(hash)))
    }

    public static func redirectedAsset(at page: URL, installed: String, channel: Channel) throws -> (version: String, url: URL)? {
        let tagPage = latestPage.deletingLastPathComponent().appendingPathComponent("tag")
        guard page.scheme == tagPage.scheme, page.host == tagPage.host, page.port == nil,
              page.deletingLastPathComponent().path == tagPage.path else { throw InvalidRelease() }
        return try newerAsset(tag: page.lastPathComponent, installed: installed, channel: channel)
    }

    private static func newerAsset(tag: String, installed: String, channel: Channel) throws -> (version: String, url: URL)? {
        let version = String(tag.dropFirst())
        guard tag.hasPrefix("v"), let current = components(installed), let latest = components(version) else {
            throw InvalidRelease()
        }
        guard current.lexicographicallyPrecedes(latest) else { return nil }
        let suffix = channel == .selfSigned ? "-self-signed" : ""
        let name = "GestureKeys-\(version)-arm64\(suffix).zip"
        let url = latestPage.deletingLastPathComponent().appendingPathComponent("download")
            .appendingPathComponent(tag).appendingPathComponent(name)
        return (version, url)
    }

    private static func components(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { Int($0) }
        guard parts.count == 3, numbers.count == 3,
              zip(parts, numbers).allSatisfy({ $1 >= 0 && $0 == String($1) }) else { return nil }
        return numbers
    }

    private struct InvalidRelease: Error {}

    private struct GitHubRelease: Decodable {
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]

        struct Asset: Decodable {
            let name: String
            let state: String
            let size: Int
            let digest: String?
        }
    }
}
