# Aqara Camera E1 — fully local in Home Assistant (no cloud)

Root the **Aqara Camera E1** (CH-C01E / `lumi.camera.acn006`, SigmaStar Infinity6E, firmware 4.5.20_0020) and control
everything from Home Assistant over MQTT — **pan/tilt, auto-tracking, privacy, night vision, LED, presets** — with the
camera's internet access blocked. Video goes to HA via local RTSP and can be re-exported to Apple Home with HomeKit Secure Video.

> ⚠️ Rooting flashes a modified rootfs over the camera's own. You can brick the device and you **will void the warranty**.
> **Make a full flash backup first** (`scripts/mtd_backup.sh`) — the `FAC` partition (Wi-Fi MAC + RF calibration) is unique per
> device and cannot be regenerated if lost.
>
> **No soldering is required to flash.** The install uses the camera's own solderless **SD-card recovery mode** (hold reset at
> power-on). A 3.3 V USB-serial on the UART header is *optional* — only a recovery/debug lifeline if a flash goes wrong.
>
> **No Aqara firmware is committed to this repository.** `scripts/fetch_blobs.sh` pulls it from public sources, verified by MD5
> (see [Firmware & AI model](#firmware--ai-model)).

## What you get in Home Assistant
MQTT-discovered device **"Aqara Camera E1"**:

| Entity | Type | Notes |
|---|---|---|
| Pan / Tilt | number | absolute degrees (pan −170..170, tilt −15..52) |
| Up / Down / Left / Right | button | 15° nudges |
| Recalibrate | button | re-home the motors |
| Auto tracking | switch | stock person tracking, works offline |
| Person detection | switch | OFF also disables tracking |
| Privacy mode | switch | stops stream + AI, optional privacy position, restores position afterwards |
| Privacy position | select | Stay / Lens down / Preset 1–4 |
| Night vision | select | Auto / On / Off (direct to vidicond, applies live) |
| Status LED | switch | |
| Go to / Save preset 1–4 | button | stored in `/data/ptz/presets` |
| Moving | binary_sensor | ON while a bridge move runs (+12 s) — used to suppress self-triggered motion |
| Telnet | switch | root shell on port 23; auto re-opens if the broker is unreachable ~10 min |

## How it works
```
 HA (Mosquitto) ◄──MQTT──► ptz_bridge.sh (on camera, /data/ptz)
                                ├─ motorctl3 ──ioctl──► /dev/mi_motor        (pan/tilt)
                                ├─ aibus ──► /tmp/miio_agent.socket           (arm tracking offline)
                                ├─ aibus ──► /tmp/vidicond.socket             (night vision / ISP)
                                ├─ asetprop persist.app.*                     (privacy, person detection, tracking)
                                └─ gpio45 sysfs                               (status LED)
 Stock /etc/init.d/S90app ──► /data/scripts/post_init.sh ──► starts fw_manager + bridge (+ telnetd)
```
Because the hook lives in writable `/data`, the bridge also survives stock firmware updates. The bridge sets the clock itself
(router NTP or HA's HTTP `Date` header), because the stock `ai` refuses to move or report people without a valid time.

Full technical details (ioctl ABI, bus messages, partition map, dead ends): **[docs/hardware-reference.md](docs/hardware-reference.md)**.

## Firmware & AI model
Nothing proprietary is stored here. Both binaries are public and are fetched on demand, pinned by MD5, by
`scripts/fetch_blobs.sh` into `blobs/` (gitignored):

| File | Purpose | Source | MD5 |
|---|---|---|---|
| stock OTA `4.5.20_0020` | holds the `rootfs.bin` you build the mod from | [absent42/Aqara-Firmware-Archive](https://github.com/absent42/Aqara-Firmware-Archive) (GitHub, anonymous) | `a22216a432d80e2b0b5b89872be1e088` |
| AI model `3.6.0` | restores offline auto-tracking (`/res/encModels`) | Aqara public CDN (`cdn.aqara.com`, the URL the camera logs during an AI OTA) | `64d553fd06fc794feb6d7b151efb9b84` |

Both download without any Aqara account or token. The AI model is optional — it is only needed for stock auto-tracking, and
can alternatively be delivered once by the Aqara cloud (see Notes). Run:
```sh
./scripts/fetch_blobs.sh        # -> blobs/firmware_4.5.20_0020.bin, blobs/model_3.6.0.bin
```

## Repository layout
| Path | Purpose |
|---|---|
| `camera/ptz_bridge.sh` | MQTT ↔ camera bridge with HA discovery (runs on the camera) |
| `camera/post_init.sh` | boot hook → `/data/scripts/post_init.sh` |
| `camera/install_ptz.sh` | installer/updater, run on the camera |
| `camera/mqtt.conf.example` | broker settings template |
| `src/motorctl3.c` | `/dev/mi_motor` tool (init / stop / pos / goto / status) |
| `src/aibus.c` | client for the Lumi unix-socket message bus |
| `src/legacy/` | earlier motor tool iterations (kept for reference) |
| `build_tools.sh` | cross-compiles `src/*` to static ARMv7 in `bin/` (podman/docker) |
| `rootfs-mod/build_mod_rootfs.sh` | builds `rootfs.bin.mod` from a stock `rootfs.bin` (root shell, telnet, `/dev/ptmx`) |
| `scripts/fetch_blobs.sh` | downloads + MD5-verifies the stock firmware and AI model into `blobs/` |
| `scripts/mtd_backup.sh` | full NAND backup to SD (`nanddump`, all 13 partitions + SHA256SUMS) |
| `scripts/dev/` | probes and tests used during reverse engineering |
| `recon/` | network probes used before rooting (ports, RTSP auth) |
| `homeassistant/` | HA setup notes, automation and template helper |

## Installation (short version)
1. **Fetch the blobs**: `./scripts/fetch_blobs.sh` (stock firmware + AI model, verified by MD5).
2. **Build the modified rootfs**: extract `rootfs.bin` from the OTA (see *Firmware format* in the reference doc), then on a
   Linux box/container with `squashfs-tools`:
   `sudo rootfs-mod/build_mod_rootfs.sh rootfs.bin rootfs.bin.mod`.
3. **Flash via SD (no soldering)**: put the mod on a FAT32 card as `rootfs.bin`, hold the reset button while powering on.
   **Do it twice** (A/B slots).
4. **Backup**: telnet in, put `scripts/mtd_backup.sh` on the SD card, run it, copy the result off the card.
5. **Broker**: create a Mosquitto login, `cp camera/mqtt.conf.example camera/mqtt.conf` and fill it in.
6. **Build tools**: `./build_tools.sh`.
7. **Install**: in the repo root run `python3 -m http.server 8000`, then on the camera:
   ```sh
   wget -O /tmp/i.sh http://<HOST_IP>:8000/camera/install_ptz.sh && sh /tmp/i.sh <HOST_IP> autostart
   ```
8. **Block the camera's internet** in your router. Follow `homeassistant/setup.md` for video, HomeKit and automations.

> **Optional UART lifeline:** a 3.3 V USB-serial on RX/TX/GND (115200 8N1, pad location in the reference doc) lets you watch
> U-Boot and recover a bad flash. Not needed for a normal install — SD recovery works even from a bootloop.

**Kill switches:** `touch /data/ptz/DISABLED` (bridge off) · `rm /data/scripts/post_init.sh` (fully stock boot) · UART always works.

## Notes
- Auto-tracking needs the AI model package "algorithm 3.6.0" in `/res/encModels`. Either `fetch_blobs.sh` it and push it to the
  camera (`wget` to `/tmp/lumi_fw_ai.bin`, then `ai_upgrade.sh`), or let the camera receive that AI-only OTA once from the Aqara
  cloud and then block it again.
- RTSP `admin/123456` only exists while `persist.app.debug_log=true` (set by the mod).
- Never run two `ai` processes and never `killall -9 ai` (IPU deadlock until reboot).

## Disclaimer
Independent research project, not affiliated with Aqara/Lumi. Use at your own risk.

## License
[MIT](LICENSE). Applies to the code and docs in this repository only — no Aqara firmware is included.
