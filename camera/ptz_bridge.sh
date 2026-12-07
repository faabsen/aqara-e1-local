#!/bin/sh
# ptz_bridge.sh - Aqara Camera E1: local pan/tilt <-> MQTT with Home Assistant discovery.
# Lives in /data/ptz/ (writable UBI). Needs: motorctl3, mqtt.conf (HOST PORT USER PASS [SPAN]).
# Entities: number Pan / Tilt, buttons Left/Right/Up/Down/Recalibrate, switch Auto tracking, ..., switch Telnet.
D=/data/ptz
. $D/mqtt.conf
M=$D/motorctl3
SPAN=${SPAN:-5000}          # us per half-step (stock 10080; 5000 tested OK)
NUDGE=${NUDGE:-15}          # degrees per arrow button
PAN_MIN=-170; PAN_MAX=170   # app units, driver clamps to +-175
TILT_MIN=-15; TILT_MAX=52   # app units = driver -12..41
S=$(hostname | sed 's/.*-//' | tr 'A-Z' 'a-z'); [ -n "$S" ] || S=e1
B=aqara_e1/$S; UID_=aqara_e1_$S
LOG=/tmp/ptz_bridge.log
MQ="-h $HOST -p ${PORT:-1883} -u $USER -P $PASS"
TP="persist.app.camera_ai_figure_trace persist.app.camera_ai_pet_trace persist.app.camera_ai_voice_trace persist.app.camera_ai_roaming_trace"

log(){ echo "$(date +%T) $*" >> $LOG; }
pub(){ mosquitto_pub $MQ -r -t "$1" -m "$2" 2>>$LOG; }

get_pos(){ s=$($M status 2>/dev/null)
  PX=$(echo "$s" | sed -n 's/.* x=\(-\{0,1\}[0-9]*\) .*/\1/p'); PY=$(echo "$s" | sed -n 's/.* y=\(-\{0,1\}[0-9]*\) .*/\1/p')
  [ -n "$PX" ] || PX=0; [ -n "$PY" ] || PY=0; }
idle(){ case "$($M status 2>/dev/null)" in *"h_active=0"*"v_active=0"*) return 0;; esac; return 1; }
waitidle(){ n=$(( $1 * 4 )); while [ $n -gt 0 ]; do idle && return 0; sleep 0.25; n=$((n-1)); done; return 1; }
clamp(){ v=$1; [ "$v" -lt "$2" ] && v=$2; [ "$v" -gt "$3" ] && v=$3; echo $v; }
int(){ v=${1%%.*}; case "$v" in ''|-) echo 0;; *) echo "$v";; esac; }

# "Moving" sensor: ON while a move WE started runs + HOLD s after it (camera motion sensor fires on own pan/tilt;
# HA uses this to keep HomeKit Secure Video from recording our own moves). Seq file guards overlapping moves.
MF=/tmp/ptz_moving.seq; HOLD=${HOLD:-12}
moving_on(){ n=$(( $(cat $MF 2>/dev/null || echo 0) + 1 )); echo $n > $MF; pub $B/moving/state ON; }
moving_off(){ n=$(cat $MF 2>/dev/null); ( sleep $HOLD; [ "$(cat $MF 2>/dev/null)" = "$n" ] && pub $B/moving/state OFF ) & }

publish_pos(){ get_pos; pub $B/pan/state "$PX"; pub $B/tilt/state "$PY"; LASTP="$PX/$PY"; }

goto(){ x=$(clamp "$(int "$1")" $PAN_MIN $PAN_MAX); y=$(clamp "$(int "$2")" $TILT_MIN $TILT_MAX)
  idle || { $M stop >/dev/null; waitidle 5; }     # driver ignores a move while one is running
  moving_on; log "goto $x $y"; $M move "$x" "$y" "$SPAN" >/dev/null 2>>$LOG
  waitidle 40; publish_pos; moving_off
  asetprop persist.app.camera_ai_ptz_recall_post "$PX:$PY"; }   # ai restores this after boot / ai restart

# presets: 4 slots in /data/ptz/presets ("N X Y" per line); "Go to preset N" / "Save preset N" buttons
PF=$D/presets; NPRE=${NPRE:-4}
preset_save(){ get_pos; { grep -v "^$1 " $PF 2>/dev/null; echo "$1 $PX $PY"; } > $PF.new && mv $PF.new $PF; sync; log "preset $1 saved: $PX $PY"; }
preset_go(){ l=$(grep "^$1 " $PF 2>/dev/null); [ -n "$l" ] || { log "preset $1 empty"; return; }; set -- $l; goto "$2" "$3"; }

