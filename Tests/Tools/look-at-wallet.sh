#!/bin/bash
# Opens Wallet's sheet with two cards in the Simulator and describes what is on screen. It needs $SIM and DerivedData.
TEST_RUNNER_WALLET_SHEET=1 Tests/Tools/with-limit.sh 240 wallet.log xcodebuild test-without-building \
  -project Pocketknife.xcodeproj -scheme Pocketknife -derivedDataPath DerivedData -destination "id=$SIM" \
  -only-testing:AppTests/WalletTests/testTheSheet &
RUNNING=$!
last=
while kill -0 $RUNNING 2>/dev/null; do
  sleep 3
  now=$(grep -aoE "WALLET SHEET [a-z]+ is (open|closed)" wallet.log 2>/dev/null | tail -1)
  # Every sheet once, a while after it opened.
  if [ "$now" != "$last" ]; then last=$now; case "$now" in *open)
    sleep 9
    echo "$now"
    perl -e 'alarm 30; exec @ARGV' xcrun simctl io "$SIM" screenshot --type=bmp wallet.bmp >/dev/null 2>&1 && python3 Tests/Tools/colors.py wallet.bmp;;
  esac; fi
done
grep -aE "error:|Test Case|WALLET|\*\*" wallet.log || tail -30 wallet.log
grep -q "testTheSheet]' passed" wallet.log
