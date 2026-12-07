#!/bin/sh
# move_test.sh - clean motor test: ai out of the way, stock speed, never interrupt a running move,
# and show the driver's own kernel messages after every command.
# Run right after a fresh boot (so the kernel's boot homing has completed and nothing is wedged).
M=/tmp/motorctl3
SPAN=${1:-10000}        # us per half-step. stock ai uses 10080 (clamped 10000); kernel boot homing 1250
pause(){ echo ">>> $1 - watch, then Enter"; read _; }
klog(){ dmesg -c 2>/dev/null | grep -vE 'fwlog|bl_|key:|IPv6|eapol|AUDIO|MI_|Ae|DRV_|Cmdq|CamOs' | sed 's/^/   [k] /'; }
waitidle(){ i=0; while [ $i -lt 120 ]; do
    s=$($M status); case "$s" in *"h_active=0"*"v_active=0"*) echo "   $s"; return;; esac
    sleep 0.5; i=$((i+1)); done; echo "   TIMEOUT still active: $s"; }
go(){ echo "-- move x=$1 y=$2 span=$SPAN"; $M move $1 $2 $SPAN; klog; waitidle; klog; }

echo "== stop app_monitor + ai"; killall -9 app_monitor.sh 2>/dev/null; killall ai 2>/dev/null; sleep 2; killall -9 ai 2>/dev/null
dmesg | grep -E 'Motor_dev|inited|initing|step .* error|state error|Unknown the|ptz ver' | tail -20 | sed 's/^/   [boot] /'
dmesg -c >/dev/null 2>&1
echo "== wait for any running move/homing to finish"; waitidle
go -60 10;  pause "PAN -> -60"
go  60 10;  pause "PAN -> +60"
go -60 10;  pause "PAN -> -60 again"
go -60 30;  pause "TILT -> 30"
go -60  0;  pause "TILT -> 0"
go -60 30;  pause "TILT -> 30 again"
echo "== done"
