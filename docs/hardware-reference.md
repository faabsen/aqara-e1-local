# Aqara Camera E1 (CH-C01E, lumi.camera.acn006) — Hardware, Firmware & Reverse-Engineering Notes

All findings are for firmware **4.5.20_0020** (the only version seen). Offsets/addresses refer to that build.

## Boards / UART
- Main board `YuYan-MAIN-01A-2`; junction board `YuYan-JB-01A-1` (USB-C, stepper H-bridges, speaker, reset button, LED).
- **UART** pads on the main board, bottom-left: **RX · TX · GND** (left → right). 115200 8N1, **3.3 V**, do not connect VCC.
  On macOS use `/dev/cu.usbserial-*` (not `tty.*`).

## SoC / flash / radio
- SigmaStar **Infinity6E** (`SSC012B-S01A`), Linux 4.9.84, U-Boot 2015.01.
- SPI NAND 128 MiB (ID `EF AA 21`), block 128 KiB, page 2048, OOB 64.
- Wi-Fi/BT: **BL616** over USB (no Ethernet). → OpenIPC is not a practical replacement (no BL616 driver, no `mi_motor`).

### MTD partitions
```
mtd0 IPL0 0xc0000 · mtd1 IPL_CUST0 0x60000 · mtd2 IPL_CUST1 0x60000 · mtd3 UBOOT0 0x60000 · mtd4 UBOOT1 0x60000
mtd5 ENV0 0x40000 · mtd6 KERNEL0 0x300000 · mtd7 KERNEL1 0x300000 · mtd8 ROOTFS0 0x1e00000 · mtd9 ROOTFS1 0x1e00000
mtd10 FAC 0x40000 (Wi-Fi MAC + RF calibration — unique per device, BACK IT UP)
mtd11 RES 0x2800000 · mtd12 UBI 0x1200000 (/data, /config, /misc)
```

## Network ports (stock + mod)
**8554** RTSP · **40507** HomeKit (HAP) · **25309** · **54324** Lumi local protocol · **5353** mDNS · **23** telnet (mod, switchable).

## Entry method (proven)
- **Hold reset at power-on → SD upgrade**: U-Boot loads `uboot.bin` / `linux.bin` / `rootfs.bin` from a FAT32 SD card
  (`do sdcard upgrade!!!`). Only CRC32 — no signature, no encryption. Works even in a bootloop.
- **`/etc/init.d/S90app` runs `/data/scripts/post_init.sh` if it exists** (otherwise `asetprop sys.camera_ptz_moving true; fw_manager.sh -r`).
  `/data` is writable UBI → hooks there survive firmware updates.
- Kernel modules are loaded in `/etc/init.d/S20drv` (stock order: `mi_keyboard` → `mi_motor`).

### A/B slot selection
`fw_upgrade` writes to the inactive slot and flips ENV0 vars `mtdnewest` / `mtdcrc32` / `mtdactsize`; identical images are skipped.
→ **Flash a modified rootfs in TWO reset-hold cycles** so both slots carry it. Keep a known-good `rootfs.bin.mod.STABLE`.

### `fw_manager.sh -r`
`persist.app.debug_log=true` → logs to `/tmp/mdlog.txt`, `/tmp/bmlog.txt`, `/tmp/aulog.txt` and starts `rtsp -u admin -p 123456`;
otherwise everything goes to `/dev/null` and `rtsp -a` (random credentials per start). Then `app_monitor.sh`.

### Root access problems solved (rootfs mod)
- `/etc/passwd` is a symlink to read-only `/res/passwd` → replaced with a real passwordless file.
- **No `/dev/ptmx`** → busybox telnetd accepts and immediately drops connections → `mknod /dev/ptmx c 5 2`.
- Stock `fw_manager.sh` disables the UART console (`/sys/class/tty/tty/enable`) → re-enabled; vendor app output redirected off the console.

## Firmware format
OTA `.bin` = `LMFW` header (104 B) + tar of `linux.bin` + `rootfs.bin`.
Each = 16 B Lumi header (`fwsslmrt`/…, CRC32, length) + payload. rootfs payload: squashfs, XZ, 128 KiB blocks.
DTB at decompressed-kernel offset 4525200.

