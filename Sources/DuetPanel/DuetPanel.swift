import AppKit

/// Spotlight-style floating panel. Becomes key without activating the app,
/// so the app you were working in stays frontmost.
final class DuetPanel: NSPanel {
    var onEscape: (() -> Void)?
    var onClose: (() -> Void)?
    /// Scrolling the (possibly dimmed, non-key) panel counts as activity.
    var onScroll: (() -> Void)?

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .titled, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(button)?.isHidden = true
        }
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        animationBehavior = .utilityWindow
        minSize = NSSize(width: 320, height: 360)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        // Escape (no modifiers) hides the panel, even if the web view would swallow it.
        if event.type == .keyDown, event.keyCode == 53,
           event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
            onEscape?()
            return
        }
        if event.type == .scrollWheel { onScroll?() }
        super.sendEvent(event)
    }

    /// The app is never active, so make sure ⌘-shortcuts reach the hidden main menu.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        return NSApp.mainMenu?.performKeyEquivalent(with: event) ?? false
    }

    /// ⌘W (File ▸ Close) hides instead of closing.
    override func performClose(_ sender: Any?) { onClose?() }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
}

/// Thin strip at the top of the panel you can drag to move it
/// (the web view would otherwise eat every mouse-down).
final class DragStripView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
}