# night vision: sent straight to vidicond (ha_master only pushes its in-memory copy at start); persisted for boot.
# ir_cut 0=off 1=on 2=auto (verified 12-07). Privacy forces IR off.
VS=/tmp/vidicond.socket
ir_send(){ $D/aibus $VS -w 1 '{"cmd":"commissioning","data":{"type":"isp","setting":{"ir_cut":'$1'}}}' >/dev/null 2>>$LOG; }
nv_state(){ case "$(agetprop persist.app.camera_ir_cut)" in 0) echo Off;; 1) echo On;; *) echo Auto;; esac; }
nv_apply(){ case "$(nv_state)" in Off) v=0;; On) v=1;; *) v=2;; esac; [ "$(privacy_state)" = ON ] && v=0; ir_send $v; log "ir_cut -> $v"; }
set_nv(){ case "$1" in Off) v=0;; On) v=1;; Auto) v=2;; *) return;; esac
  asetprop persist.app.camera_ir_cut $v; nv_apply; pub $B/nightvision/state "$(nv_state)"; }

# privacy: persist.app.camera_sleep is watched by rtsp/ai/recorder/webrtc themselves (stream stops, no tracking).
# Optional privacy position ($D/privacy.pos: Stay | Lens down | Preset N); previous position kept in $D/privacy.ret.
privacy_state(){ case "$(agetprop persist.app.camera_sleep)" in true|1) echo ON;; *) echo OFF;; esac; }
ppos_state(){ v=$(cat $D/privacy.pos 2>/dev/null); echo "${v:-Stay}"; }
set_ppos(){ case "$1" in Stay|"Lens down"|"Preset "[1-9]) echo "$1" > $D/privacy.pos; sync;; esac; pub $B/privacypos/state "$(ppos_state)"; }
set_privacy(){ want=$1
  if [ "$1" = ON ] && [ "$(privacy_state)" = OFF ]; then
    get_pos; echo "$PX $PY" > $D/privacy.ret
    asetprop persist.app.camera_sleep true; pub $B/privacy/state ON; nv_apply
    case "$(ppos_state)" in "Lens down") goto "$PX" $TILT_MIN;; "Preset "*) p=$(ppos_state); preset_go "${p#Preset }";; esac
  elif [ "$1" = OFF ] && [ "$(privacy_state)" = ON ]; then
    asetprop persist.app.camera_sleep false; pub $B/privacy/state OFF; nv_apply
    [ "$(ppos_state)" != Stay ] && [ -s $D/privacy.ret ] && { set -- $(cat $D/privacy.ret); goto "$1" "$2"; }
  fi
  sync; pub $B/privacy/state "$(privacy_state)"; log "privacy $want -> $(privacy_state) (pos: $(ppos_state))"; }

# status LED = gpio45 (verified 12-07). ha_master only writes the value file -> pin as input = LED dark,
# whatever ha_master does. persist.app.camera_no_led makes ha_master itself pick its no-LED state from next boot.
LEDG=/sys/class/gpio/gpio${LED_GPIO:-45}
led_state(){ case "$(agetprop persist.app.camera_no_led)" in true|1) echo OFF;; *) echo ON;; esac; }
led_apply(){ if [ "$(led_state)" = OFF ]; then echo in > $LEDG/direction
  elif [ "$(cat $LEDG/direction 2>/dev/null)" = in ]; then echo high > $LEDG/direction; fi 2>>$LOG; }
set_led(){ case "$1" in ON) asetprop persist.app.camera_no_led false;; OFF) asetprop persist.app.camera_no_led true;; *) return;; esac
  led_apply; sync; pub $B/led/state "$(led_state)"; log "status led $1 -> $(led_state)"; }

# telnet root shell (port 23). OFF is persisted as $D/telnet.off; post_init.sh honours it at boot.
# Fail-safe against lock-out: if the broker stays unreachable ~10 min, telnet is re-opened until HA is back
# (flag /tmp/telnet.failsafe); UART always works regardless.
TF=$D/telnet.off; TFS=/tmp/telnet.failsafe
telnet_state(){ [ -e $TF ] && echo OFF || echo ON; }
telnet_start(){ [ -e /dev/ptmx ] || { mknod /dev/ptmx c 5 2; chmod 666 /dev/ptmx; }
  pidof telnetd >/dev/null || /usr/sbin/telnetd -l /bin/sh; }