## Motor control — `/dev/mi_motor` ioctl ABI (`mi_motor.ko`)
```c
struct mi_motor_msg    { int32 x, y, x_step, y_step, span_x, span_y; uint8 last_x_dir, last_y_dir; }; // 28 B
struct mi_motor_status { int32 h_active, h_direction, v_active, v_direction, x, y, x_step, y_step; }; // 32 B
```
| ioctl | nr | use |
|---|---|---|
| `0x00006D02` | 2 | INIT / re-home |
| `0x00006D08` | 8 | STOP (soft) |
| `0xC01C6D01` | 1 | **ABSOLUTE MOVE (async)**, app angles |
| `0xC01C6D05` | 5 | read position |
| `0xC0206D07` | 7 | status |
| `0xC0086D09` | 9 | restore saved position |
| `0xC01C6D0C` | 12 | SYNC backlash-compensated move (device step units, or angles if a step field == 360) |

- `span` = µs per half-step, 1000..10000 (stock 10080; 5000 works fine).
- App units = degrees. Pan device = 0.8 × app; device ranges pan ±140, tilt −12..41 (app tilt −15..52). +pan = image moves left.
- A move issued while another runs is a no-op.
- **The "buzz" bug:** early tools used nr12 with `x_step/y_step = 0` → every move targeted (0,0). The real move is nr1.
- `ai` restores the position from `persist.app.camera_ai_ptz_recall_post` (`"x:y"`) → the bridge writes it after each move.

## Local message bus & daemons
- **miio agent** `/tmp/miio_agent.socket` — AF_UNIX SOCK_SEQPACKET, NUL-terminated JSON. Commands: bind/register/perform/stare/sight.
  A second client cannot bind an already-bound address. `ai` = 4096, recorder = 1024.
- **Arm auto-tracking offline:**
  `{"method":"ai.event","params":{"name":"ai_write","value":{"res":"14.122.85","payload":{"value":1}}}}`.
  Tracking needs `persist.app.camera_ai_figure_active` **and** `..._figure_trace`. `ai` picks up the
  `persist.app.camera_ai_{figure,pet,voice,roaming}_trace` props live.
- **Clock:** `ai_check_sch` refuses moves while time < 2019-12-31, and person events are dropped unless
  `sys.timing_done=true` (normally set by ha_master after cloud time sync). Offline the bridge does NTP (router) or HA HTTP `Date`
  fallback, sets `sys.timing_done`, TZ `CET-1CEST,M3.5.0,M10.5.0/3`.
- **Person events** (`ai_report`, res `13.97.85`) are sent with `_to` ha_master → not observable by other bus clients.
  → A native "person detected" entity over the bus is not possible; the HomeKit motion sensor is used instead.
- **vidicond** `/tmp/vidicond.socket` (SOCK_SEQPACKET): `{"cmd":"commissioning","data":{"type":"isp","setting":{"ir_cut":N}}}`
  — ir_cut 0 = off, 1 = on, 2 = auto. Same message also takes mirror, flip, osd_format, shelter, pwrfreq, ldc, motion_*.
  `asetprop` of ha_master-owned settings has no runtime effect (ha_master only pushes its in-memory model); persist with
  `persist.app.camera_ir_cut` for the next boot.
- **Privacy:** `persist.app.camera_sleep=true` → rtsp/ai/recorder/webrtc/ppcs stop by themselves.
- **Status LED:** no `/sys/class/leds`; ha_master drives **gpio45 (blue)** via sysfs. OFF = `echo in > direction` (+ `persist.app.camera_no_led=true`),
  ON = `echo high > direction`. Other colours probably gpio44/46. gpio23/24 = IR-cut, gpio9 unknown output.
- **Auto-tracking AI model:** an outdated model in `/res` broke tracking; fixed by the cloud AI-only OTA "algorithm 3.6.0"
  (installs to `/res/encModels`). After that, everything works with the camera's internet blocked.

### ha_master RE pointers
Settings model: +0x215 ldc, +0x216 sleep, +0x217 osd, +0x218 no_led, +0x21c osd_format, +0x220 shelter, +0x224 ir_cut, +0x228 pwrfreq.
Setters @0x262fa4.. (write props only); vidicond configure builder @0x294860; ir_cut sender @0x295384 (sends 0 while sleeping);
send helper @0x2945d4; `persist.app.camera_ir_cut` read at boot @0x2605a4.

## Dead ends (don't repeat)
- Disabling `mi_keyboard` in S20drv → **bootloop**.
- Runtime `rmmod`/`insmod mi_motor` → EBUSY / broken driver. GPIO13 EBUSY, UART/tty and day/night theories were red herrings.
- `killall -9 ai` or starting a second `ai` → IPU deadlock until reboot.
- busybox `killall`/`pidof` don't match shell scripts → use `ps | grep`.
- Replacing the firmware with OpenIPC: loses pan/tilt and Wi-Fi.

## Open items
- LED: also release gpio44/46 (other colours).
- Apple Home has no "camera off" state for privacy via HA's HomeKit export.
- Telnet shell TZ is still China (cosmetic).
