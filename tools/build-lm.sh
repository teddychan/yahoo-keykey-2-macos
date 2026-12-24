#!/bin/bash
# Rebuild the committed McBopomofo language model, Resources/data.txt, from its pinned upstream.
# Requires: git, python3, make. The result must match DATA_SHA256, so the file the tests read is
# the file the app ships; see Resources/MCBOPOMOFO-DATA-LICENSE.txt for source and license.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$ROOT/.lm-build"

# Pinned upstream revision for the bundled language-model data (supply-chain
# safety). REVIEW AND UPDATE THIS DELIBERATELY: bump it only after inspecting
# the upstream changes, since the resulting data.txt ships inside the app.
# Resolve the current HEAD with:
#   git ls-remote https://github.com/openvanilla/McBopomofo HEAD
MCBOPOMOFO_SHA="040097ebc32a6287e6c4d36ceab7c32fd1e1c2a2"
# SHA-256 of the data.txt that revision builds. To move to a new revision, change MCBOPOMOFO_SHA,
# run this script, put the hash it reports here, run it again, and commit Resources/data.txt.
DATA_SHA256="6831bf640cb30a7431bd0c8f2eb574bdce50938e86d52a868241086f8f5ce7d8"

mkdir -p "$WORK" "$ROOT/Resources"
if [ ! -d "$WORK/McBopomofo" ]; then
  git clone --depth 1 https://github.com/openvanilla/McBopomofo "$WORK/McBopomofo"
fi
git -C "$WORK/McBopomofo" fetch --depth 1 origin "$MCBOPOMOFO_SHA"
git -C "$WORK/McBopomofo" checkout --detach "$MCBOPOMOFO_SHA"
HEAD_SHA=$(git -C "$WORK/McBopomofo" rev-parse HEAD)
if [ "$HEAD_SHA" != "$MCBOPOMOFO_SHA" ]; then
  echo "ERROR: McBopomofo checkout is $HEAD_SHA, expected pinned $MCBOPOMOFO_SHA" >&2
  exit 1
fi
DATA_DIR="$WORK/McBopomofo/Source/Data"
make -C "$DATA_DIR"   # runs main_compiler.py -> data.txt
[ -s "$DATA_DIR/data.txt" ] || { echo "ERROR: make produced no data.txt (empty or missing)" >&2; exit 1; }
BUILT_SHA256=$(shasum -a 256 "$DATA_DIR/data.txt" | cut -d' ' -f1)
if [ "$BUILT_SHA256" != "$DATA_SHA256" ]; then
  echo "ERROR: built data.txt has SHA-256 $BUILT_SHA256, expected $DATA_SHA256" >&2
  exit 1
fi
cp "$DATA_DIR/data.txt" "$ROOT/Resources/data.txt"
LINES=$(cat "$ROOT/Resources/data.txt" | wc -l)
echo "Wrote $ROOT/Resources/data.txt ($LINES lines)"
