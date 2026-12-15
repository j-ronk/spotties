import AppKit
import SpottiesKit
import SwiftUI

/// Everything the panel shows, so `--render` can draw it from fixtures without touching the display.
struct MenuState {
    var available = true
    var step = 0
    var reachable = 29
    var lowest = 0
    var zones: [Zone] = []
    var zone: Zone = .native
    var extraDarkAllowed = true
    var boostAllowed = true
    var boostOnBattery = false
    var openAtLogin = false
    var warnings: [String] = []
    /// False when the build has no updater, which hides Check for Updates.
    var updates = false
}

struct MenuActions {
    var setStep: (Int) -> Void = { _ in }
    var setExtraDarkAllowed: (Bool) -> Void = { _ in }
    var setBoostAllowed: (Bool) -> Void = { _ in }
    var setBoostOnBattery: (Bool) -> Void = { _ in }
    var setOpenAtLogin: (Bool) -> Void = { _ in }
    var openAccessibility: () -> Void = {}
    var checkForUpdates: () -> Void = {}
    var quit: () -> Void = {}
}

struct MenuView: View {
    @ObservedObject var model: AppModel
    let updater: SparkleUpdater?

    var body: some View {
        MenuPanel(state: MenuState(
            available: model.available, step: model.step, reachable: model.reachable, lowest: model.lowest,
            zones: model.zones, zone: model.zone, extraDarkAllowed: model.settings.extraDarkAllowed, boostAllowed: model.settings.boostAllowed, boostOnBattery: model.settings.boostOnBattery,
            openAtLogin: model.openAtLogin, warnings: model.warnings, updates: updater != nil
        ), actions: MenuActions(
            setStep: { model.setStep(Double($0)) },
            setExtraDarkAllowed: model.setExtraDarkAllowed,
            setBoostAllowed: model.setBoostAllowed,
            setBoostOnBattery: model.setBoostOnBattery,
            setOpenAtLogin: model.setOpenAtLogin,
            openAccessibility: model.openAccessibilitySettings,
            checkForUpdates: { updater?.checkForUpdates() },
            quit: { NSApplication.shared.terminate(nil) }
        ))
    }
}

/// Laid out like Control Centre's Display module over a system menu: title and slider, then switch rows,
/// warnings only when there are any, then Check for Updates (when the build has an updater) and Quit last.
struct MenuPanel: View {
    let state: MenuState
    let actions: MenuActions

    static let width: CGFloat = 280

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Display").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text(zoneLabel).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                BrightnessSlider(step: state.step, reachable: state.reachable, lowest: state.lowest, zones: state.zones,
                                 enabled: state.available, onChange: actions.setStep)
            }
            .padding(.horizontal, 8)
            .padding(.top, 4)
            .padding(.bottom, 6)

            MenuDivider()
            SwitchRow("Extra dark", isOn: state.extraDarkAllowed, action: actions.setExtraDarkAllowed)
            SwitchRow("Boost", isOn: state.boostAllowed, action: actions.setBoostAllowed)
            SwitchRow("Boost on battery", isOn: state.boostOnBattery, action: actions.setBoostOnBattery)
                .disabled(!state.boostAllowed)
            SwitchRow("Open at login", isOn: state.openAtLogin, action: actions.setOpenAtLogin)

            if !state.warnings.isEmpty {
                MenuDivider()
                ForEach(state.warnings, id: \.self) { warning in
                    if warning == Warnings.accessibility {
                        MenuRow(action: actions.openAccessibility) { WarningLabel(text: warning, opens: true) }
                    } else {
                        WarningLabel(text: warning, opens: false).menuRowPadding()
                    }
                }
            }

            MenuDivider()
            if state.updates {
                MenuRow(action: actions.checkForUpdates) { Text("Check for Updates…"); Spacer() }
            }
            MenuRow(action: actions.quit) {
                Text("Quit")
                Spacer()
                Text("⌘Q").foregroundStyle(.secondary)
            }
            .keyboardShortcut("q")
        }
        .font(.system(size: 13))
        .padding(6)
        .frame(width: Self.width)
    }

    private var zoneLabel: String {
        switch state.zone {
        case .dim: "Dim"
        case .native: "Normal"
        case .boost: "Boost"
        }
    }
}

/// The hairline between groups in a system menu, inset to the text.
private struct MenuDivider: View {
    var body: some View {
        Rectangle().fill(.primary.opacity(0.1)).frame(height: 1).padding(.horizontal, 8).padding(.vertical, 5)
    }
}

private extension View {
    func menuRowPadding() -> some View {
        frame(maxWidth: .infinity, minHeight: 24, alignment: .leading).padding(.horizontal, 8)
    }
}

/// A title with a small switch at the trailing edge, as in the Wi-Fi and Bluetooth menus.
private struct SwitchRow: View {
    let title: String
    let isOn: Bool
    let action: (Bool) -> Void
    @SwiftUI.Environment(\.isEnabled) private var enabled

    init(_ title: String, isOn: Bool, action: @escaping (Bool) -> Void) {
        self.title = title
        self.isOn = isOn
        self.action = action
    }

    var body: some View {
        HStack {
            Text(title).foregroundStyle(enabled ? .primary : .tertiary)
            Spacer()
            Toggle(title, isOn: Binding(get: { isOn }, set: action))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
        .menuRowPadding()
        .frame(height: 28)
    }
}

/// A clickable row with the menu's rounded hover highlight.
private struct MenuRow<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) { label }
                .menuRowPadding()
                .contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(hovering ? 0.1 : 0)))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct WarningLabel: View {
    let text: String
    let opens: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
                .frame(width: 16)
            Text(text)
            Spacer(minLength: 0)
            if opens {
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
            }
        }
    }
}
