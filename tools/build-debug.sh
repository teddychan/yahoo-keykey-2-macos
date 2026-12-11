#!/bin/bash
# Build the LOCAL DEBUG input method, build/Yahoo KeyKey 2 Debug.app, with SwiftPM.
#
#   cd <the top of a yahoo-keykey-2-macos checkout or worktree> && tools/build-debug.sh
#
# A SEPARATE input method named "Yahoo! KeyKey 2 Debug" with bundle id
# com.dragonapp.inputmethod.yahoo-keykey.debug, so a local test build never collides with or shadows
# the installed RELEASE IME. (Two bundles sharing the release id register as duplicates in Launch
# Services and hide the real input source from the Input Sources picker.) It only builds:
# tools/run-debug.sh installs and launches it, and a bot installs it by hand.
#
# `swift build` compiles the root Package.swift (App/ against KeyKeyEngine, DragonKit and Sparkle,
# all resolved by SwiftPM), then this script assembles the bundle and signs it with the stable
# "ClipMenu Dev" certificate, so privacy grants survive rebuilds (see the signing step). The RELEASE app
# is built differently, by tools/build-app.sh with swiftc; Package.swift pins the same DragonKit
# and Sparkle versions, and this script refuses to build when they drift apart.
#
# The bot guards read this script before it runs, and refuse raw swiftc, make, tar and git
# fetch/checkout; they allow `swift build` only in a checkout of an app repo, run from that
# checkout. So it runs from the top of the checkout and names every path relative to it: no cd, no
# helper script, no $ROOT, X=$(…) unquoted, no redirect into a $VAR path, and no regex operator
# (the guards read its tilde as the home folder).
set -euo pipefail

if [[ ! -f Package.swift || ! -f App/InputController.swift || ! -f tools/build-app.sh ]]; then
  echo "error: run this from the top of a yahoo-keykey-2-macos checkout or worktree" >&2
  exit 1
fi

RELEASE_BUNDLE_ID="com.dragonapp.inputmethod.yahoo-keykey"
DEBUG_BUNDLE_ID="${RELEASE_BUNDLE_ID}.debug"
# The bundle FILENAME, not the name a user sees — that comes from the plist, renamed below. No "!"
# on purpose, like the release's YahooKeyKey2.app (#126): tools/run-debug.sh and the verify skill
# install, kill and relaunch by this exact path, and renaming it would strand the old bundle in
# ~/Library/Input Methods beside the new one, two copies claiming the one .debug id.
APP_BUNDLE_NAME="Yahoo KeyKey 2 Debug"
APP="build/${APP_BUNDLE_NAME}.app"
EXECUTABLE_NAME="YahooKeyKey2"
# `swift build -c debug` keeps this link to its bin path on both SwiftPM build systems
# (.build/arm64-apple-macosx/debug on the old one, .build/out/Products/Debug on the new).
BIN=".build/debug"

if [[ "$APP_BUNDLE_NAME" != *" Debug" || "$DEBUG_BUNDLE_ID" != "$RELEASE_BUNDLE_ID.debug" ]]; then
  echo "error: refusing to package or clean a non-Debug identity" >&2
  exit 1
fi

echo "==> Checking Package.swift pins against the release build"
# The release bundle links the DragonKit tag in tools/build-app.sh and the Sparkle version in
# tools/fetch-sparkle.sh. A Debug build on other versions would test something that never ships.
KIT_VERSION=$(sed -n 's/^DRAGONKIT_TAG="v\(.*\)"$/\1/p' tools/build-app.sh)
SPARKLE_VERSION=$(sed -n 's/^SPARKLE_VERSION="\(.*\)"$/\1/p' tools/fetch-sparkle.sh)
if [[ -z "$KIT_VERSION" || -z "$SPARKLE_VERSION" ]]; then
  echo "error: could not read DRAGONKIT_TAG from tools/build-app.sh or SPARKLE_VERSION from tools/fetch-sparkle.sh" >&2
  exit 1
fi
for manifest in Package.swift Packages/KeyKeyApp/Package.swift; do
  # A whole-line match (-x), so a commented-out pin cannot satisfy the check.
  if ! grep -qxF "        .package(url: \"https://github.com/teddychan/dragon-kit\", exact: \"$KIT_VERSION\")," "$manifest"; then
    echo "error: $manifest does not pin dragon-kit exact: \"$KIT_VERSION\" (DRAGONKIT_TAG in tools/build-app.sh)" >&2
    exit 1
  fi
