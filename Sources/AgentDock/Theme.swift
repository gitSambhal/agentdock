import SwiftUI

/// Color means project. All other parts are neutral.
struct Theme {
    let body, ink: Color

    init(_ scheme: ColorScheme) {
        body = scheme == .dark ? Color(hex: 0x23262D) : Color(hex: 0xF7F8FA)
        ink = scheme == .dark ? Color(hex: 0xF1F3F6) : Color(hex: 0x1B1E24)
    }

    var quiet: Color { ink.opacity(0.66) }
    var well: Color { ink.opacity(0.07) }
    var line: Color { ink.opacity(0.13) }

    /// White text is readable on each of these.
    private static let tabs: [Color] = [0x3D63D8, 0xB2453A, 0x4A7538, 0x8B4A9C, 0x8F620E, 0x1C757C, 0xB03A6B, 0x56606E]
        .map(Color.init(hex:))

    static func tab(_ project: String) -> Color { tabs[tabIndex(project, count: tabs.count)] }

    /// A new project gets the least used color and keeps it, also after a restart.
    static func tabIndex(_ project: String, count: Int, defaults: UserDefaults = .standard) -> Int {
        var saved = defaults.dictionary(forKey: "projectColors") as? [String: Int] ?? [:]
        if let index = saved[project], (0..<count).contains(index) { return index }
        let index = (0..<count).min { a, b in
            saved.values.filter { $0 == a }.count < saved.values.filter { $0 == b }.count
        } ?? 0
        saved[project] = index
        defaults.set(saved, forKey: "projectColors")
        return index
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

struct CardButtonStyle: ButtonStyle {
    let theme: Theme
    let isMain: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(isMain ? theme.body : theme.ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 7).fill(isMain ? theme.ink : theme.well))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
