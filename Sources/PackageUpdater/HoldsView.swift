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
        GroupBox("Held packages") {
            VStack(alignment: .leading, spacing: 6) {
                if model.holds.isEmpty {
                    Text("Held packages are never upgraded.").foregroundStyle(.secondary)
                }
                ForEach(model.holds) { hold in
                    HStack {
                        Text(hold.name)
                        Text(title(hold.manager)).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Release") { model.release(hold) }.controlSize(.small)
                    }
                }
                Divider()
                HStack {
                    Picker("Manager", selection: $form.manager) {
                        ForEach(Hold.managers, id: \.self) { Text(title($0)).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                    TextField("Package name", text: $form.name).onSubmit(add)
                    Button("Hold", action: add)
                        .disabled(Hold(manager: form.manager, name: form.name) == nil)
                }
                if let problem = model.holdProblem { Text(problem).foregroundStyle(.red) }
            }
            .padding(4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .disabled(model.isRunning)
        }
    }

    private func title(_ id: String) -> String { Manager.all.first { $0.id == id }?.title ?? id }

    private func add() {
        guard let hold = Hold(manager: form.manager, name: form.name) else { return }
        model.hold(hold)
        form.name = ""
    }
}
