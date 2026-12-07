#!/bin/bash
# rootfs.bin.mod for Aqara Camera E1 (lumi.camera.acn006). Run as root (Docker).
# Reliable root access: real passwordless /etc/passwd + telnetd + serial shell.
# FIX (2026-12-04): create /dev/ptmx so busybox telnetd can allocate a pty
#                   (missing ptmx = telnet accepts then drops instantly).
#                   + boot-time self-diag dumped to /dev/console ~20s after boot.
set -euo pipefail
IN="${1:-rootfs.bin}"; OUT="${2:-rootfs.bin.mod}"
command -v unsquashfs >/dev/null && command -v mksquashfs >/dev/null || { echo "need squashfs-tools"; exit 1; }
test -f "$IN"
echo "[1] unwrap"; tail -c +17 "$IN" > _rootfs.sqsh
head -c4 _rootfs.sqsh | grep -q hsqs || { echo "ERR not squashfs"; exit 1; }
rm -rf _ext && mkdir _ext; unsquashfs -d _ext/root _rootfs.sqsh >/dev/null
R=_ext/root

echo "[2] real passwordless /etc/passwd (was a symlink -> read-only /res/passwd)"
rm -f "$R/etc/passwd"
printf 'root::0:0:root:/root:/bin/sh\n' > "$R/etc/passwd"
chmod 0644 "$R/etc/passwd"
[ -e "$R/etc/group" ] || printf 'root:x:0:\n' > "$R/etc/group"
[ -d "$R/root" ] || mkdir -p "$R/root"

echo "[3] inittab -> raw passwordless serial shell"
sed -i 's|^::respawn:-/bin/login|#::respawn:-/bin/login|; s|^#::respawn:-/bin/sh|::respawn:-/bin/sh|' "$R/etc/inittab"
grep -q '^::respawn:-/bin/sh' "$R/etc/inittab" || echo "::respawn:-/bin/sh" >> "$R/etc/inittab"

echo "[4] S90app: create /dev/ptmx, start telnetd, quiet console, redirect app spam, boot self-diag"
S="$R/etc/init.d/S90app"
sed -i '\#telnetd#d' "$S"                 # drop any telnetd line added by an earlier build
sed -i '\#__AQARA_DIAG__#d' "$S"          # drop any prior diag line
sed -i '\#mknod /dev/ptmx#d' "$S"         # drop any prior ptmx line
sed -i '\#> /res/passwd#d' "$S"           # drop RO passwd write if present (keep stock default-pw block alone)
# Insert the whole access+diag block right after the existing devpts mount line.
sed -i '\#mount -t devpts devpts /dev/pts#a \
echo 1 > /proc/sys/kernel/printk 2>/dev/null\
[ -e /dev/ptmx ] || mknod /dev/ptmx c 5 2\
chmod 666 /dev/ptmx 2>/dev/null\
asetprop persist.app.debug_log true 2>/dev/null\
echo enable > /sys/class/tty/tty/enable 2>/dev/null\
/usr/sbin/telnetd \&\
( sleep 20; echo enable > /sys/class/tty/tty/enable 2>/dev/null; { echo __AQARA_DIAG__; echo -n "ptmx: "; ls -l /dev/ptmx 2>\&1; echo -n "pts : "; mount | grep pts; echo -n "tnet: "; pidof telnetd; echo -n "ip  : "; ifconfig wlan0 2>/dev/null | grep "inet addr"; echo -n "motr: "; /usr/bin/motorctl status 2>\&1; echo __AQARA_DIAG_END__; } > /dev/console 2>\&1 ) \&' "$S"
if [ "${STOCKTTY:-0}" = "1" ]; then
  # PAN TEST VARIANT: behave like stock for the UART/app path (stock pan worked after
  # fw_manager disables the UART). Keep ptmx+telnetd; drop our UART forcing; run fw_manager
  # un-redirected; force debug_log=false AFTER property_service is up (earlier asetprop is a no-op).
  echo "   STOCKTTY=1: stock UART/app behaviour (serial goes quiet after boot; use telnet)"
  sed -i '\#asetprop persist.app.debug_log true#d' "$S"
  sed -i '\#^echo enable > /sys/class/tty/tty/enable#d' "$S"
  sed -i 's#( sleep 20; echo enable > /sys/class/tty/tty/enable 2>/dev/null; #( sleep 20; #' "$S"
  sed -i 's#{ echo __AQARA_DIAG__;#{ echo __AQARA_DIAG__; echo -n "tty : "; cat /sys/class/tty/tty/enable;#' "$S"
  sed -i '\#^property_service -i#a asetprop persist.app.debug_log false 2>/dev/null' "$S"
else
  # detach vendor app output from the console so the serial shell stays usable
  sed -i 's#fw_manager.sh -r$#fw_manager.sh -r </dev/null >/tmp/fw.log 2>\&1#' "$S"
fi
chmod 0755 "$S"
echo "   --- S90app injected block ---"; sed -n '6,14p' "$S" | sed 's/^/     /'

echo "[4b] S20drv: load mi_motor BEFORE mi_keyboard (so mi_motor claims GPIO13 as output; mi_keyboard still loads and takes IRQ74 for the button)"
python3 - "$R/etc/init.d/S20drv" <<'PYEOF'
import sys
p=sys.argv[1]; lines=open(p).read().splitlines(True)
kb=mt=None
for i,l in enumerate(lines):
    ls=l.lstrip()
    if ls.startswith('#'): continue
    if 'mi_keyboard.ko' in l and 'insmod' in l: kb=i
    if 'mi_motor.ko' in l and 'insmod' in l: mt=i
if kb is not None and mt is not None and mt>kb:
    ml=lines.pop(mt); lines.insert(kb, ml); open(p,'w').writelines(lines)
    print("   reordered OK: mi_motor now precedes mi_keyboard")
else:
    print("   WARN reorder NOT applied (kb=%r mt=%r)"%(kb,mt))
PYEOF
echo "   --- S20drv order now ---"; grep -nE 'mi_motor|mi_keyboard' "$R/etc/init.d/S20drv" | sed 's/^/     /'

echo "[5] bake motorctl + motorctl2"
[ -f motorctl ] && { install -m0755 motorctl "$R/usr/bin/motorctl"; echo "   baked motorctl"; } || echo "   (no motorctl)"
[ -f motorctl2 ] && { install -m0755 motorctl2 "$R/usr/bin/motorctl2"; echo "   baked motorctl2"; } || echo "   (no motorctl2)"

echo "[6] mksquashfs"; rm -f _new.sqsh
mksquashfs "$R" _new.sqsh -comp xz -b 131072 -noappend -no-progress >/dev/null
python3 - "$OUT" <<'PY'
import sys,struct,zlib
p=open('_new.sqsh','rb').read()
open(sys.argv[1],'wb').write(b'fwsslmrt'+struct.pack('<I',zlib.crc32(p)&0xffffffff)+struct.pack('<I',len(p))+p)
print("   wrote %s payload=%d crc=0x%08x"%(sys.argv[1],len(p),zlib.crc32(p)&0xffffffff))
PY
echo "[7] done:"; ls -l "$OUT"
