import AppKit
import ServiceManagement

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel: PanelController
    private let openSettingsWindow: () -> Void

    private let toggleItem = NSMenuItem(title: "Show DuetPanel", action: #selector(togglePanel), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
    private let hoverItem = NSMenuItem(title: "Undim on Hover", action: #selector(toggleUndimOnHover), keyEquivalent: "")
    private let replyItem = NSMenuItem(title: "Dim While Claude Replies", action: #selector(toggleDimWhileReplying), keyEquivalent: "")
    private let dictationItem = NSMenuItem(title: "🎤 Key Toggles DuetPanel", action: #selector(toggleDictationKey), keyEquivalent: "")
    private let zoomMenu = NSMenu()
    private var zoomItem: NSMenuItem!

    private let clickAwayMenu = NSMenu()
    private let hideAfterMenu = NSMenu()
    private let fadeMenu = NSMenu()
    private let opacitySlider = OpacitySliderView()
    private var hideAfterItem: NSMenuItem!

    private static let hideDelays: [TimeInterval] = [5, 10, 15, 30, 60, 120, Settings.never]
    private static let fades: [(String, TimeInterval)] = [("Off", 0), ("Fast", 0.1), ("Normal", 0.2), ("Slow", 0.4)]

    init(panel: PanelController, openSettingsWindow: @escaping () -> Void) {
        self.panel = panel
        self.openSettingsWindow = openSettingsWindow
        super.init()

        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "bubble.left.and.bubble.right", accessibilityDescription: "DuetPanel")
            image?.isTemplate = true
            button.image = image
        }

        for behavior in ClickAwayBehavior.allCases {
            clickAwayMenu.addItem(choice(behavior.title, #selector(setClickAway(_:)), behavior.rawValue))
        }
        opacitySlider.onChange = { [weak self] alpha in
            Settings.shared.dimAlpha = alpha
            self?.panel.dimAlphaChanged()
        }
        for delay in Self.hideDelays {
            let title = delay == Settings.never ? "Never" : (delay < 60 ? "\(Int(delay)) Seconds" : "\(Int(delay / 60)) Minute\(delay == 60 ? "" : "s")")
            hideAfterMenu.addItem(choice(title, #selector(setHideDelay(_:)), delay))
        }
        for (title, duration) in Self.fades {
            fadeMenu.addItem(choice(title, #selector(setFade(_:)), duration))
        }

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false  // so Opacity/Hide After can be greyed out by hand
        for item in [toggleItem, loginItem, hoverItem, dictationItem, replyItem] { item.target = self }
        menu.addItem(toggleItem)
        menu.addItem(item("Reload", #selector(reload)))
        for (title, action, key) in [
            ("Zoom In", #selector(PanelController.zoomIn(_:)), "+"),
            ("Zoom Out", #selector(PanelController.zoomOut(_:)), "-"),
            ("Actual Size", #selector(PanelController.resetZoom(_:)), "0"),
        ] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = panel
            zoomMenu.addItem(item)
        }
        zoomItem = submenu("Zoom", zoomMenu)
        menu.addItem(zoomItem)
        menu.addItem(.separator())
        menu.addItem(submenu("When Clicked Away", clickAwayMenu))
        hideAfterItem = submenu("Hide After", hideAfterMenu)
        menu.addItem(hideAfterItem)
        menu.addItem(hoverItem)
        menu.addItem(replyItem)
        let sliderItem = NSMenuItem()
        sliderItem.view = opacitySlider
        menu.addItem(sliderItem)
        menu.addItem(submenu("Fade", fadeMenu))
        menu.addItem(.separator())
        menu.addItem(dictationItem)
        menu.addItem(item("Settings…", #selector(showSettings), key: ","))
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(item("Quit DuetPanel", #selector(quit), key: "q"))
        statusItem.menu = menu
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func choice(_ title: String, _ action: Selector, _ value: Any) -> NSMenuItem {
        let item = item(title, action)
        item.representedObject = value
        return item
    }

    private func submenu(_ title: String, _ submenu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        return item
    }

    // MARK: NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        let settings = Settings.shared
        toggleItem.title = panel.isVisible ? "Hide DuetPanel" : "Show DuetPanel"
        zoomItem.title = "Zoom (\(panel.zoomPercent)%)"
        dictationItem.state = settings.dictationKeyToggles ? .on : .off
        dictationItem.title = DictationKeyMonitor.shared.needsAccessibility
            ? "🎤 Key Toggles DuetPanel (Grant Accessibility…)"
            : "🎤 Key Toggles DuetPanel"
        switch SMAppService.mainApp.status {
        case .enabled: loginItem.state = .on
        case .requiresApproval: loginItem.state = .mixed
        default: loginItem.state = .off
        }

        check(clickAwayMenu) { ($0 as? String) == settings.clickAway.rawValue }
        opacitySlider.value = settings.dimAlpha
        check(hideAfterMenu) { ($0 as? Double) == settings.hideDelay }
        check(fadeMenu) { abs(($0 as? Double ?? -9) - settings.fadeDuration) < 0.001 }

        // Opacity and delay only matter for "Dim, Then Hide".
        let dimming = settings.clickAway == .dimThenHide
        opacitySlider.isEnabled = dimming
        hideAfterItem.isEnabled = dimming
        hoverItem.isEnabled = dimming
        hoverItem.state = settings.undimOnHover ? .on : .off
        replyItem.state = settings.dimWhileReplying ? .on : .off
    }

    private func check(_ menu: NSMenu, _ isSelected: (Any?) -> Bool) {
        for item in menu.items { item.state = isSelected(item.representedObject) ? .on : .off }
    }

    // MARK: Actions

    @objc private func togglePanel() {
        if panel.isVisible { panel.hide() } else { panel.showAndFocusInput() }
    }

    @objc private func reload() { panel.reload() }
    @objc private func showSettings() { openSettingsWindow() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func setClickAway(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let value = ClickAwayBehavior(rawValue: raw) {
            Settings.shared.clickAway = value
        }
    }

    @objc private func setHideDelay(_ sender: NSMenuItem) {
        if let value = sender.representedObject as? Double { Settings.shared.hideDelay = value }
    }

    @objc private func toggleDictationKey() {
        let monitor = DictationKeyMonitor.shared
        if monitor.needsAccessibility {
            // On but not swallowing the key yet: take the user to the permission instead.
            monitor.apply(promptForAccess: true)
            monitor.openAccessibilitySettings()
            return
        }
        Settings.shared.dictationKeyToggles.toggle()
        monitor.apply(promptForAccess: Settings.shared.dictationKeyToggles)
    }

    @objc private func toggleDimWhileReplying() {
        Settings.shared.dimWhileReplying.toggle()
    }

    @objc private func toggleUndimOnHover() {
        Settings.shared.undimOnHover.toggle()
    }

    @objc private func setFade(_ sender: NSMenuItem) {
        if let value = sender.representedObject as? Double { Settings.shared.fadeDuration = value }
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
                if service.status == .requiresApproval {
                    SMAppService.openSystemSettingsLoginItems()
                }
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Launch at Login"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}
