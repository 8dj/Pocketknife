#!/bin/bash
# Looks at the Dynamic Island on iOS 27, with or without the part that draws it: island-27.sh with|without
PART=DerivedData/Build/Products/Debug-iphonesimulator/Pocketknife.app/PlugIns/PocketknifeActivity.appex
if [ "$1" = without ]; then
  mv "$PART" island.appex || exit 1
  TEST=testThereIsNoEmptyIslandWithoutItsPart
else
  [ -d "$PART" ] || mv island.appex "$PART" || exit 1
  TEST=testTheIslandShowsTheCode
fi
Tests/Tools/with-limit.sh 420 "$1.log" xcodebuild test-without-building \
  -project Pocketknife.xcodeproj -scheme Pocketknife -derivedDataPath DerivedData -destination "id=$SIM" \
  -test-timeouts-enabled YES -maximum-test-execution-time-allowance 240 \
  -only-testing:AppTests/IslandPartTests -only-testing:ScreenTests/IslandTests/$TEST
grep -E "error:|Test Case|ISLAND|\*\*|Ended after" "$1.log" || tail -40 "$1.log"
# Every test has to be there, and none may have failed.
grep -q "$TEST]' passed" "$1.log" && ! grep -qE "^Test Case .* failed|error: -\[" "$1.log"
