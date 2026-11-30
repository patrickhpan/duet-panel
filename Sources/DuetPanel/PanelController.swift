import AppKit
import WebKit

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    let panel: DuetPanel
    let web: WebController

    private static let dragStripHeight: CGFloat = 14

    /// Dimmed after click-away, waiting to fade out.
    private var isDimmed = false
    private var hideTimer: Timer?
    private var mouseInside = false
    /// Bumped by every show/hide so a finished fade-out can tell it was superseded.
    private var fadeGeneration = 0
    /// A text message was sent and Claude hasn't answered yet: stay dimmed, don't auto-hide.
    private var awaitingReply = false

    var isVisible: Bool { panel.isVisible }

    override init() {
        panel = DuetPanel(contentRect: NSRect(origin: .zero, size: DEFAULT_PANEL_SIZE))
        web = WebController()
        super.init()

        let content = NSView(frame: NSRect(origin: .zero, size: DEFAULT_PANEL_SIZE))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        let strip = DragStripView()
        let webView = web.webView
        strip.translatesAutoresizingMaskIntoConstraints = false
        webView.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(webView)
        content.addSubview(strip)
        NSLayoutConstraint.activate([
            strip.topAnchor.constraint(equalTo: content.topAnchor),
            strip.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            strip.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            strip.heightAnchor.constraint(equalToConstant: Self.dragStripHeight),
            webView.topAnchor.constraint(equalTo: strip.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        // Hovering the dimmed panel pauses its fade-out countdown.
        content.addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self, userInfo: nil
        ))
        panel.contentView = content
        panel.delegate = self
        panel.onEscape = { [weak self] in self?.hide() }
        panel.onClose = { [weak self] in self?.hide() }
        panel.onScroll = { [weak self] in self?.restartHideTimer() }
        web.replyHandler.onSent = { [weak self] in self?.textMessageSent() }
        web.replyHandler.onReply = { [weak self] in self?.claudeReplied() }

        if !panel.setFrameUsingName(Config.frameAutosaveName) {
            panel.setFrame(defaultFrame(), display: false)
        }
        panel.setFrameAutosaveName(Config.frameAutosaveName)
    }

    /// Centered horizontally, near the top of the screen that has the mouse.
    private func defaultFrame() -> NSRect {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: min(DEFAULT_PANEL_SIZE.width, visible.width),
                          height: min(DEFAULT_PANEL_SIZE.height, visible.height - 40))
        let x = visible.midX - size.width / 2
        let y = visible.maxY - size.height - min(80, visible.height * 0.08)
        return NSRect(origin: NSPoint(x: x.rounded(), y: max(visible.minY, y).rounded()), size: size)
    }

    // MARK: Show / hide

    /// Hides if the panel is up and focused; otherwise (hidden, or dimmed after
    /// click-away) brings it back with the message box focused.
    func toggle() {
        debugLog("toggle: visible=\(panel.isVisible) key=\(panel.isKeyWindow) dimmed=\(isDimmed)")
        if panel.isVisible && panel.isKeyWindow && !isDimmed { hide() } else { showAndFocusInput() }
    }

    /// Never calls NSApp.activate: the non-activating panel takes keyboard focus
    /// while the app you were in stays frontmost.
    func show() {
        setUnread(false)
        cancelDim()
        fadeGeneration += 1
        if !panel.isVisible { panel.alphaValue = 0 }
        moveToMouseScreen()
        panel.orderFrontRegardless()
        panel.makeKey()
        let responder = panel.firstResponder as? NSView
        if responder == nil || !responder!.isDescendant(of: web.webView) {
            panel.makeFirstResponder(web.webView)
        }
        fade(to: 1)
        debugLog("show: key=\(panel.isKeyWindow) frame=\(panel.frame)")
    }

    /// Shows the panel (if needed) and puts the caret in the page's message box.
    func showAndFocusInput() {
        show()
        web.focusInput()
    }

    /// Fades out, then orders out. Focus stays with (or returns to) the frontmost app.
    func hide() {
        cancelDim()
        awaitingReply = false
        guard panel.isVisible else { return }
        fadeGeneration += 1
        let generation = fadeGeneration
        fade(to: 0) { [weak self] in
            guard let self, generation == self.fadeGeneration else { return }
            self.panel.orderOut(nil)
            self.panel.alphaValue = 1
        }
    }

    func reload() { web.webView.reload() }

    // MARK: Zoom (targets of the hidden main menu and the status menu)

    private lazy var zoomHUD: ZoomHUD = {
        let hud = ZoomHUD()
        if let content = panel.contentView {
            hud.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(hud)
            NSLayoutConstraint.activate([
                hud.centerXAnchor.constraint(equalTo: content.centerXAnchor),
                hud.topAnchor.constraint(equalTo: content.topAnchor, constant: 40),
            ])
        }
        return hud
    }()

    @objc func zoomIn(_ sender: Any?) { zoomHUD.flash(web.zoomIn()) }
    @objc func zoomOut(_ sender: Any?) { zoomHUD.flash(web.zoomOut()) }
    @objc func resetZoom(_ sender: Any?) { zoomHUD.flash(web.setZoom(1)) }

    var zoomPercent: Int { Int((web.zoom * 100).rounded()) }

    func load(_ url: URL) { web.load(url) }

    private func fade(to alpha: CGFloat, completion: (@MainActor () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Settings.shared.fadeDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().alphaValue = alpha
        }, completionHandler: {
            MainActor.assumeIsolated { completion?() }
        })
    }

    // MARK: Dim while Claude replies

    /// You sent a text message: dim and give the keyboard back to the app you were in.
    private func textMessageSent() {
        guard Settings.shared.dimWhileReplying, panel.isVisible, panel.isKeyWindow else { return }
        awaitingReply = true
        // Ordering out a key non-activating panel returns key status to the frontmost app's
        // window; ordering straight back in (without makeKey) keeps the panel on screen.
        panel.orderOut(nil)
        panel.orderFrontRegardless()
        hideTimer?.invalidate()
        hideTimer = nil
        isDimmed = true
        mouseInside = NSMouseInRect(NSEvent.mouseLocation, panel.frame, false)
        fade(to: mouseInside && Settings.shared.undimOnHover ? 1 : Settings.shared.dimAlpha)
        debugLog("text sent: dimmed, waiting for reply")
    }

    /// Claude answered (message or react): back to full opacity, without taking the keyboard.
    /// It stays at full opacity until you hover and leave (dims + countdown) or use it.
    private func claudeReplied() {
        let wasAwaiting = awaitingReply
        awaitingReply = false
        // Hidden while Claude worked: flag the menu bar icon instead.
        if !panel.isVisible {
            setUnread(true)
            debugLog("reply while hidden: badge")
            return
        }
        guard wasAwaiting, !panel.isKeyWindow else { return }
        hideTimer?.invalidate()
        hideTimer = nil
        fade(to: 1)
        debugLog("reply: undimmed")
    }

    // MARK: Unread badge

    /// Called when the "Claude replied while the panel was hidden" state changes.
    var onUnreadChange: ((Bool) -> Void)?
    private(set) var hasUnread = false

    private func setUnread(_ unread: Bool) {
        guard unread != hasUnread else { return }
        hasUnread = unread
        onUnreadChange?(unread)
    }

    // MARK: Follow the mouse to its display

    /// If the mouse is on a different display than the panel, move the panel there,
    /// keeping the same edge anchor and margin (see Placement).
    private func moveToMouseScreen() {
        let mouse = NSEvent.mouseLocation
        guard let target = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) else { return }
        let frame = panel.frame
        let current = Self.screen(for: frame)
        if current == target { return }

        let to = target.visibleFrame
        let new: NSRect
        if let from = current?.visibleFrame {
            new = Placement.move(frame, from: from, to: to)
        } else {
            // Panel is off every display (one was unplugged): top-center default.
            let size = NSSize(width: min(frame.width, to.width), height: min(frame.height, to.height))
            new = NSRect(x: (to.midX - size.width / 2).rounded(),
                         y: (to.maxY - size.height - min(80, to.height * 0.08)).rounded(),
                         width: size.width, height: size.height)
        }
        debugLog("moving to mouse screen: \(frame) -> \(new)")
        panel.setFrame(new, display: false)
    }

    /// Screen holding most of `frame`, or nil if it's off every screen.
    private static func screen(for frame: NSRect) -> NSScreen? {
        var best: (NSScreen, CGFloat)?
        for screen in NSScreen.screens {
            let overlap = frame.intersection(screen.frame)
            let area = overlap.isNull ? 0 : overlap.width * overlap.height
            if area > 0, area > (best?.1 ?? 0) { best = (screen, area) }
        }
        return best?.0
    }

    // MARK: Click-away dimming

    private func handleClickAway() {
        let settings = Settings.shared
        switch settings.clickAway {
        case .stayVisible:
            return
        case .hide:
            hide()
        case .dimThenHide:
            if settings.hideDelay == 0 { hide(); return }
            isDimmed = true
            mouseInside = NSMouseInRect(NSEvent.mouseLocation, panel.frame, false)
            fade(to: mouseInside && settings.undimOnHover ? 1 : settings.dimAlpha)
            restartHideTimer()
            debugLog("dimmed to \(settings.dimAlpha); hide delay \(settings.hideDelay)s")
        }
    }

    private func cancelDim() {
        isDimmed = false
        hideTimer?.invalidate()
        hideTimer = nil
    }

    /// (Re)starts the countdown, unless the mouse is over the panel.
    private func restartHideTimer() {
        hideTimer?.invalidate()
        hideTimer = nil
        let delay = Settings.shared.hideDelay
        guard isDimmed, !mouseInside, !awaitingReply, delay > 0 else { return }  // never: stay dimmed
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isDimmed else { return }
                debugLog("dim timeout: hiding")
                self.hide()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        hideTimer = timer
    }

    // Explicit selectors: this isn't an NSResponder, so plain @objc would export
    // `mouseEnteredWith:` and NSTrackingArea's `mouseEntered:` would never arrive.
    @objc(mouseEntered:) func mouseEntered(with event: NSEvent) {
        mouseInside = true
        debugLog("mouseEntered: dimmed=\(isDimmed)")
        guard isDimmed else { return }
        hideTimer?.invalidate()
        hideTimer = nil
        // Full opacity while hovered, but stays non-key: your other app keeps the keyboard.
        if Settings.shared.undimOnHover { fade(to: 1) }
    }

    /// Live preview while dragging the opacity slider.
    func dimAlphaChanged() {
        guard isDimmed, !(mouseInside && Settings.shared.undimOnHover) else { return }
        panel.alphaValue = Settings.shared.dimAlpha
    }

    @objc(mouseExited:) func mouseExited(with event: NSEvent) {
        mouseInside = false
        debugLog("mouseExited: dimmed=\(isDimmed)")
        guard isDimmed else { return }
        fade(to: Settings.shared.dimAlpha)
        restartHideTimer()
    }

    // MARK: NSWindowDelegate

    func windowDidBecomeKey(_ notification: Notification) {
        debugLog("didBecomeKey")
        // Clicking the dimmed panel brings it back to full opacity.
        if isDimmed {
            cancelDim()
            fade(to: 1)
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        debugLog("didResignKey: newKey=\(String(describing: NSApp.keyWindow)) front=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "?")")
        guard Settings.shared.clickAway != .stayVisible else { return }
        // Defer so NSApp.keyWindow reflects the new key window.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel.isVisible, !self.panel.isKeyWindow else { return }
            // We dimmed it ourselves after a send; don't hide it.
            if self.awaitingReply { return }
            // Our own sheet (file picker), popup (sign-in) or settings window took key: stay.
            if self.panel.attachedSheet != nil { return }
            if let key = NSApp.keyWindow, key !== self.panel { return }
            self.handleClickAway()
        }
    }
}

/// Set DUET_DEBUG=1 to log panel focus changes to stderr.
func debugLog(_ message: @autoclosure () -> String) {
    guard ProcessInfo.processInfo.environment["DUET_DEBUG"] != nil else { return }
    FileHandle.standardError.write(("[DuetPanel \(Date().timeIntervalSince1970)] " + message() + "\n").data(using: .utf8)!)
}
