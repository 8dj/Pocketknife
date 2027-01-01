"""Sets up a network tunnel shaped like LocalDevVPN's, so the tests can check that it is noticed.

The Simulator uses the Mac's network, so it sees this one. Needs root. Runs until it is stopped.
"""
import socket
import subprocess
import time

UTUN_OPT_IFNAME = 2

control = socket.socket(socket.PF_SYSTEM, socket.SOCK_DGRAM, socket.SYSPROTO_CONTROL)
control.connect("com.apple.net.utun_control")
name = control.getsockopt(socket.SYSPROTO_CONTROL, UTUN_OPT_IFNAME, 64).rstrip(b"\0").decode()
# LocalDevVPN's own address and the one it stands in for.
subprocess.run(["ifconfig", name, "inet", "10.7.1.1", "10.7.0.1", "netmask", "255.255.255.255", "up"], check=True)
print("up:", name, flush=True)
while True:
    time.sleep(60)
