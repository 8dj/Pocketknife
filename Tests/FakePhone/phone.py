"""A made-up iPhone for the device tests. It answers like the real developer services, with known values.

Every service gets a port of its own. The list is printed as `name=port` lines, then READY.
Say `quiet`, `drop`, `deny` or `odd` on standard input to make it misbehave, `newer` to make it answer like the
newest iOS where that is different, and `ok` to end that.
`tell layout` prints what the Home Screen looks like by now, and so on for everything in STATE.
"""
import asyncio
import json
import plistlib
import struct
import sys
import time
from plistlib import UID

MOOD = {"now": "ok"}

# The rows a real iPhone 16 Pro Max gives, cut down to what matters.
BATTERY = {
    "CurrentCapacity": 82, "MaxCapacity": 100, "IsCharging": True, "ExternalConnected": True, "FullyCharged": False,
    "NominalChargeCapacity": 4498, "AppleRawMaxCapacity": 4470, "AppleRawCurrentCapacity": 3670, "DesignCapacity": 4685,
    "CycleCount": 214, "Temperature": 3120, "Voltage": 4020, "InstantAmperage": 4450, "TimeRemaining": 41,
    "Serial": "F5D000000000000", "AdapterDetails": {"Watts": 20, "Voltage": 9000, "Current": 2220, "Description": "usb host", "IsWireless": False},
}
# The same on iOS 27.2, where some of it moved.
NEWER_BATTERY = {
    "IOPMPowerSource": {
        "Voltage": 4499, "InstantAmperage": 5, "CurrentCapacity": 100, "IsCharging": False, "ExternalConnected": True,
        "FullyCharged": True, "CycleCount": 1, "BatteryData": {"DesignCapacity": 4830, "FullChargeCapacity": 4650},
    },
    "AppleSmartBatteryPack": {"BatteryData": {"Temperature": 2669, "DesignCapacity": 1900}},
}
APPS = {
    "com.example.kite": {"CFBundleDisplayName": "Kite", "ApplicationType": "User", "CFBundleExecutable": "Kite",
                         "Path": "/private/var/containers/Bundle/Application/A1/Kite.app", "CFBundleShortVersionString": "3.1",
                         "SignerIdentity": "Apple Development: Someone", "Entitlements": {"get-task-allow": True},
                         "NSCameraUsageDescription": "For pictures", "NSContactsUsageDescription": "To find friends",
                         "NSLocationWhenInUseUsageDescription": "Weather", "UIBackgroundModes": ["audio", "location"],
                         "SKAdNetworkItems": [{"SKAdNetworkIdentifier": "abc.skadnetwork"}] * 40},
    "com.example.dice": {"CFBundleName": "Dice", "ApplicationType": "User", "CFBundleExecutable": "Dice",
                         "Path": "/private/var/containers/Bundle/Application/B2/Dice.app", "CFBundleShortVersionString": "1.0",
                         "SignerIdentity": "Apple iPhone OS Application Signing", "Entitlements": {}},
    "com.apple.mobilesafari": {"CFBundleDisplayName": "Safari", "ApplicationType": "System", "CFBundleExecutable": "MobileSafari",
                               "Path": "/Applications/MobileSafari.app"},
    "com.apple.hidden": {"CFBundleDisplayName": "Hidden", "ApplicationType": "Hidden", "CFBundleExecutable": "Hidden",
                         "SBAppTags": ["hidden"], "Path": "/Applications/Hidden.app"},
}
LOCKDOWN = {"ModelNumber": "MYW33", "RegionInfo": "LL/A", "HardwareModel": "D94AP", "BuildVersion": "24A348", "SerialNumber": "F0000000TEST",
            "FirmwareVersion": "iBoot-13822.1.2", "BasebandVersion": "2.40.01", "WiFiAddress": "a0:b1:c2:d3:e4:f5",
            "BluetoothAddress": "a0:b1:c2:d3:e4:f6", "ActivationState": "Activated", "UniqueChipID": 1234567890}
