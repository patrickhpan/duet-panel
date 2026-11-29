import AppKit
import ApplicationServices
import KeyboardShortcuts

/// Makes the 🎤 dictation key (key code 176) toggle DuetPanel.
///
/// With Accessibility permission it installs a HID-level event tap that swallows the key,
/// so macOS never sees it and doesn't start dictation or ask to enable it. Without the
/// permission it falls back to a plain global hotkey: the panel still toggles, but macOS
/// also reacts to the key.
@MainActor
final class DictationKeyMonitor {
    static let shared = DictationKeyMonitor()

    var onPress: (() -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var trustTimer: Timer?

    var isTapActive: Bool { tap != nil }

    /// The option is on but DuetPanel can't swallow the key yet.
    var needsAccessibility: Bool { Settings.shared.dictationKeyToggles && !AXIsProcessTrusted() }

    /// Brings the hotkey/tap in line with the setting. `promptForAccess` shows the system
    /// Accessibility prompt if permission is missing (use when the user just turned it on).
    func apply(promptForAccess: Bool = false) {
        guard Settings.shared.dictationKeyToggles else {
            stopTap()
            setFallbackHotkey(false)
            return
        }
        if AXIsProcessTrusted(), startTap() {
            setFallbackHotkey(false)  // the tap swallows the key; avoid a double toggle
            return
        }
        setFallbackHotkey(true)
        if promptForAccess {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        }
        waitForTrust()
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Private

    private func setFallbackHotkey(_ on: Bool) {
        let shortcut = on ? KeyboardShortcuts.Shortcut(carbonKeyCode: DICTATION_KEY_CODE, carbonModifiers: 0) : nil
        KeyboardShortcuts.setShortcut(shortcut, for: .dictationKey)
    }

    /// Poll until the user grants Accessibility, then switch to the tap.
    private func waitForTrust() {
        guard trustTimer == nil else { return }
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                guard Settings.shared.dictationKeyToggles else {
                    timer.invalidate(); self.trustTimer = nil; return
                }
                if AXIsProcessTrusted() {
                    timer.invalidate()
                    self.trustTimer = nil
                    debugLog("dictation key: Accessibility granted")
                    self.apply()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        trustTimer = timer
    }

    @discardableResult
    private func startTap() -> Bool {
        if tap != nil { return true }
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: dictationTapCallback, userInfo: nil
        ) else {
            debugLog("dictation key: tapCreate failed")
            return false
        }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        debugLog("dictation key: tap active")
        return true
    }

    private func stopTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    /// macOS disables taps that are slow or when secure input kicks in; turn it back on.
    fileprivate func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    fileprivate func pressed() { onPress?() }
}

private let dictationTapCallback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        DispatchQueue.main.async { MainActor.assumeIsolated { DictationKeyMonitor.shared.reenable() } }
        return Unmanaged.passUnretained(event)
    }
    guard event.getIntegerValueField(.keyboardEventKeycode) == Int64(DICTATION_KEY_CODE) else {
        return Unmanaged.passUnretained(event)
    }
    if type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
        DispatchQueue.main.async { MainActor.assumeIsolated { DictationKeyMonitor.shared.pressed() } }
    }
    return nil  // swallow: macOS never sees the 🎤 key
}
