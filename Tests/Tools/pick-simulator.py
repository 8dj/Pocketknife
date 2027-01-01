"""Prints the ID of a simulator: pick-simulator.py <iOS version> <iPhone name>. Reads `simctl list devices available -j`."""
import json, sys

version, name = sys.argv[1].replace(".", "-"), sys.argv[2]
devices = json.load(sys.stdin)["devices"]
found = [d["udid"] for runtime, phones in devices.items() if runtime.endswith("iOS-" + version) for d in phones if d["name"] == name]
if not found:
    sys.exit(f"No {name} with iOS {sys.argv[1]}, only: " + ", ".join(f"{d['name']} ({r.split('.')[-1]})" for r, p in devices.items() for d in p))
print(found[0])
