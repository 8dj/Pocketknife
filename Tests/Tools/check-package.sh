#!/bin/bash
# Looks into the app and both IPAs for what has to be there and what must not: check-package.sh <app>
APP=$1 problems=0
wrong() { echo "error: $1"; problems=1; }
info() { plutil -extract "$1" raw "$2/Info.plist"; }

echo "Version $(info CFBundleShortVersionString "$APP") ($(info CFBundleVersion "$APP")), iOS $(info MinimumOSVersion "$APP") or later, $(lipo -archs "$APP/Pocketknife")"
for file in Assets.car universal.js legacy.js maciOS.js Geode.js; do [ -e "$APP/$file" ] || wrong "$file is missing"; done
PART=$APP/PlugIns/PocketknifeActivity.appex
for key in CFBundleShortVersionString CFBundleVersion; do
  [ "$(info $key "$APP")" = "$(info $key "$PART")" ] || wrong "The part for the Dynamic Island has another $key, and iOS would refuse it"
done
case "$(info CFBundleIdentifier "$PART")" in "$(info CFBundleIdentifier "$APP")".*) ;; *) wrong "The part for the Dynamic Island doesn't belong to the app" ;; esac

# The made-up readings are only for the simulator.
for text in SimulatedPhone SimulatedPairing; do
  if strings -a "$APP/Pocketknife" | grep -qi "$text"; then wrong "Code for tests is in the app: $text"; fi
done
unzip -l Pocketknife-Full.ipa | grep -q "PocketknifeActivity.appex/PocketknifeActivity$" || wrong "The Full file has no part for the Dynamic Island"
if unzip -l Pocketknife-No-Widget.ipa | grep -q appex; then wrong "The No Widget file has one"; fi
if unzip -l Pocketknife-Full.ipa | grep -qE "xctest|\\.swift$|\\.DS_Store"; then wrong "There are files in it that nobody needs"; fi
exit $problems
