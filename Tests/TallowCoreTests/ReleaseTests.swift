import Foundation
import Testing
@testable import TallowCore

private let sum = String(repeating: "a1", count: 32)

private func release(tag: String = "v1.2", name: String = "Tallow.zip", digest: String? = "sha256:" + sum,
                     url: String = "https://github.com/tomtan2007/tallow/releases/download/v1.2/Tallow.zip") -> Release? {
    let digest = digest.map { "\"\($0)\"" } ?? "null"
    return Release(Data(#"{"tag_name":"\#(tag)","html_url":"https://github.com/tomtan2007/tallow/releases/tag/v1.2","assets":[{"name":"\#(name)","browser_download_url":"\#(url)","digest":\#(digest)}]}"#.utf8))
}

@Test func readsARelease() {
    #expect(release()?.version == "1.2")
    #expect(release()?.checksum == sum)
}

@Test func refusesAReleaseItCannotTrust() {
    #expect(release(digest: nil) == nil)
    #expect(release(digest: "sha256:short") == nil)
    #expect(release(name: "Other.zip") == nil)
    #expect(release(tag: "v1.2-beta") == nil)
    #expect(release(url: "http://github.com/tomtan2007/tallow/a.zip") == nil)
    #expect(release(url: "https://github.com/someone/else/a.zip") == nil)
    #expect(release(url: "https://example.com/tomtan2007/tallow/a.zip") == nil)
    #expect(Release(Data("<html>".utf8)) == nil)
}

@Test func comparesVersionsByNumber() {
    #expect(release(tag: "v1.10")!.isNewer(than: "1.9"))
    #expect(release(tag: "v1.1.1")!.isNewer(than: "1.1"))
    #expect(release(tag: "v2")!.isNewer(than: "1.9.9"))
    #expect(!release(tag: "v1.1")!.isNewer(than: "1.1.0"))
    #expect(!release(tag: "v1.1")!.isNewer(than: "1.2"))
    #expect(!release(tag: "v1.1")!.isNewer(than: "unknown"))
}
