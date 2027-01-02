"""A made-up iPhone for the device tests. It answers like the real developer services, with known values.

Every service gets a port of its own. The list is printed as `name=port` lines, then READY.
Say `quiet`, `drop`, `deny` or `odd` on standard input to make it misbehave, `newer` to make it answer like the
newest iOS where that is different, and `ok` to end that.
`tell jit` prints what the debugger was asked to do, and so on for everything in STATE.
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
PROCESSES = [
    {"pid": 0, "name": "kernel_task", "isApplication": False}, {"pid": 41, "name": "locationd", "isApplication": False},
    {"pid": 310, "name": "MobileSafari", "realAppName": "/Applications/MobileSafari.app/MobileSafari", "isApplication": True},
    {"pid": 420, "name": "Kite", "realAppName": "/private/var/containers/Bundle/Application/A1/Kite.app/Kite", "isApplication": True},
]
# What the taps say about them. A real iPhone has around 600, most of them asleep.
MEASURED = {pid: {"pid": pid, "name": name, "cpuUsage": usage, "physFootprint": memory} for pid, name, usage, memory in [
    (0, "kernel_task", 11.5, 30_000_000), (310, "MobileSafari", 84.0, 412_000_000), (420, "Kite", 24.0, 1_500_000_000),
    (41, "locationd", None, 9_000_000), *((1_000 + n, f"daemon-with-a-long-name-{n}", 0.01, 2_000_000 + n) for n in range(600))]}
PNG = bytes.fromhex("89504e470d0a1a0a0000000d4948445200000001000000010804000000b51c0c020000000b4944415478da63fcff1f0003030200efbfa7db0000000049454e44ae426082")
LAYOUT = [[["com.apple.mobilesafari"], [{"displayIdentifier": "com.example.kite", "displayName": "Kite"}, {"displayName": "Games", "listType": "folder", "iconLists": [[{"displayIdentifier": "com.example.dice"}]]}]]]
STATE = {"layout": [[{"displayIdentifier": "com.apple.mobilesafari"}], [{"displayIdentifier": "com.example.kite"}, {"displayName": "Games", "listType": "folder", "iconLists": [[{"displayIdentifier": "com.example.dice"}]]}]], "unlimited": [], "running": list(PROCESSES), "beats": 0, "jit": {}}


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


async def pcapd(link):
    def packet(pid, command, data, io=1):
        header = struct.pack(">IBIBHBIII", 95, 2, len(data), 6, 0, io, 2, 14, 0) + b"en0".ljust(16, b"\0")
        header += struct.pack("<I", pid) + command.encode().ljust(17, b"\0") + struct.pack(">I", 0) + struct.pack("<I", pid) + command.encode().ljust(17, b"\0")
        now = time.time()
        header += struct.pack(">II", int(now), int(now % 1 * 1e6))
        return header + data
    ethernet = bytes.fromhex("0011223344556677889900aa0800")
    def tcp(source, target, port, payload):
        ip = struct.pack(">BBHHHBBH4s4s", 0x45, 0, 40 + len(payload), 1, 0, 64, 6, 0, bytes(source), bytes(target))
        return ethernet + ip + struct.pack(">HHIIBBHHH", 50_000, port, 1, 1, 0x50, 0x18, 65_535, 0, 0) + payload
    while True:
        if MOOD["now"] == "drop":
            return
        for data in (packet(420, "Kite", tcp((192, 168, 1, 24), (93, 184, 216, 34), 443, b"x" * 40)),
                     packet(310, "MobileSafari", tcp((192, 168, 1, 24), (1, 1, 1, 1), 443, b"y" * 400), 0)):
            await link.write(data)
        await asyncio.sleep(0.05)


async def lockdown(link):
    while True:
        request = await link.read()
        key = request.get("Key")
        await link.write({"Request": request["Request"], "Value": LOCKDOWN.get(key) if key else LOCKDOWN})


async def heartbeat(link):
    while True:
        await link.write({"Interval": 1, "SupportsSleepyTime": True})
        assert (await link.read())["Command"] == "Polo"
        STATE["beats"] += 1
        await asyncio.sleep(0.05)


# MARK: Apple's debugserver, which speaks GDB

def little(value):
    return struct.pack("<Q", value).hex()


async def debugserver(reader, writer):
    """Has one app that asks for a page of its own, puts code there, and then lets the debugger go."""
    story = STATE["jit"] = {"attached": None, "left": False, "pages": [], "answer": None, "keeps": False, "sums": True}
    needs_plus, page = True, 0x105000000

    def stop(command, size, place):
        registers = {"00": 0, "01": size, "10": command, "20": place}
        return "T05thread:2203;" + "".join(f"{name}:{little(value)};" for name, value in registers.items()) + "metype:6;"

    stops = iter([stop(1, 0x104000, 0x4000), stop(0, 0, 0x5000)])
    while True:
        if (await reader.readexactly(1)) != b"$":
            continue
        text = (await reader.readuntil(b"#"))[:-1].decode()
        given = (await reader.readexactly(2)).decode()
        if given != f"{sum(text.encode()) % 256:02x}":
            story["sums"] = False
        if text == "QStartNoAckMode":
            answer = "OK"
        elif text == "QSetDetachOnError:1":
            story["keeps"], answer = True, "OK"
        elif text.startswith("vAttach;"):
            story["attached"] = int(text[8:], 16)
            answer = "E96" if MOOD["now"] == "deny" else "T11thread:2203;"
        elif text == "c":
            answer = "X09" if MOOD["now"] == "odd" else next(stops, "X09")
        elif text.startswith("m"):
            answer = "a0013ed4"  # brk #0xf00d
        elif text.startswith("_M"):
            answer = f"{page:x}"
        elif text.startswith("M"):
            place, rest = text[1:].split(",")
            story["pages"].append(int(place, 16))
            answer = "OK" if rest == "1:69" else "E01"
        elif text.startswith("P"):
            if text.startswith("P0="):
                story["answer"] = text[3:19]
            answer = "OK"
        elif text == "D":
            story["left"], answer = True, "OK"
        else:
            answer = ""
        writer.write((b"+" if needs_plus else b"") + b"$" + answer.encode() + b"#" + f"{sum(answer.encode()) % 256:02x}".encode())
        if text == "QStartNoAckMode":
            needs_plus = False
        await writer.drain()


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
            "runningProcesses": STATE["running"],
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

    async def networking(self, channel, number, selector, _):
        if selector != "startMonitoring":
            return
        def address(*ip, port):
            return struct.pack(">BBH4B8x", 16, 2, port, *ip)
        mine = address(192, 168, 1, 24, port=50_000)
        self.send(channel, [0, [4, "en0"]])
        self.send(channel, [0, [9, "utun5"]])
        self.send(channel, [1, [mine, address(93, 184, 216, 34, port=443), 4, 420, 131_072, 0, 1, 1]])
        self.send(channel, [1, [mine, address(1, 1, 1, 1, port=443), 4, 310, 131_072, 0, 2, 1]])
        self.send(channel, [1, [address(10, 7, 1, 1, port=50_001), address(10, 7, 0, 1, port=49_152), 9, 999, 131_072, 0, 3, 1]])
        sent = {"n": 0}
        def update():
            sent["n"] += 1
            self.send(channel, [2, [10, 1_000 * sent["n"], 5, 500, 0, 0, 0, 10, 12, 1, 0]])
            self.send(channel, [2, [1, 200, 1, 100, 0, 0, 0, 10, 12, 2, 0]])
        self.repeat(0.1, update)

    async def processcontrol(self, channel, number, selector, arguments):
        if selector.startswith("launchSuspended"):
            # Apps that run already come to the front with the number they have.
            name = APPS[unarchive(arguments[1])]["CFBundleExecutable"]
            known = [x["pid"] for x in STATE["running"] if x["name"] == name]
            if not known:
                STATE["running"] = STATE["running"] + [{"pid": 777, "name": name, "isApplication": True}]
            self.send(channel, (known or [777])[0], answering=number, kind=3)
        elif selector == "killPid:":
            pid = plistlib.loads(arguments[0])["$objects"][1] if isinstance(arguments[0], bytes) else arguments[0]
            STATE["running"] = [x for x in STATE["running"] if x["pid"] != pid]
        elif selector == "requestDisableMemoryLimitsForPid:":
            STATE["unlimited"].append(arguments[0])
            self.send(channel, MOOD["now"] != "deny", answering=number, kind=3)

    def stop(self):
        for job in self.jobs:
            job.cancel()


# MARK: starting everything

PLIST_SERVICES = {
    "com.apple.mobile.diagnostics_relay.shim.remote": diagnostics, "com.apple.springboardservices.shim.remote": springboard,
    "com.apple.mobile.lockdown.remote.trusted": lockdown,
    "com.apple.mobile.installation_proxy.shim.remote": installation, "com.apple.os_trace_relay.shim.remote": os_trace,
    "com.apple.pcapd.shim.remote": pcapd, "com.apple.mobile.heartbeat.shim.remote": heartbeat,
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

    async def serve_debugger(reader, writer):
        try:
            await debugserver(reader, writer)
        except (asyncio.IncompleteReadError, ConnectionError):
            pass
        finally:
            writer.close()

    services["com.apple.internal.dt.remote.debugproxy"] = serve_debugger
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
        if line == "ok":
            STATE["running"], STATE["unlimited"] = list(PROCESSES), []
        MOOD["now"] = line
        print(f"mood {line}", flush=True)


asyncio.run(main())