# What the taps say about them. A real iPhone has around 600, most of them asleep.
MEASURED = {pid: {"pid": pid, "name": name, "cpuUsage": usage, "physFootprint": memory} for pid, name, usage, memory in [
    (0, "kernel_task", 11.5, 30_000_000), (310, "MobileSafari", 84.0, 412_000_000), (420, "Kite", 24.0, 1_500_000_000),
    (41, "locationd", None, 9_000_000), *((1_000 + n, f"daemon-with-a-long-name-{n}", 0.01, 2_000_000 + n) for n in range(600))]}
PNG = bytes.fromhex("89504e470d0a1a0a0000000d4948445200000001000000010804000000b51c0c020000000b4944415478da63fcff1f0003030200efbfa7db0000000049454e44ae426082")
LAYOUT = [[["com.apple.mobilesafari"], [{"displayIdentifier": "com.example.kite", "displayName": "Kite"}, {"displayName": "Games", "listType": "folder", "iconLists": [[{"displayIdentifier": "com.example.dice"}]]}]]]
STATE = {"layout": [[{"displayIdentifier": "com.apple.mobilesafari"}], [{"displayIdentifier": "com.example.kite"}, {"displayName": "Games", "listType": "folder", "iconLists": [[{"displayIdentifier": "com.example.dice"}]]}]]}


# MARK: the older services, which speak property lists

class Plists:
    def __init__(self, reader, writer):
        self.reader, self.writer = reader, writer

    async def read(self):
        length, = struct.unpack(">I", await self.reader.readexactly(4))
        return plistlib.loads(await self.reader.readexactly(length))

    async def write(self, value):
        data = plistlib.dumps(value)
        self.writer.write(struct.pack(">I", len(data)) + data)
        await self.writer.drain()

    async def check_in(self):
        assert (await self.read())["Request"] == "RSDCheckin"
        await self.write({"Request": "RSDCheckin"})
        await self.write({"Request": "StartService"})


async def diagnostics(link):
    while True:
        request = await link.read()
        if request["Request"] == "Goodbye":
            return await link.write({"Status": "Success"})
        if MOOD["now"] == "deny":
            await link.write({"Status": "Failure"})
        elif MOOD["now"] == "newer":
            entry = NEWER_BATTERY.get(request.get("EntryClass"))
            await link.write({"Status": "Success", "Diagnostics": {"IORegistry": entry} if entry else {}})
        elif request.get("EntryClass") in ("IOPMPowerSource", "AppleSmartBattery") or request.get("EntryName") == "AppleSmartBattery":
            await link.write({"Status": "Success", "Diagnostics": {"IORegistry": BATTERY}})
        else:
            await link.write({"Status": "Success", "Diagnostics": {}})


async def springboard(link):
    while True:
        request = await link.read()
        if request["command"] == "getIconPNGData":
            await link.write({"pngData": PNG} if request["bundleId"] in APPS else {})
        elif request["command"] == "getIconState":
            await link.write(STATE["layout"])
        elif request["command"] == "setIconState":
            STATE["layout"] = request["iconState"]
            # Not even a property list, just the length of nothing.
            link.writer.write(struct.pack(">I", 0))
            await link.writer.drain()


async def installation(link):
    while True:
        request = await link.read()
        options = request.get("ClientOptions", {})
        kind, wanted = options.get("ApplicationType", "Any"), options.get("ReturnAttributes")
        apps = {k: {"CFBundleIdentifier": k, **v} for k, v in APPS.items() if kind == "Any" or v["ApplicationType"] == kind}
        if wanted:
            apps = {k: {a: v[a] for a in wanted if a in v} for k, v in apps.items()}
        if request["Command"] == "Lookup":
            await link.write({"LookupResult": apps, "Status": "Complete"})
        else:
            rows = list(apps.values())
            await link.write({"CurrentList": rows[:1], "Status": "BrowsingApplications"})
            await link.write({"CurrentList": rows[1:], "Status": "Complete"})


def log_entry(pid, level, process, image, message, subsystem="", category=""):
    def text(value):
        return value.encode() + b"\0"
    image, message = text(image), text(message)
    labels = (text(subsystem), text(category)) if subsystem else (b"", b"")
    now = time.time()
    head = struct.pack("<BII", 2, 8, 129) + struct.pack("<I", pid) + struct.pack("<Q", pid) + bytes(16) + bytes(18)
    head += struct.pack("<QI", int(now), int(now % 1 * 1e6)) + bytes(1) + bytes([level]) + bytes(38)
    head += struct.pack("<HIIII", len(image), len(message), 64, len(labels[0]), len(labels[1])) + bytes(4)
    body = head + text(process) + image + message + labels[0] + labels[1]
    return b"\x02" + struct.pack("<I", len(body)) + body


