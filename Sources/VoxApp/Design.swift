import AppKit
import SwiftUI

// Vox's look: Boska for headings, Geist for everything else, black and white. Colour appears only where it means something.

extension Color {
    static let canvas = dynamic(0xFFFFFF, 0x000000)
    static let ink = dynamic(0x171717, 0xEDEDED)
    static let quiet = dynamic(0x4D4D4D, 0xA1A1A1)
    static let faint = dynamic(0x737373, 0x8F8F8F)
    static let hairline = dynamic(0xEAEAEA, 0x2E2E2E)
    static let edge = dynamic(0xC9C9C9, 0x454545)
    static let wash = dynamic(0xF2F2F2, 0x1A1A1A)
    static let danger = dynamic(0xCB2A2F, 0xFF6166)
    static let good = dynamic(0x107D32, 0x62C073)
    static let caution = Color(nsColor: .init(hex: 0xFFB224))

    private static func dynamic(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { NSColor(hex: $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light) })
    }
}

extension NSColor {
    nonisolated convenience init(hex: Int) {
        self.init(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
    }
    static let canvas = NSColor(Color.canvas)
}

/// Loads a bundled font at any weight. macOS fills in scripts it lacks, such as Devanagari.
enum Typeface: String {
    case sans = "Geist-Variable", mono = "GeistMono-Variable", serif = "Boska-Variable"

    private static var descriptors: [Typeface: CTFontDescriptor?] = [:]
    private static var made: [String: Font] = [:]

    func font(_ size: CGFloat, weight: Int = 400) -> Font {
        let key = "\(rawValue) \(size) \(weight)"
        if let font = Self.made[key] { return font }
        guard let descriptor else {
            // Boska is downloaded at build time, so it can be missing.
            return self == .serif ? Typeface.sans.font(size, weight: weight)
                : .system(size: size, weight: weight >= 500 ? .medium : .regular, design: self == .mono ? .monospaced : .default)
        }
        let weightAxis = 0x7767_6874 // "wght"
        let varied = CTFontDescriptorCreateCopyWithVariation(descriptor, weightAxis as CFNumber, CGFloat(weight))
        let font = Font(CTFontCreateWithFontDescriptor(varied, size, nil))
        Self.made[key] = font
        return font
    }

    private var descriptor: CTFontDescriptor? {
        if let known = Self.descriptors[self] { return known }
        // In the app bundle, or in the repo when running a debug build.
        let folders = [Bundle.main.resourceURL?.appending(path: "Fonts"), URL(filePath: "Resources/Fonts")].compactMap(\.self)
        let file = folders.map { $0.appending(path: "\(rawValue).ttf") }.first { FileManager.default.fileExists(atPath: $0.path) }
        let found = file.flatMap { (CTFontManagerCreateFontDescriptorsFromURL($0 as CFURL) as? [CTFontDescriptor])?.first }
        Self.descriptors[self] = .some(found)
        return found
    }
}

enum TextRole {
    case statement, title, heading, body, label, small, data

    var font: Font {
        switch self {
        case .statement: Typeface.serif.font(40, weight: 500)
        case .title: Typeface.serif.font(28, weight: 500)
        case .heading: Typeface.serif.font(18, weight: 600)
        case .body: Typeface.sans.font(14)
        case .label: Typeface.sans.font(14, weight: 500)
        case .small: Typeface.sans.font(13)
        case .data: Typeface.mono.font(12)
        }
    }
    var tracking: CGFloat {
        switch self {
        case .statement: -0.6
        case .title: -0.3
        default: 0
        }
    }
}

extension View {
    func role(_ role: TextRole) -> some View { font(role.font).tracking(role.tracking) }
}

// MARK: Layout

/// A symbol in a fixed-width slot, so the text beside it always lines up.
struct Icon: View {
    let name: String
    var size: CGFloat = 13

    var body: some View {
        Image(systemName: name).font(.system(size: size)).frame(width: 18).accessibilityHidden(true)
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Color.hairline).frame(height: 1).accessibilityHidden(true) }
}

/// The frame every page shares, so nothing moves when switching between them.
struct PageLayout<Content: View>: View {
    var title: String?
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { page in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let title { Text(title).role(.title).frame(height: 32).padding(.bottom, -8).accessibilityAddTraits(.isHeader) }
                    content
                }
                .padding(24)
                .frame(maxWidth: 760, alignment: .leading)
                // The page's own width, so an always-visible scroll bar sits in the margin instead of narrowing the content.
                .frame(width: page.size.width, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct PageSection<Content: View>: View {
    let name: String
    var spacing: CGFloat = 8
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            Text(name).role(.heading).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) { content }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A name on the left with its control on the same line.
struct ControlRow<Control: View, Below: View>: View {
    let name: String
    var detail: String?
    @ViewBuilder let control: Control
    @ViewBuilder let below: Below

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                Text(name).role(.heading).fixedSize().accessibilityAddTraits(.isHeader)
                HStack(spacing: 8) { control }.frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(minHeight: 36)
            if let detail {
                Text(detail).role(.small).foregroundStyle(Color.quiet).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 560, alignment: .leading).padding(.top, -6)
            }
            below
        }
    }
}

extension ControlRow where Below == EmptyView {
    init(name: String, detail: String? = nil, @ViewBuilder control: () -> Control) {
        self.init(name: name, detail: detail, control: control) { EmptyView() }
    }
}

