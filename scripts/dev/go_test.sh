#!/bin/sh
# go_test.sh - first test with the CORRECT absolute move (ioctl nr1 = 0xC01C6D01).
# x = pan app angle (-175..175), y = tilt app angle; span = us per half-step (1000..10000).
M=/tmp/motorctl3; SPAN=${1:-10000}
pause(){ echo ">>> $1 - watch, then Enter"; read _; }
klog(){ dmesg -c 2>/dev/null | grep -E 'Motor_dev|inited|initing|step|Unknown|Warning' | sed 's/^/   [k] /'; }
waitidle(){ i=0; while [ $i -lt 240 ]; do s=$($M status)
    case "$s" in *"h_active=0"*"v_active=0"*) echo "   done after $((i/2))s: $s"; return;; esac
    sleep 0.5; i=$((i+1)); done; echo "   TIMEOUT: $s"; }
go(){ echo "-- move pan=$1 tilt=$2"; $M move $1 $2 $SPAN | tail -1; sleep 0.3; $M status | sed 's/^/   running: /'; waitidle; klog; }

killall -9 app_monitor.sh 2>/dev/null; killall ai 2>/dev/null; sleep 2; killall -9 ai 2>/dev/null
dmesg -c >/dev/null 2>&1; echo "== start: $($M status)"
go -90 10;  pause "PAN left to -90"
go  90 10;  pause "PAN right to +90"
go   0 10;  pause "PAN back to centre"
go   0 35;  pause "TILT up to 35"
go   0 -5;  pause "TILT down to -5"
go -45 20;  pause "BOTH: pan -45, tilt 20"
echo "== done"
