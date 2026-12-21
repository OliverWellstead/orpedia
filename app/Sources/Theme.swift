import SwiftUI

// MARK: - Small state boxes
//
// SwiftUI's `@State` is a macro in this SDK, and macro plugins ship only with a
// full Xcode install. Chalk is built with the Command Line Tools alone, so
// local view state lives in tiny observable boxes instead. Same behaviour,
// no macro.

final class ObservableBox<Value>: ObservableObject {
    @Published var value: Value

    init(_ value: Value) {
        self.value = value
    }
}

final class HoverBox: ObservableObject {
    @Published var isHovering = false
}

// MARK: - Palette

enum Palette {
    static let canvas = Color(red: 0.973, green: 0.969, blue: 0.961)
    static let sidebar = Color(red: 0.949, green: 0.945, blue: 0.933)
    static let card = Color.white
    static let hairline = Color(red: 0.88, green: 0.874, blue: 0.86)
    static let ink = Color(red: 0.11, green: 0.11, blue: 0.12)
    static let muted = Color(red: 0.42, green: 0.41, blue: 0.40)

    static let accents: [Color] = [
        Color(red: 0.33, green: 0.40, blue: 0.93),
        Color(red: 0.06, green: 0.60, blue: 0.58),
        Color(red: 0.93, green: 0.55, blue: 0.16),
        Color(red: 0.88, green: 0.29, blue: 0.46),
        Color(red: 0.24, green: 0.63, blue: 0.34),
        Color(red: 0.15, green: 0.52, blue: 0.88),
        Color(red: 0.56, green: 0.34, blue: 0.87),
        Color(red: 0.84, green: 0.30, blue: 0.27)
    ]

    static func accent(_ index: Int) -> Color {
        accents[((index % accents.count) + accents.count) % accents.count]
    }
}

// MARK: - Reusable pieces

struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9.5, weight: .bold, design: .rounded))
            .tracking(0.7)
            .foregroundStyle(Palette.muted.opacity(0.75))
    }
}

struct IconButton: View {
    let system: String
    let help: String
    let action: () -> Void

    @StateObject private var hover = HoverBox()

    var body: some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.ink.opacity(hover.isHovering ? 0.9 : 0.55))
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(hover.isHovering ? Palette.ink.opacity(0.07) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hover.isHovering = $0 }
    }
}

struct PillButton: View {
    let title: String
    var systemImage: String? = nil
    let action: () -> Void

    @StateObject private var hover = HoverBox()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 10, weight: .bold))
                }
                Text(title).font(.system(size: 11.5, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(hover.isHovering ? Palette.ink : Palette.ink.opacity(0.8))
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Palette.ink.opacity(hover.isHovering ? 0.09 : 0.05))
            )
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
    }
}

struct KindChip: View {
    let kind: Int
    let color: Int

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: Kind.symbol(kind)).font(.system(size: 8, weight: .bold))
            Text(Kind.label(kind)).font(.system(size: 9.5, weight: .bold, design: .rounded))
        }
        .foregroundStyle(Palette.accent(color))
        .padding(.horizontal, 6)
        .padding(.vertical, 2.5)
        .background(Capsule(style: .continuous).fill(Palette.accent(color).opacity(0.12)))
    }
}

struct ColorSwatches: View {
    @Binding var selection: Int

    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<Palette.accents.count, id: \.self) { index in
                let active = selection == index
                Circle()
                    .fill(Palette.accent(index))
                    .frame(width: 19, height: 19)
                    .overlay(
                        Circle()
                            .strokeBorder(Palette.ink.opacity(active ? 0.55 : 0), lineWidth: 2)
                            .padding(-3)
                    )
                    .onTapGesture { selection = index }
                    .help("Colour \(index + 1)")
            }
        }
    }
}

struct FieldRow<Content: View>: View {
    let label: String
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Palette.muted)
                .frame(width: 74, alignment: .trailing)
            content
                .font(.system(size: 12.5))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Thin rule that reads as a hairline on the paper background.
struct Hairline: View {
    var body: some View {
        Rectangle()
            .fill(Palette.hairline)
            .frame(height: 1)
    }
}
