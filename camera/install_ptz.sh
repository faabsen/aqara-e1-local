#!/bin/sh
# install_ptz.sh <HOST_IP> - fetch bridge files from `python3 -m http.server 8000` run in the REPO ROOT
#   (needs bin/ from ./build_tools.sh and camera/mqtt.conf from mqtt.conf.example) into /data and start the bridge.
# Does NOT enable autostart; run with "autostart" as 2nd arg to also install /data/scripts/post_init.sh.
SRC=http://${1:?usage: install_ptz.sh <IP> [autostart]}:8000
set -e
mkdir -p /data/ptz /data/scripts
cd /data/ptz
for f in bin/motorctl3 bin/aibus camera/ptz_bridge.sh camera/mqtt.conf; do n=${f##*/}; wget -q -O $n.new $SRC/$f; mv $n.new $n; done
chmod 755 motorctl3 aibus ptz_bridge.sh; chmod 600 mqtt.conf
echo "-- tracking props now:"; for p in figure pet voice roaming; do echo "  camera_ai_${p}_trace=$(agetprop persist.app.camera_ai_${p}_trace)"; done
if [ "$2" = autostart ]; then wget -q -O /data/scripts/post_init.sh $SRC/camera/post_init.sh; chmod 755 /data/scripts/post_init.sh; echo "-- autostart installed"; fi
# stop EVERY running bridge (+ its mosquitto_sub); busybox killall/pkill can't match shell scripts
for pid in $(ps | grep -E 'ptz_bridge\.sh|mosquitto_sub .*aqara_e1' | grep -v grep | awk '{print $1}'); do kill $pid 2>/dev/null || true; done
sleep 1
nohup /data/ptz/ptz_bridge.sh </dev/null >/dev/null 2>&1 &
sleep 4; echo "-- bridge log:"; cat /tmp/ptz_bridge.log
