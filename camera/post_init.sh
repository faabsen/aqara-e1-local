#!/bin/sh
# /data/scripts/post_init.sh - run by STOCK S90app instead of its last two lines (also on unmodified firmware).
# 0) root shell that survives firmware updates (stock rootfs has no /dev/ptmx and a passworded login)
[ -e /dev/ptmx ] || { mknod /dev/ptmx c 5 2; chmod 666 /dev/ptmx; }
#    HA switch "Telnet" OFF = /data/ptz/telnet.off -> close it again (modified rootfs S90app already started one).
#    Only honoured when the bridge will run, so a disabled/missing bridge can never lock us out.
if [ -e /data/ptz/telnet.off ] && [ -x /data/ptz/ptz_bridge.sh ] && [ ! -e /data/ptz/DISABLED ]; then
  pids=$(pidof telnetd) && kill $pids
else pidof telnetd >/dev/null || /usr/sbin/telnetd -l /bin/sh; fi
# 1) exactly what S90app would have done
asetprop sys.camera_ptz_moving true
fw_manager.sh -r </dev/null >/tmp/fw.log 2>&1
# 2) local PTZ MQTT bridge for Home Assistant
[ -x /data/ptz/ptz_bridge.sh ] && [ ! -e /data/ptz/DISABLED ] && \
  nohup /data/ptz/ptz_bridge.sh </dev/null >/dev/null 2>&1 &
# kill switch: touch /data/ptz/DISABLED (bridge off) or rm /data/scripts/post_init.sh (fully stock)