# Two records as real iPhones sent them, from the tests of pymobiledevice3: the start of an activity on iOS 27.0,
# and a message on iOS 27.4.
REAL_RECORDS = [bytes.fromhex(x) for x in (
    "020200000081000000f5000000f5000000000000001479ae4d23f432da85f682c2a31afb7f1700aa070100000000807308010000000080fe73cc6a00000000cef5030002011302fc06ed01"
    "c4af6d1b0a00000084500000000000001479ae4d23f432da85f682c2a31afb7f170015000000000000000000685c08000000000000002f7573722f6c6962657865632f6c6f636174696f6e"
    "64002f7573722f6c6962657865632f6c6f636174696f6e6400434c3a20496e636f6d696e67206d65737361676500",
    "020800000081000000260000002600000000000000912b09e66e2f3de1b9c92c687f68de321b007a050500000000800000000000000000d953296b0000000096d7060004022402b43c514a"
    "3c1da95ac1010000e1f9050000000000c3e6b7f190b0351385277fafab09efe746001200000038b003001700000008000000000000002f7573722f6c6962657865632f72756e6e696e6762"
    "6f61726464002f53797374656d2f4c6962726172792f507269766174654672616d65776f726b732f52756e6e696e67426f6172642e6672616d65776f726b2f52756e6e696e67426f617264"
    "0050726f63657373696e67206576656e747300636f6d2e6170706c652e72756e6e696e67626f6172640067656e6572616c00"
)]


async def os_trace(link):
    request = await link.read()
    assert request["Request"] == "StartActivity"
    link.writer.write(b"\x01")
    await link.write({"Status": "RequestSuccessful"})
    count = 0
    while True:
        if MOOD["now"] == "drop":
            return
        if MOOD["now"] != "quiet":
            if MOOD["now"] == "odd":
                # A zero byte inside a message, no message at all, and a level between the known ones.
                for entry in (log_entry(1, 0, "/a", "/b", "zero\0inside"), log_entry(1, 0, "/a", "/b", ""), log_entry(1, 3, "/a", "/b", "user action")):
                    link.writer.write(entry)
            for entry in (
                log_entry(420, 0, "/private/var/containers/Bundle/Application/A1/Kite.app/Kite", "/usr/lib/libobjc.A.dylib", f"Loaded level {count}", "com.example.kite", "game"),
                log_entry(41, 16, "/usr/libexec/locationd", "/usr/libexec/locationd", "Couldn’t get a fix é"),
                log_entry(0, 2, "/kernel", "/kernel", "debug line"),
                *(b"\x02" + struct.pack("<I", len(record)) + record for record in REAL_RECORDS),
            ):
                link.writer.write(entry)
            if count == 2:
                link.writer.write(log_entry(1, 0, "/a", "/b", "long" * 20_000, "com.example.long", "x"))
            count += 1
        await link.writer.drain()
        await asyncio.sleep(0.02)


async def lockdown(link):
    while True:
        request = await link.read()
        key = request.get("Key")
        await link.write({"Request": request["Request"], "Value": LOCKDOWN.get(key) if key else LOCKDOWN})


# MARK: the instruments service, which speaks DTX

class Measurement:
    """What the taps send. iOS puts every one of them into an object of its own."""

    def __init__(self, value, kind="DTSysmonTapMessage"):
        self.value, self.kind = value, kind


