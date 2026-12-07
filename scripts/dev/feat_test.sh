#!/bin/sh
# feat_test.sh - probe privacy / night vision / LED control (run on camera via telnet, from /data/ptz)
A=/data/ptz/aibus; V=/tmp/vidicond.socket
ask(){ printf '\n>>> %s  [Enter] ' "$1"; read x; }
echo "== LED hardware"; ls /sys/class/leds 2>/dev/null; for l in /sys/class/leds/*; do [ -d "$l" ] && echo "$l: trigger=$(cat $l/trigger 2>/dev/null | tr ' ' '\n' | grep '\[') br=$(cat $l/brightness)"; done
echo "-- exported gpios:"; ls /sys/class/gpio | grep gpio; for g in /sys/class/gpio/gpio*; do [ -f $g/value ] && echo "$g dir=$(cat $g/direction) val=$(cat $g/value)"; done
echo "-- props:"; for p in camera_sleep camera_no_led camera_ir_cut camera_flip; do echo "  $p=$(agetprop persist.app.$p)"; done; echo "  sys.led_state=$(agetprop sys.led_state)"
irc(){ echo "-- ir_cut=$1 ->"; $A $V -w 2 '{"cmd":"commissioning","data":{"type":"isp","setting":{"ir_cut":'$1'}}}'; }
ask "NIGHT VISION: cover the lens / darken the room if possible. Next: ir_cut=1"; irc 1
ask "Did the image turn black&white / IR LEDs glow? Next: ir_cut=0"; irc 0
ask "Colour / IR off? Next: ir_cut=2 (expected auto)"; irc 2
ask "PRIVACY: next sets camera_sleep=true (watch: lens/motor, LED, HA stream)"
asetprop persist.app.camera_sleep true; sleep 5; echo "  rtsp: $(netstat -ltn 2>/dev/null | grep -c ':8554 ')  led_state=$(agetprop sys.led_state)"
ask "What happened? Next: camera_sleep=false"
asetprop persist.app.camera_sleep false; sleep 5; echo "  rtsp: $(netstat -ltn 2>/dev/null | grep -c ':8554 ')  led_state=$(agetprop sys.led_state)"
echo "== done"; for l in /sys/class/leds/*; do [ -d "$l" ] && echo "$l br=$(cat $l/brightness)"; done
