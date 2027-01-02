#!/bin/bash
# Runs the device tests on Linux, as root. FAKEPHONE is where libfakephone.a was built.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=${OUT:-build/device-tests}
mkdir -p "$OUT"
"${SWIFTC:-swiftc}" -g ${SANITIZE:+-sanitize=$SANITIZE} -o "$OUT/run" \
  -I Tests/Device/fakephone -I Pocketknife/idevice \
  Tests/Device/*.swift \
  Pocketknife/Device/{Plist,Tunnel+Services,SharedTunnel,LiveFeed,InstalledApp,Permission,IconFeed,ProcessName}.swift Pocketknife/Connection/LinkError.swift \
  Pocketknife/Tools/Battery/Battery{Reading,Feed}.swift Pocketknife/Tools/Performance/ProcessLoad.swift \
  Pocketknife/Tools/Console/{LogLine,LogBook}.swift Pocketknife/Tools/Traffic/{ProxyRequest,AgentName,TrafficLog,Trackers}.swift \
  Pocketknife/Tools/Metadata/{HiddenDetail,ZipArchive,OfficeCleaner,MP3Cleaner,PDFNotes,PhotoNotes}.swift \
  Pocketknife/Tools/Cards/Wallet/{DER,PassCertificate,PassRequest,PassFile}.swift \
  Pocketknife/Tools/HomeScreen/{HomeLayout,SavedLayouts}.swift Pocketknife/Tools/Permissions/PrivacyReport.swift \
  Pocketknife/Tools/Saver/{MediaLink,FoundMedia}.swift Pocketknife/Tools/Stories/StoryFeed.swift Pocketknife/Tools/Blocker/BlockProfile.swift Pocketknife/Tools/Wifi/NetworkMath.swift \
  -L "${FAKEPHONE:-Tests/FakePhone/target/release}" -lfakephone -lm -lpthread -ldl
python3 Tests/Tools/make-documents.py build/documents stored
DOCUMENTS=build/documents "$OUT/run" "$@"