def archive(value):
    """NSKeyedArchiver, as far as it is needed here."""
    objects, classes = ["$null"], {}

    def add(item):
        objects.append(None)
        place = len(objects) - 1
        if item is None:
            # Lists can't hold nothing, so iOS puts this object in its place.
            objects[place] = {"$class": kind("NSNull")}
        elif isinstance(item, Measurement):
            objects[place] = {"DTTapMessagePlist": add(item.value), "$class": kind(item.kind, "DTTapMessage")}
        elif isinstance(item, (list, tuple)):
            objects[place] = {"NS.objects": [add(x) for x in item], "$class": kind("NSArray")}
        elif isinstance(item, dict):
            objects[place] = {"NS.keys": [add(k) for k in item], "NS.objects": [add(v) for v in item.values()], "$class": kind("NSDictionary")}
        elif isinstance(item, bytes):
            objects[place] = item
        else:
            objects[place] = item
        return UID(place)

    def kind(name, *parents):
        if name not in classes:
            objects.append({"$classname": name, "$classes": [name, *parents, "NSObject"]})
            classes[name] = UID(len(objects) - 1)
        return classes[name]

    top = add(value)
    return plistlib.dumps({"$version": 100_000, "$archiver": "NSKeyedArchiver", "$top": {"root": top}, "$objects": objects}, fmt=plistlib.FMT_BINARY)


def unarchive(data):
    """NSKeyedUnarchiver, as far as it is needed here."""
    plist = plistlib.loads(data)
    objects = plist["$objects"]

    def read(item):
        item = objects[item.data] if isinstance(item, UID) else item
        if not isinstance(item, dict):
            return None if item == "$null" else item
        values = [read(x) for x in item.get("NS.objects", [])]
        return dict(zip([read(x) for x in item["NS.keys"]], values)) if "NS.keys" in item else values

    return read(plist["$top"]["root"])


class DTX:
    def __init__(self, reader, writer):
        self.reader, self.writer = reader, writer
        self.names, self.jobs, self.number = {}, [], 1_000

    def send(self, channel, value=None, answering=None, kind=2, pieces=1, argument=None):
        payload = archive(value) if value is not None else b""
        aux = b""
        if argument is not None:
            data = archive(argument)
            aux = struct.pack("<III", 10, 2, len(data)) + data
            aux = struct.pack("<IIII", 0x1F0, 0, len(aux), 0) + aux
        body = struct.pack("<BBBBIII", kind, 0, 0, 0, len(aux), len(aux) + len(payload), 0) + aux + payload
        self.number += 1
        number, turn = (answering, 1) if answering is not None else (self.number, 0)
        wire = channel if turn else -channel
        def head(piece, count, length):
            return struct.pack("<IIHHIIIiI", 0x1F3D5B79, 32, piece, count, length, number, turn, wire, 0)
        if pieces == 1:
            self.writer.write(head(0, 1, len(body)) + body)
            return
        # Big messages come in several pieces, after one with only a header.
        size = len(body) // pieces + 1
        self.writer.write(head(0, pieces + 1, len(body)))
        for index in range(pieces):
            part = body[index * size:(index + 1) * size]
            self.writer.write(head(index + 1, pieces + 1, len(part)) + part)

    async def read(self):
        head = await self.reader.readexactly(32)
        _, _, _, _, length, number, _, channel, wants_reply = struct.unpack("<IIHHIIIiI", head)
        body = await self.reader.readexactly(length)
        _, aux_length, total = struct.unpack_from("<III", body)
        aux, payload = body[16:16 + aux_length], body[16 + aux_length:16 + total]
        return number, channel, bool(wants_reply), unarchive(payload) if payload else None, self.arguments(aux)

    @staticmethod
    def arguments(aux):
        values, at = [], 16
        while at + 4 <= len(aux):
            kind, = struct.unpack_from("<I", aux, at)
            at += 4
            if kind == 10:
                continue
            if kind in (1, 2):
                length, = struct.unpack_from("<I", aux, at)
                values.append(aux[at + 4:at + 4 + length])
                at += 4 + length
            elif kind == 3:
                values.append(struct.unpack_from("<I", aux, at)[0])
                at += 4
            else:
                values.append(struct.unpack_from("<d" if kind == 9 else "<q", aux, at)[0])
                at += 8
        return values

    async def run(self):
        # The iPhone speaks first and lists what it offers.
        self.send(0, "_notifyOfPublishedCapabilities:", argument={"com.apple.instruments.server.services.sysmontap": 7})
        while True:
            number, channel, wants_reply, selector, arguments = await self.read()
            if channel == 0:
                if selector == "_requestChannelWithCode:identifier:":
                    self.names[arguments[0]] = unarchive(arguments[1])
                    self.send(0, answering=number, kind=0)
                await self.writer.drain()
                continue
            name = self.names[channel].rsplit(".", 1)[-1]
            await getattr(self, name)(channel, number, selector, arguments)
            await self.writer.drain()

    def repeat(self, seconds, work):
        async def loop():
            try:
                while MOOD["now"] != "drop":
                    if MOOD["now"] != "quiet":
                        work()
                        await self.writer.drain()
                    await asyncio.sleep(seconds)
                self.writer.close()
            except (ConnectionError, asyncio.CancelledError):
                pass
        self.jobs.append(asyncio.create_task(loop()))

    async def deviceinfo(self, channel, number, selector, _):
        answers = {
            "sysmonProcessAttributes": list(next(iter(MEASURED.values()))) + ["memResidentSize", "threadCount"],
            "sysmonSystemAttributes": ["vmFreeCount", "vmUsedCount", "physMemSize", "vmCompressorPageCount"],
        }
        self.send(channel, answers.get(selector), answering=number, kind=3)

    async def sysmontap(self, channel, number, selector, arguments):
        if selector == "setConfig:":
            self.config = unarchive(arguments[0])
        if selector == "start":
            self.send(channel, Measurement({"k": 0, "tv": 65_536}))
            if not self.config["sysAttrs"]:
                return  # Nobody has seen an iPhone answer that, so this one doesn't either.
            system = {"CPUCount": 6, "EnabledCPUs": 6, "SystemCPUUsage": {"CPU_TotalLoad": 228.0}, "System": [1_000] * len(self.config["sysAttrs"]), "Type": 41}
            turn = {"n": 0}
            def measure():
                turn["n"] += 1
                # Usage is a difference, so the first time there is none.
                rows = {pid: [None if x == "cpuUsage" and turn["n"] == 1 else row.get(x) for x in self.config["procAttrs"]] for pid, row in MEASURED.items()}
                self.send(channel, Measurement([system]))
                self.send(channel, Measurement([{"Processes": rows, "Type": 5}]), pieces=3)
            self.repeat(0.1, measure)

    async def opengl(self, channel, number, selector, _):
        if selector == "startSamplingAtTimeInterval:":
            self.send(channel, answering=number, kind=3)
            self.repeat(0.1, lambda: self.send(channel, {"XRVideoCardRunTimeStamp": 1, "CoreAnimationFramesPerSecond": 60, "Alloc system memory": 1}))

    def stop(self):
        for job in self.jobs:
            job.cancel()


