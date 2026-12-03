import Foundation
import Testing
@testable import UpdaterCore

@Test func splitsLinesAcrossChunks() {
    var splitter = LineSplitter()
    #expect(splitter.add(Data("one\r\ntw".utf8)) == ["one", ""])
    #expect(splitter.add(Data("o\rthree".utf8)) == ["two"])
    #expect(splitter.finish() == ["three"])
}

@Test func cleansTerminalOutput() {
    #expect(LogLine.parse("\u{1B}[1m╭─────╮\u{1B}[0m") == nil)
    #expect(LogLine.parse("  ⠋ working") == nil)
    #expect(LogLine.parse("   ") == nil)
    #expect(LogLine.parse("\u{1B}[1m│\u{1B}[0m  ✓ Complete   \u{1B}[1m│\u{1B}[0m")
            == LogLine(kind: .title, text: "✓ Complete"))
    #expect(LogLine.parse("\u{1B}[0;36m▸ pip\u{1B}[0m") == LogLine(kind: .section, text: "▸ pip"))
    #expect(LogLine.parse("  ✗ pip failed") == LogLine(kind: .failure, text: "✗ pip failed"))
}

@Test func readsWaitingUpdates() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try "alpha\t1.0\t2.0\nbeta\n".write(to: directory.appendingPathComponent("brew"), atomically: true, encoding: .utf8)
    try "!Could not check\n".write(to: directory.appendingPathComponent("mas"), atomically: true, encoding: .utf8)

    let groups = PendingGroup.load(from: directory)
    #expect(groups.map(\.id) == ["brew", "mas"])
    #expect(groups[0].items.map(\.name) == ["alpha", "beta"])
    #expect(groups[0].items[0].to == "2.0")
    #expect(groups[1].items.isEmpty && groups[1].note == "Could not check")
}

@Test func findsInstalledManagers() {
    let found = Manager.installed(searchPath: "/a:/b") { ["/b/brew", "/a/pip3"].contains($0) }
    #expect(found.map(\.id) == ["brew", "pip"])
}

@Test func addsUsualFoldersToAShortPath() {
    let path = EnginePaths.searchPath(from: "/usr/bin:/bin", home: URL(fileURLWithPath: "/h"))
    #expect(path.hasPrefix("/usr/bin:/bin:/opt/homebrew/bin"))
    #expect(path.split(separator: ":").filter { $0 == "/usr/bin" }.count == 1)
}

private final class Collected: @unchecked Sendable {
    var lines: [String] = []
    var code: Int32 = -1
    let done = DispatchSemaphore(value: 0)
}

private func runScript(_ body: String, stopAfterFirstLine: Bool = false) throws -> Collected {
    let script = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".sh")
    try body.write(to: script, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: script) }
    let result = Collected()
    let started = DispatchSemaphore(value: 0)
    let run = try EngineRun(script: script, arguments: ["a b"], environment: ["PATH": "/usr/bin:/bin"],
                            onLine: { result.lines.append($0); started.signal() },
                            onExit: { result.code = $0; result.done.signal() })
    if stopAfterFirstLine {
        #expect(started.wait(timeout: .now() + 10) == .success)
        run.stop()
    }
    #expect(result.done.wait(timeout: .now() + 10) == .success)
    return result
}

@Test func runsInATerminalWithoutInput() throws {
    let result = try runScript("""
        [ -t 1 ] && echo terminal
        [ -t 0 ] || echo no-input
        echo "arg: $1"
        exit 3
        """)
    #expect(result.lines.filter { !$0.isEmpty } == ["terminal", "no-input", "arg: a b"])
    #expect(result.code == 3)
}

@Test func stopEndsTheScriptAndItsChildren() throws {
    // The child is running before "child" is printed, so Stop cannot overtake it
    let result = try runScript("trap 'echo cleaned' EXIT\nsleep 60 &\nsleep 0.2\necho \"child $!\"\nwait\n",
                               stopAfterFirstLine: true)
    #expect(result.code != 0)
    #expect(result.lines.contains("cleaned"))
    let child = try #require(result.lines.first { $0.hasPrefix("child ") }?.split(separator: " ").last)
    usleep(200_000)
    #expect(kill(try #require(pid_t(String(child))), 0) != 0, "the child is still running")
}

