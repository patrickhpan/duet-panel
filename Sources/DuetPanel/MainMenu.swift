import AppKit

/// Accessory apps show no menu bar, but key equivalents still route through
/// NSApp.mainMenu. Without this, ⌘C/⌘V/etc. do nothing in the web view.
enum MainMenu {
    @MainActor
    static func make(zoomTarget: AnyObject) -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        appItem.submenu = NSMenu(title: "DuetPanel")
        main.addItem(appItem)

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        let plain = edit.addItem(withTitle: "Paste and Match Style",
                                 action: #selector(NSTextView.pasteAsPlainText(_:)), keyEquivalent: "v")
        plain.keyEquivalentModifierMask = [.command, .option, .shift]
        edit.addItem(withTitle: "Delete", action: #selector(NSText.delete(_:)), keyEquivalent: "")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)

        let view = NSMenu(title: "View")
        // WKWebView implements reload(_:), reached through the responder chain.
        view.addItem(withTitle: "Reload", action: #selector(WKWebViewReload.reload(_:)), keyEquivalent: "r")
        view.addItem(.separator())
        // ⌘= and ⌘+ both zoom in (the menu is never shown, so the duplicate is invisible).
        for (title, action, key) in [
            ("Zoom In", #selector(PanelController.zoomIn(_:)), "="),
            ("Zoom In", #selector(PanelController.zoomIn(_:)), "+"),
            ("Zoom Out", #selector(PanelController.zoomOut(_:)), "-"),
            ("Actual Size", #selector(PanelController.resetZoom(_:)), "0"),
        ] {
            view.addItem(withTitle: title, action: action, keyEquivalent: key).target = zoomTarget
        }
        let viewItem = NSMenuItem()
        viewItem.submenu = view
        main.addItem(viewItem)

        let window = NSMenu(title: "Window")
        // DuetPanel overrides performClose(_:) to hide.
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let windowItem = NSMenuItem()
        windowItem.submenu = window
        main.addItem(windowItem)

        return main
    }
}

/// Only used to name the selector.
@objc private protocol WKWebViewReload {
    func reload(_ sender: Any?)
}
