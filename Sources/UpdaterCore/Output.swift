import Foundation

/// Turns the bytes of a terminal session into lines.
public struct LineSplitter {
    private var buffer = Data()

    public init() {}

    public mutating func add(_ data: Data) -> [String] {
        buffer.append(data)
        var lines: [String] = []
        // Spinners redraw with a carriage return, so that ends a line too
        while let end = buffer.firstIndex(where: { $0 == 10 || $0 == 13 }) {
            lines.append(String(decoding: buffer[buffer.startIndex..<end], as: UTF8.self))
            buffer.removeSubrange(buffer.startIndex...end)
        }
        return lines
    }

    public mutating func finish() -> [String] {
        defer { buffer.removeAll() }
        return buffer.isEmpty ? [] : [String(decoding: buffer, as: UTF8.self)]
    }
}

/// One line of the engine's output, ready to show.
public struct LogLine: Equatable, Sendable {
    public enum Kind: Sendable { case title, section, item, success, failure, text }
    public let kind: Kind
    public let text: String

    public init(kind: Kind, text: String) {
        self.kind = kind
        self.text = text
    }

    private static let escapes = try! NSRegularExpression(
        pattern: "\u{1B}(?:\\[[0-?]*[ -/]*[@-~]|[@-Z\\\\-_])")
    private static let noise = ["Scanning packages", "Installing updates", "Updating gems",
                                "Checking gems", "Checking packages", "TERM environment"]
    private static let spinner = "⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏"
    private static let borders = CharacterSet(charactersIn: "╭╮╰╯│─=")

    /// Returns nil for lines that carry no information: spinners, box borders, blanks.
    public static func parse(_ raw: String) -> LogLine? {
        var text = escapes.stringByReplacingMatches(
            in: raw, range: NSRange(raw.startIndex..., in: raw), withTemplate: "")
        text = text.replacingOccurrences(of: "^D\u{8}\u{8}", with: "")
        text = String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.value >= 32 }))
        text = text.trimmingCharacters(in: .whitespaces)
        guard let first = text.first, !spinner.contains(first) else { return nil }
        if text.unicodeScalars.allSatisfy({ borders.contains($0) }) { return nil }
        if !text.contains("Checking for updates"), noise.contains(where: text.contains) { return nil }

        let boxed = first == "│"
        if boxed {
            text = text.trimmingCharacters(in: CharacterSet(charactersIn: "│ "))
            if text.isEmpty { return nil }
        }

        let kind: Kind
        if text.hasPrefix("✗") { kind = .failure }
        else if boxed { kind = .title }
        else if text.hasPrefix("▸") { kind = .section }
        else if text.hasPrefix("✓") { kind = .success }
        else if text.hasPrefix("●") || text.hasPrefix("→") { kind = .item }
        else { kind = .text }
        return LogLine(kind: kind, text: text)
    }
}
