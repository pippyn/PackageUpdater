import SwiftUI
import UpdaterCore

struct DashboardView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 16) {
            if let release = model.updates.available {
                NewVersionBanner(release: release, updates: model.updates, busy: model.isRunning)
            }
            if !model.warnings.isEmpty {
                WarningsCard(warnings: model.warnings) { model.page = .history }
            }
            StatusHeader(model: model)
            HStack(alignment: .top, spacing: 16) {
                ScrollView {
                    VStack(spacing: 16) {
                        ManagersCard(model: model)
                        WaitingCard(model: model)
                        HoldsView(model: model)
                    }
                    .padding(.horizontal, 2).padding(.bottom, 8)
                }
                .scrollIndicators(.never)
                .frame(minWidth: 320, idealWidth: 360, maxWidth: 400)
                OutputPanel(lines: model.lines)
                    .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
    }
}

struct NewVersionBanner: View {
    let release: AppRelease
    @ObservedObject var updates: UpdateCheck
    /// An update run is going, so the app cannot restart now
    let busy: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle").font(.title3)
            VStack(alignment: .leading, spacing: 3) {
                Text("Package Updater \(release.version) is available").fontWeight(.semibold)
                if let note = updates.installProblem ?? updates.manualReason {
                    Text(note).font(.callout).foregroundStyle(.orange)
                }
            }
            Spacer()
            InstallButtons(updates: updates, busy: busy)
        }
        .card(padding: 12)
    }
}

/// Install in place when that is possible, with the release page next to it.
struct InstallButtons: View {
    @ObservedObject var updates: UpdateCheck
    let busy: Bool

    var body: some View {
        HStack(spacing: 8) {
            if updates.installing {
                ProgressView().controlSize(.small)
                Text("Installing…").foregroundStyle(.secondary)
            } else {
                Button("Release Notes") { updates.openDownload() }
                    .help("Opens the release page on GitHub")
                if updates.manualReason == nil {
                    Button("Install and Restart") { updates.install() }
                        .buttonStyle(.borderedProminent)
                        .disabled(busy)
                        .help(busy ? "Wait until the run has finished" : "Replaces this app with the new version")
                }
            }
        }
    }
}

struct WarningsCard: View {
    let warnings: [RunWarning]
    let showHistory: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").font(.title3).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(warnings) { Text($0.message).fontWeight(.semibold) }
            }
            Spacer()
            Button("Show History", action: showHistory)
        }
        .card(padding: 12)
    }
}

/// The current status, with the Check, Run Updates and Stop buttons.
struct StatusHeader: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if model.isRunning {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: symbol).font(.title).foregroundStyle(color)
                }
            }
            .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(headline).font(.title3.weight(.semibold))
                Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                if let progress = model.progress {
                    ProgressView(value: progress).frame(maxWidth: 320)
                }
            }
            Spacer(minLength: 12)
            if model.isRunning {
                Button("Stop") { model.stop() }
            } else {
                Button("Check") { model.start(check: true) }
                    .help("Look for updates without installing anything")
                    .disabled(model.selected.isEmpty)
                Button("Run Updates") { model.start(check: false) }
                    .buttonStyle(.borderedProminent)
                    .help("Install updates for the selected package managers")
                    .disabled(model.selected.isEmpty)
            }
        }
        .padding(.horizontal, 4)
    }

    private var unchecked: Bool { model.pending.contains { $0.note != nil } }

    private var color: Color {
        switch model.state {
        case .failed: .red
        case .running, .stopped: .secondary
        default: model.waitingCount > 0 || model.pending.isEmpty ? .secondary : unchecked ? .orange : .green
        }
    }

    private var symbol: String {
        switch model.state {
        case .failed: "exclamationmark.circle"
        case .stopped: "stop.circle"
        default: model.waitingCount > 0 ? "arrow.down.circle" : model.pending.isEmpty ? "magnifyingglass.circle"
            : unchecked ? "questionmark.circle" : "checkmark.circle"
        }
    }

    private var headline: String {
        switch model.state {
        case .running(let check): return check ? "Checking for updates…" : "Updating your Mac…"
        case .failed: return "The run reported an error"
        case .stopped: return "Stopped"
        default:
            if model.waitingCount == 1 { return "1 update waiting" }
            if model.waitingCount > 1 { return "\(model.waitingCount) updates waiting" }
            if model.pending.isEmpty { return "Ready to check" }
            return unchecked ? "Nothing waiting, but not everything could be checked" : "Everything is up to date"
        }
    }

    private var detail: String {
        if model.isRunning { return model.currentSection ?? "Starting…" }
        if case .failed(let reason) = model.state { return reason }
        var parts: [String] = []
        if let last = model.history.first {
            parts.append("Last run \(last.date), \(last.totalUpdated) updated")
        }
        if model.schedule.enabled, let next = model.schedule.next(after: Date()) {
            parts.append("Next run \(next.formatted(date: .abbreviated, time: .shortened))")
        }
        return parts.isEmpty ? "Check looks for updates without installing anything." : parts.joined(separator: "  ·  ")
    }
}

