import AppKit
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let togglePanel = Self("togglePanel", default: .init(.space, modifiers: [.control, .option]))
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panelController: PanelController!
    private var statusController: StatusItemController!
    private var settingsWindow: SettingsWindowController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        panelController = PanelController()
        settingsWindow = SettingsWindowController { [weak self] url in
            self?.panelController.load(url)
        }

        NSApp.mainMenu = MainMenu.make(zoomTarget: panelController)

        statusController = StatusItemController(
            panel: panelController,
            openSettingsWindow: { [weak self] in self?.settingsWindow.show() }
        )

        KeyboardShortcuts.onKeyDown(for: .togglePanel) { [weak self] in
            self?.panelController.toggle()
        }

        DistributedNotificationCenter.default().addObserver(
            forName: Config.toggleNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.panelController.toggle() }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: Config.focusInputNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.panelController.showAndFocusInput() }
        }

        if CommandLine.arguments.contains("--show") {
            panelController.show()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
