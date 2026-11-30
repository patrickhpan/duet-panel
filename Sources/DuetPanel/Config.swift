import Foundation

// First-launch defaults. Everything here except INPUT_SELECTORS and the panel size can be
// changed at runtime from the menu bar icon (stored in UserDefaults, see Settings.swift).

/// The page shown in the panel.
let DUET_URL = URL(string: "https://claude.ai/duet")!

/// What happens when the panel loses focus (you click another app).
let DEFAULT_CLICK_AWAY: ClickAwayBehavior = .dimThenHide

/// Opacity while dimmed after click-away.
let CLICK_AWAY_DIM_ALPHA: Double = 0.25

/// Seconds the dimmed panel stays up before fading out (Settings.never = stay dimmed).
/// Hovering pauses the countdown, clicking the panel brings it back.
let CLICK_AWAY_HIDE_DELAY: TimeInterval = 15

/// Hovering the dimmed panel brings it back to full opacity (moving away dims it again).
let DEFAULT_UNDIM_ON_HOVER = true

/// The 🎤 dictation key (F5 row on recent Apple keyboards) toggles the panel instead of
/// starting dictation. Off by default so it doesn't surprise anyone.
let DEFAULT_DICTATION_KEY_TOGGLES = false

/// Key code the 🎤 key sends (seen with a key logger on an Apple internal keyboard).
let DICTATION_KEY_CODE = 176

/// After you send a text message the panel dims and hands the keyboard back to your app;
/// when Claude replies (message or react) it returns to full opacity.
let DEFAULT_DIM_WHILE_REPLYING = true

/// Duration of the show/hide/dim fades, in seconds.
let FADE_DURATION: TimeInterval = 0.2

/// CSS selectors tried in order to find the message box, which gets focus when the panel opens.
/// The first visible match wins.
let INPUT_SELECTORS = [
    "[data-testid=\"chat-input\"]",
    ".ProseMirror[contenteditable=\"true\"]",
    "[contenteditable=\"true\"]",
    "textarea",
]

/// Default panel size on first launch. Size and position are remembered afterwards.
let DEFAULT_PANEL_SIZE = NSSize(width: 480, height: 720)

enum Config {
    /// Hosts that count as "inside" the app. Main-frame link clicks to anything
    /// else open in the default browser.
    static let internalHostSuffixes = ["claude.ai"]

    /// Sign-in providers that may load inside the app (redirects or popups)
    /// so OAuth flows keep working.
    static let authHosts: Set<String> = [
        "accounts.google.com",
        "appleid.apple.com",
    ]

    static func isInternal(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return isInternalHost(host)
    }

    /// claude.ai (and subdomains), plus the host of the configured page URL.
    static func isInternalHost(_ host: String) -> Bool {
        let host = host.lowercased()
        var suffixes = internalHostSuffixes
        if let configured = Settings.shared.url.host?.lowercased() { suffixes.append(configured) }
        return suffixes.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    static func isAuth(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return authHosts.contains(host)
    }

    /// Safari user agent built from the installed Safari's version, so it stays current.
    static let safariUserAgent: String = {
        let fallback = "26.1"
        var version = fallback
        let plist = URL(fileURLWithPath: "/Applications/Safari.app/Contents/Info.plist")
        if let dict = NSDictionary(contentsOf: plist),
           let v = dict["CFBundleShortVersionString"] as? String, !v.isEmpty {
            version = v
        }
        return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(version) Safari/605.1.15"
    }()

    static let frameAutosaveName = "DuetPanelFrame"

    /// Posting this distributed notification toggles the panel (handy for scripts/testing).
    static let toggleNotification = Notification.Name("DuetPanel.toggle")
    /// Shows the panel and focuses the message box.
    static let focusInputNotification = Notification.Name("DuetPanel.focusInput")
}
