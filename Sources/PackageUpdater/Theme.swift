import SwiftUI
import UpdaterCore

/// The name and symbol of a package manager.
struct ManagerStyle {
    let title: String
    let symbol: String

    init(_ id: String) {
        let known = [
            "brew": "mug", "brew-apps": "app.badge", "mas": "bag",
            "pip": "chevron.left.forwardslash.chevron.right", "gem": "diamond", "npm": "shippingbox",
            "yarn": "circle.hexagongrid", "pnpm": "square.grid.3x3", "pipx": "terminal", "macos": "apple.logo",
        ]
        symbol = known[id] ?? "cube"
        title = id == "brew-apps" ? "Self-updating apps" : Manager.all.first { $0.id == id }?.title ?? id
    }
}

struct ManagerIcon: View {
    let id: String

    var body: some View {
        let style = ManagerStyle(id)
        Image(systemName: style.symbol)
            .foregroundStyle(.secondary)
            .frame(width: 20)
            .help(style.title)
            .accessibilityLabel(style.title)
    }
}

extension View {
    /// A plain box around a group of related things.
    func card(padding: CGFloat = 14) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)))
    }
}

struct CardTitle: View {
    let text: String
    var detail = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).font(.headline)
            Spacer()
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct VersionChange: View {
    let from: String
    let to: String

    var body: some View {
        if !to.isEmpty {
            Text(from.isEmpty ? to : "\(from) → \(to)")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}
