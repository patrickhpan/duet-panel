import AppKit
import KeyboardShortcuts
import SwiftUI

private struct SettingsView: View {
    let onURLChange: (URL) -> Void
    @State private var urlText = Settings.shared.url.absoluteString
    @State private var urlError: String?
    @State private var dictationKey = Settings.shared.dictationKeyToggles

    var body: some View {
        Form {
            Section("Shortcuts") {
                KeyboardShortcuts.Recorder("Toggle DuetPanel:", name: .togglePanel)
                KeyboardShortcuts.Recorder("Also:", name: .togglePanel2)
                KeyboardShortcuts.Recorder("Also:", name: .togglePanel3)
                Toggle("🎤 key (F5) toggles DuetPanel instead of dictation", isOn: $dictationKey)
                    .onChange(of: dictationKey) { _, on in
                        Settings.shared.dictationKeyToggles = on
                        DictationKeyMonitor.shared.apply(promptForAccess: on)
                    }
            }
            Section("Page") {
                TextField("URL:", text: $urlText)
                    .onSubmit(applyURL)
                if let urlError {
                    Text(urlError).foregroundStyle(.red).font(.caption)
                }
                HStack {
                    Button("Reset") {
                        urlText = DUET_URL.absoluteString
                        applyURL()
                    }
                    Spacer()
                    Button("Load", action: applyURL).keyboardShortcut(.defaultAction)
                }
            }
            Section {
                Button("Reset All Settings to Defaults") {
                    Settings.shared.resetToDefaults()
                    KeyboardShortcuts.reset(KeyboardShortcuts.Name.allToggles)
                    DictationKeyMonitor.shared.apply()
                    dictationKey = Settings.shared.dictationKeyToggles
                    urlText = Settings.shared.url.absoluteString
                    onURLChange(Settings.shared.url)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize()
    }

    private func applyURL() {
        var text = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), let scheme = url.scheme, ["http", "https"].contains(scheme),
              url.host != nil else {
            urlError = "Enter a web address like https://claude.ai/duet"
            return
        }
        urlError = nil
        urlText = url.absoluteString
        if url != Settings.shared.url {
            Settings.shared.url = url
            onURLChange(url)
        }
    }
}

/// Small non-activating window with the shortcut recorders and page URL.
@MainActor
final class SettingsWindowController {
    private var window: NSPanel?
    private let onURLChange: (URL) -> Void

    init(onURLChange: @escaping (URL) -> Void) {
        self.onURLChange = onURLChange
    }

    func show() {
        if window == nil {
            let hosting = NSHostingView(rootView: SettingsView(onURLChange: onURLChange))
            let panel = NSPanel(
                contentRect: NSRect(origin: .zero, size: hosting.fittingSize),
                styleMask: [.titled, .closable, .nonactivatingPanel],
                backing: .buffered, defer: false
            )
            panel.title = "DuetPanel Settings"
            panel.contentView = hosting
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.center()
            window = panel
        }
        window?.orderFrontRegardless()
        window?.makeKey()
    }
}