done
if ! grep -qxF "        .package(url: \"https://github.com/sparkle-project/Sparkle\", exact: \"$SPARKLE_VERSION\")," Package.swift; then
  echo "error: Package.swift does not pin Sparkle exact: \"$SPARKLE_VERSION\" (SPARKLE_VERSION in tools/fetch-sparkle.sh)" >&2
  exit 1
fi

if [[ ! -f Resources/data.txt ]]; then
  echo "error: Resources/data.txt is missing (gitignored); copy it from another checkout or run tools/build-lm.sh" >&2
  exit 1
fi

# Remove the previous bundle first, so a failed check or compile can never leave an older build in
# place for an installer to pick up as if it were this one.
rm -rf "$APP"

echo "==> Checking for the Debug signing certificate"
# Signed with the stable self-signed "ClipMenu Dev" certificate that the ClipMenu 2 and Ice 2 Debug
# builds also use, never ad-hoc. macOS keys a privacy grant on the bundle id plus the designated
# requirement. Ad-hoc, that requirement is the cdhash, which changes whenever the code or
# Info.plist does (the build number alone changes it), so every rebuild looked like a new app.
# Signed with this certificate it is "this identifier and this certificate", the same every build.
# Pinned by its SHA-1 fingerprint, not its name: a new certificate that is also called "ClipMenu Dev"
# would pass a name check and still cost every grant. No fallback to ad-hoc, and checked before the
# compile, so a missing certificate stops the build and leaves no unsigned bundle behind.
SIGN_NAME="ClipMenu Dev"
SIGN_SHA1="975B9679A2F7EB512FE55179AEDC160C2008BA8D"
# Not piped into grep -q: under pipefail, grep closing the pipe early can fail the pipeline.
IDENTITIES=$(security find-identity -p codesigning)
if [[ "$IDENTITIES" != *"$SIGN_SHA1 \"$SIGN_NAME\""* ]]; then
  echo "error: the \"$SIGN_NAME\" code-signing identity $SIGN_SHA1 is not in the keychain. The Debug IME is" >&2
  echo "       signed with it so privacy grants survive rebuilds; install that certificate, don't sign ad-hoc or" >&2
  echo "       make a new one" >&2
  exit 1
fi

echo "==> Building with SwiftPM (debug)"
# Debug configuration: -Onone, so the debugger is usable and assert/precondition survive into the
# build being tested. The release build is -O.
swift build -c debug --product YahooKeyKey2

echo "==> Checking the binary carries the Debug-only 聯想 phrase file"
# The positive control for the release check in tools/build-app.sh: Package.swift defines
# KEYKEY_USER_PHRASES for this configuration, so this binary must carry the marker the feature
# logs. Without this check the release check would pass on any binary, even one where the
# marker had moved. UserPhraseFileTests keeps the name the same as the app's.
USER_PHRASES_MARKER="KEYKEY_USER_PHRASES_COMPILED_IN"
BINARY_STRINGS=$(strings -a "$BIN/$EXECUTABLE_NAME")
if [[ "$BINARY_STRINGS" != *"$USER_PHRASES_MARKER"* ]]; then
  echo "error: $BIN/$EXECUTABLE_NAME lacks $USER_PHRASES_MARKER: the Debug-only 聯想 phrase file was not compiled in" >&2
  exit 1
fi

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN/$EXECUTABLE_NAME" "$APP/Contents/MacOS/$EXECUTABLE_NAME"

