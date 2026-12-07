#!/usr/bin/env python3
"""Deeper probe of Aqara E1 ports 25309 and 54324 (your own camera on your LAN)."""
import socket, sys, binascii, time

if len(sys.argv) < 2:
    sys.exit(f"error: missing camera IP address\nusage: {sys.argv[0]} <CAMERA_IP>")
H = sys.argv[1]

def talk(port, data, timeout=3, read_timeout=None):
    r = b""
    try:
        s = socket.create_connection((H, port), timeout=timeout)
        s.settimeout(read_timeout or timeout)
        if data:
            s.sendall(data)
        while len(r) < 16384:
            chunk = s.recv(4096)
            if not chunk:
                break
            r += chunk
        s.close()
    except Exception as e:
        return ("ERR", str(e))
    return ("OK", r)

def show(port, label, data, **kw):
    status, r = talk(port, data, **kw)
    if status == "ERR":
        print(f"{port} {label:18} -> ERR {r}")
    else:
        hx = binascii.hexlify(r[:120]).decode()
        print(f"{port} {label:18} -> {len(r):4d}B  {hx}")
    return r if status == "OK" else b""

FEEF = bytes.fromhex("feef02000103eeeb")

print("=== 54324 : FE EF binary protocol ===")
# The device sends feef02000103eeeb unsolicited-ish. Try varied frames.
frames = {
    "nothing":        b"",
    "lf":             b"\n",
    "feef-echo":      FEEF,
    "feef-hdr-only":  bytes.fromhex("feef"),
    "feef-0200":      bytes.fromhex("feef0200"),
    "feef-len0":      bytes.fromhex("feef0000"),
    "feef-ff":        bytes.fromhex("feef0200ffffffff"),
    "feef-0103-zero": bytes.fromhex("feef0200010300000000"),
    "feef-plus-json": FEEF + b'{"cmd":"get_prop"}',
    "feef-01":        bytes.fromhex("feef020001"),
    "two-feef":       FEEF + FEEF,
    "feef-0100":      bytes.fromhex("feef02000100eeeb"),
    "feef-0203":      bytes.fromhex("feef02000203eeeb"),
}
for label, fr in frames.items():
    show(54324, label, fr, timeout=3, read_timeout=3)
    time.sleep(0.1)

print("\n=== 54324 : read-after-connect (does it push data?) ===")
show(54324, "listen-5s", b"", timeout=3, read_timeout=5)

print("\n=== 25309 : silent port, try first-packets ===")
probes25 = {
    "nothing":   b"",
    "lf":        b"\n",
    "crlf":      b"\r\n\r\n",
    "feef":      FEEF,
    "http":      f"GET / HTTP/1.1\r\nHost: {H}\r\n\r\n".encode(),
    "options":   f"OPTIONS * RTSP/1.0\r\nCSeq: 1\r\n\r\n".encode(),
    "mqtt":      bytes.fromhex("101000044d51545404020000000474657374"),  # MQTT CONNECT
    "tls":       bytes.fromhex("160301002a0100002603015a"),            # TLS ClientHello start
    "json":      b'{"id":1,"method":"miIO.info"}\r\n',
    "2131":      bytes.fromhex("21310020ffffffffffffffff"),            # miio hello
    "zero4":     b"\x00\x00\x00\x00",
}
for label, fr in probes25.items():
    show(25309, label, fr, timeout=3, read_timeout=4)
    time.sleep(0.1)

print("\n=== 25309 : read-after-connect (does it push data?) ===")
show(25309, "listen-6s", b"", timeout=3, read_timeout=6)
