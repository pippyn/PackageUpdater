import AppKit
import UpdaterCore

/// Looks on GitHub for a newer version of the app, and installs it when asked.
@MainActor
final class UpdateCheck: ObservableObject {
    enum Result: Equatable {
        case unknown, checking, current, unpublished
        case available(AppRelease)
        case failed(String)
    }

    @Published private(set) var result: Result = .unknown
    @Published private(set) var installing = false
    @Published private(set) var installProblem: String?
    /// Whether this is a moment at which the app may restart
    var mayRestart: () -> Bool = { true }
    @Published var automatic: Bool {
        didSet {
            UserDefaults.standard.set(automatic, forKey: "checksForNewVersion")
            if automatic { checkIfDue() }
        }
    }
    /// Called the first time a newer version is seen
    var onNewVersion: (AppRelease) -> Void = { _ in }

    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    private let feed: URL
    private let testFeed: Bool
    private var nextCheck = Date.distantPast

    init(environment: [String: String]) {
        // PU_RELEASES_URL points a test setup at its own answer
        let test = environment["PU_RELEASES_URL"].flatMap(URL.init(string:))
        feed = test ?? AppRelease.latestURL
        testFeed = test?.isFileURL == true
        automatic = UserDefaults.standard.object(forKey: "checksForNewVersion") as? Bool ?? true
    }

    var available: AppRelease? {
        if case .available(let release) = result { release } else { nil }
    }

    var summary: String {
        switch result {
        case .unknown: "Not checked yet"
        case .checking: "Checking…"
        case .current: "You have the latest version"
        case .unpublished: "No version has been published yet"
        case .available(let release): "Version \(release.version) is available"
        case .failed(let reason): reason
        }
    }

    /// Once at launch and then daily; sooner again after a failure.
    func checkIfDue() {
        guard automatic, Date() >= nextCheck else { return }
        check()
    }

    func check() {
        guard result != .checking, !installing else { return }
        let before = result
        result = .checking
        nextCheck = Date().addingTimeInterval(24 * 3600)
        Task {
            let found = await fetch()
            if case .failed = found {
                nextCheck = Date().addingTimeInterval(3600)
                // A lost connection does not make a known new version go away
                if case .available = before { result = before } else { result = found }
                return
            }
            result = found
            if case .available(let release) = found { announce(release) }
        }
    }

    func openDownload() {
        if let page = available?.page { NSWorkspace.shared.open(page) }
    }

    /// Why the offered version has to be installed by hand, if it does
    var manualReason: String? {
        guard let release = available else { return nil }
        if release.package == nil { return "This release has to be installed by hand" }
        return Installer.obstacle(for: Bundle.main.bundleURL)
    }

    /// Downloads, checks and swaps in the new version, then restarts into it.
    func install() {
        guard !installing, mayRestart(), manualReason == nil,
              let release = available, let package = release.package else { return }
        installing = true
        installProblem = nil
        let app = Bundle.main.bundleURL
        Task {
            do {
                let image = try await download(package.image)
                let signature = try await download(package.signature)
                try await Task.detached {
                    try Installer.install(image: image, signature: signature, version: release.version, over: app)
                }.value
                try restart(app)
            } catch {
                installProblem = "Could not install: \(error.localizedDescription)"
                installing = false
            }
        }
    }

    private func download(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue("PackageUpdater", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode ?? 200 == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    /// Leaves a small helper behind that opens the app again once this one is gone.
    private func restart(_ app: URL) throws {
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", #"while /bin/kill -0 "$1" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open -n "$2""#,
                            "restart", String(ProcessInfo.processInfo.processIdentifier), app.path]
        try helper.run()
        NSApplication.shared.terminate(nil)
    }

    private func announce(_ release: AppRelease) {
        guard UserDefaults.standard.string(forKey: "announcedVersion") != release.version else { return }
        UserDefaults.standard.set(release.version, forKey: "announcedVersion")
        onNewVersion(release)
    }

    private func fetch() async -> Result {
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("PackageUpdater", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 200
            if status == 404 { return .unpublished }
            guard status == 200, let release = AppRelease.parse(data, localFiles: testFeed) else {
                return .failed("Could not check: GitHub gave an unexpected answer")
            }
            return release.isNewer(than: version) ? .available(release) : .current
        } catch {
            return .failed("Could not check: \(error.localizedDescription)")
        }
    }
}
