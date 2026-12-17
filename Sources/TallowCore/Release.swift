import Foundation

/// A published version of Tallow, as GitHub describes it.
public struct Release: Equatable, Sendable {
    public let version: String
    /// What's new, for people.
    public let page: URL
    public let download: URL
    /// The SHA-256 of the download, in lowercase hex.
    public let checksum: String

    /// Nil if the reply lacks anything needed to update safely.
    public init?(_ reply: Data, trusting isTrusted: (URL) -> Bool = Release.isOnGitHub) {
        struct Reply: Decodable {
            struct Asset: Decodable { let name: String; let browser_download_url: URL; let digest: String? }
            let tag_name: String; let html_url: URL; let assets: [Asset]
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: reply),
              let zip = reply.assets.first(where: { $0.name == "Tallow.zip" }),
              let digest = zip.digest?.lowercased(), digest.hasPrefix("sha256:"),
              isTrusted(zip.browser_download_url), isTrusted(reply.html_url) else { return nil }
        version = reply.tag_name.hasPrefix("v") ? String(reply.tag_name.dropFirst()) : reply.tag_name
        checksum = String(digest.dropFirst(7))
        page = reply.html_url
        download = zip.browser_download_url
        guard Release.numbers(version) != nil, checksum.count == 64, checksum.allSatisfy(\.isHexDigit) else { return nil }
    }

    public static func isOnGitHub(_ url: URL) -> Bool {
        url.scheme == "https" && url.host() == "github.com" && url.path().hasPrefix("/tomtan2007/tallow/")
    }

    public func isNewer(than current: String) -> Bool {
        guard let new = Release.numbers(version), let old = Release.numbers(current) else { return false }
        for i in 0..<max(new.count, old.count) {
            let a = i < new.count ? new[i] : 0, b = i < old.count ? old[i] : 0
            if a != b { return a > b }
        }
        return false
    }

    private static func numbers(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        return parts.contains { $0 == nil || $0! < 0 } ? nil : parts.compactMap { $0 }
    }
}
