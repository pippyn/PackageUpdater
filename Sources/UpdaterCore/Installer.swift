import CryptoKit
import Foundation

/// Replaces the installed app with a newer one from a release's disk image.
public enum Installer {
    /// The public half of the key releases are signed with (scripts/signing.swift).
    public static let publicKey = "dSCBH9uGsiMC7JzN7J8m3lI2UtAH+AiIGVC5j8Z+KCQ="

    public struct Problem: LocalizedError, Equatable {
        public let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    /// Nil when this copy can replace itself, otherwise why it cannot.
    public static func obstacle(for app: URL) -> String? {
        if app.pathExtension != "app" { return "This copy is not an app bundle" }
        if app.path.contains("/AppTranslocation/") || app.path.hasPrefix("/Volumes/") {
            return "Move Package Updater to the Applications folder first"
        }
        if !FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) {
            return "You are not allowed to change the folder the app is in"
        }
        return nil
    }

    static func isSigned(_ data: Data, signature: Data, publicKey: String) -> Bool {
        guard let text = String(data: signature, encoding: .utf8),
              let signature = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let raw = Data(base64Encoded: publicKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw) else { return false }
        return key.isValidSignature(signature, for: data)
    }

    /// Nothing is opened before the signature is checked, and the app is only
    /// replaced when the new one is the same app in the promised version.
    public static func install(image: Data, signature: Data, version: String, over app: URL,
                               publicKey: String = Installer.publicKey) throws {
        guard isSigned(image, signature: signature, publicKey: publicKey) else {
            throw Problem("The download is not signed by the maker of this app, so it was not installed")
        }
        let files = FileManager.default
        let work = files.temporaryDirectory.appendingPathComponent("PackageUpdater-\(UUID().uuidString)")
        let mount = work.appendingPathComponent("image")
        try files.createDirectory(at: mount, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: work) }
        let file = work.appendingPathComponent("update.dmg")
        try image.write(to: file)
        try tool("/usr/bin/hdiutil", "attach", "-quiet", "-readonly", "-nobrowse", "-noautoopen",
                 "-mountpoint", mount.path, file.path)
        // Runs before the folder is removed
        defer { try? tool("/usr/bin/hdiutil", "detach", "-quiet", "-force", mount.path) }

        // A folder on the same disk as the app, so the swap cannot stop halfway
        let staging = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                    appropriateFor: app, create: true)
        defer { try? files.removeItem(at: staging) }
        let new = staging.appendingPathComponent(app.lastPathComponent)
        try tool("/usr/bin/ditto", mount.appendingPathComponent("Package Updater.app").path, new.path)

        let offered = info(new), current = info(app)
        guard let identifier = current["CFBundleIdentifier"],
              offered["CFBundleIdentifier"] == identifier else {
            throw Problem("The download holds a different app")
        }
        // An older signed image must not pass for a newer release
        guard offered["CFBundleShortVersionString"] == version else {
            throw Problem("The download is not version \(version)")
        }
        try tool("/usr/bin/codesign", "--verify", "--deep", "--strict", new.path)
        _ = try files.replaceItemAt(app, withItemAt: new)
    }

    private static func info(_ app: URL) -> [String: String] {
        let url = app.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: url),
              let list = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let values = list as? [String: Any] else { return [:] }
        return values.compactMapValues { $0 as? String }
    }

    private static func tool(_ path: String, _ arguments: String...) throws {
        let process = Process()
        let errors = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        try process.run()
        let said = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let name = URL(fileURLWithPath: path).lastPathComponent
            let reason = String(decoding: said, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw Problem("\(name) failed: \(reason)")
        }
    }
}
