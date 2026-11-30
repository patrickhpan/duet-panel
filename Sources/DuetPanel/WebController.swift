import AppKit
import WebKit

@MainActor
final class WebController: NSObject, WKNavigationDelegate, WKUIDelegate {
    let webView: WKWebView
    private var popups: [PopupController] = []
    private var urlObservation: NSKeyValueObservation?
    private var lastBounce: (url: URL, at: Date)?
    /// Blank-page watchdog: reloads when a finished load never shows any text.
    private var blankReloads = 0
    private var blankCheck: DispatchWorkItem?
    static let blankCheckDelay: TimeInterval = 15
    static let maxBlankReloads = 3
    /// Reports text sends and Claude's replies from the page (see ReplyWatcher).
    let replyHandler = ReplyWatcher.Handler()
    private let diagnosticsHandler = PageDiagnostics.Handler()

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.mediaTypesRequiringUserActionForPlayback = []
        ReplyWatcher.install(in: config, handler: replyHandler)
        PageDiagnostics.install(in: config, handler: diagnosticsHandler)
        webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = Config.safariUserAgent
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.pageZoom = Settings.shared.pageZoom
        webView.isInspectable = true
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        load(Settings.shared.url)
        // In-page navigation (history.pushState) never reaches decidePolicyFor; watch the URL.
        urlObservation = webView.observe(\.url, options: [.new]) { [weak self] webView, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.urlChanged() } }
        }
    }

    /// The page navigated itself somewhere outside the panel's page: hand that page to the
    /// Claude app / browser and go back.
    private func urlChanged() {
        guard let url = webView.url, !PageScope.isAllowed(url, base: Settings.shared.url) else { return }
        // If the site keeps redirecting us out (e.g. the page moved), don't loop.
        if let last = lastBounce, last.url == url, Date().timeIntervalSince(last.at) < 5 {
            debugLog("page scope: repeated bounce to \(url.path); leaving it")
            return
        }
        lastBounce = (url, Date())
        PageScope.openOutside(url)
        if let back = webView.backForwardList.backItem?.url, PageScope.isAllowed(back, base: Settings.shared.url) {
            webView.goBack()
        } else {
            load(Settings.shared.url)
        }
    }

    func load(_ url: URL) {
        webView.load(URLRequest(url: url))
    }

    // MARK: Zoom (text and layout, like Safari's ⌘+/⌘-)

    static let zoomSteps: [Double] = [0.5, 0.67, 0.75, 0.8, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]

    var zoom: Double { webView.pageZoom }

    /// Sets and saves the zoom; returns the new value.
    @discardableResult
    func setZoom(_ value: Double) -> Double {
        let clamped = min(Self.zoomSteps.last!, max(Self.zoomSteps.first!, value))
        webView.pageZoom = clamped
        // Pinch magnification is separate from page zoom; reset it so ⌘0 really means 100%.
        if value == 1 { webView.magnification = 1 }
        Settings.shared.pageZoom = clamped
        return clamped
    }

    @discardableResult
    func zoomIn() -> Double {
        setZoom(Self.zoomSteps.first { $0 > zoom + 0.001 } ?? Self.zoomSteps.last!)
    }

    @discardableResult
    func zoomOut() -> Double {
        setZoom(Self.zoomSteps.last { $0 < zoom - 0.001 } ?? Self.zoomSteps.first!)
    }

    // MARK: Focus the message box

    /// Focuses the message box (first visible match of INPUT_SELECTORS).
    /// If it already had focus when the panel was hidden, the caret stays where it was;
    /// otherwise it goes to the end of the draft.
    func focusInput() {
        let selectors = (try? String(data: JSONEncoder().encode(INPUT_SELECTORS), encoding: .utf8)) ?? "[]"
        let js = """
        (() => {
          const selectors = \(selectors);
          const visible = el => { const r = el.getBoundingClientRect(); return r.width > 0 && r.height > 0; };
          const active = document.activeElement;
          if (active && active !== document.body && visible(active) && selectors.some(s => active.matches(s))) {
            active.focus();  // keeps the existing selection
            return "kept";
          }
          for (const sel of selectors) {
            const el = [...document.querySelectorAll(sel)].find(visible);
            if (!el) continue;
            el.focus();
            if (el.isContentEditable) {
              const range = document.createRange();
              range.selectNodeContents(el);
              range.collapse(false);
              const s = window.getSelection();
              s.removeAllRanges();
              s.addRange(range);
            } else if (typeof el.setSelectionRange === "function") {
              el.setSelectionRange(el.value.length, el.value.length);
            }
            return sel;
          }
          return null;
        })()
        """
        webView.evaluateJavaScript(js) { result, error in
            debugLog("focusInput: matched=\(String(describing: result)) error=\(String(describing: error))")
        }
    }

    // MARK: Navigation

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        decisionHandler(Self.policy(for: navigationAction))
    }

    /// Shared by the main view and popups.
    static func policy(for action: WKNavigationAction) -> WKNavigationActionPolicy {
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else { return .allow }

        // mailto:, tel:, zoommtg:, etc. go to the system.
        if !["http", "https", "about", "blob", "data", "file", "javascript"].contains(scheme) {
            NSWorkspace.shared.open(url)
            return .cancel
        }
        let isMainFrame = action.targetFrame?.isMainFrame ?? true
        // claude.ai pages other than the panel's page open in the Claude app / browser.
        if isMainFrame, !PageScope.isAllowed(url, base: Settings.shared.url) {
            PageScope.openOutside(url)
            return .cancel
        }
        // Main-frame link clicks that leave claude.ai open in the default browser.
        if isMainFrame, action.navigationType == .linkActivated,
           scheme == "http" || scheme == "https",
           !Config.isInternal(url), !Config.isAuth(url) {
            NSWorkspace.shared.open(url)
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        debugLog("load finished: \(webView.url?.path ?? "?")")
        scheduleBlankCheck()
        PageDiagnostics.logState(of: webView, label: "finish")
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { PageDiagnostics.logState(of: webView, label: "finish+5s") }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        debugLog("load failed: \(error.localizedDescription)")
        scheduleBlankCheck()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        debugLog("load failed (provisional): \(error.localizedDescription)")
        scheduleBlankCheck()
    }

    // MARK: Blank-page watchdog

    /// After a load ends, check the page actually shows something; if it's still empty
    /// (seen 2026-11-30: page loaded, app never rendered), reload. A few tries per launch;
    /// the count resets once a page renders.
    private func scheduleBlankCheck() {
        blankCheck?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.checkForBlankPage() }
        blankCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.blankCheckDelay, execute: work)
    }

    private func checkForBlankPage() {
        // Hidden pages are throttled by WebKit and may not have rendered yet; only judge
        // what's on screen. Check again later while hidden.
        guard webView.window?.isVisible == true else {
            scheduleBlankCheck()
            return
        }
        // Rendered = Duet's thread/composer exists, or a real amount of text (login page,
        // other pages, or Duet after a redesign). A loading screen with a few words isn't.
        let js = """
        (() => {
          if (document.querySelector('[data-testid="messages-thread"], [data-testid="messages-composer"]')) return true;
          return (document.body ? document.body.innerText.trim().length : 0) > 200;
        })()
        """
        webView.evaluateJavaScript(js) { [weak self] result, _ in
            guard let self else { return }
            if (result as? Bool) == true {
                self.blankReloads = 0
                return
            }
            guard self.blankReloads < Self.maxBlankReloads else {
                debugLog("blank page: giving up after \(Self.maxBlankReloads) reloads")
                return
            }
            self.blankReloads += 1
            debugLog("blank page: not rendered \(Self.blankCheckDelay)s after load; reload \(self.blankReloads)/\(Self.maxBlankReloads)")
            // A fresh load of the panel's page, not reload(), in case the current URL is the problem.
            self.load(Settings.shared.url)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        debugLog("web content process terminated; reloading")
        webView.reload()
    }

    // MARK: New windows (target=_blank, window.open)

    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        let url = navigationAction.request.url
        if let url, url.scheme == "http" || url.scheme == "https" {
            if !Config.isInternal(url) && !Config.isAuth(url) {
                NSWorkspace.shared.open(url)
                return nil
            }
            if !PageScope.isAllowed(url, base: Settings.shared.url) {
                PageScope.openOutside(url)
                return nil
            }
            if Config.isInternal(url) && navigationAction.navigationType == .linkActivated {
                webView.load(navigationAction.request)
                return nil
            }
        }
        // window.open to claude.ai / a sign-in provider (or about:blank): real popup,
        // so window.opener-based OAuth flows work.
        let popup = PopupController(configuration: configuration, parent: webView.window) { [weak self] closed in
            self?.popups.removeAll { $0 === closed }
        }
        popups.append(popup)
        return popup.webView
    }

    // MARK: File uploads

    func webView(_ webView: WKWebView,
                 runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor ([URL]?) -> Void) {
        let open = NSOpenPanel()
        open.allowsMultipleSelection = parameters.allowsMultipleSelection
        open.canChooseDirectories = parameters.allowsDirectories
        open.canChooseFiles = true
        if let window = webView.window {
            open.beginSheetModal(for: window) { response in
                completionHandler(response == .OK ? open.urls : nil)
                window.makeKey()
            }
        } else {
            completionHandler(open.runModal() == .OK ? open.urls : nil)
        }
    }

    // MARK: Microphone

    func webView(_ webView: WKWebView,
                 requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        if type == .microphone && Config.isInternalHost(origin.host) {
            decisionHandler(.grant)
        } else {
            decisionHandler(.prompt)
        }
    }

    // MARK: JS dialogs

    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        guard let window = webView.window else { alert.runModal(); completionHandler(); return }
        alert.beginSheetModal(for: window) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        guard let window = webView.window else {
            completionHandler(alert.runModal() == .alertFirstButtonReturn); return
        }
        alert.beginSheetModal(for: window) { completionHandler($0 == .alertFirstButtonReturn) }
    }
}

