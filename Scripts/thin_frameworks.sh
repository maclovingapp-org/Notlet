#!/bin/bash
# Notlet is Apple silicon only. Swift packages such as Sparkle ship Universal binaries, so this strips the
# Intel slices from everything embedded in Contents/Frameworks and re-signs it, innermost code first.
# Runs after the frameworks are embedded and before Xcode signs the app.
set -euo pipefail

FRAMEWORKS="${TARGET_BUILD_DIR}/${FRAMEWORKS_FOLDER_PATH}"
[[ -d "$FRAMEWORKS" ]] || exit 0

thinned=false
while IFS= read -r -d '' file; do
  archs=$(lipo -archs "$file" 2> /dev/null) || continue
  if [[ "$archs" != "arm64" && " $archs " == *" arm64 "* ]]; then
    lipo "$file" -thin arm64 -output "$file.thin"
    mv "$file.thin" "$file"
    thinned=true
  fi
done < <(find "$FRAMEWORKS" -type f -perm -u+x -print0)
$thinned || exit 0

identity="${EXPANDED_CODE_SIGN_IDENTITY:--}"
[[ -n "$identity" ]] || identity=-
sign() {
  codesign --force --sign "$identity" --preserve-metadata=identifier,entitlements,flags,runtime \
    $([[ "$identity" == - ]] || echo --timestamp=none) "$1"
}
# Deepest bundles first (XPC services, helper apps), then standalone tools beside a framework's binary
# (Sparkle's Autoupdate), then each framework itself.
while IFS= read -r -d '' bundle; do sign "$bundle"; done < <(
  find "$FRAMEWORKS" -depth \( -name '*.xpc' -o -name '*.app' \) -print0)
while IFS= read -r -d '' fw; do
  for version in "$fw"/Versions/*; do
    if [[ -L "$version" ]]; then continue; fi
    for tool in "$version"/*; do
      if [[ -f "$tool" && -x "$tool" && "$(basename "$tool")" != "$(basename "$fw" .framework)" ]]; then
        sign "$tool"
      fi
    done
  done
  sign "$fw"
done < <(find "$FRAMEWORKS" -depth -name '*.framework' -print0)