@Test func doesNotWaitForSomethingLeftRunning() throws {
    let result = try runScript("sleep 30 &\necho done\n")
    #expect(result.lines.contains("done"))
    #expect(result.code == 0)
}

private let historyLines = """
{"date":"2026-11-02 09:00","duration":"9s","total_updated":2,"packages":["brew:alpha","pip:foo"]}
not json
{"date":"2026-11-28 09:00","duration":"1m 11s","total_updated":0,"packages":[],"versions":{},"failed":[],"log":"20261128-090000-1.log"}
{"date":"2026-11-30 19:26","duration":"21s","total_updated":1,"packages":["brew:alpha"],"versions":{"brew:alpha":["1.0","2.0"]},"failed":[]}
{"date":"2026-12-01 09:00","duration":"5s","total_updated":0,"packages":[],"failed":["pip"]}

"""

@Test func readsHistoryNewestFirstAndSkipsBrokenLines() {
    let entries = History.parse(Data(historyLines.utf8))
    #expect(entries.map(\.date.description).first == "2026-12-01 09:00")
    #expect(entries.count == 4)
    #expect(entries[1].versionText(for: "brew:alpha") == "1.0 → 2.0")
    #expect(entries[3].failed == nil)
}

@Test func filtersHistory() {
    let entries = History.parse(Data(historyLines.utf8))
    #expect(History.filter(entries, query: "", showAll: false).count == 3)
    #expect(History.filter(entries, query: "", showAll: true).count == 4)
    #expect(History.filter(entries, query: " FOO ", showAll: false).map(\.date) == ["2026-11-02 09:00"])
    #expect(History.filter(entries, query: "11-28", showAll: false).count == 1)
}

@Test func summarisesHistory() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let now = ISO8601DateFormatter().date(from: "2026-12-02T12:00:00Z")!
    let result = Statistics(History.parse(Data(historyLines.utf8)), now: now, calendar: calendar)
    #expect(result.runs == 4 && result.runsWithUpdates == 2 && result.packages == 3)
    #expect(result.last7Days == 1 && result.last30Days == 1)
    #expect(result.lastUpdate == "2026-11-30 19:26")
    #expect(result.averagePerUpdate == 1.5)
    #expect(result.medianSeconds == 15 && result.longestSeconds == 71)
    #expect(result.failedRuns == 1 && result.trackedRuns == 3)
    #expect(result.byManager == [.init(label: "brew", value: 2), .init(label: "pip", value: 1)])
    #expect(result.mostUpdated.first == .init(label: "brew:alpha", value: 2))
    // 2 and 30 November 2026 are Mondays
    #expect(result.byWeekday.first == .init(label: "Mon", value: 3))
    #expect(result.timeline.map(\.value) == [2, 0, 1, 0])
    #expect(Statistics([]).medianSeconds == nil)
}

@Test func readsOnlyRunLogs() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    for name in ["20261128-090000-1.log", "secret.txt"] {
        try "▸ pip\n✓ Up to date\n".write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
    #expect(History.runLog(named: "20261128-090000-1.log", in: directory)?.map(\.kind) == [.section, .success])
    #expect(History.runLog(named: "secret.txt", in: directory) == nil)
    #expect(History.runLog(named: "../20261128-090000-1.log", in: directory) == nil)
}

@Test func readsALargeHistoryQuickly() {
    let line = #"{"date":"2026-11-30 19:26","duration":"21s","total_updated":1,"packages":["brew:alpha"],"versions":{"brew:alpha":["1.0","2.0"]},"failed":[]}"# + "\n"
    let data = Data(String(repeating: line, count: 100_000).utf8)
    let start = Date()
    let result = Statistics(History.parse(data))
    #expect(result.runs == 100_000)
    #expect(Date().timeIntervalSince(start) < 20)
}
