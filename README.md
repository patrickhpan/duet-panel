# DuetPanel

<img src="Resources/AppIcon-preview.png" width="128" alt="DuetPanel icon: two overlapping speech bubbles, one with text lines and one with a voice waveform">

Tiny macOS menu bar utility: a Spotlight-style floating panel showing one web page
(claude.ai/duet by default), toggled with a global hotkey. It never activates itself, so the
app you're working in stays frontmost.

> **Unofficial.** DuetPanel is an independent project, not made by, affiliated with, or
> endorsed by Anthropic. Claude and Claude Duet are Anthropic's; DuetPanel just shows the
> claude.ai web page in a panel and uses your own claude.ai login.
>
> **Works as of November 29, 2026.** Focusing the message box, dimming while Claude
> replies, the reply badge and keeping the panel on Duet rely on how the Duet page is built
> today. If the page changes, those features stop working quietly until DuetPanel is
> updated; the panel itself keeps working.

- **⌃⌥Space** toggles the panel (change it in menu bar icon ▸ *Settings…*). Opening it puts
  the caret in the message box: back where it was if you were already typing there, otherwise
  at the end of the draft
- **Esc** or **⌘W** fades it out
- Up to two extra shortcuts (*Settings…* ▸ Also). Optionally the **🎤 dictation key** (F5 row)
  toggles the panel instead of dictation: menu bar ▸ *🎤 Key Toggles DuetPanel*. With
  Accessibility permission DuetPanel swallows the key so macOS never offers dictation;
  without it the panel still toggles but macOS also reacts to the key
- Click another app and the panel dims to 25%, then fades out after 15 s. Hovering it pauses
  the countdown and brings it back to full opacity (*Undim on Hover*); clicking it or
  pressing the hotkey brings it back for typing
- Send a **text** message and the panel dims and hands the keyboard back to the app you were
  in; it doesn't fade out while Claude works. When Claude answers (a message or a react) it
  comes back to full opacity without taking the keyboard (*Dim While Claude Replies*)
- It opens on the display the mouse is on. It keeps the same edge and margin there: 24pt from
  the top-right corner on one display stays 24pt from the top-right corner on another.
  It counts as centered on an axis if it's within 5% (at least 40pt) of the middle
