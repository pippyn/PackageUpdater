import Foundation

/// Opens the app when the user logs in, through a file in LaunchAgents.
///
/// macOS ties its own login item registration to the code signature, and an app
/// without an Apple developer certificate gets a new one with every build, so
/// that registration stops working after an update. This file only names a path.
public struct LoginAgent {
    public let file: URL
    private let identifier: String

    public init(home: URL, identifier: String) {
        self.identifier = identifier
        file = home.appendingPathComponent("Library/LaunchAgents/\(identifier).login.plist")
    }

    public var enabled: Bool { FileManager.default.fileExists(atPath: file.path) }

    public func enable(app: URL) throws {
        let contents: [String: Any] = [
            "Label": "\(identifier).login",
            "ProgramArguments": ["/usr/bin/open", app.path],
            "RunAtLoad": true,
            "LimitLoadToSessionType": "Aqua",
            // Lets System Settings show the app's name for this entry
            "AssociatedBundleIdentifiers": [identifier],
        ]
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: contents, format: .xml, options: 0)
            .write(to: file, options: .atomic)
    }

    public func disable() throws {
        if enabled { try FileManager.default.removeItem(at: file) }
    }

    /// The app that gets opened, if switched on.
    public var target: String? {
        guard let data = try? Data(contentsOf: file),
              let list = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let arguments = (list as? [String: Any])?["ProgramArguments"] as? [String] else { return nil }
        return arguments.last
    }

    /// Follows the app when it has been moved. A copy that runs from a disk
    /// image or another temporary place does not take over.
    public func follow(app: URL) {
        guard let target, target != app.path, !FileManager.default.fileExists(atPath: target),
              Installer.obstacle(for: app) == nil else { return }
        try? enable(app: app)
    }
}