/// Rows with a hairline between them.
struct Rows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(items) { item in
                if item.id != items.first?.id { Hairline() }
                row(item)
            }
        }
    }
}

struct EmptyNote: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).role(.label)
            Text(detail).foregroundStyle(Color.quiet).lineSpacing(4).frame(maxWidth: 440, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Controls

struct VoxButton: ButtonStyle {
    enum Kind { case primary, secondary, plain }
    var kind = Kind.secondary
    var height: CGFloat = 28

    func makeBody(configuration: Configuration) -> some View { Face(kind: kind, height: height, configuration: configuration) }

    private struct Face: View {
        let kind: Kind
        let height: CGFloat
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            configuration.label.font(Typeface.sans.font(kind == .plain ? 13 : 14, weight: kind == .plain ? 400 : 500)).lineLimit(1).fixedSize()
                .padding(.horizontal, kind == .plain ? 0 : 11)
                .frame(height: height)
                .foregroundStyle(text)
                .background(fill, in: .rect(cornerRadius: 6))
                .overlay { if kind == .secondary || !isEnabled && kind == .primary { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.hairline) } }
                .contentShape(.rect)
                .onHover { isHovered = $0 }
        }

        private var text: Color {
            guard isEnabled else { return .faint }
            return switch kind {
            case .primary: .canvas
            case .secondary: .ink
            case .plain: isHovered || configuration.isPressed ? .ink : .quiet
            }
        }
        private var fill: Color {
            switch kind {
            case .primary: isEnabled ? .ink.opacity(configuration.isPressed ? 0.75 : isHovered ? 0.88 : 1) : .wash
            case .secondary: isEnabled && configuration.isPressed ? .hairline : isEnabled && isHovered ? .wash : .canvas
            case .plain: .clear
            }
        }
    }
}

extension ButtonStyle where Self == VoxButton {
    static var primary: VoxButton { .init(kind: .primary) }
    static var secondary: VoxButton { .init(kind: .secondary) }
    static var quiet: VoxButton { .init(kind: .plain, height: 20) }
}

struct VoxField: View {
    let prompt: String
    @Binding var text: String
    var isSecret = false
    var icon: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            if let icon { Icon(name: icon).foregroundStyle(Color.quiet) }
            if isSecret { SecureField(prompt, text: $text, prompt: promptText) } else { TextField(prompt, text: $text, prompt: promptText) }
        }
        .textFieldStyle(.plain).labelsHidden().font(Typeface.sans.font(14)).focused($isFocused)
        .padding(.horizontal, 10).frame(height: 36)
        .background(Color.canvas, in: .rect(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isFocused ? Color.ink : .edge))
        .contentShape(.rect)
        .onTapGesture { isFocused = true }
    }

    private var promptText: Text { Text(prompt).foregroundStyle(Color.faint) }
}

struct VoxSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            track(configuration.isOn).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.12), value: configuration.isOn)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }

    private func track(_ isOn: Bool) -> some View {
        Capsule().fill(isOn ? Color.ink : .edge).frame(width: 36, height: 20)
            .overlay(alignment: isOn ? .trailing : .leading) { Circle().fill(Color.canvas).padding(2) }
    }
}

/// A few choices side by side, with the current one filled in.
struct Segments<Value: Hashable>: View {
    let name: String
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, title in
                Button { selection = value } label: {
                    Text(title).font(Typeface.sans.font(14, weight: 500))
                        .foregroundStyle(selection == value ? Color.ink : .quiet)
                        .frame(maxWidth: .infinity).frame(height: 28)
                        .background(selection == value ? Color.wash : .clear, in: .rect(cornerRadius: 5))
                        .overlay { if selection == value { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.edge) } }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }
        .padding(3)
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.hairline))
        .accessibilityElement(children: .contain).accessibilityLabel(name)
    }
}

/// Many choices, one at a time.
struct Dropdown<Value: Hashable>: View {
    let name: String
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        Menu {
            Picker(name, selection: $selection) {
                ForEach(options, id: \.0) { value, title in Text(title).tag(value) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            HStack {
                Text(options.first { $0.0 == selection }?.1 ?? "").font(Typeface.sans.font(14))
                Spacer(minLength: 8)
                Icon(name: "chevron.up.chevron.down", size: 10).foregroundStyle(Color.quiet)
            }
            .padding(.leading, 10).padding(.trailing, 6).frame(width: 220, height: 36)
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.edge))
            .contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(name).accessibilityValue(options.first { $0.0 == selection }?.1 ?? "")
    }
}

struct Keycaps: View {
    let labels: [String]
    let isActive: Bool
    var isLarge = false

    var body: some View {
        HStack(spacing: isLarge ? 8 : 4) {
            if labels.isEmpty { Text("Waiting for keys").foregroundStyle(Color.quiet) }
            ForEach(labels, id: \.self) { label in
                Text(label)
                    .font(Typeface.sans.font(isLarge ? 16 : 13, weight: 500))
                    .padding(.horizontal, isLarge ? 12 : 7)
                    .frame(minWidth: isLarge ? 40 : 24, minHeight: isLarge ? 40 : 24)
                    .foregroundStyle(isActive ? Color.canvas : .ink)
                    .background(isActive ? Color.ink : .canvas, in: .rect(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isActive ? Color.ink : .edge))
            }
        }
        .accessibilityElement(children: .combine)
    }
}