telnet_apply(){ if [ "$(telnet_state)" = OFF ] && [ ! -e $TFS ]; then
    pids=$(pidof telnetd) && { kill $pids 2>/dev/null; log "telnetd stopped"; }
  else pidof telnetd >/dev/null || { telnet_start; log "telnetd started"; }; fi; }
set_telnet(){ case "$1" in ON) rm -f $TF;; OFF) : > $TF;; *) return;; esac; sync
  pub $B/telnet/state "$(telnet_state)"; log "telnet $1"; telnet_apply; }   # report first: OFF ends open sessions

tracking_state(){ for p in $TP; do case "$(agetprop $p)" in true|1) echo ON; return;; esac; done; echo OFF; }
# ai refuses tracking moves while the clock is before 2020 ("time not sync..." in ai_check_sch).
# Without internet the camera never syncs -> sync from the LAN: FritzBox NTP, else HA's HTTP Date header.
# after a good sync do what ha_master does after its cloud time sync: sys.timing_done gates ALL ai object/person
# events (ObjectResultCallBack). Also force the local time zone (the cloud left China time, GMT-08:00).
TZSTR=${TZSTR:-CET-1CEST,M3.5.0,M10.5.0/3}
time_ok(){ asetprop sys.timing_done true; echo "$TZSTR" > /var/TZ 2>/dev/null; export TZ="$TZSTR"
  log "time synced via $1: $(date) (timing_done=$(agetprop sys.timing_done))"; }
time_sync(){
  for s in ${NTP:-192.168.178.1}; do
    timeout 15 ntpd -n -q -p "$s" >/dev/null 2>&1 && { time_ok "ntp $s"; return 0; }
  done
  d=$(wget -S -O /dev/null "http://$HOST:8123/" 2>&1 | sed -n 's/^ *[Dd]ate: *//p' | head -1)
  [ -n "$d" ] && date -u -D '%a, %d %b %Y %H:%M:%S' -s "${d% GMT}" >/dev/null 2>&1 && { time_ok "HA http date"; return 0; }
  log "time sync FAILED (clock: $(date))"; return 1; }
# arm/disarm tracking in the RUNNING ai exactly like ha_master does after cloud sync:
# miio agent bus (/tmp/miio_agent.socket, SOCK_SEQPACKET) -> ai.event/ai_write res 14.122.85 -> ai re-reads props, (re)arms
arm_tracking(){ v=0; [ "$(tracking_state)" = ON ] && v=1
  $D/aibus /tmp/miio_agent.socket -w 1 '{"method":"ai.event","params":{"name":"ai_write","value":{"res":"14.122.85","payload":{"value":'$v'}}}}' >/dev/null 2>>$LOG
  log "armed tracking via agent bus (value=$v, rc=$?)"; }
set_tracking(){
  if [ "$1" = ON ]; then
    if [ -s $D/trace.saved ]; then while IFS='=' read -r p v; do [ -n "$v" ] && asetprop "$p" "$v"; done < $D/trace.saved
    else asetprop persist.app.camera_ai_figure_trace true; fi
    asetprop persist.app.camera_ai_figure_active true      # tracking needs person detection too (as in the app)
  else
    [ "$(tracking_state)" = ON ] && { : > $D/trace.saved; for p in $TP; do echo "$p=$(agetprop $p)" >> $D/trace.saved; done; }
    for p in $TP; do case "$(agetprop $p)" in true) asetprop $p false;; 1) asetprop $p 0;; esac; done
  fi
  pub $B/tracking/state "$(tracking_state)"; sync     # report first: HA reverts the toggle if the state arrives late
  log "tracking $1 -> $(tracking_state) (props + agent-bus arm; ai is never restarted)"
  arm_tracking
  pub $B/tracking/state "$(tracking_state)"; }

detection_state(){ case "$(agetprop persist.app.camera_ai_figure_active)" in true|1) echo ON;; *) echo OFF;; esac; }
set_detection(){   # person detection; tracking depends on it (as in the Aqara app)
  if [ "$1" = ON ]; then asetprop persist.app.camera_ai_figure_active true
  else asetprop persist.app.camera_ai_figure_active false; [ "$(tracking_state)" = ON ] && set_tracking OFF; fi
  pub $B/detection/state "$(detection_state)"; arm_tracking; log "detection $1 -> $(detection_state)"; }
