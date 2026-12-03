import Foundation

/// The text of the notification shown after a run.
public enum RunSummary {
    /// `entry` is the history entry this run added, if any.
    public static func message(check: Bool, exitCode: Int32, entry: HistoryEntry?, waiting: Int) -> String {
        if exitCode == 75 { return "Skipped: another update was already running." }
        func count(_ number: Int, _ noun: String) -> String { "\(number) \(noun)\(number == 1 ? "" : "s")" }
        var parts: [String] = []
        if let failed = entry?.failed, !failed.isEmpty {
            parts.append("Failed: \(failed.joined(separator: ", "))")
        } else if exitCode != 0 {
            parts.append("Finished with errors")
        }
        if let updated = entry?.totalUpdated, updated > 0 { parts.append("\(count(updated, "package")) updated") }
        if waiting > 0 { parts.append("\(count(waiting, "update")) waiting") }
        if parts.isEmpty { return check ? "No updates waiting." : "All packages up to date." }
        return parts.joined(separator: ". ") + "."
    }
}