- **⌘C/⌘V/⌘X/⌘A/⌘Z/⇧⌘Z** work in the page, **⌘R** reloads
- **⌘+ / ⌘- / ⌘0** zoom in, out, and back to 100% (50–300%, Safari's steps). Also in the menu bar
  icon ▸ *Zoom*. The level is remembered; a small badge shows it as you change it
- Drag the thin strip along the top edge to move it. Size and position are remembered
- The page stays loaded while hidden. Login persists (`WKWebsiteDataStore.default()`)
- If the page finishes loading but never renders (seen once after a restart), it reloads
  itself: checked 15 s after each load while the panel is visible, up to 3 times
- If Claude replies while the panel is hidden, the menu bar icon gets a dot until you open it
- The panel stays on its page: links that leave claude.ai, and other claude.ai pages
  (artifacts, chats, …), open in your default browser. Sign-in pages may load in the panel
- File uploads and microphone access (claude.ai origins only) work

Requirements: macOS 14+, Apple Silicon, Xcode command line tools (Swift 5.10+).

## Install from a release

Download `DuetPanel-x.y.z.zip` from Releases, unzip it, move `DuetPanel.app` to /Applications,
and open it. Releases are signed with Developer ID and notarized.

## Build

```sh
./build.sh
```

Produces `build/DuetPanel.app` (release, arm64, ad-hoc signed, `LSUIElement`).

## Install

```sh
./build.sh --install
open /Applications/DuetPanel.app
```

`--install` quits a running copy and replaces `/Applications/DuetPanel.app`.

### Signed and notarized build

Needs a **Developer ID Application** certificate (Xcode ▸ Settings ▸ Accounts ▸ Manage
Certificates ▸ + ▸ Developer ID Application) and a stored notarytool profile, set up once:

```sh
xcrun notarytool store-credentials duetpanel-notary --apple-id YOUR_APPLE_ID --team-id YOUR_TEAM_ID
```

It prompts for an app-specific password (create one at account.apple.com). Then:

```sh
VERSION=1.0.1 ./build.sh --notarize
```

That signs with hardened runtime (`DuetPanel.entitlements` allows the microphone), notarizes,
staples, checks Gatekeeper, and writes `dist/DuetPanel-VERSION.zip`.
Then turn on **Launch at Login** from the menu bar icon. If macOS asks for approval,
it opens System Settings ▸ General ▸ Login Items.

## Configure

From the menu bar icon (saved in UserDefaults, applied right away):

| Menu | Options |
|---|---|
| When Clicked Away | Dim, Then Hide · Hide Immediately · Stay Visible |
| Hide After | 5 s … 2 min · Never (stays dimmed) |
| Undim on Hover | On: hovering the dimmed panel restores full opacity |
| Dim While Claude Replies | On: dim after a text send, full opacity when Claude answers |
| Dimmed Opacity | Slider, 5–100% in 5% notches (100% = no dimming); previews live if the panel is dimmed |
| Fade | Off · Fast · Normal · Slow |
| Settings… | Both shortcuts, the page URL, reset everything to defaults |

Defaults and the rest live in `Sources/DuetPanel/Config.swift` (rebuild after editing):

| Constant | Default | |
|---|---|---|
| `DUET_URL` | `https://claude.ai/duet` | Default page |
| `DEFAULT_CLICK_AWAY` | `.dimThenHide` | Default click-away behavior |
| `CLICK_AWAY_DIM_ALPHA` | `0.25` | Default dimmed opacity |
| `CLICK_AWAY_HIDE_DELAY` | `15` | Default seconds before the dimmed panel fades out |
| `DEFAULT_UNDIM_ON_HOVER` | `true` | Default for *Undim on Hover* |
| `FADE_DURATION` | `0.2` | Default fade length in seconds |
| `INPUT_SELECTORS` | ProseMirror, contenteditable, textarea | How the panel finds the message box to focus |
| `DEFAULT_PANEL_SIZE` | 480×720 | First-launch size |
| `Config.internalHostSuffixes` | `claude.ai` | Hosts that stay in the panel (plus the page URL's host) |
| `Config.authHosts` | Google, Apple | Sign-in hosts allowed in-panel / as popups |

The bundle ID defaults to `local.duetpanel.DuetPanel` (`BUNDLE_ID=… ./build.sh` to change).
Changing it moves the WebKit data store, so you'd log in again.

## Scripting and debugging

- `DuetPanel.app/Contents/MacOS/DuetPanel --show` shows the panel at launch.
- Posting the distributed notification `DuetPanel.toggle` toggles the panel;
  `DuetPanel.focusInput` shows it and focuses the message box.
- `DUET_DEBUG=1` logs focus changes, page loads, page JavaScript errors and a structure-only
  page summary to stderr.
- The web inspector is enabled: right-click ▸ Inspect Element.

## Notes

- `Vendor/KeyboardShortcuts` is [sindresorhus/KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts)
  2.4.0 with one small patch so its localization bundle loads from `Contents/Resources`.
  Stock SwiftPM only looks in the `.app` root, which codesign won't sign.
  See `Vendor/KeyboardShortcuts/PATCH.md`.
- Login: email sign-in sends a link that opens in your browser. Use the verification code
  option in the panel instead. Google/Apple sign-in are allowed to run inside the panel
  (redirects or popups), but I haven't tested them.
- The first microphone use triggers the macOS permission prompt. That prompt takes focus,
  so with click-away on the panel hides. Reopen it after you allow access.
- Ad-hoc signing means each rebuild is a "new" app to TCC, so macOS may ask for
  microphone permission again after you rebuild.

## License

MIT, see [LICENSE](LICENSE). The vendored KeyboardShortcuts library is MIT too
(`Vendor/KeyboardShortcuts/license`).
