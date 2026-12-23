import ServiceManagement
import SwiftUI

/// The panel that opens from the hand icon.
struct MenuPanel: View {
    static let width: CGFloat = 380
    @ObservedObject var store: RequestStore
    let showSample: () -> Void
    /// The design under the pointer. The small screen shows it, but only a click selects it.
    @State private var pointed: Design?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SmallScreen(design: pointed ?? store.design, position: store.position, isPaused: store.paused, showSample: showSample)
            Picker("Position", selection: $store.position) {
                ForEach(Position.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            DesignGrid(selected: $store.design, pointed: $pointed)
            Divider()
            Options(store: store)
            Divider()
            HStack {
                Text("Suhail Akhtar's AgentDock").foregroundStyle(.secondary)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
            .font(.system(size: 12))
        }
        .padding(16)
        .frame(width: Self.width)
    }
}

/// A small copy of the Mac screen, with the card in its place.
struct SmallScreen: View {
    private static let size = CGSize(width: 348, height: 158)
    private static let notch = CGSize(width: 58, height: 10)
    private static let dock = CGSize(width: 96, height: 18)
    let design: Design
    let position: Position
    let isPaused: Bool
    let showSample: () -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var isPointed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isAtNotch = position == .notch
        let image = isAtNotch ? Thumbnail.notchCard(design) : Thumbnail.card(design, isDark: scheme == .dark)
        let full = CardPicture.size(image), scale = scale(of: full)
        let card = CGSize(width: full.width * scale, height: full.height * scale)
        let black = isAtNotch && !isPaused ? CGSize(width: card.width, height: Self.notch.height + card.height) : Self.notch
        ZStack(alignment: .top) {
            Desktop()
            Rectangle().fill(.white.opacity(scheme == .dark ? 0.1 : 0.35)).frame(height: Self.notch.height)
            NotchShape(size: black).fill(.black)
            HStack(spacing: 4) {
                ForEach(0..<6, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 3).fill(.white.opacity(scheme == .dark ? 0.35 : 0.8)).frame(width: 10, height: 10)
                }
            }
            .frame(width: Self.dock.width, height: Self.dock.height)
            .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(scheme == .dark ? 0.14 : 0.4)))
            .position(x: Self.size.width / 2, y: Self.size.height - 5 - Self.dock.height / 2)
            CardPicture(image: image, scale: scale)
                .position(center(of: card))
                .mask(alignment: .top) { if isAtNotch { NotchShape(size: black) } else { Rectangle() } }
                .opacity(isPaused ? 0 : 1)
            if isPaused {
                Text("Paused. Claude asks in its own session.")
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxHeight: .infinity)
            } else if isPointed {
                Text("Show a sample")
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(.regularMaterial, in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(8)
                    .transition(.opacity)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.12), value: position)
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0), value: isPaused)
        .contentShape(Rectangle())
        .onTapGesture { if !isPaused { showSample() } }
        .onHover { inside in withAnimation(.easeOut(duration: 0.15)) { isPointed = inside } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isPaused ? "AgentDock is paused" : "\(design.title) card, \(position.title)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if !isPaused { showSample() } }
    }

    /// The card is larger than on a real screen, so that the user can see its design.
    private func scale(of size: CGSize) -> CGFloat {
        let space = position == .dock ? CGSize(width: 108, height: 110) : CGSize(width: 220, height: 104)
        return min(space.width / size.width, space.height / size.height, 0.5)
    }

    private func center(of card: CGSize) -> CGPoint {
        let middle = Self.size.width / 2, bottom = Self.size.height - 5
        return switch position {
        case .dock: CGPoint(x: middle + Self.dock.width / 2 + 8 + card.width / 2, y: bottom - card.height / 2)
        case .bottom: CGPoint(x: middle, y: bottom - Self.dock.height - 6 - card.height / 2)
        case .notch: CGPoint(x: middle, y: Self.notch.height + card.height / 2)
        }
    }
}

struct DesignGrid: View {
    private static let picture = CGSize(width: 63, height: 40)
    @Binding var selected: Design
    @Binding var pointed: Design?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.picture.width), spacing: 8), count: 5), spacing: 10) {
            ForEach(Design.allCases, id: \.self) { design in
                let isSelected = design == selected
                Button { selected = design } label: {
                    VStack(spacing: 5) {
                        picture(of: design)
                            .frame(width: Self.picture.width, height: Self.picture.height)
                            .background(Desktop())
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8.5, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2)
                                    .padding(-3).opacity(isSelected ? 1 : 0)
                            }
                        Text(design.title).font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? .primary : .secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside { pointed = design } else if pointed == design { pointed = nil }
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

private extension DesignGrid {
    /// A long card starts at the left and goes out of the picture, because all of it would be too small to see.
    func picture(of design: Design) -> some View {
        let image = Thumbnail.card(design, isDark: scheme == .dark), size = CardPicture.size(image)
        let space = CGSize(width: Self.picture.width - 10, height: Self.picture.height - 10)
        let fit = min(space.width / size.width, space.height / size.height), scale = max(fit, 0.24)
        let isLong = size.width * scale > space.width && size.height * scale <= space.height
        return CardPicture(image: image, scale: isLong ? scale : fit)
            .padding(.horizontal, 5)
            .frame(width: Self.picture.width, alignment: isLong ? .leading : .center)
    }
}

private struct Options: View {
    @ObservedObject var store: RequestStore
    /// The app saves this when the first finished answer arrives.
    @AppStorage("stopHookSeen") private var stopHookSeen = false
    @State private var copied = false
    @State private var startsAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            row("Show when Claude finishes", isOn: $store.showsFinished)
            if store.showsFinished && !stopHookSeen {
                HStack(alignment: .firstTextBaseline) {
                    note("No finished answer arrived yet. Claude Code needs the Stop hook in its user settings.")
                    Spacer(minLength: 12)
                    Button(copied ? "Copied" : "Copy hook") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(Self.stopHook, forType: .string)
                        copied = true
                    }
                    .controlSize(.small)
                }
            }
            row("Play sounds", isOn: $store.playsSounds)
            row("Show seconds in the time ring", isOn: $store.showsSeconds)
                .disabled(!store.hasRing)
                .help(store.hasRing ? "" : "This card has no ring. The notch, Liquid and Island have one.")
            row("Start at login", isOn: Binding(get: { startsAtLogin }, set: setLogin))
            if let loginError { note(loginError) }
            row("Pause", isOn: $store.paused)
        }
    }

    private func row(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(title).font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(.switch)
            .controlSize(.mini)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = "macOS did not change this: \(error.localizedDescription)" }
        startsAtLogin = SMAppService.mainApp.status == .enabled
    }

    private static let stopHook = #"""
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "\"$HOME/Library/Application Support/AgentDock/agentdock-hook\"",
            "timeout": 10
          }
        ]
      }
    ]
    """#
}
