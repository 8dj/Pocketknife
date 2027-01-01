#!/bin/bash
# Takes out the part that draws the Dynamic Island, like some signing apps do, and looks at what is left.
rm -r DerivedData/Build/Products/Debug-iphonesimulator/Pocketknife.app/PlugIns/PocketknifeActivity.appex || exit 1
xcrun simctl uninstall "$SIM" com.8dj.pocketknife
Tests/Tools/with-limit.sh 480 without.log xcodebuild test-without-building \
  -project Pocketknife.xcodeproj -scheme Pocketknife -derivedDataPath DerivedData -destination "id=$SIM" \
  -test-timeouts-enabled YES -maximum-test-execution-time-allowance 240 \
  -only-testing:AppTests/IslandPartTests -only-testing:ScreenTests/IslandTests/testThereIsNoEmptyIslandWithoutItsPart
result=$?
grep -E "error:|Test Case|ISLAND|\*\*|Ended after" without.log || tail -40 without.log
exit $result
