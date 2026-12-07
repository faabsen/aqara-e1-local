#!/bin/sh
# seq_test.sh - repeated moves with the stock `ai` daemon OUT of the way.
# Runtime only; a power-cycle restores ai. Run over telnet.
M=/tmp/motorctl3
pause(){ echo ">>> $1 - watch, then Enter"; read _; }
mv(){ $M stop >/dev/null; $M move $1 $2 3000; sleep 5; $M status; }

echo "== stopping app_monitor (respawner) and ai"
killall -9 app_monitor.sh 2>/dev/null; killall ai 2>/dev/null; sleep 2; killall -9 ai 2>/dev/null
ps | grep -E ' ai( |$)|app_monitor' | grep -v grep || echo "   ai + app_monitor gone"
$M status

echo "== INIT (stock boot homing, span 5000)"
$M stop; $M init 5000; pause "INIT: did pan and/or tilt sweep to an end stop?"
sleep 2; $M status

echo "== PAN x3 (tilt fixed at 10)"
mv -60 10; pause "PAN -> -60 : rotate/buzz/nothing?"
mv  60 10; pause "PAN -> +60 : rotate/buzz/nothing?"
mv -60 10; pause "PAN -> -60 again : rotate/buzz/nothing?"

echo "== TILT x3 (pan fixed at -60)"
mv -60 30; pause "TILT -> 30 : rotate/buzz/nothing?"
mv -60  0; pause "TILT -> 0 : rotate/buzz/nothing?"
mv -60 30; pause "TILT -> 30 again : rotate/buzz/nothing?"

echo "== done. dmesg motor lines:"; dmesg | grep -iE 'motor|span|init' | tail -15
