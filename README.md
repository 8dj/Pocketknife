# Pocketknife

A growing set of iPhone tools in one app. No jailbreak needed.

## Tools
- **Location changer**: pick a spot on the map and set it as your iPhone's location, or move along a route by walking, biking, driving or bus. Places and routes can be saved.

**Device**
- **Battery**: real health, charge cycles, temperature and charging speed
- **Performance**: processor, memory and frames, also over other apps in the Dynamic Island
- **Console**: the live system log, with search and filters
- **Checkup**: 12 short hardware tests, for buying or selling an iPhone
- **Diagnostics**: model and region, firmware, addresses, battery and more

**Network**
- **Wi-Fi check**: speed, delay, and who else is on your Wi-Fi
- **Ad blocker**: a DNS profile that blocks ads and trackers everywhere
- **App traffic**: which app talks to whom, right now
- **Packet capture**: every packet in a `.pcap` file for Wireshark

**Privacy**
- **Permissions**: what each app may ask for, and what it really did, from your App Privacy Report
- **Vault**: photos and files, encrypted and behind Face ID
- **Metadata**: what files say about you, and copies that don't

**Media**
- **Photo cleaner**: photos and videos without places, cameras and names
- **Icon saver**: app icons in full size
- **Media saver**: videos and pictures from links, and Instagram stories without being seen

**Customize**
- **Cards**: your picture as a card, with a double tap on the back of the iPhone
- **Dynamic Island**: a made-up delivery, ride, flight or song, a timer, a countdown or your own text
- **Home Screen**: saves the layout and puts it back

**Power user**
- **JIT**: for emulators and games that are made for it
- **RAM boost**: lifts the memory limit of an app

## Requirements
- iOS 17.4 or later
- Developer Mode turned on
- [LocalDevVPN](https://apps.apple.com/app/localdevvpn/id6755608044)
- A way to sign and install the app

## Pairing
- **iOS 27 and later**: the app pairs with your iPhone by itself. No computer needed.
- **iOS 26 and older**: make a Remote pairing file once with [idevice_pair](https://github.com/jkcoxson/idevice_pair/releases) on a computer, then choose it in the app.

## Building
There's no Xcode project in the repo. [XcodeGen](https://github.com/yonaskolb/XcodeGen) makes it from `project.yml`:

```sh
xcodegen generate
```

The library that talks to the iPhone is built from [idevice](https://github.com/jkcoxson/idevice) with a few changes of our own. This needs Rust:

```sh
Library/build.sh ios
```

Every push is also built by GitHub Actions, which makes two unsigned IPAs:
- **Full**: everything, including what shows in the Dynamic Island. Its widget extension must be signed too. Signing apps that leave extensions out also leave the Dynamic Island out.
- **No Widget**: shows the pairing code in a notification instead, and has nothing in the Dynamic Island. Easier to sign.

## Testing
`Tests/Device/run.sh` runs the code that talks to the iPhone against a made-up one, on Linux. GitHub Actions does that on every push, and runs the app in a simulator, where it makes its readings up.

## Status
Early development. Not tested on every iPhone or iOS version.

## Credits
Built on [RouteSim](https://github.com/funeralized/RouteSim) (MIT), [StikDebug](https://github.com/StikDebug/StikDebug) (AGPL-3.0, including its JIT scripts) and [idevice](https://github.com/jkcoxson/idevice) (MIT). Their licenses are in [Licenses](Licenses). [yt-dlp](https://github.com/yt-dlp/yt-dlp) showed how sites describe their videos.

## License
[AGPL-3.0](LICENSE)
