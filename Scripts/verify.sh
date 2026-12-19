#!/bin/bash
# Builds Notlet (Release), runs the tests, launches the app with measurement on and prints the
# performance numbers from ARCHITECTURE.md §Performance.
#
#   Scripts/verify.sh            # build + shell tests + unit tests + 3 measured launches
#   Scripts/verify.sh --no-tests # skip the XCTest suite
#   Scripts/verify.sh --trace    # also record an Instruments "Logging" trace (os_signpost)
#
# Launch time is measured in-process from the kernel's process start time to the moment the
# status item exists (signpost "Launch", subsystem com.macloving.Notlet). Numbers are printed as
# "NOTLET_METRIC <name> <ms>". No network access; nothing is uploaded.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
DD="$ROOT/build/verify"
RUN_TESTS=1; TRACE=0
for arg in "$@"; do
  case "$arg" in --no-tests) RUN_TESTS=0 ;; --trace) TRACE=1 ;; esac
done

bold() { printf '\n\033[1m%s\033[0m\n' "$*"; }

bold "1. Versioning shell tests"
Scripts/tests/test_versioning.sh

bold "2. Release build (warnings are errors)"
xcodebuild -project Notlet.xcodeproj -scheme Notlet -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath "$DD" build \
  | grep -E "warning:|error:|BUILD (SUCCEEDED|FAILED)" | grep -v "^    " || true
APP="$DD/Build/Products/Release/Notlet.app"
[[ -d "$APP" ]] || { echo "build failed"; exit 1; }
echo "App size: $(du -sh "$APP" | cut -f1)   version: $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist") ($(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist"))"

if [[ $RUN_TESTS == 1 ]]; then
  bold "3. Unit tests"
  xcodebuild -project Notlet.xcodeproj -scheme Notlet -configuration Debug -derivedDataPath "$ROOT/build/verify-tests" \
    -only-testing:NotletTests test 2>&1 | grep -E "Test run with|✘" | grep -v linkd || true
fi

METRICS="$HOME/Library/Containers/com.macloving.Notlet/Data/tmp/notlet-metrics.txt"
measure() { # $1 = env assignments
  pkill -x Notlet 2>/dev/null || true; sleep 1
  rm -f "$METRICS"
  # shellcheck disable=SC2086
  open -n $1 "$APP" --args -onboardingCompleted YES -teamBannerDismissed YES
  for _ in $(seq 1 40); do grep -q "NOTLET_METRIC done" "$METRICS" 2>/dev/null && break; sleep 0.5; done
  cat "$METRICS" 2>/dev/null || echo "(no metrics)"
}

bold "4. Launch + panel (3 runs)   budgets: status item <400 ms, first open <150 ms, later opens <50 ms"
for run in 1 2 3; do echo "-- run $run"; measure "--env NOTLET_MEASURE=1"; done

bold "5. Text engine on a 20,000-word note   budget: keystroke <8.3 ms (120 Hz)"
measure "--env NOTLET_MEASURE=1 --env NOTLET_BENCH=1" | grep -E "bench|mainThread"

bold "6. Idle (panel hidden)   budget: 0.0% CPU, <60 MB"
pkill -x Notlet 2>/dev/null || true; sleep 1
open -n "$APP" --args -onboardingCompleted YES -teamBannerDismissed YES
sleep 8
PID="$(pgrep -x Notlet)"
top -l 4 -s 5 -pid "$PID" -stats pid,cpu,idlew,mem | grep -E "^ *$PID" | tail -3
pkill -x Notlet || true

if [[ $TRACE == 1 ]]; then
  bold "7. Instruments Logging trace (os_signpost)"
  OUT="$ROOT/build/verify/launch.trace"; rm -rf "$OUT"
  xcrun xctrace record --template Logging --time-limit 6s --output "$OUT" --launch -- "$APP/Contents/MacOS/Notlet" \
    -onboardingCompleted YES > /dev/null 2>&1 || echo "(xctrace could not launch the app; see README ▸ Measuring)"
  [[ -d "$OUT" ]] && xcrun xctrace export --input "$OUT" --xpath '/trace-toc/run/data/table[@schema="os-signpost"]' 2>/dev/null \
    | grep -oE 'Launch[^<]*' | head -5 || true
fi

bold "Machine"
sysctl -n machdep.cpu.brand_string; echo "$(( $(sysctl -n hw.memsize) / 1073741824 )) GB RAM · $(sw_vers -productName) $(sw_vers -productVersion) · load: $(uptime | sed 's/.*load averages: //')"
