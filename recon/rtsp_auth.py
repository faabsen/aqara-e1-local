#!/usr/bin/env python3
"""Try a small list of typical RTSP credentials against the Aqara E1 (your own camera).

Does real RTSP Digest auth. A path that still returns 401 after we send credentials
means wrong password; anything else (200/404/454/...) means the password was ACCEPTED
(404 just means that path doesn't exist, but auth passed).

Usage:  python3 rtsp_auth.py [host]
"""
import socket, sys, hashlib, re, itertools, time

if len(sys.argv) < 2:
    sys.exit(f"error: missing camera IP address\nusage: {sys.argv[0]} <CAMERA_IP>")
H = sys.argv[1]
PORT = 8554
PATH = "/"  # auth is checked before the path, so one path is enough to test creds

USERS = ["admin", "root", "user", "aqara", "Admin", "guest"]
PASSWORDS = ["", "admin", "12345", "123456", "1234", "password", "aqara",
             "888888", "666666", "123456789", "root", "12345678", "camera",
             "admin123", "4321", "0000", "11111111", "system"]

def h(s): return hashlib.md5(s.encode()).hexdigest()

def send(sock, req):
    sock.sendall(req.encode())
    data = b""
    sock.settimeout(4)
    try:
        while len(data) < 8192:
            chunk = sock.recv(4096)
            if not chunk: break
            data += chunk
            if b"\r\n\r\n" in data: break
    except socket.timeout:
        pass
    return data.decode(errors="replace")

def parse_digest(resp):
    m = re.search(r'WWW-Authenticate:\s*Digest\s+(.*)', resp, re.I)
    if not m: return None
    params = dict(re.findall(r'(\w+)="?([^",]+)"?', m.group(1)))
    return params

def try_cred(user, pw):
    url = f"rtsp://{H}:{PORT}{PATH}"
    with socket.create_connection((H, PORT), timeout=4) as s:
        cseq = 1
        req = (f"DESCRIBE {url} RTSP/1.0\r\nCSeq: {cseq}\r\n"
               f"Accept: application/sdp\r\nUser-Agent: probe\r\n\r\n")
        resp = send(s, req)
        if "401" not in resp.split("\r\n", 1)[0]:
            return resp.split("\r\n", 1)[0], resp  # no auth needed?
        d = parse_digest(resp)
        if not d or "realm" not in d or "nonce" not in d:
            return "NO-DIGEST", resp
        realm, nonce = d["realm"], d["nonce"]
        ha1 = h(f"{user}:{realm}:{pw}")
        ha2 = h(f"DESCRIBE:{url}")
        response = h(f"{ha1}:{nonce}:{ha2}")
        cseq += 1
        auth = (f'Digest username="{user}", realm="{realm}", nonce="{nonce}", '
                f'uri="{url}", response="{response}"')
        req = (f"DESCRIBE {url} RTSP/1.0\r\nCSeq: {cseq}\r\n"
               f"Authorization: {auth}\r\nAccept: application/sdp\r\n"
               f"User-Agent: probe\r\n\r\n")
        resp = send(s, req)
        return resp.split("\r\n", 1)[0], resp

print(f"Testing {len(USERS)}x{len(PASSWORDS)} = {len(USERS)*len(PASSWORDS)} combos against {H}:{PORT}\n")
found = []
for user, pw in itertools.product(USERS, PASSWORDS):
    try:
        status, resp = try_cred(user, pw)
        ok = "401" not in status
        tag = "  <<< ACCEPTED" if ok else ""
        print(f"{user:8} / {pw or '(empty)':12} -> {status}{tag}")
        if ok:
            found.append((user, pw, status, resp))
        time.sleep(0.15)
    except Exception as e:
        print(f"{user:8} / {pw or '(empty)':12} -> ERR {e}")

print("\n=== RESULT ===")
if found:
    for user, pw, status, resp in found:
        print(f"ACCEPTED: {user} / {pw!r}  ({status})")
        print(resp)
else:
    print("No credential in the list was accepted.")
