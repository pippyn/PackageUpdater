import SwiftUI
import UpdaterCore

struct DashboardView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HSplitView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    managers
                    waiting
                    HoldsView(model: model)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minWidth: 260, idealWidth: 300, maxWidth: 420)
            OutputView(lines: model.lines)
                .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var managers: some View {
        GroupBox("Package managers") {
            VStack(alignment: .leading, spacing: 6) {
                if model.managers.isEmpty {
                    Text("No package managers found.").foregroundStyle(.secondary)
                }
                ForEach(model.managers) { manager in
                    Toggle(manager.title, isOn: Binding(
                        get: { !model.excluded.contains(manager.id) },
                        set: { on in
                            if on { model.excluded.remove(manager.id) } else { model.excluded.insert(manager.id) }
                        }))
                }
            }
            .padding(4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .disabled(model.isRunning)
        }
    }

    private var waiting: some View {
        GroupBox("Waiting updates") {
            VStack(alignment: .leading, spacing: 10) {
                let groups = model.pending.filter { !$0.items.isEmpty || $0.note != nil }
                if model.pending.isEmpty {
                    Text("Nothing checked yet.").foregroundStyle(.secondary)
                } else if groups.isEmpty {
                    Label("Nothing waiting", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                }
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(group.title).font(.headline)
                        if let note = group.note {
                            Label(note, systemImage: "exclamationmark.triangle")
                                .font(.callout).foregroundStyle(.orange)
                        }
                        ForEach(group.items) { item in
                            HStack(alignment: .firstTextBaseline) {
                                Text(item.name)
                                Spacer()
                                if !item.to.isEmpty {
                                    Text("\(item.from) → \(item.to)").font(.caption.monospaced()).foregroundStyle(.secondary)
                                }
                                if model.isHeld(manager: group.id, name: item.name) {
                                    Text("Held").font(.caption).foregroundStyle(.orange)
                                } else if let hold = Hold(manager: group.id, name: item.name) {
                                    Button("Hold back", systemImage: "pause.circle") { model.hold(hold) }
                                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                                        .help("Never upgrade \(item.name)")
                                        .disabled(model.isRunning)
                                }
                            }
                        }
                        Text("Checked \(group.checked.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                }
            }
            .padding(4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct OutputView: View {
    let lines: [(id: Int, line: LogLine)]
    var followsEnd = true

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    if lines.isEmpty {
                        Text("Output appears here when you run a check or an update.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(lines, id: \.id) { entry in
                        row(entry.line).id(entry.id)
                    }
                }
                .textSelection(.enabled)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .onAppear {
                if followsEnd, let last = lines.last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
            .onChange(of: lines.count) {
                if followsEnd, let last = lines.last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
        }
    }

    @ViewBuilder private func row(_ line: LogLine) -> some View {
        let text = Text(line.text)
        switch line.kind {
        case .title: text.font(.title3.bold()).padding(.vertical, 4)
        case .section: text.font(.headline).foregroundStyle(.tint).padding(.top, 8)
        case .success: text.foregroundStyle(.green)
        case .failure: text.foregroundStyle(.red)
        case .item: text.font(.body.monospaced()).padding(.leading, 16)
        case .text: text.foregroundStyle(.secondary)
        }
    }
}
