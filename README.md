# Pocketknife

A growing set of iPhone tools in one app. No jailbreak needed.

## Tools
- **Location changer**: pick a spot on the map and set it as your iPhone's location, or move along a route by walking, biking, driving or bus. Places and routes can be saved.
- More tools coming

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

Every push is also built by GitHub Actions, which makes two unsigned IPAs:
- **Full**: shows the pairing code in the Dynamic Island. It has a widget extension that must be signed too.
- **No Widget**: shows the code in a notification instead. Easier to sign.

## Status
Early development. Not tested on every iPhone or iOS version.

## Credits
Built on [RouteSim](https://github.com/funeralized/RouteSim) (MIT), [StikDebug](https://github.com/StikDebug/StikDebug) (AGPL-3.0) and [idevice](https://github.com/jkcoxson/idevice) (MIT). Their licenses are in [Licenses](Licenses).

## License
[AGPL-3.0](LICENSE)
