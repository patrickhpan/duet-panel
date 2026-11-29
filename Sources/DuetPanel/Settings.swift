import Foundation

enum ClickAwayBehavior: String, CaseIterable {
    case dimThenHide
    case hide
    case stayVisible

    var title: String {
        switch self {
        case .dimThenHide: "Dim, Then Hide"
        case .hide: "Hide Immediately"
        case .stayVisible: "Stay Visible"
        }
    }
}

/// Runtime settings, persisted in UserDefaults. Defaults come from Config.swift.
final class Settings {
    static let shared = Settings()

    /// Stored hide delay meaning "stay dimmed until I come back".
    static let never: TimeInterval = -1

    private let defaults = UserDefaults.standard

    private enum Key {
        static let url = "url"
        static let clickAway = "clickAway"
        static let dimAlpha = "dimAlpha"
        static let hideDelay = "hideDelay"
        static let fadeDuration = "fadeDuration"
        static let undimOnHover = "undimOnHover"
        static let pageZoom = "pageZoom"
        static let dictationKeyToggles = "dictationKeyToggles"
        static let dimWhileReplying = "dimWhileReplying"
    }

    private init() {
        defaults.register(defaults: [
            Key.url: DUET_URL.absoluteString,
            Key.clickAway: DEFAULT_CLICK_AWAY.rawValue,
            Key.dimAlpha: CLICK_AWAY_DIM_ALPHA,
            Key.hideDelay: CLICK_AWAY_HIDE_DELAY,
            Key.fadeDuration: FADE_DURATION,
            Key.undimOnHover: DEFAULT_UNDIM_ON_HOVER,
            Key.pageZoom: 1.0,
            Key.dictationKeyToggles: DEFAULT_DICTATION_KEY_TOGGLES,
            Key.dimWhileReplying: DEFAULT_DIM_WHILE_REPLYING,
        ])
    }

    var url: URL {
        get { defaults.string(forKey: Key.url).flatMap(URL.init(string:)) ?? DUET_URL }
        set { defaults.set(newValue.absoluteString, forKey: Key.url) }
    }

    var clickAway: ClickAwayBehavior {
        get { defaults.string(forKey: Key.clickAway).flatMap(ClickAwayBehavior.init(rawValue:)) ?? DEFAULT_CLICK_AWAY }
        set { defaults.set(newValue.rawValue, forKey: Key.clickAway) }
    }

    var dimAlpha: Double {
        get { min(1, max(0.05, defaults.double(forKey: Key.dimAlpha))) }
        set { defaults.set(newValue, forKey: Key.dimAlpha) }
    }

    /// Seconds, or `Settings.never`.
    var hideDelay: TimeInterval {
        get { defaults.double(forKey: Key.hideDelay) }
        set { defaults.set(newValue, forKey: Key.hideDelay) }
    }

    var fadeDuration: TimeInterval {
        get { max(0, defaults.double(forKey: Key.fadeDuration)) }
        set { defaults.set(newValue, forKey: Key.fadeDuration) }
    }

    var undimOnHover: Bool {
        get { defaults.bool(forKey: Key.undimOnHover) }
        set { defaults.set(newValue, forKey: Key.undimOnHover) }
    }

    /// WKWebView.pageZoom, 1.0 = 100%.
    var pageZoom: Double {
        get { min(3, max(0.5, defaults.double(forKey: Key.pageZoom))) }
        set { defaults.set(newValue, forKey: Key.pageZoom) }
    }

    var dictationKeyToggles: Bool {
        get { defaults.bool(forKey: Key.dictationKeyToggles) }
        set { defaults.set(newValue, forKey: Key.dictationKeyToggles) }
    }

    var dimWhileReplying: Bool {
        get { defaults.bool(forKey: Key.dimWhileReplying) }
        set { defaults.set(newValue, forKey: Key.dimWhileReplying) }
    }

    func resetToDefaults() {
        for key in [Key.url, Key.clickAway, Key.dimAlpha, Key.hideDelay, Key.fadeDuration, Key.undimOnHover, Key.pageZoom, Key.dictationKeyToggles, Key.dimWhileReplying] {
            defaults.removeObject(forKey: key)
        }
    }
}
