import AppKit

/// Keeps the panel on its page (e.g. claude.ai/duet). Any other claude.ai page opens in the
/// default browser. (The Claude desktop app ignored claude://claude.ai/artifact/… links when
/// tried on 2026-11-29, so they aren't sent there.)
enum PageScope {
    /// claude.ai paths that may always load in the panel, so signing in keeps working.
    static let alwaysAllowedPathPrefixes = [
        "/login", "/logout", "/magic-link", "/verify", "/auth", "/oauth", "/sso",
        "/onboarding", "/api/", "/cdn-cgi/",
    ]

    /// Whether `url` may load in the panel given the configured page `base`.
    /// Only claude.ai pages are restricted (other sites are handled as external links).
    static func isAllowed(_ url: URL, base: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              Config.isInternal(url) else { return true }
        let prefix = trimmedPath(base)
        if prefix.isEmpty { return true }  // page is the site root: everything's in scope
        let path = url.path.isEmpty ? "/" : url.path
        if path == prefix || path.hasPrefix(prefix + "/") { return true }
        return alwaysAllowedPathPrefixes.contains { path.hasPrefix($0) }
    }

    private static func trimmedPath(_ url: URL) -> String {
        var path = url.path
        while path.hasSuffix("/") { path.removeLast() }
        return path
    }

    /// Opens a page that doesn't belong in the panel in the default browser.
    static func openOutside(_ url: URL) {
        debugLog("page scope: \(url.path) -> browser")
        NSWorkspace.shared.open(url)
    }
}
