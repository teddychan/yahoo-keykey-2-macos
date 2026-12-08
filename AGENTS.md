# AGENTS.md

## Agent skills

### Issue tracker

Issues are tracked in GitHub Issues on `teddychan/yahoo-keykey-2-macos`, via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

The five default triage labels (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`), used as-is. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the repo root, created lazily. See `docs/agents/domain.md`.

## Project rules

- Keep a dot-separated `inputmethod` component in the bundle id (`com.dragonapp.inputmethod.yahoo-keykey`,
  and in any future input method's id). Without it macOS never registers the bundle as an input source: it
  never appears in Input Sources, nothing is logged, and `TISRegisterInputSource` still returns `noErr`.
  v2.0.0 shipped broken this way. If the id ever has to change, change every copy in one go: `App/Info.plist`
  (bundle id, `TISInputSourceID`, `InputMethodConnectionName`, the mode keys), the `App/*.lproj/InfoPlist.strings`
  keys, `RELEASE_BUNDLE_ID` in `tools/build-debug.sh`, `releaseBundleID` in `App/AppMenuController.swift`, the
  fallback in `App/SettingsModel.swift`, and the Homebrew cask. Sparkle only updates within the same id.
- Two builds. The release app is `tools/build-app.sh` (swiftc; DragonKit cloned into gitignored
  `vendor/dragon-kit` at `DRAGONKIT_TAG`, Sparkle from `tools/fetch-sparkle.sh`). The local Debug IME is
  `tools/build-debug.sh`: `swift build` on the root `Package.swift`, then bundle assembly, run from the top of
  the checkout; bots may run it, and `swift test` in `Packages/KeyKeyEngine` and `Packages/KeyKeyApp`, but
  not `build-app.sh`, `run-debug.sh` or `build-lm.sh`. When you bump DragonKit or Sparkle, change
  `DRAGONKIT_TAG` / `SPARKLE_VERSION` and the `exact:` pins in `Package.swift` and
  `Packages/KeyKeyApp/Package.swift` together; `build-debug.sh` refuses to build while they differ.
  `build-debug.sh` signs with the self-signed "ClipMenu Dev" certificate (shared with the ClipMenu 2 and
  Ice 2 Debug builds) so privacy grants survive rebuilds, and stops if that identity is missing. Never
  switch it to ad-hoc (`-s -`) or a new certificate, and keep the `.debug` bundle id: either change makes
  Teddy grant the Debug IME again.
- Only the About support link in `App/AboutConfig.swift` keeps the pre-rename repo name
  `teddychan/yahoo-keykey-2`, on purpose: DragonKit CONFORMANCE §R15 requires the support repo to equal
  the website path `/yahoo-keykey-2/`, so leave it until DragonKit accepts the `-macos` suffix. `SUFeedURL`
  in `App/Info.plist` uses the current name `teddychan/yahoo-keykey-2-macos`. Never create a new repo
  named `teddychan/yahoo-keykey-2`; it would break the support link.
