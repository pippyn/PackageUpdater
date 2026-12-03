import Foundation

/// A published version of the app itself, as GitHub describes it.
public struct AppRelease: Equatable {
    public static let repository = "pippyn/PackageUpdater"
    public static let latestURL = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!

    public struct Package: Equatable {
        public var image: URL
        public var signature: URL
    }

    public var version: String
    public var page: URL
    /// What the app can install itself; nil for a release without a signature
    public var package: Package?

    /// Nil for drafts, previews, odd version tags and links that do not lead
    /// to this project's releases.
    /// `localFiles` lets a test setup offer files from this Mac. Whatever is
    /// downloaded still has to carry a valid signature.
    public static func parse(_ data: Data, localFiles: Bool = false) -> AppRelease? {
        struct Reply: Decodable {
            var tag_name: String
            var html_url: URL
            var draft: Bool?
            var prerelease: Bool?
            var assets: [Asset]?
        }
        struct Asset: Decodable {
            var name: String
            var browser_download_url: URL
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
              reply.draft != true, reply.prerelease != true else { return nil }
        let version = reply.tag_name.hasPrefix("v") ? String(reply.tag_name.dropFirst()) : reply.tag_name
        let page = reply.html_url
        guard numbers(version) != nil,
              page.scheme == "https", page.host == "github.com",
              page.standardized.path.hasPrefix("/\(repository)/releases/") else { return nil }
        func asset(_ name: String) -> URL? {
            guard let url = reply.assets?.first(where: { $0.name == name })?.browser_download_url else { return nil }
            if localFiles && url.isFileURL { return url }
            guard url.scheme == "https", url.host == "github.com",
                  url.standardized.path.hasPrefix("/\(repository)/releases/download/") else { return nil }
            return url
        }
        let name = "PackageUpdater-\(version).dmg"
        var package: Package?
        if let image = asset(name), let signature = asset(name + ".sig") {
            package = Package(image: image, signature: signature)
        }
        return AppRelease(version: version, page: page, package: package)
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