/// Small floating window for window.open popups (e.g. "Sign in with Google").
@MainActor
final class PopupController: NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    let webView: WKWebView
    private let window: NSPanel
    private let onClose: (PopupController) -> Void

    init(configuration: WKWebViewConfiguration, parent: NSWindow?, onClose: @escaping (PopupController) -> Void) {
        self.onClose = onClose
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 500, height: 640), configuration: configuration)
        webView.customUserAgent = Config.safariUserAgent
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 500, height: 640),
                         styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        super.init()
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.contentView = webView
        window.delegate = self
        webView.navigationDelegate = self
        webView.uiDelegate = self
        if let parent {
            let f = parent.frame
            window.setFrameOrigin(NSPoint(x: f.midX - 250, y: f.maxY - 640 - 40))
        } else {
            window.center()
        }
        window.orderFrontRegardless()
        window.makeKey()
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        // A popup that wanders off to an unrelated site goes to the browser instead.
        if let url = navigationAction.request.url, url.scheme == "http" || url.scheme == "https",
           navigationAction.targetFrame?.isMainFrame ?? true,
           !Config.isInternal(url), !Config.isAuth(url) {
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
            if webView.url == nil || webView.url?.absoluteString == "about:blank" { window.close() }
            return
        }
        decisionHandler(WebController.policy(for: navigationAction))
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        window.title = webView.title ?? ""
    }

    func webViewDidClose(_ webView: WKWebView) { window.close() }

    func windowWillClose(_ notification: Notification) { onClose(self) }
}
