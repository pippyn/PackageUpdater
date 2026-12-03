import CryptoKit
import Foundation
import Testing
@testable import UpdaterCore

/// A folder with an installed app and a disk image holding another one.
private struct Setup {
    let folder: URL
    let installed: URL
    let image: Data
    let key = Curve25519.Signing.PrivateKey()

    init(offered version: String, identifier: String = "test.app") throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("install-\(UUID().uuidString)")
        installed = folder.appendingPathComponent("Applications/Package Updater.app")
        try Setup.makeApp(installed, version: "1.0", identifier: "test.app")
        let source = folder.appendingPathComponent("source")
        try Setup.makeApp(source.appendingPathComponent("Package Updater.app"), version: version, identifier: identifier)
        let file = folder.appendingPathComponent("new.dmg")
        try Setup.run("/usr/bin/hdiutil", "create", "-quiet", "-format", "UDZO", "-volname", "New",
                      "-srcfolder", source.path, file.path)
        image = try Data(contentsOf: file)
    }

    func install(_ data: Data? = nil, version: String) throws {
        let signature = try key.signature(for: image).base64EncodedString()
        try Installer.install(image: data ?? image, signature: Data(signature.utf8), version: version,
                              over: installed, publicKey: key.publicKey.rawRepresentation.base64EncodedString())
    }

    var installedVersion: String? {
        NSDictionary(contentsOf: installed.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
    }

    static func makeApp(_ app: URL, version: String, identifier: String) throws {
        let binaries = app.appendingPathComponent("Contents/MacOS")
        try FileManager.default.createDirectory(at: binaries, withIntermediateDirectories: true)
        try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: binaries.appendingPathComponent("tool").path)
        let info: NSDictionary = ["CFBundleIdentifier": identifier, "CFBundleShortVersionString": version,
                                  "CFBundleExecutable": "tool", "CFBundlePackageType": "APPL"]
        try info.write(to: app.appendingPathComponent("Contents/Info.plist"))
        try run("/usr/bin/codesign", "--force", "--sign", "-", app.path)
    }

    static func run(_ path: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
    }

    func cleanUp() { try? FileManager.default.removeItem(at: folder) }
}

@Test func installsASignedNewerApp() throws {
    let setup = try Setup(offered: "2.0")
    defer { setup.cleanUp() }
    try setup.install(version: "2.0")
    #expect(setup.installedVersion == "2.0")
}

@Test func refusesWhatItShouldNotInstall() throws {
    let setup = try Setup(offered: "2.0")
    defer { setup.cleanUp() }
    var changed = setup.image
    changed[changed.count / 2] ^= 1
    #expect(throws: Installer.Problem.self) { try setup.install(changed, version: "2.0") }
    // A signed image offered as another version
    #expect(throws: Installer.Problem.self) { try setup.install(version: "3.0") }
    #expect(setup.installedVersion == "1.0")

    let other = try Setup(offered: "2.0", identifier: "other.app")
    defer { other.cleanUp() }
    #expect(throws: Installer.Problem.self) { try other.install(version: "2.0") }
    #expect(other.installedVersion == "1.0")
}
