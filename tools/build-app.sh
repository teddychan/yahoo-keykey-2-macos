#!/bin/bash
# Build "Yahoo! KeyKey 2" (YahooKeyKey2.app) headlessly with swiftc, assemble the .app
# bundle, ad-hoc sign it.
#
# This is a deliberate deviation from the plan's "create the Xcode project in the IDE"
# step: we cannot drive the Xcode GUI, so we compile and assemble the bundle by hand.
# The artifact is identical in shape to what Xcode would produce: an LSUIElement IMK
# host app containing the engine, data.txt, and the IMK Info.plist.
#
# Requires: swiftc (Xcode toolchain), codesign, plutil. Produces ./build/YahooKeyKey2.app.
#
# This is the RELEASE build (release.yml runs it). The local Debug build, "Yahoo KeyKey 2
# Debug.app", is tools/build-debug.sh, a SwiftPM build the bot guards let a bot run; they refuse
# this script's raw swiftc, and its helpers' git fetch/checkout and tar.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="$ROOT/build"
if [[ -n "${KEYKEY_DEBUG_ID:-}" ]]; then
  echo "error: KEYKEY_DEBUG_ID is gone; build the Debug IME with tools/build-debug.sh (or tools/run-debug.sh)" >&2
  exit 1
fi
APP_BUNDLE_NAME="YahooKeyKey2"
APP="$BUILD/${APP_BUNDLE_NAME}.app"
ENGINE_SRC="$ROOT/Packages/KeyKeyEngine/Sources/KeyKeyEngine"
APP_SRC="$ROOT/App"
MODULE_DIR="$BUILD/modules"
EXECUTABLE_NAME="YahooKeyKey2"
ENTITLEMENTS="$APP_SRC/YahooKeyKey2.entitlements"
SPARKLE_CACHE="$ROOT/build/sparkle"
# Pinned DragonKit checkout. Cloned under vendor/ (see the adoption notes) at the tag in
# DRAGONKIT_TAG below — that assignment is the pin, so it is not repeated here. Its SwiftPM
# build produces the DragonKit / DragonKitUpdates modules and the DragonKit resource bundle.
# Never copied into App/ sources.
KIT_DIR="$ROOT/vendor/dragon-kit"

SDK=$(xcrun --sdk macosx --show-sdk-path)
# Apple Silicon only: pin the target to arm64 regardless of the build host's
# architecture. Yahoo! KeyKey 2 does not ship an Intel (x86_64) slice. macOS 26 minimum.
TARGET="arm64-apple-macosx26.0"

# Optimization. swiftc defaults to -Onone, so until now every build — including the notarized
# release, which comes through this same script — shipped the engine and the app UNOPTIMIZED,
# inside a process attached to every app that takes keyboard input. Measured on the bundled 五代
# table (arm64, Xcode 26.6), -Onone vs -O: Cangjie table parse 73 -> 34 ms, 速成 table derive
# 78 -> 8 ms, 2000 速成 compositions 21 -> 2 ms. The local Debug build (tools/build-debug.sh) stays
# at -Onone so the debugger is usable (and so assert/precondition survive into the build tested).
OPT="-O"

# Optional: regenerate the bundled LM (Resources/data.txt) first. A clean checkout omits
# data.txt by design; pass --build-lm to generate it via tools/build-lm.sh before building.
if [[ "${1:-}" == "--build-lm" ]]; then
  echo "==> Building language model (data.txt)"
  /bin/bash "$ROOT/tools/build-lm.sh"
fi

echo "==> Ensuring Sparkle is vendored"
/bin/bash "$ROOT/tools/fetch-sparkle.sh"

echo "==> Cleaning previous build"
rm -rf "$APP" "$MODULE_DIR"
mkdir -p "$MODULE_DIR"