discovery(){
  MAC=$(cat /sys/class/net/wlan0/address 2>/dev/null); CNS=''; [ -n "$MAC" ] && CNS='"cns":[["mac","'$MAC'"]],'   # same MAC as the FRITZ!Box device -> HA merges them
  dev='"dev":{"ids":["'$UID_'"],'$CNS'"name":"Aqara Camera E1","mf":"Aqara","mdl":"CH-C01E (local PTZ)","sw":"4.5.20_0020 + ptz_bridge"},"avty_t":"'$B'/status"'
  pub homeassistant/number/$UID_/pan/config '{"name":"Pan","uniq_id":"'$UID_'_pan","cmd_t":"'$B'/pan/set","stat_t":"'$B'/pan/state","min":'$PAN_MIN',"max":'$PAN_MAX',"step":1,"mode":"slider","unit_of_meas":"°","ic":"mdi:pan-horizontal",'"$dev"'}'
  pub homeassistant/number/$UID_/tilt/config '{"name":"Tilt","uniq_id":"'$UID_'_tilt","cmd_t":"'$B'/tilt/set","stat_t":"'$B'/tilt/state","min":'$TILT_MIN',"max":'$TILT_MAX',"step":1,"mode":"slider","unit_of_meas":"°","ic":"mdi:pan-vertical",'"$dev"'}'
  for b in left right up down; do
    pub homeassistant/button/$UID_/$b/config '{"name":"Pan/tilt '$b'","uniq_id":"'$UID_'_'$b'","cmd_t":"'$B'/nudge/set","pl_prs":"'$b'","ic":"mdi:arrow-'$b'-bold",'"$dev"'}'
  done
  i=1; while [ $i -le $NPRE ]; do
    pub homeassistant/button/$UID_/preset$i/config '{"name":"Go to preset '$i'","uniq_id":"'$UID_'_preset'$i'","cmd_t":"'$B'/preset/set","pl_prs":"'$i'","ic":"mdi:numeric-'$i'-box",'"$dev"'}'
    pub homeassistant/button/$UID_/save$i/config '{"name":"Save preset '$i'","uniq_id":"'$UID_'_save'$i'","cmd_t":"'$B'/savepreset/set","pl_prs":"'$i'","ent_cat":"config","ic":"mdi:content-save",'"$dev"'}'
    i=$((i+1)); done
  pub homeassistant/switch/$UID_/privacy/config '{"name":"Privacy mode","uniq_id":"'$UID_'_privacy","cmd_t":"'$B'/privacy/set","stat_t":"'$B'/privacy/state","ic":"mdi:eye-off",'"$dev"'}'
  pub homeassistant/select/$UID_/privacypos/config '{"name":"Privacy position","uniq_id":"'$UID_'_privacypos","cmd_t":"'$B'/privacypos/set","stat_t":"'$B'/privacypos/state","options":["Stay","Lens down","Preset 1","Preset 2","Preset 3","Preset 4"],"ent_cat":"config","ic":"mdi:camera-off-outline",'"$dev"'}'
  pub homeassistant/select/$UID_/nightvision/config '{"name":"Night vision","uniq_id":"'$UID_'_nightvision","cmd_t":"'$B'/nightvision/set","stat_t":"'$B'/nightvision/state","options":["Auto","On","Off"],"ent_cat":"config","ic":"mdi:weather-night",'"$dev"'}'
  pub $B/privacy/state "$(privacy_state)"; pub $B/privacypos/state "$(ppos_state)"; pub $B/nightvision/state "$(nv_state)"
  pub homeassistant/switch/$UID_/led/config '{"name":"Status LED","uniq_id":"'$UID_'_led","cmd_t":"'$B'/led/set","stat_t":"'$B'/led/state","ent_cat":"config","ic":"mdi:led-on",'"$dev"'}'
  pub $B/led/state "$(led_state)"
  pub homeassistant/switch/$UID_/telnet/config '{"name":"Telnet","uniq_id":"'$UID_'_telnet","cmd_t":"'$B'/telnet/set","stat_t":"'$B'/telnet/state","ent_cat":"config","ic":"mdi:console-network",'"$dev"'}'
  pub $B/telnet/state "$(telnet_state)"
  pub homeassistant/button/$UID_/home/config '{"name":"Recalibrate pan/tilt","uniq_id":"'$UID_'_home","cmd_t":"'$B'/home/set","pl_prs":"PRESS","ent_cat":"config","ic":"mdi:crosshairs-gps",'"$dev"'}'
  pub homeassistant/switch/$UID_/tracking/config '{"name":"Auto tracking","uniq_id":"'$UID_'_tracking","cmd_t":"'$B'/tracking/set","stat_t":"'$B'/tracking/state","ent_cat":"config","ic":"mdi:target-account",'"$dev"'}'
  pub homeassistant/switch/$UID_/detection/config '{"name":"Person detection","uniq_id":"'$UID_'_detection","cmd_t":"'$B'/detection/set","stat_t":"'$B'/detection/state","ent_cat":"config","ic":"mdi:account-search",'"$dev"'}'
  pub homeassistant/binary_sensor/$UID_/moving/config '{"name":"Moving","uniq_id":"'$UID_'_moving","stat_t":"'$B'/moving/state","dev_cla":"moving","ent_cat":"diagnostic",'"$dev"'}'
  pub $B/moving/state OFF
  pub $B/tracking/state "$(tracking_state)"; pub $B/detection/state "$(detection_state)"; publish_pos; pub $B/status online; }