echo "==> Assembling Info.plist (resolving \${EXECUTABLE_NAME})"
cp App/Info.plist "$APP/Contents/Info.plist"
sed -i '' "s/\${EXECUTABLE_NAME}/$EXECUTABLE_NAME/g" "$APP/Contents/Info.plist"
# The build number is the commit count and the commit's own datetime sits beside it, as in the
# release build, so About shows "v2.20.2 Debug (<build>) · <commit date> UTC". They come in as
# KEYKEY_BUILD_NUMBER and KEYKEY_COMMIT_DATE (tools/run-debug.sh reads them from git) because this
# script cannot run git: the bot guards refuse git in the same call as swift build, which runs code
# that could rewrite the repository's config before git reads it. Without them the build keeps
# App/Info.plist's placeholder number and shows no date.
BUILD_NUM="${KEYKEY_BUILD_NUMBER:-}"
if [[ -n "$BUILD_NUM" && -n "${BUILD_NUM//[0-9]/}" ]]; then
  echo "error: KEYKEY_BUILD_NUMBER must be digits, got '$BUILD_NUM'" >&2
  exit 1
fi
if [[ -n "$BUILD_NUM" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUM" "$APP/Contents/Info.plist"
fi
COMMIT_DATE="${KEYKEY_COMMIT_DATE:-}"
if [[ -n "$COMMIT_DATE" ]]; then
  /usr/libexec/PlistBuddy -c "Add :DragonCommitDate string $COMMIT_DATE" "$APP/Contents/Info.plist"
fi
plutil -lint "$APP/Contents/Info.plist"

echo "==> Copying resources"
# The same files, from the same places, as tools/build-app.sh.
for f in Resources/data.txt Resources/cangjie.txt Resources/cangjie-yahoo.txt Resources/simplex-yahoo.txt \
  Resources/pinyin-zhuyin.txt Resources/zhuyin-yahoo.txt Packages/KeyKeyEngine/Resources/opencc-TSCharacters.txt \
  App/AppIcon.icns App/YahooKeyKey.tiff App/YahooKeyKey@2x.tiff; do
  if [ ! -f "$f" ]; then
    echo "ERROR: $f missing" >&2
    exit 1
  fi
  cp "$f" "$APP/Contents/Resources/"
done
for lproj in App/*.lproj; do
  [ -d "$lproj" ] && cp -R "$lproj" "$APP/Contents/Resources/"
done
# DragonKit resolves its own localized strings from Contents/Resources/DragonKit_DragonKit.bundle.
if [ ! -d "$BIN/DragonKit_DragonKit.bundle" ]; then
  echo "ERROR: DragonKit_DragonKit.bundle missing from $BIN" >&2
  exit 1
fi
cp -R "$BIN/DragonKit_DragonKit.bundle" "$APP/Contents/Resources/DragonKit_DragonKit.bundle"

echo "==> Applying debug identity ($DEBUG_BUNDLE_ID / ${APP_BUNDLE_NAME}.app)"
PLIST="$APP/Contents/Info.plist"
# Single pass moves every release-id occurrence into the .debug namespace: CFBundleIdentifier,
# TISInputSourceID, InputMethodConnectionName, and the two ComponentInputModeDict mode ids
# (...Cangjie / ...Simplex / ...Zhuyin / ...Pinyin). InputController matches modes by that
# SUFFIX, which is preserved, so mode switching keeps working. SUFeedURL/SUPublicEDKey don't contain
# the base id, so they're untouched.
sed -i '' "s|${RELEASE_BUNDLE_ID}|${DEBUG_BUNDLE_ID}|g" "$PLIST"
# Distinct name in the menu bar / Input Sources picker: " Debug" appended to whatever the two
# name keys hold, found by KEY and never by the name itself. This used to match the literal
# "Yahoo KeyKey 2", which silently matched nothing once #126 renamed the product
# "Yahoo! KeyKey 2" — every Debug build after that carried the .debug id and the Debug channel
# under the release's exact name, and the build still exited 0. The result is now asserted
# below, after the localized overrides, so a rename can no longer slip past unnoticed.
# A plain assignment, so set -e stops the build if a key is missing rather than writing " Debug".
for key in CFBundleName CFBundleDisplayName; do
  NAME=$(/usr/libexec/PlistBuddy -c "Print :$key" "$PLIST")
  /usr/libexec/PlistBuddy -c "Set :$key $NAME Debug" "$PLIST"
done
# The version field stays the numeric candidate for the NEXT public release — never
# "2.11.1 (Debug)". MAC-APP-RELEASE-LIFECYCLE.md makes CFBundleShortVersionString the sole
# source of truth the release tag is asserted against, and the shared release workflow
# compares the tag to exactly this key, so a channel label inside it breaks the tag gate.
# This app never grew that mutation — clipmenu-2, ice-2 and spectacle-2 each did — so assert
# it rather than trust it: the day someone adds one, the debug build fails here, not the tag.
SHORT_VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST")
# Spelled without the regex operator, whose tilde the bot guards read as the home folder: digits and two
# dots, none leading, trailing or doubled, which is ^[0-9]+\.[0-9]+\.[0-9]+$.
DOTS="${SHORT_VERSION//[0-9]/}"
if [[ "$DOTS" != ".." || "$SHORT_VERSION" == .* || "$SHORT_VERSION" == *. || "$SHORT_VERSION" == *..* ]]; then
  echo "ERROR: CFBundleShortVersionString must be a numeric X.Y.Z candidate, got '$SHORT_VERSION'" >&2
  exit 1
fi
# The word "Debug" lives HERE instead, as build-channel metadata. DragonAbout (v3.3.0+) reads
# this key and renders "v2.11.1 Debug (<build>) · <commit date> UTC", so a screenshot in a bug
# report identifies the build without the version field ever carrying a non-numeric value.
# Set-then-Add because the key is absent from the committed template but present on a rebuild
# into an existing bundle — the same shape as the DragonCommitDate stamp above.
/usr/libexec/PlistBuddy -c "Set :DragonBuildChannel Debug" "$PLIST" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Add :DragonBuildChannel string Debug" "$PLIST"
# Belt and braces with the DragonAbout.isDebugBuild guard in InputController: the app hands the
# IMK input menu no route into Sparkle in a Debug build, and this makes the plist say so too,
# so a scheduled check is impossible even if that guard is ever removed.
plutil -replace SUEnableAutomaticChecks -bool false "$PLIST"
# And take the production feed URL out of the Debug bundle altogether, which closes the one
# route the menu guard does not: 設定… ▸ 更新 keeps its pane (the canon sidebar order must be
# identical in both channels), and opening it is enough to make DragonUpdater build Sparkle.
# Without SUFeedURL, SPUUpdater.start throws, DragonUpdater catches that and returns nil, so
# canCheckForUpdates is false and the pane's button renders disabled — an honest "updates are
# off in a local build" rather than a live button pointed at the release appcast. Absence is
# fine: this runs again on a rebuild into an existing bundle, where the key is already gone.
/usr/libexec/PlistBuddy -c "Delete :SUFeedURL" "$PLIST" 2>/dev/null || true
# Re-key the localized input-mode display names (倉頡 / 速成) to the .debug mode ids, and
# re-label the localized app name so the picker/menu show "Yahoo! KeyKey 2 Debug" (the
# localized CFBundleDisplayName here would otherwise override the Info.plist value above).
# Keyed on the CFBundleName / CFBundleDisplayName lines for the same reason as the plist.
for lproj in "$APP/Contents/Resources"/*.lproj; do
  sf="$APP/Contents/Resources/${lproj##*/}/InfoPlist.strings"
  [ -f "$sf" ] || continue
  sed -i '' "s|${RELEASE_BUNDLE_ID}|${DEBUG_BUNDLE_ID}|g" "$sf"
  sed -i '' -E 's|^(CFBundle(Display)?Name = "[^"]*)(";)$|\1 Debug\3|' "$sf"
  # And mark the mode names themselves. Re-keying moved the KEYS to the .debug mode ids but left
  # their VALUES reading exactly "倉頡" / "速成" / "拼音" — character for character the release
  # IME's. These are the strings System Settings ▸ Keyboard ▸ Input Sources actually lists, so the
  # picker showed two identical entries per mode with no way to tell which build you were adding,
  # and the ⌃Space switcher and the menu-bar item were equally ambiguous once both were enabled.
  #
  # That defeated the point of the whole .debug identity: MAC-APP-RELEASE-LIFECYCLE.md requires
  # every hands-on build to say "Debug" visibly, and for an IME the mode name is the only place a
  # user ever sees it — the bundle name suffixed above never appears in the picker's list rows.
  # Reported from a screenshot of two indistinguishable 倉頡 entries.
  #
  # Runs after the re-key so it matches the .debug ids, and only rewrites lines whose key is a
  # .debug mode id, so CFBundleName/CFBundleDisplayName above are untouched. `rm -rf "$APP"` at
  # the top of this script recreates the bundle every build, so this always starts from the
  # pristine source file — the substitution is never applied twice.
  sed -i '' -E "s|^(\"${DEBUG_BUNDLE_ID}\.[A-Za-z]+\" = \"[^\"]*)(\";)$|\1 (Debug)\2|" "$sf"
  # These files are now regex-edited rather than merely re-keyed, so prove each one still parses.
  # A malformed .strings does not fail the build or the launch: macOS silently falls back to
  # showing the raw KEY as the mode name, which would read as a much stranger bug than this one.
  plutil -lint "$sf" >/dev/null
done
plutil -lint "$PLIST"
# Prove the rename took, in the plist and in every locale that overrides it — the same stance as
# the numeric-version assert above. A pattern that matches nothing is not an error to sed, which
# is exactly how the name went unrenamed for a month. A missing key reads as "" and fails too.
for f in "$PLIST" "$APP/Contents/Resources"/*.lproj; do
  [ "$f" = "$PLIST" ] || f="$APP/Contents/Resources/${f##*/}/InfoPlist.strings"
  for key in CFBundleName CFBundleDisplayName; do
    NAME=$(/usr/libexec/PlistBuddy -c "Print :$key" "$f" 2>/dev/null || true)
    if [[ "$NAME" != *" Debug" ]]; then
      echo "ERROR: $key in ${f#$APP/} is '$NAME', not a Debug name — the debug rename matched nothing" >&2
      exit 1
    fi
  done
