import Foundation

/// A package as its manager knows it.
public struct PackageRef: Hashable, Sendable {
    public let manager: String
    public let name: String

    private static let managers = ["brew", "brew-apps", "mas", "pip", "gem", "npm", "yarn", "pnpm", "pipx", "macos"]

    /// nil for unknown managers and unusable names.
    public init?(manager: String, name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard Self.managers.contains(manager), !name.isEmpty, name.count <= 200, !name.hasPrefix("-"),
              !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.union(.newlines).contains($0) })
        else { return nil }
        self.manager = manager
        // RubyGems reports installed gems as "name-1.2.3" or "name-1.2.3-arm64-darwin"
        self.name = manager == "gem"
            ? name.replacing(#/-[0-9]+(\.[0-9A-Za-z]+)+(-[A-Za-z0-9_]+)*$/#, with: "")
            : name
    }

    /// From a "manager:name" key, as the history stores it.
    public init?(key: String) {
        let parts = key.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        self.init(manager: parts[0], name: parts[1])
    }

    /// From a line of the engine's output, such as "● name 1.0 → 2.0",
    /// listed under the section of `manager`.
    public init?(outputLine: String, manager: String) {
        guard outputLine.hasPrefix("●") else { return nil }
        var words = outputLine.dropFirst().split(separator: " ").map(String.init)
        if manager == "mas" || manager == "macos" {
            // These names contain spaces, so only the versions are cut off
            if let arrow = words.firstIndex(of: "→"), arrow >= 1 { words.removeSubrange((arrow - 1)...) }
            else if manager == "macos", words.count > 1 { words.removeLast() }
            self.init(manager: manager, name: words.joined(separator: " "))
        } else {
            guard let first = words.first else { return nil }
            self.init(manager: manager, name: first)
        }
    }

    /// The package's page on its manager's own website, where there is a fixed address for it.
    public var registryPage: URL? {
        let base: String
        switch manager {
        case "pip", "pipx": base = "https://pypi.org/project/"
        case "gem": base = "https://rubygems.org/gems/"
        case "npm", "yarn", "pnpm": base = "https://www.npmjs.com/package/"
        default: return nil
        }
        return name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed).flatMap { URL(string: base + $0) }
    }
}

public struct PackageInfo: Equatable, Sendable {
    public var summary = ""
    public var installed = ""
    public var latest = ""
    public var license = ""
    public var homepage: URL?
    public var page: URL?

    /// Package metadata is written by strangers, so only web addresses are opened.
    static func web(_ text: String?) -> URL? {
        guard let text, let url = URL(string: text.trimmingCharacters(in: .whitespaces)),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host() != nil else { return nil }
        return url
    }

    /// Reads what `--info` printed. nil when it holds nothing usable.
    public static func parse(_ output: Data, for package: PackageRef) -> PackageInfo? {
        let info: PackageInfo?
        switch package.manager {
        case "brew", "brew-apps": info = brew(output)
        case "mas": info = appStore(output)
        case "pip", "pipx": info = pip(String(decoding: output, as: UTF8.self))
        case "gem": info = gem(String(decoding: output, as: UTF8.self))
        case "npm", "yarn", "pnpm": info = npm(output)
        default: info = nil
        }
        guard var info, info != PackageInfo() else { return nil }
        info.page = info.page ?? package.registryPage
        return info
    }

    private static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func brew(_ data: Data) -> PackageInfo? {
        guard let root = object(data) else { return nil }
        var info = PackageInfo()
        let formula = (root["formulae"] as? [[String: Any]])?.first
        guard let entry = formula ?? (root["casks"] as? [[String: Any]])?.first else { return nil }
        info.summary = entry["desc"] as? String ?? ""
        info.homepage = web(entry["homepage"] as? String)
        if formula != nil {
            info.latest = (entry["versions"] as? [String: Any])?["stable"] as? String ?? ""
            info.installed = (entry["installed"] as? [[String: Any]])?.last?["version"] as? String ?? ""
            info.license = entry["license"] as? String ?? ""
        } else {
            info.latest = entry["version"] as? String ?? ""
            info.installed = entry["installed"] as? String ?? ""
        }
        // Only Homebrew's own packages have a page on its website
        let tap = entry["tap"] as? String
        if tap == "homebrew/core" || tap == "homebrew/cask",
           let name = (entry["name"] as? String) ?? (entry["token"] as? String) {
            info.page = web("https://formulae.brew.sh/\(formula != nil ? "formula" : "cask")/\(name)")
        }
        return info
    }

    private static func appStore(_ data: Data) -> PackageInfo? {
        guard let entry = object(data) else { return nil }
        var info = PackageInfo()
        let description = entry["description"] as? String ?? ""
        info.summary = description.split(separator: "\n").first.map(String.init) ?? ""
        info.latest = entry["version"] as? String ?? ""
        info.homepage = web(entry["sellerUrl"] as? String)
        info.page = web(entry["appStorePageURL"] as? String ?? entry["trackViewUrl"] as? String)
        return info
    }

    private static func fields(_ text: String) -> [String: String] {
        var fields: [String: String] = [:]
        for line in text.split(separator: "\n") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces)
            if fields[key] == nil { fields[key] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces) }
        }
        return fields
    }

    private static func pip(_ text: String) -> PackageInfo? {
        let fields = fields(text)
        var info = PackageInfo()
        info.summary = fields["Summary"] ?? ""
        info.installed = fields["Version"] ?? ""
        info.license = [fields["License-Expression"], fields["License"]].compactMap { $0 }.first { !$0.isEmpty } ?? ""
        info.homepage = web(fields["Home-page"])
        return info
    }

    private static func gem(_ text: String) -> PackageInfo? {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        // "name (2.0, 1.0)", then indented details, a blank line and the description
        guard let start = lines.firstIndex(where: { $0.wholeMatch(of: #/[^ ]+ \([^()]*\)/#) != nil }),
              let open = lines[start].firstIndex(of: "(") else { return nil }
        let details = lines[(start + 1)...]
        let fields = fields(details.joined(separator: "\n"))
        var info = PackageInfo()
        info.installed = String(lines[start][lines[start].index(after: open)...].dropLast())
        info.license = fields["License"] ?? fields["Licenses"] ?? ""
        info.homepage = web(fields["Homepage"])
        if let blank = details.firstIndex(of: "") {
            info.summary = details[blank...].map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }.joined(separator: " ")
        }
        return info
    }

    private static func npm(_ data: Data) -> PackageInfo? {
        // Some versions of npm wrap the answer in a list
        let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]]
        guard let entry = list?.last ?? object(data) else { return nil }
        var info = PackageInfo()
        info.summary = entry["description"] as? String ?? ""
        info.latest = entry["version"] as? String ?? ""
        info.license = entry["license"] as? String ?? ""
        info.homepage = web(entry["homepage"] as? String)
        return info
    }

    /// Runs the engine's `--info`. Blocks, so call it off the main thread.
    public static func load(_ package: PackageRef, script: URL, environment: [String: String]) -> PackageInfo? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path, "--info", package.manager, package.name]
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? parse(data, for: package) : nil
    }
}
