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
            HeroCard(model: model)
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
                OutputPanel(model: model, lines: model.lines)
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
            Image(systemName: "sparkles").foregroundStyle(Theme.accent)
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
struct HeroCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().fill(color.gradient).frame(width: 54, height: 54)
                    .shadow(color: color.opacity(0.4), radius: 8, y: 3)
                if model.isRunning {
                    ProgressView().controlSize(.regular).tint(.white).colorScheme(.dark)
                } else {
                    Image(systemName: symbol).font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(headline).font(.title2.bold())
                Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                if let progress = model.progress {
                    ProgressView(value: progress).frame(maxWidth: 320)
                }
            }
            Spacer(minLength: 12)
            if model.isRunning {
                Button(role: .destructive) { model.stop() } label: {
                    Label("Stop", systemImage: "stop.fill").padding(.horizontal, 6)
                }
                .controlSize(.large)
            } else {
                Button { model.start(check: true) } label: {
                    Label("Check", systemImage: "magnifyingglass").padding(.horizontal, 6)
                }
                .controlSize(.large)
                .help("Look for updates without installing anything")
                .disabled(model.selected.isEmpty)
                Button { model.start(check: false) } label: {
                    Label("Run Updates", systemImage: "arrow.down.circle.fill").padding(.horizontal, 6)
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .help("Install updates for the selected package managers")
                .disabled(model.selected.isEmpty)
            }
        }
        .card(padding: 18)
    }

    private var unchecked: Bool { model.pending.contains { $0.note != nil } }

    private var color: Color {
        switch model.state {
        case .running: Theme.accent
        case .failed: .red
        case .stopped: .gray
        default: model.waitingCount > 0 ? .orange : model.pending.isEmpty ? Theme.accent : unchecked ? .yellow : .green
        }
    }

    private var symbol: String {
        switch model.state {
        case .failed: "exclamationmark"
        case .stopped: "stop.fill"
        default: model.waitingCount > 0 ? "arrow.down" : model.pending.isEmpty ? "sparkle.magnifyingglass"
            : unchecked ? "questionmark" : "checkmark"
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

/// A checkbox drawn as a tile.
struct TileToggle: ToggleStyle {
    let id: String
    let waiting: Int

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 9) {
                ManagerBadge(id: id)
                VStack(alignment: .leading, spacing: 0) {
                    configuration.label.font(.callout.weight(.medium)).lineLimit(1)
                    if waiting > 0 { Text("\(waiting) waiting").font(.caption2).foregroundStyle(.orange) }
                }
                Spacer(minLength: 0)
                Image(systemName: configuration.isOn ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(configuration.isOn ? Theme.accent : Color.secondary.opacity(0.5))
            }
            .padding(8)
            .frame(minHeight: 44)
            .background(configuration.isOn ? Theme.accent.opacity(0.10) : Color.primary.opacity(0.03),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(configuration.isOn ? Theme.accent.opacity(0.45) : Color.primary.opacity(0.08)))
            .opacity(configuration.isOn ? 1 : 0.65)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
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
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(model.managers) { manager in
                    Toggle(manager.title, isOn: Binding(
                        get: { !model.excluded.contains(manager.id) },
                        set: { on in
                            if on { model.excluded.remove(manager.id) } else { model.excluded.insert(manager.id) }
                        }))
                    .toggleStyle(TileToggle(id: manager.id, waiting: waiting(manager.id)))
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
                Label("Nothing checked yet", systemImage: "clock").foregroundStyle(.secondary)
            } else if groups.isEmpty {
                Label("Nothing waiting", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
            }
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) {
                        ManagerBadge(id: group.id, size: 20)
                        Text(group.title).font(.subheadline.weight(.semibold))
                        if !group.items.isEmpty { Pill(text: "\(group.items.count)", color: .orange) }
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
            PackageInfoButton(model: model, package: PackageRef(manager: group, name: item.name))
            Spacer(minLength: 4)
            VersionChange(from: item.from, to: item.to)
            if model.isHeld(manager: group, name: item.name) {
                Pill(text: "Held", color: .orange)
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
    let model: AppModel
    let lines: [(id: Int, line: LogLine)]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Live output", systemImage: "terminal").font(.headline)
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
                OutputView(model: model, lines: lines)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .card(padding: 0)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct OutputView: View {
    let model: AppModel
    let lines: [(id: Int, line: LogLine)]
    var followsEnd = true

    var body: some View {
        let packages = packagesByLine
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(lines, id: \.id) { entry in
                        row(entry.line, package: packages[entry.id]).id(entry.id)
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

    /// The package each listed line is about, going by the section it appears in.
    private var packagesByLine: [Int: PackageRef] {
        var packages: [Int: PackageRef] = [:]
        var manager = ""
        for entry in lines {
            if entry.line.kind == .section {
                manager = sectionID(sectionName(entry.line))
            } else if entry.line.kind == .item {
                packages[entry.id] = PackageRef(outputLine: entry.line.text, manager: manager)
            }
        }
        return packages
    }

    private func sectionName(_ line: LogLine) -> String {
        line.text.trimmingCharacters(in: CharacterSet(charactersIn: "▸ "))
    }

    @ViewBuilder private func row(_ line: LogLine, package: PackageRef?) -> some View {
        switch line.kind {
        case .title:
            Text(line.text).font(.title3.bold()).padding(.vertical, 4)
        case .section:
            let name = sectionName(line)
            HStack(spacing: 8) {
                ManagerBadge(id: sectionID(name), size: 20)
                Text(name).font(.headline)
            }
            .padding(.top, 10)
        case .success:
            marked("checkmark.circle.fill", .green, line.text.trimmingCharacters(in: CharacterSet(charactersIn: "✓ ")))
        case .failure:
            marked("xmark.octagon.fill", .red, line.text.trimmingCharacters(in: CharacterSet(charactersIn: "✗ ")))
        case .item:
            HStack(spacing: 8) {
                Text(line.text.trimmingCharacters(in: CharacterSet(charactersIn: "●→ ")))
                    .font(.callout.monospaced())
                PackageInfoButton(model: model, package: package)
            }
            .padding(.leading, 28)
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
