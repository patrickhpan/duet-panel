import AppKit
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let togglePanel = Self("togglePanel", default: .init(.space, modifiers: [.control, .option]))
    // Extra, optional shortcuts that do the same thing. Unassigned by default.
    static let togglePanel2 = Self("togglePanel2")
    static let togglePanel3 = Self("togglePanel3")
    /// Fallback hotkey for the 🎤 key, managed by DictationKeyMonitor (not user-recordable).
    static let dictationKey = Self("dictationKey")
    static let allToggles: [Self] = [.togglePanel, .togglePanel2, .togglePanel3, .dictationKey]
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
        panelController.onUnreadChange = { [weak self] unread in self?.statusController.setBadge(unread) }

        DictationKeyMonitor.shared.onPress = { [weak self] in self?.panelController.toggle() }
        DictationKeyMonitor.shared.apply()
        for name in KeyboardShortcuts.Name.allToggles {
            KeyboardShortcuts.onKeyDown(for: name) { [weak self] in
                self?.panelController.toggle()
            }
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
