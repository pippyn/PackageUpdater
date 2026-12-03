import Foundation

/// A published version of the app itself, as GitHub describes it.
public struct AppRelease: Equatable {
    public static let repository = "pippyn/PackageUpdater"
    public static let latestURL = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!

    public var version: String
    public var page: URL

    /// Nil for drafts, previews, odd version tags and links that do not lead
    /// to this project's releases.
    public static func parse(_ data: Data) -> AppRelease? {
        struct Reply: Decodable {
            var tag_name: String
            var html_url: URL
            var draft: Bool?
            var prerelease: Bool?
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
              reply.draft != true, reply.prerelease != true else { return nil }
        let version = reply.tag_name.hasPrefix("v") ? String(reply.tag_name.dropFirst()) : reply.tag_name
        let page = reply.html_url
        guard numbers(version) != nil,
              page.scheme == "https", page.host == "github.com",
              page.standardized.path.hasPrefix("/\(repository)/releases/") else { return nil }
        return AppRelease(version: version, page: page)
    }

    /// Compares number by number, so 1.10 is newer than 1.9 and 1.2.0 equals 1.2.
    public func isNewer(than current: String) -> Bool {
        guard let mine = Self.numbers(version), let theirs = Self.numbers(current) else { return false }
        for index in 0..<max(mine.count, theirs.count) {
            let a = index < mine.count ? mine[index] : 0
            let b = index < theirs.count ? theirs[index] : 0
            if a != b { return a > b }
        }
        return false
    }

    private static func numbers(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
        return parts.compactMap { $0 }
    }
}
