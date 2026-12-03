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

@Test func listsTheManagersTheEngineNames() {
    #expect(Manager.listed("pip\nbrew\nunknown\n").map(\.id) == ["brew", "pip"])
}

/// The app starts with the short PATH of Finder; tools installed through nvm
/// are only found because the engine looks for them.
@Test func asksTheEngineWhichManagersThereAre() throws {
    let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../Engine/update-all-packages.sh").standardized
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let node = home.appendingPathComponent(".nvm/versions/node/v1.0.0/bin")
    try FileManager.default.createDirectory(at: node, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    for name in ["yarn", "pnpm"] {
        let tool = node.appendingPathComponent(name)
        try "#!/bin/sh\n".write(to: tool, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
    }
    let found = Manager.installed(script: script, environment: ["HOME": home.path, "PATH": "/usr/bin:/bin:/usr/sbin"])
    #expect(found.map(\.id).contains("yarn") && found.map(\.id).contains("pnpm"))
    #expect(found.map(\.id).contains("macos"))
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

@Test func savesHoldsInTheEnginesFormat() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "/held.txt")
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    #expect(Holds.load(file).isEmpty)
    var holds = Holds.adding(try #require(Hold(manager: "pip", name: " My_Lib ")), to: [])
    holds = Holds.adding(try #require(Hold(manager: "brew", name: "openssl@4")), to: holds)
    holds = Holds.adding(holds[0], to: holds)
    try Holds.save(holds, to: file)
    #expect(try String(contentsOf: file, encoding: .utf8) == "brew:openssl@4\npip:My_Lib\n")
    #expect(Holds.load(file) == holds)
    #expect(holds[1].covers(manager: "pip", name: "my.lib"))
    #expect(!holds[0].covers(manager: "brew", name: "OpenSSL@4"))
}

@Test func refusesUnusableHolds() {
    for (manager, name) in [("yarn", "a"), ("brew", ""), ("brew", "--force"), ("brew", "a\nbrew:b"),
                            ("brew", String(repeating: "a", count: 101))] {
        #expect(Hold(manager: manager, name: name) == nil)
    }
}

private func utc() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

private func at(_ text: String) -> Date { ISO8601DateFormatter().date(from: text + ":00Z")! }

@Test func plansRunsOnWeekdays() {
    let schedule = Schedule(enabled: true, hour: 9, minute: 0, weekdaysOnly: true)
    // 4 December 2026 is a Friday
    #expect(schedule.next(after: at("2026-12-04T08:59"), calendar: utc()) == at("2026-12-04T09:00"))
    #expect(schedule.next(after: at("2026-12-04T09:00"), calendar: utc()) == at("2026-12-07T09:00"))
    #expect(schedule.latest(atOrBefore: at("2026-12-06T12:00"), calendar: utc()) == at("2026-12-04T09:00"))
    var daily = schedule
    daily.weekdaysOnly = false
    #expect(daily.next(after: at("2026-12-04T09:00"), calendar: utc()) == at("2026-12-05T09:00"))
}

@Test func runsOnceForMissedTimes() {
    var schedule = Schedule(enabled: true)
    let handled = at("2026-12-01T09:00")
    #expect(!schedule.isDue(handled: handled, now: at("2026-12-02T08:59"), calendar: utc()))
    #expect(schedule.isDue(handled: handled, now: at("2026-12-04T15:00"), calendar: utc()))
    #expect(!schedule.isDue(handled: at("2026-12-04T15:00"), now: at("2026-12-06T15:00"), calendar: utc()))
    schedule.enabled = false
    #expect(!schedule.isDue(handled: handled, now: at("2026-12-04T15:00"), calendar: utc()))
}

@Test func skipsTheHourTheClocksSkip() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
    let schedule = Schedule(enabled: true, hour: 2, minute: 30, weekdaysOnly: false)
    // 28 March 2027 has no 02:30 in Amsterdam; a run is still planned that day
    let next = schedule.next(after: at("2027-03-27T12:00"), calendar: calendar)
    #expect(next != nil && next! < at("2027-03-28T12:00"))
}

@Test func describesARun() {
    let entry = History.parse(Data(#"{"date":"d","total_updated":1,"failed":["pip"]}"#.utf8)).first
    #expect(RunSummary.message(check: false, exitCode: 1, entry: entry, waiting: 2)
            == "Failed: pip. 1 package updated. 2 updates waiting.")
    #expect(RunSummary.message(check: false, exitCode: 0, entry: nil, waiting: 0) == "All packages up to date.")
    #expect(RunSummary.message(check: true, exitCode: 0, entry: nil, waiting: 1) == "1 update waiting.")
    #expect(RunSummary.message(check: false, exitCode: 75, entry: nil, waiting: 0).hasPrefix("Skipped"))
}

private func release(_ tag: String, page: String = "https://github.com/pippyn/PackageUpdater/releases/tag/x",
                     extra: String = "") -> AppRelease? {
    AppRelease.parse(Data("{\"tag_name\":\"\(tag)\",\"html_url\":\"\(page)\"\(extra)}".utf8))
}

@Test func comparesVersionsByNumber() {
    #expect(release("v1.10")?.isNewer(than: "1.9") == true)
    #expect(release("1.2.1")?.isNewer(than: "1.2") == true)
    #expect(release("v1.2.0")?.isNewer(than: "1.2") == false)
    #expect(release("v1.1")?.isNewer(than: "1.2") == false)
}

@Test func ignoresReleasesItShouldNotOffer() {
    #expect(release("nightly") == nil)
    #expect(release("v1..2") == nil)
    #expect(release("v2.0", extra: ",\"prerelease\":true") == nil)
    #expect(release("v2.0", extra: ",\"draft\":true") == nil)
    #expect(release("v2.0", page: "https://example.com/pippyn/PackageUpdater/releases/tag/v2.0") == nil)
    #expect(release("v2.0", page: "http://github.com/pippyn/PackageUpdater/releases/tag/v2.0") == nil)
    #expect(release("v2.0", page: "https://github.com/pippyn/PackageUpdater/releases/../../../other/repo") == nil)
    #expect(AppRelease.parse(Data("not json".utf8)) == nil)
}

private func runs(_ lines: [String]) -> [HistoryEntry] {
    History.parse(Data(lines.joined(separator: "\n").utf8))
}

private func run(_ day: Int, failed: [String], managers: [String]? = nil) -> String {
    let list = { (names: [String]) in "[" + names.map { "\"\($0)\"" }.joined(separator: ",") + "]" }
    let included = managers.map { ",\"managers\":" + list($0) } ?? ""
    return "{\"date\":\"2026-11-\(String(format: "%02d", day)) 09:00\",\"failed\":\(list(failed))\(included)}"
}

@Test func warnsAboutAManagerThatKeepsFailing() {
    // Oldest first, as the file is written
    let history = runs([run(20, failed: []), run(21, failed: ["pip", "gem"]), run(22, failed: ["pip"]),
                        run(23, failed: [], managers: ["brew"]), run(24, failed: ["pip", "gem"])])
    let found = RunWarning.find(in: history, managers: ["brew", "pip", "gem"],
                                now: at("2026-11-25T09:00"), calendar: utc())
    #expect(found == [.failing(manager: "pip", runs: 3)])
    #expect(found.first?.message == "pip failed in the last 3 runs")
    #expect(RunWarning.find(in: history, managers: ["brew"], now: at("2026-11-25T09:00"), calendar: utc()).isEmpty)
}

@Test func warnsAfterAWeekWithoutRuns() {
    let history = runs([run(20, failed: [])])
    #expect(RunWarning.find(in: history, managers: [], now: at("2026-11-27T08:59"), calendar: utc()).isEmpty)
    #expect(RunWarning.find(in: history, managers: [], now: at("2026-11-27T09:00"), calendar: utc()) == [.stale(days: 7)])
    #expect(RunWarning.find(in: [], managers: ["pip"], now: at("2026-11-27T09:00"), calendar: utc()).isEmpty)
}

@Test func offersOnlySignedPackagesFromThisProject() {
    let base = "https://github.com/pippyn/PackageUpdater/releases/download/v2.0/PackageUpdater-2.0.dmg"
    func assets(_ urls: [(String, String)]) -> String {
        ",\"assets\":[" + urls.map { "{\"name\":\"\($0.0)\",\"browser_download_url\":\"\($0.1)\"}" }
            .joined(separator: ",") + "]"
    }
    let image = ("PackageUpdater-2.0.dmg", base), signature = ("PackageUpdater-2.0.dmg.sig", base + ".sig")
    #expect(release("v2.0", extra: assets([image, signature]))?.package?.image.absoluteString == base)
    #expect(release("v2.0", extra: assets([image]))?.package == nil)
    #expect(release("v2.0", extra: assets([image, (signature.0, "https://example.com/x.sig")]))?.package == nil)
    #expect(release("v2.0", extra: assets([(image.0, "file:///tmp/x.dmg"), signature]))?.package == nil)
}

@Test func opensAtLoginThroughALaunchAgent() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("login-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    let agent = LoginAgent(home: home, identifier: "test.app")
    #expect(!agent.enabled)
    try agent.disable()
    let gone = home.appendingPathComponent("Old/Package Updater.app")
    try agent.enable(app: gone)
    #expect(agent.enabled && agent.target == gone.path)
    // The old place no longer exists, so the entry moves along with the app
    let moved = home.appendingPathComponent("Package Updater.app")
    try FileManager.default.createDirectory(at: moved, withIntermediateDirectories: true)
    agent.follow(app: moved)
    #expect(agent.target == moved.path)
    // While that one exists, another copy leaves the entry alone
    agent.follow(app: home.appendingPathComponent("Copy.app"))
    #expect(agent.target == moved.path)
    try agent.disable()
    #expect(!agent.enabled)
}
