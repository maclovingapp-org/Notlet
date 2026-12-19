#!/bin/bash
# Cuts a Notlet release. Local only: never pushes, never uploads.
#
#   Scripts/release.sh [major|minor|patch] [--install] [--no-bump]
#
#   1. Bumps VERSION (default: patch). --no-bump releases the current VERSION as-is.
#   2. Prepends a dated CHANGELOG.md section built from the git log since the last tag
#      (skipped if the section already exists).
#   3. Commits and tags v<version> locally.
#   4. Archives the Release build and exports dist/Notlet-<version>.app and .zip.
#      The build number is stamped automatically (YYYYMMDDHHMM, see Scripts/compute_version.sh).
#   5. --install: replaces /Applications/Notlet.app and launches it.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
source Scripts/lib_version.sh

PART="patch"; INSTALL=0; BUMP=1
for arg in "$@"; do
  case "$arg" in
    major|minor|patch) PART="$arg" ;;
    --install) INSTALL=1 ;;
    --no-bump) BUMP=0 ;;
    *) echo "usage: $0 [major|minor|patch] [--install] [--no-bump]" >&2; exit 2 ;;
  esac
done

if [[ -n "$(git status --porcelain)" ]]; then
  echo "error: working tree has uncommitted changes — commit or stash them first." >&2
  exit 1
fi

CURRENT="$(tr -d '[:space:]' < VERSION)"
if [[ $BUMP == 1 ]]; then NEW="$(bump_version "$CURRENT" "$PART")"; else NEW="$CURRENT"; fi
TAG="v$NEW"
if git rev-parse -q --verify "refs/tags/$TAG" > /dev/null; then
  echo "error: tag $TAG already exists." >&2
  exit 1
fi
echo "Releasing Notlet $NEW (was $CURRENT)"
echo "$NEW" > VERSION

# CHANGELOG: prepend "## [NEW] - DATE" with commit subjects since the last tag.
if ! grep -q "^## \[$NEW\]" CHANGELOG.md; then
  LAST_TAG="$(git describe --tags --abbrev=0 2>/dev/null || true)"
  RANGE="${LAST_TAG:+$LAST_TAG..}HEAD"
  NOTES="$(git log --no-merges --pretty='- %s' "$RANGE" | grep -v -E '^- (Release v|Merge )' || true)"
  [[ -z "$NOTES" ]] && NOTES="- Maintenance release."
  python3 - "$NEW" "$(date +%Y-%m-%d)" "$NOTES" <<'PY'
import sys
new, date, notes = sys.argv[1], sys.argv[2], sys.argv[3]
path = "CHANGELOG.md"
text = open(path, encoding="utf-8").read()
head, sep, rest = text.partition("\n## ")
section = f"## [{new}] - {date}\n\n{notes}\n\n"
out = head.rstrip() + "\n\n" + section + (("## " + rest) if sep else "")
open(path, "w", encoding="utf-8").write(out)
PY
fi

git add VERSION CHANGELOG.md
git commit -q -m "Release $TAG" || true
git tag -a "$TAG" -m "Notlet $NEW"

ARCHIVE="$ROOT/build/archive/Notlet-$NEW.xcarchive"
rm -rf "$ARCHIVE"
xcodebuild -project Notlet.xcodeproj -scheme Notlet -configuration Release -derivedDataPath "$ROOT/build/release" \
  -destination 'generic/platform=macOS' -archivePath "$ARCHIVE" archive | grep -E "warning:|error:|ARCHIVE (SUCCEEDED|FAILED)" | grep -v "^    " || true
APP_IN_ARCHIVE="$ARCHIVE/Products/Applications/Notlet.app"
[[ -d "$APP_IN_ARCHIVE" ]] || { echo "error: archive failed" >&2; exit 1; }

mkdir -p dist
rm -rf "dist/Notlet-$NEW.app" "dist/Notlet-$NEW.zip"
ditto "$APP_IN_ARCHIVE" "dist/Notlet-$NEW.app"
codesign --verify --deep --strict "dist/Notlet-$NEW.app"
( cd dist && ditto -c -k --sequesterRsrc --keepParent "Notlet-$NEW.app" "Notlet-$NEW.zip" )
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "dist/Notlet-$NEW.app/Contents/Info.plist")"
echo "Built dist/Notlet-$NEW.app ($NEW, build $BUILD) and dist/Notlet-$NEW.zip"

if [[ $INSTALL == 1 ]]; then
  pkill -x Notlet || true
  sleep 1
  rm -rf /Applications/Notlet.app
  ditto "dist/Notlet-$NEW.app" /Applications/Notlet.app
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/Notlet.app
  open /Applications/Notlet.app
  echo "Installed /Applications/Notlet.app and launched it."
fi
echo "Done. Nothing was pushed — publish the tag yourself when ready: git push origin $TAG"
