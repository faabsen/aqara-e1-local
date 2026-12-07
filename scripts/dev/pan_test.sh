#!/bin/sh
# pan_test.sh - runtime test for the E1 pan (GPIO13) blocker. Run over TELNET, not serial
# (step 2 disables the UART exactly like stock fw_manager does; serial will go silent).
# Nothing here touches flash. Power-cycle restores everything.
M=/tmp/motorctl3
chmod +x $M 2>/dev/null
pause(){ echo; echo ">>> $1"; echo ">>> watch the camera, then press Enter"; read _; }

echo "===== 0. state before touching anything ====="
echo -n "tty enable : "; cat /sys/class/tty/tty/enable 2>&1
echo -n "debug_log  : "; agetprop persist.app.debug_log
echo -n "uart_log   : "; agetprop persist.app.uart_log
echo -n "ptz_moving : "; agetprop sys.camera_ptz_moving
mount | grep -q debugfs || mount -t debugfs none /sys/kernel/debug 2>/dev/null
echo "--- GPIO owners (pan 6/7/11/13 + ctrl 60, tilt ctrl 59) ---"
grep -E 'gpio-(6|7|11|13|59|60) ' /sys/kernel/debug/gpio 2>&1
echo "--- kernel motor/gpio/padmux lines ---"
dmesg | grep -iE 'motor|gpio 13|padmux|tty0' | tail -20
echo "--- app PTZ lines (ai logs to mdlog in debug mode) ---"
grep -ihE 'motor|ptz' /tmp/mdlog.txt /tmp/aulog.txt /tmp/bmlog.txt 2>/dev/null | tail -20
$M status; $M pos

echo; echo "===== 1. baseline pan with UART still enabled (expected: buzz only) ====="
$M move -100 15 3000; pause "pan to -100: did it ROTATE or only buzz?"
$M move 100 15 3000;  pause "pan to +100: rotate or buzz?"

echo; echo "===== 2. disable UART exactly like stock fw_manager.sh run_prepare ====="
echo disable > /sys/class/tty/tty/enable
echo -n "tty enable now: "; cat /sys/class/tty/tty/enable
grep -E 'gpio-13 ' /sys/kernel/debug/gpio 2>&1
$M move -100 15 3000; pause "UART off, pan to -100: rotate or buzz?"
$M move 100 15 3000;  pause "UART off, pan to +100: rotate or buzz?"

echo; echo "===== 3. stock boot init (ai action 8 = ioctl 0x6D02, span 5000) ====="
$M stop
$M init 5000; pause "INIT: did BOTH axes sweep to the end stops (stock boot homing)?"
$M status
$M move 0 15 3000; pause "after INIT, pan to 0 (centre): rotate or buzz?"

echo; echo "===== done. re-enable UART with: echo enable > /sys/class/tty/tty/enable ====="
dmesg | tail -15
