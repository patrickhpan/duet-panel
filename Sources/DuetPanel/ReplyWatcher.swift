import WebKit

/// Watches the Duet page for "you sent a text message" and "Claude answered".
///
/// The page script (injected at document end, main frame only) reports:
/// - `sent`: the Send button was clicked, or Enter was pressed in the composer while the
///   Send button was showing (it only shows when there's text). Voice messages don't count.
/// - `reply`: after a send, either a new "Claude" message appears after yours, or Claude
///   reacts to your message (`[role=img][aria-label^="Claude reacted"]` inside it).
///
/// It relies on the Duet page's structure (articles labelled "You"/"Claude" inside
/// `[data-testid="messages-thread"]`), checked by hand on 2026-11-29. If the page changes,
/// sends/replies simply stop being detected; nothing else breaks.
enum ReplyWatcher {
    static let handlerName = "duetPanel"

    static let script = """
    (() => {
      if (window.__duetPanelWatcher) return;
      window.__duetPanelWatcher = true;
      const post = (type, how) => { try { window.webkit.messageHandlers.\(handlerName).postMessage({ type, how }); } catch (e) {} };
      const label = el => el && el.getAttribute && el.getAttribute('aria-label');
      const articles = () => [...document.querySelectorAll('[data-testid="messages-thread"] [role="article"]')];
      const lastYou = () => articles().filter(a => label(a) === 'You').pop() || null;
      const sendButton = () => [...document.querySelectorAll('button,[role="button"]')].find(b => label(b) === 'Send');

      let awaiting = false;
      let mine = null;        // the article for the message just sent, once it renders
      let seenBefore = null;  // the latest "You" article before sending

      const markSent = how => {
        awaiting = true;
        seenBefore = lastYou();
        mine = null;
        post('sent', how);
      };
      const replied = how => { awaiting = false; mine = null; post('reply', how); };

      document.addEventListener('click', e => {
        const b = e.target.closest && e.target.closest('button,[role="button"]');
        if (b && label(b) === 'Send') markSent('button');
      }, true);
      document.addEventListener('keydown', e => {
        if (e.key !== 'Enter' || e.shiftKey || e.altKey || e.metaKey || e.ctrlKey || e.isComposing) return;
        if (!e.target.closest || !e.target.closest('[data-testid="messages-composer"]')) return;
        if (sendButton()) markSent('enter');
      }, true);

      const check = () => {
        if (!awaiting) return;
        const you = lastYou();
        if (!mine) {
          // Our message is the newest "You" row and the last row overall when it first renders.
          const all = articles();
          if (you && you !== seenBefore && all[all.length - 1] === you) mine = you; else return;
        }
        if (!mine.isConnected) mine = you;  // the list re-rendered; the newest "You" is still ours
        if (!mine) return;
        if (mine.querySelector('[role="img"][aria-label^="Claude reacted"]')) return replied('react');
        const all = articles();
        const i = all.indexOf(mine);
        if (i >= 0 && all.slice(i + 1).some(a => label(a) === 'Claude')) replied('message');
      };
      new MutationObserver(check).observe(document.documentElement, { childList: true, subtree: true });
    })();
    """

    /// Weak wrapper so WKUserContentController (which retains its handlers) doesn't keep
    /// the WebController alive.
    final class Handler: NSObject, WKScriptMessageHandler {
        var onSent: (() -> Void)?
        var onReply: (() -> Void)?

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
            debugLog("reply watcher: \(type) (\(body["how"] as? String ?? "?"))")
            switch type {
            case "sent": onSent?()
            case "reply": onReply?()
            default: break
            }
        }
    }

    static func install(in config: WKWebViewConfiguration, handler: Handler) {
        let controller = config.userContentController
        controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        controller.add(handler, name: handlerName)
    }
}
