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
