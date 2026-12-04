import SwiftUI
import UpdaterCore

@MainActor
final class PackageInfoLoader: ObservableObject {
    enum State { case loading, loaded(PackageInfo), unavailable }
    @Published var isShown = false
    @Published var state = State.loading

    func load(_ package: PackageRef, script: URL, environment: [String: String]) {
        if case .loaded = state { return }
        state = .loading
        Task {
            let info = await Task.detached {
                PackageInfo.load(package, script: script, environment: environment)
            }.value
            state = info.map(State.loaded) ?? .unavailable
        }
    }
}

/// The small "i" beside a package name, and the panel it opens.
struct PackageInfoButton: View {
    let model: AppModel
    let package: PackageRef?
    @StateObject private var loader = PackageInfoLoader()

    var body: some View {
        if let package {
            Button("About \(package.name)", systemImage: "info.circle") { loader.isShown = true }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
                .help("About \(package.name)")
                .popover(isPresented: $loader.isShown, arrowEdge: .trailing) {
                    PackageInfoPanel(model: model, package: package, loader: loader)
                }
        }
    }
}

private struct PackageInfoPanel: View {
    let model: AppModel
    let package: PackageRef
    @ObservedObject var loader: PackageInfoLoader

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ManagerBadge(id: package.manager)
                VStack(alignment: .leading, spacing: 1) {
                    Text(package.name).font(.headline).textSelection(.enabled)
                    Text(ManagerStyle(package.manager).title).font(.caption).foregroundStyle(.secondary)
                }
            }
            if package.manager == "macos" {
                Text("A macOS update. Software Update shows what it contains.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                Button("Open Software Update", systemImage: "gear") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Software-Update-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
            } else {
                details.onAppear { loader.load(package, script: model.script, environment: model.environment) }
            }
        }
        .padding(16)
        .frame(width: 320, alignment: .leading)
    }

    @ViewBuilder private var details: some View {
        switch loader.state {
        case .loading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Asking \(ManagerStyle(package.manager).title)…").foregroundStyle(.secondary)
            }
        case .unavailable:
            Text("No information found. The package may have been removed, or the network is unavailable.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            links(nil, package.registryPage)
        case .loaded(let info):
            if !info.summary.isEmpty {
                Text(info.summary).font(.callout).lineLimit(8)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                fact("Installed", info.installed)
                fact("Latest", info.latest)
                fact("License", info.license)
            }
            .font(.caption)
            links(info.homepage, info.page)
        }
    }

    @ViewBuilder private func fact(_ title: String, _ value: String) -> some View {
        if !value.isEmpty {
            GridRow {
                Text(title).foregroundStyle(.secondary)
                Text(value).lineLimit(2).textSelection(.enabled)
            }
        }
    }

    private func links(_ homepage: URL?, _ page: URL?) -> some View {
        HStack {
            if let homepage {
                Button("Website", systemImage: "globe") { NSWorkspace.shared.open(homepage) }
                    .help(homepage.absoluteString)
            }
            if let page, page != homepage {
                Button(package.manager == "mas" ? "App Store Page" : "Package Page", systemImage: "arrow.up.right.square") {
                    NSWorkspace.shared.open(page)
                }
                .help(page.absoluteString)
            }
        }
        .controlSize(.small)
    }
}