# MARK: starting everything

PLIST_SERVICES = {
    "com.apple.mobile.diagnostics_relay.shim.remote": diagnostics, "com.apple.springboardservices.shim.remote": springboard,
    "com.apple.mobile.lockdown.remote.trusted": lockdown,
    "com.apple.mobile.installation_proxy.shim.remote": installation, "com.apple.os_trace_relay.shim.remote": os_trace,
}


async def main():
    def serve_plists(service):
        async def accept(reader, writer):
            link = Plists(reader, writer)
            try:
                await link.check_in()
                await service(link)
            except (asyncio.IncompleteReadError, ConnectionError):
                pass
            finally:
                writer.close()
        return accept

    async def serve_dtx(reader, writer):
        dtx = DTX(reader, writer)
        try:
            await dtx.run()
        except (asyncio.IncompleteReadError, ConnectionError):
            pass
        finally:
            dtx.stop()
            writer.close()

    services = {name: serve_plists(service) for name, service in PLIST_SERVICES.items()}
    services["com.apple.instruments.dtservicehub"] = serve_dtx

    for name, accept in services.items():
        server = await asyncio.start_server(accept, "0.0.0.0", 0)
        print(f"{name}={server.sockets[0].getsockname()[1]}")
    print("READY", flush=True)

    loop = asyncio.get_running_loop()
    while line := await loop.run_in_executor(None, sys.stdin.readline):
        line = line.strip()
        if line.startswith("tell "):
            # What the tests want to know about things only the iPhone can see.
            print("told", json.dumps(STATE[line[5:]]), flush=True)
            continue
        MOOD["now"] = line
        print(f"mood {line}", flush=True)


asyncio.run(main())
