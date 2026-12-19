#!/bin/bash
# Writes the version computed by compute_version.sh into this target's built Info.plist.
# Runs as the last build phase of every product target, before code signing.
set -euo pipefail

ENV_FILE="${BUILD_DIR}/NotletVersion-${CONFIGURATION}.env"
if [[ ! -f "$ENV_FILE" ]]; then
  "${SRCROOT}/Scripts/compute_version.sh"
fi
# shellcheck disable=SC1090
source "$ENV_FILE"

PLIST="${TARGET_BUILD_DIR}/${INFOPLIST_PATH}"
PB=/usr/libexec/PlistBuddy
"$PB" -c "Set :CFBundleShortVersionString ${NOTLET_MARKETING_VERSION}" "$PLIST"
"$PB" -c "Set :CFBundleVersion ${NOTLET_BUILD_NUMBER}" "$PLIST"

# The app bundles the CHANGELOG section for its version as the "What's New" content.
if [[ "${WRAPPER_EXTENSION:-}" == "app" ]]; then
  WHATS_NEW="${BUILD_DIR}/NotletWhatsNew-${CONFIGURATION}.md"
  mkdir -p "${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"
  DEST="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/WhatsNew.md"
  if [[ -f "$WHATS_NEW" ]]; then cp "$WHATS_NEW" "$DEST"; else : > "$DEST"; fi
fi
echo "Stamped ${PRODUCT_NAME}: ${NOTLET_MARKETING_VERSION} (${NOTLET_BUILD_NUMBER})"
