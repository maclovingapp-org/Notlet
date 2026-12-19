#!/bin/bash
# Computes Notlet's version numbers once per build and caches them for every target's stamp step,
# so the app and its widget extension always carry identical CFBundleVersion values.
#
#   MARKETING_VERSION  <- VERSION file (MAJOR.MINOR.PATCH)
#   Release build      <- YYYYMMDDHHMM (UTC), monotonically increasing
#   Debug build        <- YYYYMMDDHHMM.<n>, n = number of local commits (distinguishes dev builds)
#
# The Macloving release script passes MARKETING_VERSION (the tag) and CURRENT_PROJECT_VERSION (a build
# number from macloving.app that Sparkle compares); when they differ from the xcconfig placeholders
# (0.0.0 and 0) they win, build 1 included.
#
# Set SOURCE_DATE_EPOCH to make a build reproducible. No network access.
set -euo pipefail

SRC="${SRCROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
CONFIG="${CONFIGURATION:-Release}"
OUT_DIR="${BUILD_DIR:-$SRC/build}"
mkdir -p "$OUT_DIR"

VERSION="$(tr -d '[:space:]' < "$SRC/VERSION")"
if [[ -n "${MARKETING_VERSION:-}" && "$MARKETING_VERSION" != "0.0.0" ]]; then VERSION="$MARKETING_VERSION"; fi
if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-beta\.[0-9]+)?$ ]]; then
  echo "error: VERSION must be MAJOR.MINOR.PATCH, got '$VERSION'" >&2
  exit 1
fi

EPOCH="${SOURCE_DATE_EPOCH:-$(date -u +%s)}"
STAMP="$(date -u -r "$EPOCH" +%Y%m%d%H%M)"

if [[ -n "${CURRENT_PROJECT_VERSION:-}" && "$CURRENT_PROJECT_VERSION" != "0" ]]; then
  BUILD="$CURRENT_PROJECT_VERSION"
elif [[ "$CONFIG" == "Release" ]]; then
  BUILD="$STAMP"
else
  COUNT="$(git -C "$SRC" rev-list --count HEAD 2>/dev/null || echo 0)"
  BUILD="$STAMP.$COUNT"
fi

ENV_FILE="$OUT_DIR/NotletVersion-$CONFIG.env"
printf 'NOTLET_MARKETING_VERSION=%s\nNOTLET_BUILD_NUMBER=%s\n' "$VERSION" "$BUILD" > "$ENV_FILE"

# Extract the CHANGELOG section for this version; bundled as WhatsNew.md by stamp_version.sh.
awk -v ver="$VERSION" '
  /^## / { if (found) exit; if (index($0, "[" ver "]") || index($0, " " ver " ") || $0 ~ ("## " ver "$") || index($0, "## " ver " ")) { found = 1; next } }
  found { print }
' "$SRC/CHANGELOG.md" > "$OUT_DIR/NotletWhatsNew-$CONFIG.md" || true

echo "Notlet $VERSION ($BUILD) [$CONFIG]"
