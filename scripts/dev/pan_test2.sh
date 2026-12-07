#!/bin/sh
# pan_test2.sh - UART-off pan test that survives the telnet drop.
# Start with:  nohup sh /tmp/pan_test2.sh </dev/null >/tmp/pan2.log 2>&1 &
# Then WATCH THE CAMERA (timeline below). Telnet will die at t=0 and come back at ~t=55s.
trap '' HUP
M=/tmp/motorctl3
t0=$(cut -d. -f1 /proc/uptime)
ts(){ echo "[t+$(( $(cut -d. -f1 /proc/uptime) - t0 ))s] $*"; }
ts "uptime $(cat /proc/uptime)"; ts "gpio13: $(grep 'gpio-13 ' /sys/kernel/debug/gpio)"
sleep 3
ts "t=0   UART disable";            echo disable > /sys/class/tty/tty/enable
sleep 2
ts "t=5   pan -> -100";             $M move -100 15 3000
sleep 10
ts "t=15  pan -> +100";             $M move 100 15 3000
sleep 10
ts "t=25  stop + INIT (homing)";    $M stop; $M init 5000
sleep 20
ts "t=45  pan -> 0";                $M move 0 15 3000
sleep 8
$M status; $M pos
ts "gpio13: $(grep 'gpio-13 ' /sys/kernel/debug/gpio)"
ts "t=55  UART enable -> reconnect telnet now"; echo enable > /sys/class/tty/tty/enable
dmesg | tail -20
