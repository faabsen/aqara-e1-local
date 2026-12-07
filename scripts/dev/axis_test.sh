#!/bin/sh
# axis_test.sh [tag] - snapshot day/night + pad-mode state, then move each axis ALONE.
# Run once in the current (night) state and once in day state; compare.
M=/tmp/motorctl3; T=${1:-run}
mount | grep -q debugfs || mount -t debugfs none /sys/kernel/debug 2>/dev/null
pause(){ echo ">>> $1 - watch, then Enter"; read _; }
rd(){ # RIU reg: bank 0x103C00 (CHIPTOP), word offset $1 -> phys 0x1F207800 + off*4
  a=$(printf '0x%X' $((0x1F207800 + $1*4)))
  v=$(devmem $a 16 2>/dev/null || busybox devmem $a 16 2>/dev/null || echo n/a)
  echo "CHIPTOP[0x$(printf %X $1)] @$a = $v"; }
echo "===== $T  $(date)  uptime $(cut -d' ' -f1 /proc/uptime)"
echo "-- day/night props"; for p in $(agetprop 2>/dev/null | grep -ioE '[a-z0-9_.]*(night|ircut|ir_|infrared|day)[a-z0-9_.]*' | sort -u); do echo "$p=$(agetprop $p)"; done
echo "-- sysfs gpio values"; for g in 23 24 44 45 46; do [ -d /sys/class/gpio/gpio$g ] && echo "gpio$g $(cat /sys/class/gpio/gpio$g/direction) $(cat /sys/class/gpio/gpio$g/value)"; done
echo "-- pad mode regs (0x66 = tilt pads 111-114 PWM4-7 field; 0 = GPIO)"; rd 0x66; rd 0x67; rd 0x65
echo "-- debugfs gpio (motor pins + anything sysfs/pwm)"; grep -E 'gpio-(6|7|11|13|59|60|111|112|113|114|23|24|46) |sysfs|pwm' /sys/kernel/debug/gpio
ls /sys/class/pwm 2>/dev/null && for c in /sys/class/pwm/pwmchip*/pwm*; do [ -d $c ] && echo "$c en=$(cat $c/enable 2>/dev/null) duty=$(cat $c/duty_cycle 2>/dev/null)"; done
$M pos
P=$($M pos | sed -n 's/.* x=\(-\?[0-9]*\) y=\(-\?[0-9]*\) .*/\1 \2/p'); X=${P% *}; Y=${P#* }
echo "-- PAN only (tilt held at $Y)"
$M move -80 $Y 3000; pause "PAN -> -80: rotate / buzz / nothing?"
$M move 80 $Y 3000;  pause "PAN -> +80: rotate / buzz / nothing?"
echo "-- TILT only (pan held at 80)"
$M move 80 30 3000;  pause "TILT -> 30: rotate / buzz / nothing?"
$M move 80 0 3000;   pause "TILT -> 0: rotate / buzz / nothing?"
$M status; rd 0x66