echo "==> Compiling KeyKeyEngine module"
# Build the engine as a static library + .swiftmodule so the app can `import KeyKeyEngine`.
SDKROOT="$SDK" swiftc \
  -emit-library -static -emit-module \
  -module-name KeyKeyEngine \
  -emit-module-path "$MODULE_DIR/KeyKeyEngine.swiftmodule" \
  -o "$MODULE_DIR/libKeyKeyEngine.a" \
  -target "$TARGET" \
  -swift-version 5 "$OPT" \
  "$ENGINE_SRC"/*.swift

echo "==> Building DragonKit (SwiftPM, release) in pinned checkout"
# swift build produces the module .swiftmodules, the DragonKit resource bundle
# (DragonKit_DragonKit.bundle), and resolves Sparkle. It emits per-module object files (not a
# .a), so archive them into static libraries the app's swiftc link can consume. Uses the
# package's own tools version (6.1) — a separate compilation from the app's -swift-version 5.
# Clone the pinned tag on first use (e.g. a fresh CI checkout); vendor/ is gitignored, never
# committed. An existing checkout is reused only once it has been identified — the states and the
# reasoning live in tools/resolve-dragon-kit.sh, which is split out so
# tools/test-resolve-dragon-kit.sh can drive every one of them without a swiftc build.
# DRAGONKIT_TAG stays HERE: the propagation SOP and .github/workflows/tests.yml both read the pin
# out of this file.
DRAGONKIT_TAG="v4.5.1"
DRAGONKIT_URL="https://github.com/teddychan/dragon-kit"
/bin/bash "$ROOT/tools/resolve-dragon-kit.sh" "$KIT_DIR" "$DRAGONKIT_TAG" "$DRAGONKIT_URL"
swift build --package-path="$KIT_DIR" -c release
KIT_REL=$(swift build --package-path="$KIT_DIR" -c release --show-bin-path)
# SwiftPM's output layout moved: on the pre-xcbuild build system the .swiftmodules sit in a
# Modules/ subdirectory of the bin path, and on the current one (Xcode 26 / Swift 6.4) they sit in
# the bin path itself. Try the old location first so the pinned CI toolchain is unaffected, and
# fall back — a developer on a newer Xcode otherwise gets "no such module 'DragonKit'" from the
# App compile below, with nothing to say the cause is a directory that moved.
KIT_MODULES="$KIT_REL/Modules"
[ -d "$KIT_MODULES" ] || KIT_MODULES="$KIT_REL"
KIT_BUNDLE="$KIT_REL/DragonKit_DragonKit.bundle"

echo "==> Archiving DragonKit object files into static libs"
# Same layout move as KIT_MODULES above, and the per-module objects are what it scattered: the old
# build system left them in "<bin path>/<module>.build", the current one under
# ".build/out/Intermediates.noindex/<module>.build" — and for some modules not at all, emitting a
# single merged "<bin path>/<module>.o" instead. Take whichever of the three this toolchain
# produced, oldest layout first, and fail loudly rather than handing libtool an empty list (which
# prints its usage and exits 0-ish, so the real error surfaces much later as a link failure).
for module in DragonKit DragonKitUpdates; do
  objects=$(find "$KIT_REL/$module.build/" -name '*.o' 2>/dev/null || true)
  if [ -z "$objects" ]; then
    objects=$(find "$KIT_DIR/.build/out/Intermediates.noindex/$module.build/" -name '*.o' 2>/dev/null || true)
  fi
  if [ -z "$objects" ] && [ -f "$KIT_REL/$module.o" ]; then
    objects="$KIT_REL/$module.o"
  fi
  if [ -z "$objects" ]; then
    echo "ERROR: no object files for $module under $KIT_REL or $KIT_DIR/.build/out" >&2
    exit 1
  fi
  printf '%s\n' "$objects" | tee "$MODULE_DIR/$module.objects" >/dev/null
  libtool -static -o "$MODULE_DIR/lib$module.a" -filelist "$MODULE_DIR/$module.objects"
done

echo "==> Compiling App against KeyKeyEngine + DragonKit"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# DragonKitUpdates imports Sparkle; the app already vendors Sparkle.framework (2.9.0) via
# fetch-sparkle.sh, so both the app and DragonKitUpdates link that ONE framework — no second
# Sparkle copy. -I picks up the DragonKit/DragonKitUpdates .swiftmodules; SwiftUI/AppKit come
# from the SDK.
SDKROOT="$SDK" swiftc \
  -o "$APP/Contents/MacOS/$EXECUTABLE_NAME" \
  -target "$TARGET" \
  -swift-version 5 "$OPT" \
  -I "$MODULE_DIR" -L "$MODULE_DIR" -lKeyKeyEngine \
  -I"$KIT_MODULES" \
  -lDragonKit -lDragonKitUpdates \
  -framework InputMethodKit -framework Cocoa \
  -F "$SPARKLE_CACHE" -framework Sparkle \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  "$APP_SRC"/main.swift "$APP_SRC"/InputController.swift "$APP_SRC"/KeyEventPolicy.swift "$APP_SRC"/SharedResources.swift "$APP_SRC"/InputEngine.swift "$APP_SRC"/InputMethodModule.swift "$APP_SRC"/CandidateWindow.swift "$APP_SRC"/Preferences.swift "$APP_SRC"/SettingsModel.swift "$APP_SRC"/GeneralPane.swift "$APP_SRC"/AboutConfig.swift "$APP_SRC"/WhatsNewConfig.swift "$APP_SRC"/AppMenuController.swift "$APP_SRC"/SystemInstall.swift "$APP_SRC"/UserPhraseFile.swift

echo "==> Checking the binary leaves out the Debug-only 聯想 phrase file"
# My own 聯想 phrases (issue #188) compiles only with -D KEYKEY_USER_PHRASES, which this script
# never passes: it stays out of every release until the owner has tested it by hand. Prove it is
# out. The feature's load log line keeps the marker in any binary it is compiled into, and its
# preference key and Settings string keys are literals long enough to be stored as strings.
# tools/build-debug.sh checks the opposite, and UserPhraseFileTests keeps these names the app's.
USER_PHRASES_MARKER="KEYKEY_USER_PHRASES_COMPILED_IN"
USER_PHRASES_PREFERENCE_KEY="userPhrasesOnlyEnabled"
USER_PHRASES_STRING_KEY="keykey.general.userPhrases"
BINARY_STRINGS=$(strings -a "$APP/Contents/MacOS/$EXECUTABLE_NAME")
# A string every build has, so an empty or unreadable listing can't pass the check below.
if [[ "$BINARY_STRINGS" != *"keykey.general.associatedPhrases"* ]]; then
  echo "ERROR: could not read the strings in $APP/Contents/MacOS/$EXECUTABLE_NAME" >&2
  rm -rf "$APP"
  exit 1
fi
for name in "$USER_PHRASES_MARKER" "$USER_PHRASES_PREFERENCE_KEY" "$USER_PHRASES_STRING_KEY"; do
  if [[ "$BINARY_STRINGS" == *"$name"* ]]; then
    echo "ERROR: the release binary contains \"$name\": the Debug-only 聯想 phrase file was compiled in" >&2
    rm -rf "$APP"
    exit 1
  fi
done

echo "==> Assembling Info.plist (resolving \${EXECUTABLE_NAME})"
cp "$APP_SRC/Info.plist" "$APP/Contents/Info.plist"
sed -i '' "s/\${EXECUTABLE_NAME}/$EXECUTABLE_NAME/g" "$APP/Contents/Info.plist"
# Stamp the build number from the git commit count (shared Dragon-App convention). The committed
# CFBundleVersion is an inert placeholder; the real, monotonically-increasing number is set here so
# About shows "<short> (<build>)" and each build differs. Falls back to 1 outside a git checkout.
BUILD_NUM=$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || echo 1)
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUM" "$APP/Contents/Info.plist"
# Stamp the commit's own datetime beside the count, so both halves of About's
# "v2.11.0 (812) · 2026-Aug-08 09:14:07 UTC" describe the same commit. DragonAbout reads this key;
# without it the line silently drops the timestamp. Committer date (%cI), not author date, so a
# rebase cannot leave it pointing at an earlier moment. Set-then-Add because the key is absent
# from the committed template but present on a rebuild into an existing bundle.
COMMIT_DATE=$(git -C "$ROOT" log -1 --format=%cI 2>/dev/null || true)
if [ -n "$COMMIT_DATE" ]; then
  /usr/libexec/PlistBuddy -c "Set :DragonCommitDate $COMMIT_DATE" "$APP/Contents/Info.plist" 2>/dev/null \
    || /usr/libexec/PlistBuddy -c "Add :DragonCommitDate string $COMMIT_DATE" "$APP/Contents/Info.plist"
fi
plutil -lint "$APP/Contents/Info.plist"

echo "==> Copying bundled LM (data.txt)"
if [ ! -f "$ROOT/Resources/data.txt" ]; then
  echo "ERROR: Resources/data.txt missing; run tools/build-lm.sh first" >&2
  exit 1
fi
cp "$ROOT/Resources/data.txt" "$APP/Contents/Resources/data.txt"

echo "==> Copying bundled Cangjie table (cangjie.txt)"
if [ ! -f "$ROOT/Resources/cangjie.txt" ]; then
  echo "ERROR: Resources/cangjie.txt missing" >&2
  exit 1
fi
cp "$ROOT/Resources/cangjie.txt" "$APP/Contents/Resources/cangjie.txt"

echo "==> Copying Yahoo! KeyKey 三代 tables (cangjie-yahoo.txt, simplex-yahoo.txt)"
for f in cangjie-yahoo.txt simplex-yahoo.txt; do
  if [ ! -f "$ROOT/Resources/$f" ]; then
    echo "ERROR: Resources/$f missing" >&2
    exit 1
  fi
  cp "$ROOT/Resources/$f" "$APP/Contents/Resources/$f"
done

echo "==> Copying bundled Pinyin map (pinyin-zhuyin.txt)"
if [ ! -f "$ROOT/Resources/pinyin-zhuyin.txt" ]; then
  echo "ERROR: Resources/pinyin-zhuyin.txt missing; run tools/build-pinyin-map.py first" >&2
  exit 1
fi
cp "$ROOT/Resources/pinyin-zhuyin.txt" "$APP/Contents/Resources/pinyin-zhuyin.txt"

echo "==> Copying bundled 注音 (ㄅ半) table (zhuyin-yahoo.txt)"
if [ ! -f "$ROOT/Resources/zhuyin-yahoo.txt" ]; then
  echo "ERROR: Resources/zhuyin-yahoo.txt missing; run tools/build-zhuyin-table.py first" >&2
  exit 1
fi
cp "$ROOT/Resources/zhuyin-yahoo.txt" "$APP/Contents/Resources/zhuyin-yahoo.txt"

echo "==> Copying bundled Han-conversion table (opencc-TSCharacters.txt)"
if [ ! -f "$ROOT/Packages/KeyKeyEngine/Resources/opencc-TSCharacters.txt" ]; then
  echo "ERROR: Packages/KeyKeyEngine/Resources/opencc-TSCharacters.txt missing" >&2
  exit 1
fi
cp "$ROOT/Packages/KeyKeyEngine/Resources/opencc-TSCharacters.txt" "$APP/Contents/Resources/opencc-TSCharacters.txt"

echo "==> Copying app icon (AppIcon.icns)"
if [ ! -f "$APP_SRC/AppIcon.icns" ]; then
  echo "ERROR: App/AppIcon.icns missing; run tools/make-icon.sh first" >&2
  exit 1
fi
cp "$APP_SRC/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

echo "==> Copying input-mode icons (YahooKeyKey.tiff + @2x)"
for tiff in "$APP_SRC/YahooKeyKey.tiff" "$APP_SRC/YahooKeyKey@2x.tiff"; do
  if [ ! -f "$tiff" ]; then
    echo "ERROR: $(basename "$tiff") missing; run tools/make-icon.sh first" >&2
    exit 1
  fi
  cp "$tiff" "$APP/Contents/Resources/"
done

echo "==> Copying localized strings (.lproj)"
for lproj in "$APP_SRC"/*.lproj; do
  [ -d "$lproj" ] && cp -R "$lproj" "$APP/Contents/Resources/"
done

echo "==> Copying DragonKit resource bundle (DragonKit_DragonKit.bundle)"
# DragonKit resolves its own localized strings from Contents/Resources/DragonKit_DragonKit.bundle
# at runtime (see DragonKitResources). swift build produced it in the pinned checkout's bin dir.
if [ ! -d "$KIT_BUNDLE" ]; then
  echo "ERROR: DragonKit_DragonKit.bundle missing at $KIT_BUNDLE" >&2
  exit 1
fi
rm -rf "$APP/Contents/Resources/DragonKit_DragonKit.bundle"
cp -R "$KIT_BUNDLE" "$APP/Contents/Resources/DragonKit_DragonKit.bundle"

echo "==> Embedding Sparkle.framework"
mkdir -p "$APP/Contents/Frameworks"
rm -rf "$APP/Contents/Frameworks/Sparkle.framework"
cp -R "$SPARKLE_CACHE/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
chmod -R u+w "$APP/Contents/Frameworks/Sparkle.framework"

echo "==> Code-signing Sparkle inside-out, then the app (ad-hoc)"
SPARKLE_FW="$APP/Contents/Frameworks/Sparkle.framework"
SPARKLE_V=$(/bin/ls -d "$SPARKLE_FW"/Versions/* | grep -v '/Current$' | head -1)
# No hardened runtime here: ad-hoc code has no Team ID, so its library validation refuses the
# ad-hoc Sparkle and the app dies at launch. Releases re-sign with the Developer ID and the runtime.
for item in "$SPARKLE_V"/XPCServices/*.xpc "$SPARKLE_V/Autoupdate" "$SPARKLE_V/Updater.app"; do
  [ -e "$item" ] && codesign --force -s - "$item"
done
codesign --force -s - "$SPARKLE_FW"
# Sign the app last. No --deep: nested code (Sparkle) is already signed above.
codesign --force --entitlements "$ENTITLEMENTS" -s - "$APP"
codesign -dv "$APP"

echo "==> Done: $APP"
