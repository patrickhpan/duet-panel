# Vendored KeyboardShortcuts

Upstream: https://github.com/sindresorhus/KeyboardShortcuts, tag 2.4.0 (commit 1aef85578fdd4f9eaeeb8d53b7b4fc31bf08fe27).

Why vendored: SwiftPM's generated `Bundle.module` accessor only looks for
`KeyboardShortcuts_KeyboardShortcuts.bundle` at the *root* of the .app
(`DuetPanel.app/KeyboardShortcuts_KeyboardShortcuts.bundle`). codesign refuses to
sign an app with anything there ("unsealed contents present in the bundle root"),
and without the bundle the recorder crashes once `.build` is gone.

The patch (Sources/KeyboardShortcuts/Utilities.swift) makes `String.localized` check
`Contents/Resources` first and fall back to `Bundle.module` (used by `swift run`).

To update: copy the new upstream `Sources/` over this one and re-apply the patch.