handle(){ t=$1; p=$2; log "cmd $t '$p'"
  case "$t" in
    homeassistant/status) [ "$p" = online ] && discovery ;;
    */pan/set)  get_pos; goto "$p" "$PY" ;;
    */tilt/set) get_pos; goto "$PX" "$p" ;;
    */nudge/set) get_pos; case "$p" in
        left) goto $((PX + NUDGE)) "$PY";; right) goto $((PX - NUDGE)) "$PY";;   # +pan = image moves left (verified 12-05)
        up)   goto "$PX" $((PY + NUDGE));; down)  goto "$PX" $((PY - NUDGE));; esac ;;
    */home/set) moving_on; idle || { $M stop >/dev/null; waitidle 5; }; $M init 5000 >>$LOG 2>&1; sleep 1; waitidle 40; publish_pos; moving_off ;;
    */led/set) set_led "$p" ;;
    */telnet/set) set_telnet "$p" ;;
    */privacy/set) set_privacy "$p" ;;
    */privacypos/set) set_ppos "$p" ;;
    */nightvision/set) set_nv "$p" ;;
    */preset/set) case "$p" in [1-9]) preset_go "$p";; esac ;;
    */savepreset/set) case "$p" in [1-9]) preset_save "$p";; esac ;;
    */tracking/set) set_tracking "$p"; pub $B/detection/state "$(detection_state)" ;;
    */detection/set) set_detection "$p" ;;
  esac; }

# periodic state refresh (catches moves made by ai / auto tracking)
# + re-assert availability every minute (a stale session's last-will "offline" can land after our "online")
( i=0; while sleep 20; do get_pos; [ "$PX/$PY" != "$LASTP" ] && idle && { pub $B/pan/state "$PX"; pub $B/tilt/state "$PY"; LASTP="$PX/$PY"; }
    i=$((i+1)); [ $((i % 3)) -eq 0 ] && { pidof mosquitto_sub >/dev/null && pub $B/status online; telnet_apply; }; done ) &

log "start ($B -> $HOST)"; telnet_apply
( time_sync; for t in 30 30 60; do sleep $t; [ "$(date +%Y)" -lt 2020 ] && time_sync; arm_tracking; nv_apply; led_apply; done
  while sleep 3600; do time_sync; done ) &   # after boot: clock + arm (normally both come from the cloud)
while true; do
  f=0; until mosquitto_pub $MQ -t $B/status -m online -r 2>>$LOG; do sleep 10; f=$((f+1))
    [ $f -eq 60 ] && [ "$(telnet_state)" = OFF ] && { : > $TFS; telnet_start; log "broker unreachable ~10 min -> telnet re-opened (fail-safe)"; }; done
  [ -e $TFS ] && { rm -f $TFS; log "broker back -> fail-safe telnet ends"; }; telnet_apply
  ( sleep 2; discovery ) &
  mosquitto_sub $MQ -i "${UID_}_bridge" -v -t "$B/+/set" -t homeassistant/status \
      --will-topic $B/status --will-payload offline --will-retain 2>>$LOG |
    while read -r t p; do handle "$t" "$p"; done
  log "mosquitto_sub exited, reconnecting"; sleep 5
done
