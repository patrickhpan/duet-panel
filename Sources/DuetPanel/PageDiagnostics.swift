import WebKit

/// Debug-only (DUET_DEBUG=1) logging of what the page is doing: JavaScript errors,
/// unhandled promise rejections, console.error, and a short state summary after each
/// load (path, title length, element/text counts). Never logs page text.
enum PageDiagnostics {
    static let handlerName = "duetPanelDiag"
    static var isEnabled: Bool { ProcessInfo.processInfo.environment["DUET_DEBUG"] != nil }

    static let script = """
    (() => {
      const post = (kind, msg) => { try { window.webkit.messageHandlers.\(handlerName).postMessage(kind + ': ' + String(msg).slice(0, 300)); } catch (e) {} };
      window.addEventListener('error', e => post('error', (e.message || e) + ' @' + (e.filename || '').split('?')[0].split('/').pop() + ':' + e.lineno), true);
      window.addEventListener('unhandledrejection', e => post('rejection', e.reason && (e.reason.stack || e.reason.message) || e.reason));
      const ce = console.error;
      console.error = function (...a) { post('console.error', a.map(x => x && x.message || x).join(' ')); return ce.apply(this, a); };
    })();
    """

    /// Structure-only snapshot of the page.
    static let stateScript = """
    JSON.stringify({
      path: location.pathname,
      ready: document.readyState,
      titleLen: document.title.length,
      elements: document.getElementsByTagName('*').length,
      bodyChildren: document.body ? document.body.childElementCount : -1,
      textLen: document.body ? document.body.innerText.length : -1,
      thread: !!document.querySelector('[data-testid="messages-thread"]'),
      composer: !!document.querySelector('[data-testid="messages-composer"]'),
      visibility: document.visibilityState,
      hasFocus: document.hasFocus(),
      viewport: innerWidth + 'x' + innerHeight,
      iframes: document.querySelectorAll('iframe').length,
      canvases: document.querySelectorAll('canvas').length,
      shadowHosts: [...document.querySelectorAll('*')].filter(e => e.shadowRoot).length,
      testids: [...new Set([...document.querySelectorAll('[data-testid]')].map(e => e.dataset.testid))].slice(0, 25),
      body: [...(document.body ? document.body.children : [])].map(e => {
        const cs = getComputedStyle(e), r = e.getBoundingClientRect();
        return e.tagName.toLowerCase() + (e.id ? '#' + e.id : '') + (e.dataset.testid ? '[' + e.dataset.testid + ']' : '')
          + ' ' + Math.round(r.width) + 'x' + Math.round(r.height)
          + (cs.display === 'none' ? ' display:none' : '') + (cs.visibility !== 'visible' ? ' vis:' + cs.visibility : '')
          + (cs.opacity !== '1' ? ' op:' + cs.opacity : '') + ' kids=' + e.childElementCount;
      })
    })
    """

    final class Handler: NSObject, WKScriptMessageHandler {
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            debugLog("page \(message.body)")
        }
    }

    static func install(in config: WKWebViewConfiguration, handler: Handler) {
        guard isEnabled else { return }
        let controller = config.userContentController
        controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.add(handler, name: handlerName)
    }

    static func logState(of webView: WKWebView, label: String) {
        guard isEnabled else { return }
        webView.evaluateJavaScript(stateScript) { result, error in
            debugLog("page state (\(label)): \((result as? String) ?? String(describing: error))")
        }
    }
}
