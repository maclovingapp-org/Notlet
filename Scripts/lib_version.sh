#!/bin/bash
# Shared helpers for release.sh and its tests.
bump_version() {
  local v="$1" part="${2:-patch}"
  IFS=. read -r major minor patch <<< "$v"
  case "$part" in
    major) echo "$((major + 1)).0.0" ;;
    minor) echo "$major.$((minor + 1)).0" ;;
    patch) echo "$major.$minor.$((patch + 1))" ;;
    *) echo "unknown part '$part'" >&2; return 1 ;;
  esac
}
