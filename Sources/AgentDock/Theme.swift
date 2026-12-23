import SwiftUI

/// Color means project. All other parts are neutral.
struct Theme {
    let isDark: Bool
    let body, ink: Color

    /// The dark theme of the Island design, which is almost black in both modes.
    static let island = Theme(.dark, body: Color(hex: 0x0E0F12))

    init(_ scheme: ColorScheme, body: Color? = nil) {
        isDark = scheme == .dark
        self.body = body ?? (scheme == .dark ? Color(hex: 0x23262D) : Color(hex: 0xF7F8FA))
        ink = scheme == .dark ? Color(hex: 0xF1F3F6) : Color(hex: 0x1B1E24)
    }

    /// The one color that is not a project: an agent finished.
    var done: Color { isDark ? Color(hex: 0x5FD38A) : Color(hex: 0x1C8246) }
    var quiet: Color { ink.opacity(0.66) }
    var well: Color { ink.opacity(0.07) }
    var line: Color { ink.opacity(0.13) }

    /// White text is readable on each of these.
    private static let tabs: [Color] = [0x3D63D8, 0xB2453A, 0x4A7538, 0x8B4A9C, 0x8F620E, 0x1C757C, 0xB03A6B, 0x56606E]
        .map(Color.init(hex:))

    /// The same colors for text and small marks on a dark card.
    private static let lightTabs: [Color] = [0x7D9BFF, 0xEC8478, 0x8CC078, 0xC98BDA, 0xD9A441, 0x5FBAC2, 0xEE86AE, 0xA3AEBD]
        .map(Color.init(hex:))

    func accent(_ project: String) -> Color {
        (isDark ? Self.lightTabs : Self.tabs)[Self.tabIndex(project, count: Self.tabs.count)]
    }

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
    var radius: CGFloat = 7
    var height: CGFloat = 26
    /// The button takes all the width that it can get.
    var fills = false
    /// The second button has no background.
    var bare = false
    /// The color of the main button, if it is not the text color.
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(isMain ? theme.body : theme.ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, fills ? 6 : 12)
            .frame(height: height)
            .frame(maxWidth: fills ? .infinity : nil)
            .background(RoundedRectangle(cornerRadius: radius).fill(isMain ? tint ?? theme.ink : bare ? .clear : theme.well))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
