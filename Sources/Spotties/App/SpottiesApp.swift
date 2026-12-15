import AppKit
import SwiftUI

@main
struct SpottiesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // Render runs build no model at all, so they never touch the display or show in the menu bar.
        MenuBarExtra(isInserted: .constant(delegate.model != nil)) {
            if let model = delegate.model { MenuView(model: model, updater: delegate.updater) }
        } label: {
            if let model = delegate.model { MenuBarIcon(model: model) }
        }
        .menuBarExtraStyle(.window)
    }
}

/// The sun in the menu bar: small in the dim range, rayed in the normal range, filled while boosted.
struct MenuBarIcon: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Image(systemName: model.menuBarSymbol)
            .accessibilityLabel(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    // Built here, not when the menu first opens, so keys work from launch.
    let model: AppModel? = RenderMode.isActive ? nil : AppModel()
    let updater: SparkleUpdater? = RenderMode.isActive ? nil : SparkleUpdater.makeIfConfigured()

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let dir = RenderMode.outputDirectory {
            Task { @MainActor in exit(await RenderMode.run(to: dir) ? 0 : 1) }
            return
        }
        model?.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.stop()
    }
}
