#!/bin/bash
# Shell tests for compute_version.sh / stamp_version.sh. Run: Scripts/tests/test_versioning.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
check() { if [[ "$2" == "$3" ]]; then pass=$((pass+1)); else echo "FAIL: $1 — expected '$3', got '$2'"; fail=$((fail+1)); fi; }
match() { if [[ "$2" =~ $3 ]]; then pass=$((pass+1)); else echo "FAIL: $1 — '$2' !~ $3"; fail=$((fail+1)); fi; }

# Fixture project
mkdir -p "$TMP/src/Scripts" "$TMP/build"
cp "$ROOT/Scripts/compute_version.sh" "$ROOT/Scripts/stamp_version.sh" "$TMP/src/Scripts/"
echo "2.3.4" > "$TMP/src/VERSION"
printf '# Changelog\n\n## [2.3.4] - 2026-01-02\n\n- New thing.\n- Other thing.\n\n## [2.3.3] - 2025-12-01\n\n- Old.\n' > "$TMP/src/CHANGELOG.md"
git -C "$TMP/src" init -q && git -C "$TMP/src" add -A && git -C "$TMP/src" -c user.email=t@t -c user.name=t commit -qm init

# Release: marketing version from VERSION, build number YYYYMMDDHHMM from SOURCE_DATE_EPOCH (deterministic).
SRCROOT="$TMP/src" BUILD_DIR="$TMP/build" CONFIGURATION=Release SOURCE_DATE_EPOCH=1767225600 "$TMP/src/Scripts/compute_version.sh" > /dev/null
source "$TMP/build/NotletVersion-Release.env"
check "marketing version" "$NOTLET_MARKETING_VERSION" "2.3.4"
check "release build number" "$NOTLET_BUILD_NUMBER" "202601010000"
check "what's new extraction" "$(cat "$TMP/build/NotletWhatsNew-Release.md" | tr -d '\n')" "- New thing.- Other thing."

# Monotonic: a later timestamp gives a larger build number.
SRCROOT="$TMP/src" BUILD_DIR="$TMP/build" CONFIGURATION=Release SOURCE_DATE_EPOCH=1767225660 "$TMP/src/Scripts/compute_version.sh" > /dev/null
source "$TMP/build/NotletVersion-Release.env"
if (( NOTLET_BUILD_NUMBER > 202601010000 )); then pass=$((pass+1)); else echo "FAIL: build number not monotonic"; fail=$((fail+1)); fi

# Macloving release: MARKETING_VERSION and CURRENT_PROJECT_VERSION from release.sh win over VERSION and the timestamp.
SRCROOT="$TMP/src" BUILD_DIR="$TMP/build" CONFIGURATION=Release MARKETING_VERSION=2.3.4 CURRENT_PROJECT_VERSION=42 "$TMP/src/Scripts/compute_version.sh" > /dev/null
source "$TMP/build/NotletVersion-Release.env"
check "macloving build number" "$NOTLET_BUILD_NUMBER" "42"
check "macloving marketing version" "$NOTLET_MARKETING_VERSION" "2.3.4"
# Build 1 (an app's first Macloving release) is a real build number, not a placeholder.
SRCROOT="$TMP/src" BUILD_DIR="$TMP/build" CONFIGURATION=Release MARKETING_VERSION=2.3.4 CURRENT_PROJECT_VERSION=1 "$TMP/src/Scripts/compute_version.sh" > /dev/null
source "$TMP/build/NotletVersion-Release.env"
check "macloving build 1" "$NOTLET_BUILD_NUMBER" "1"
# The xcconfig placeholders (0.0.0, 0) don't count as overrides.
SRCROOT="$TMP/src" BUILD_DIR="$TMP/build" CONFIGURATION=Release MARKETING_VERSION=0.0.0 CURRENT_PROJECT_VERSION=0 SOURCE_DATE_EPOCH=1767225600 "$TMP/src/Scripts/compute_version.sh" > /dev/null
source "$TMP/build/NotletVersion-Release.env"
check "defaults ignored (version)" "$NOTLET_MARKETING_VERSION" "2.3.4"
check "defaults ignored (build)" "$NOTLET_BUILD_NUMBER" "202601010000"

# Debug: timestamp + commit count.
SRCROOT="$TMP/src" BUILD_DIR="$TMP/build" CONFIGURATION=Debug "$TMP/src/Scripts/compute_version.sh" > /dev/null
source "$TMP/build/NotletVersion-Debug.env"
match "debug build number" "$NOTLET_BUILD_NUMBER" '^[0-9]{12}\.1$'

# Invalid VERSION is rejected.
echo "1.0" > "$TMP/src/VERSION"
if SRCROOT="$TMP/src" BUILD_DIR="$TMP/build" CONFIGURATION=Release "$TMP/src/Scripts/compute_version.sh" > /dev/null 2>&1; then
  echo "FAIL: invalid VERSION accepted"; fail=$((fail+1)); else pass=$((pass+1)); fi
echo "2.3.4" > "$TMP/src/VERSION"

# Stamping writes both keys into an Info.plist.
mkdir -p "$TMP/out/X.app/Contents/Resources"
/usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string 0" -c "Add :CFBundleVersion string 0" "$TMP/out/X.app/Contents/Info.plist" > /dev/null
SRCROOT="$TMP/src" BUILD_DIR="$TMP/build" CONFIGURATION=Release TARGET_BUILD_DIR="$TMP/out" INFOPLIST_PATH="X.app/Contents/Info.plist" \
  WRAPPER_EXTENSION=app UNLOCALIZED_RESOURCES_FOLDER_PATH="X.app/Contents/Resources" PRODUCT_NAME=X "$TMP/src/Scripts/stamp_version.sh" > /dev/null
check "stamped short version" "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$TMP/out/X.app/Contents/Info.plist")" "2.3.4"
check "stamped build" "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$TMP/out/X.app/Contents/Info.plist")" "$(grep NOTLET_BUILD_NUMBER "$TMP/build/NotletVersion-Release.env" | cut -d= -f2)"
[[ -f "$TMP/out/X.app/Contents/Resources/WhatsNew.md" ]] && pass=$((pass+1)) || { echo "FAIL: WhatsNew.md not bundled"; fail=$((fail+1)); }

# release.sh bump logic (dry run on the fixture).
source "$ROOT/Scripts/lib_version.sh"
check "bump patch" "$(bump_version 1.2.3 patch)" "1.2.4"
check "bump minor" "$(bump_version 1.2.3 minor)" "1.3.0"
check "bump major" "$(bump_version 1.2.3 major)" "2.0.0"

echo "versioning tests: $pass passed, $fail failed"
[[ $fail -eq 0 ]]
