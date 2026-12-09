#!/usr/bin/env python3
"""Prints the pairing file for the iPhone connected to this Mac (from usbmuxd, no root needed).

Pyd's Apps tab uses it to reach the iPhone's own lockdownd through LocalDevVPN, like SideStore's pairing file.
  pyd-pairing.py            write the pairing plist (with UDID) to stdout
  pyd-pairing.py --udid     print only the UDID
Exits 2 when no iPhone is connected over USB.
"""
import plistlib
import socket
import struct
import sys


def mux(msg):
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(5)
    s.connect("/var/run/usbmuxd")
    body = plistlib.dumps({"ClientVersionString": "iphone-sideload", "ProgName": "iphone-sideload", **msg})
    s.sendall(struct.pack("<IIII", 16 + len(body), 1, 8, 1) + body)
    hdr = b""
    while len(hdr) < 16:
        hdr += s.recv(16 - len(hdr)) or sys.exit("usbmuxd closed the connection")
    n = struct.unpack("<IIII", hdr)[0] - 16
    data = b""
    while len(data) < n:
        data += s.recv(n - len(data)) or sys.exit("usbmuxd closed the connection")
    s.close()
    return plistlib.loads(data)


devices = [d["Properties"] for d in mux({"MessageType": "ListDevices"}).get("DeviceList", [])]
usb = [d for d in devices if d.get("ConnectionType") == "USB"] or devices
if not usb:
    sys.exit(2)
udid = usb[0]["SerialNumber"]
if "--udid" in sys.argv:
    print(udid)
    sys.exit(0)
rec = mux({"MessageType": "ReadPairRecord", "PairRecordID": udid}).get("PairRecordData")
if not rec:
    sys.exit(f"usbmuxd has no pair record for {udid}: trust this Mac on the iPhone first")
p = plistlib.loads(rec)
p["UDID"] = udid
sys.stdout.buffer.write(plistlib.dumps(p))