done

echo "==> Embedding Sparkle.framework"
# SwiftPM's copy of the pinned Sparkle release (the binary target in Sparkle's own package). cp -R
# keeps the framework's Versions/Current symlinks.
cp -R "$BIN/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
chmod -R u+w "$APP/Contents/Frameworks/Sparkle.framework"

echo "==> Code-signing Sparkle inside-out, then the app (as \"$SIGN_NAME\")"
SPARKLE_FW="$APP/Contents/Frameworks/Sparkle.framework"
# A signing failure (say, no access to the private key) removes the bundle, so an installer never
# finds a half-signed build at the output path.
# No hardened runtime: a self-signed certificate has no Team ID, so library validation would refuse
# Sparkle and the IME would die at launch.
for item in "$SPARKLE_FW"/Versions/B/XPCServices/*.xpc "$SPARKLE_FW/Versions/B/Autoupdate" "$SPARKLE_FW/Versions/B/Updater.app"; do
  if [ -e "$item" ]; then
    codesign --force -s "$SIGN_SHA1" "$item" || { rm -rf "$APP"; exit 1; }
  fi
done
codesign --force -s "$SIGN_SHA1" "$SPARKLE_FW" || { rm -rf "$APP"; exit 1; }
# No --entitlements, not even the empty App/YahooKeyKey2.entitlements the release build signs with
# (the Debug IME needs none). What the Mac Studio showed with the blob (#576): at launch taskgated
# logged "Disallowing ... no eligible provisioning profiles found", imklaunchagent later refused the
# bundle's InputMethodConnectionName, and the IME registered but composed nothing. Ice 2 Debug, on the
# same certificate with no blob, never gets that taskgated check, and the ad hoc builds that composed
# never did either. So the blob is the likely trigger, not yet proven live.
codesign --force -s "$SIGN_SHA1" "$APP" || { rm -rf "$APP"; exit 1; }
codesign -dv "$APP"
# Prove the requirement is the identifier plus this exact certificate, not a cdhash. codesign prints
# the fingerprint in lower case.
REQUIREMENT=$(codesign -dr - "$APP" 2>&1)
echo "$REQUIREMENT"
SIGN_SHA1_LOWER=$(printf '%s' "$SIGN_SHA1" | tr 'A-F' 'a-f')
if [[ "$REQUIREMENT" != *"identifier \"$DEBUG_BUNDLE_ID\" and certificate leaf = H\"$SIGN_SHA1_LOWER\""* ]]; then
  echo "error: the designated requirement is not \"identifier $DEBUG_BUNDLE_ID and certificate leaf = $SIGN_SHA1\"" >&2
  rm -rf "$APP"
  exit 1
fi

echo "==> Done: $APP"
