import SwiftUI
import UpdaterCore

@MainActor
final class HoldForm: ObservableObject {
    @Published var manager = "brew"
    @Published var name = ""
}

struct HoldsView: View {
    @ObservedObject var model: AppModel
    @StateObject private var form = HoldForm()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: "Held packages", detail: model.holds.isEmpty ? "" : "\(model.holds.count) held")
            if model.holds.isEmpty {
                Text("Packages you hold are never upgraded.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(model.holds) { hold in
                HStack(spacing: 8) {
                    ManagerBadge(id: hold.manager, size: 20)
                    Text(hold.name).font(.callout).lineLimit(1).truncationMode(.middle)
                    PackageInfoButton(model: model, package: PackageRef(manager: hold.manager, name: hold.name))
                        .environment(\.isEnabled, true)  // reading is fine during a run
                    Spacer()
                    Button("Release") { model.release(hold) }.controlSize(.small)
                }
            }
            HStack(spacing: 8) {
                Picker("Manager", selection: $form.manager) {
                    ForEach(Hold.managers, id: \.self) { Text(ManagerStyle($0).title).tag($0) }
                }
                .labelsHidden().fixedSize()
                TextField("Package name", text: $form.name).textFieldStyle(.roundedBorder).onSubmit(add)
                Button("Hold", action: add)
                    .disabled(Hold(manager: form.manager, name: form.name) == nil)
            }
            if let problem = model.holdProblem { Text(problem).foregroundStyle(.red) }
        }
        .card()
        .disabled(model.isRunning)
    }

    private func add() {
        guard let hold = Hold(manager: form.manager, name: form.name) else { return }
        model.hold(hold)
        form.name = ""
    }
}
