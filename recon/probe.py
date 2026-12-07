#!/usr/bin/env python3
"""Probe the Aqara Camera E1's open ports. Run on your Mac:  python3 probe.py > probe_out.txt"""
import socket, sys, binascii

if len(sys.argv) < 2:
    sys.exit(f"error: missing camera IP address\nusage: {sys.argv[0]} <CAMERA_IP>")
H = sys.argv[1]

def talk(port, data, timeout=3):
    s = socket.create_connection((H, port), timeout=timeout)
    s.settimeout(timeout)
    out = b""
    try:
        if data: s.sendall(data)
        while len(out) < 8192:
            chunk = s.recv(4096)
            if not chunk: break
            out += chunk
    except socket.timeout:
        pass
    finally:
        s.close()
    return out

print("=== RTSP :8554 ===")
paths = ["", "/", "/live", "/live/ch00_0", "/live/ch00_1", "/stream", "/ch0", "/ch1",
         "/360p", "/720p", "/1080p", "/1296p", "/main", "/sub", "/video", "/h264",
         "/unicast", "/av0_0", "/11", "/12", "/onvif1", "/live0", "/live1", "/cam/realmonitor"]
for p in paths:
    url = f"rtsp://{H}:8554{p}"
    req = (f"DESCRIBE {url} RTSP/1.0\r\nCSeq: 2\r\nAccept: application/sdp\r\n"
           f"User-Agent: probe\r\n\r\n").encode()
    try:
        r = talk(8554, req, 2)
        first = r.split(b"\r\n", 1)[0].decode(errors="replace")
        print(f"{p or '(empty)':22} -> {first}")
        if b" 200 " in r[:20] or b"WWW-Authenticate" in r:
            print(r.decode(errors="replace"))
    except Exception as e:
        print(f"{p:22} -> ERR {e}")

print("\n=== Raw banners / responses ===")
probes = {
    "empty": b"",
    "newline": b"\r\n\r\n",
    "http": f"GET / HTTP/1.1\r\nHost: {H}\r\n\r\n".encode(),
    "feef-echo": bytes.fromhex("feef02000103eeeb"),
    "json": b'{"cmd":"get"}\n',
}
for port in (25309, 40507, 54324):
    for name, data in probes.items():
        try:
            r = talk(port, data, 2)
            print(f"{port} {name:10} -> {len(r)}B {binascii.hexlify(r[:200]).decode()}  {r[:120]!r}")
        except Exception as e:
            print(f"{port} {name:10} -> ERR {e}")
