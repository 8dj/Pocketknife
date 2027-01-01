#!/bin/bash
# Takes out the part that draws the Dynamic Island, like some signing apps do, and looks at what is left.
set -o pipefail
rm -r DerivedData/Build/Products/Debug-iphonesimulator/Pocketknife.app/PlugIns/PocketknifeActivity.appex || exit 1
xcrun simctl uninstall "$SIM" com.8dj.pocketknife
xcodebuild test-without-building \
  -project Pocketknife.xcodeproj -scheme Pocketknife -derivedDataPath DerivedData -destination "id=$SIM" \
  -test-timeouts-enabled YES -maximum-test-execution-time-allowance 240 \
  -only-testing:AppTests/IslandPartTests -only-testing:ScreenTests/IslandTests/testThereIsNoEmptyIslandWithoutItsPart 2>&1 \
  | tee without.log | grep --line-buffered -E "error:|Test Case|ISLAND|\*\*"
