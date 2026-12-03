import SwiftUI
import UpdaterCore

enum Theme {
    static let accent = Color(red: 0.055, green: 0.647, blue: 0.914)
    static let accentDeep = Color(red: 0.145, green: 0.388, blue: 0.922)
    static let gradient = LinearGradient(colors: [accent, accentDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// The icon and colour a package manager is recognised by.
struct ManagerStyle {
    let title: String
    let symbol: String
    let color: Color

    init(_ id: String) {
        let known: [String: (String, Color)] = [
            "brew": ("mug.fill", .orange), "brew-apps": ("app.badge.fill", .orange),
            "mas": ("bag.fill", .blue), "pip": ("chevron.left.forwardslash.chevron.right", .teal),
            "gem": ("diamond.fill", .red), "npm": ("shippingbox.fill", .pink),
            "yarn": ("circle.hexagongrid.fill", .indigo), "pnpm": ("square.grid.3x3.fill", .yellow),
            "pipx": ("terminal.fill", .mint), "macos": ("apple.logo", .gray),
        ]
        (symbol, color) = known[id] ?? ("cube.fill", .secondary)
        title = id == "brew-apps" ? "Self-updating apps" : Manager.all.first { $0.id == id }?.title ?? id
    }
}

struct ManagerBadge: View {
    let id: String
    var size: CGFloat = 26

    var body: some View {
        let style = ManagerStyle(id)
        Image(systemName: style.symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(style.color.gradient, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .help(style.title)
            .accessibilityLabel(style.title)
    }
}

extension View {
    /// The raised panel everything on a page sits in.
    func card(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
            .shadow(color: .black.opacity(0.07), radius: 6, y: 2)
    }

    func pageBackground() -> some View {
        background(
            ZStack {
                Color(nsColor: .windowBackgroundColor)
                LinearGradient(colors: [Theme.accent.opacity(0.10), .clear], startPoint: .top, endPoint: .center)
            }
            .ignoresSafeArea())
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

struct Pill: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

struct VersionChange: View {
    let from: String
    let to: String

    var body: some View {
        if !to.isEmpty {
            HStack(spacing: 5) {
                if !from.isEmpty {
                    Text(from).foregroundStyle(.secondary)
                    Image(systemName: "arrow.right").font(.system(size: 8, weight: .bold)).foregroundStyle(.tertiary)
                }
                Text(to).fontWeight(.semibold)
            }
            .font(.caption.monospaced())
            .lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Color.primary.opacity(0.06), in: Capsule())
        }
    }
}