struct ManagersCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: "Package managers", detail: "\(model.selected.count) of \(model.managers.count) selected")
            if model.managers.isEmpty {
                Text("No package managers found.").foregroundStyle(.secondary)
            }
            VStack(spacing: 7) {
                ForEach(model.managers) { manager in
                    HStack(spacing: 8) {
                        Toggle(isOn: Binding(
                            get: { !model.excluded.contains(manager.id) },
                            set: { on in
                                if on { model.excluded.remove(manager.id) } else { model.excluded.insert(manager.id) }
                            })) {
                            HStack(spacing: 6) {
                                ManagerIcon(id: manager.id)
                                Text(manager.title)
                            }
                        }
                        .toggleStyle(.checkbox)
                        Spacer()
                        let count = waiting(manager.id)
                        if count > 0 {
                            Text("\(count) waiting").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .disabled(model.isRunning)
        }
        .card()
    }

    private func waiting(_ id: String) -> Int {
        model.pending.filter { $0.id == id || $0.id == "\(id)-apps" }.reduce(0) { $0 + $1.items.count }
    }
}

struct WaitingCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let groups = model.pending.filter { !$0.items.isEmpty || $0.note != nil }
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(text: "Waiting updates", detail: model.pending.map(\.checked).max().map {
                "Checked \($0.formatted(date: .abbreviated, time: .shortened))"
            } ?? "")
            if model.pending.isEmpty {
                Text("Nothing checked yet").foregroundStyle(.secondary)
            } else if groups.isEmpty {
                Text("Nothing waiting").foregroundStyle(.secondary)
            }
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) {
                        ManagerIcon(id: group.id)
                        Text(group.title).font(.subheadline.weight(.semibold))
                        if !group.items.isEmpty { Text("\(group.items.count)").font(.caption).foregroundStyle(.secondary) }
                    }
                    if let note = group.note {
                        Label(note, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout).foregroundStyle(.orange)
                    }
                    ForEach(group.items) { item in row(item, in: group.id) }
                    if group.id == "mas" { appStoreHelp }
                }
            }
        }
        .card()
    }

    private var appStoreHelp: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button("Open App Store", systemImage: "arrow.up.forward.app") { model.openAppStoreUpdates() }
                .controlSize(.small)
            Text("To let macOS install these, switch on Automatic Updates in App Store → Settings.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, 28)
    }

    private func row(_ item: PendingGroup.Item, in group: String) -> some View {
        HStack(spacing: 8) {
            Text(item.name).font(.callout).lineLimit(1).truncationMode(.middle).help(item.name)
            Spacer(minLength: 4)
            VersionChange(from: item.from, to: item.to)
            if model.isHeld(manager: group, name: item.name) {
                Text("Held").font(.caption).foregroundStyle(.orange)
            } else if let hold = Hold(manager: group, name: item.name) {
                Button("Hold back", systemImage: "pause.circle") { model.hold(hold) }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                    .help("Never upgrade \(item.name)")
                    .disabled(model.isRunning)
            }
        }
        .padding(.leading, 28)
    }
}

struct OutputPanel: View {
    let lines: [(id: Int, line: LogLine)]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Live output").font(.headline)
                Spacer()
                Button("Copy", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(lines.map(\.line.text).joined(separator: "\n"), forType: .string)
                }
                .controlSize(.small)
                .disabled(lines.isEmpty)
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            Divider()
            if lines.isEmpty {
                ContentUnavailableView("No output yet", systemImage: "text.line.first.and.arrowtriangle.forward",
                                       description: Text("Run a check or an update to follow it here."))
            } else {
                OutputView(lines: lines)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .card(padding: 0)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct OutputView: View {
    let lines: [(id: Int, line: LogLine)]
    var followsEnd = true

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(lines, id: \.id) { entry in
                        row(entry.line).id(entry.id)
                    }
                }
                .textSelection(.enabled)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onAppear {
                if followsEnd, let last = lines.last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
            .onChange(of: lines.count) {
                if followsEnd, let last = lines.last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
        }
    }

    @ViewBuilder private func row(_ line: LogLine) -> some View {
        switch line.kind {
        case .title:
            // The script puts a box emoji before its name
            Text(line.text.trimmingCharacters(in: CharacterSet(charactersIn: "📦 "))).font(.headline)
        case .section:
            let name = line.text.trimmingCharacters(in: CharacterSet(charactersIn: "▸ "))
            HStack(spacing: 8) {
                ManagerIcon(id: sectionID(name))
                Text(name).font(.headline)
            }
            .padding(.top, 10)
        case .success:
            marked("checkmark.circle.fill", .green, line.text.trimmingCharacters(in: CharacterSet(charactersIn: "✓ ")))
        case .failure:
            marked("xmark.octagon.fill", .red, line.text.trimmingCharacters(in: CharacterSet(charactersIn: "✗ ")))
        case .item:
            Text(line.text.trimmingCharacters(in: CharacterSet(charactersIn: "●→ ")))
                .font(.callout.monospaced()).padding(.leading, 28)
        case .text:
            Text(line.text).font(.callout).foregroundStyle(.secondary)
        }
    }

    private func marked(_ symbol: String, _ color: Color, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 20)
            Text(text).font(.callout)
        }
    }

    private func sectionID(_ name: String) -> String {
        let titles = ["Homebrew": "brew", "Mac App Store": "mas", "pip": "pip", "RubyGems": "gem",
                      "npm": "npm", "yarn": "yarn", "pnpm": "pnpm", "pipx": "pipx", "macOS": "macos"]
        return titles[name] ?? name
    }
}
