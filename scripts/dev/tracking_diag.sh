#!/bin/sh
# tracking_diag.sh - watch the STOCK ai (started by fw_manager/app_monitor) while someone walks past.
# Precondition: asetprop persist.app.debug_log true; reboot   (ai then logs to /tmp/mdlog.txt)
L=/tmp/mdlog.txt
echo "== debug_log=$(agetprop persist.app.debug_log)  tracking=$(agetprop persist.app.camera_ai_figure_trace)  sleep=$(agetprop persist.app.camera_sleep)"
echo "== processes (want exactly ONE ai):"; ps | grep -E '[ /]ai( |$)|[a]pp_monitor|[p]tz_bridge|[v]idicond' | sed 's/^/   /'
[ -f $L ] || { echo "no $L - set debug_log true and reboot first"; exit 1; }
echo "== ai startup (filtered):"
grep -E ' ai \[' $L | grep -vE 'PrintAlgoInitParams|UpdateDetectSensitivity|PrintParam' | head -40 | sed 's/^/   /'
S=$(wc -l < $L)
echo; echo ">>> WALK ACROSS THE VIEW NOW (60 s) ..."; sleep 60
echo "== new ai lines while walking:"
tail -n +$((S+1)) $L | grep -E ' ai \[|Track|track|figure|motor|ptz' | grep -vE 'PrintParam|UpdateDetect' | tail -60 | sed 's/^/   /'
echo "== new lines total: $(( $(wc -l < $L) - S ))"
echo "== motor status: $(/data/ptz/motorctl3 status)"
