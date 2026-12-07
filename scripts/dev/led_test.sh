#!/bin/sh
# led_test.sh - which GPIO is the status LED? Each candidate: input (=released) 4 s, then restored.
for g in 9 44 45 46; do
  G=/sys/class/gpio/gpio$g; v=$(cat $G/value)
  printf '\n>>> gpio%s (now %s): watch the LED, then [Enter] ' $g $v; read x
  echo in > $G/direction; sleep 4
  [ "$v" = 1 ] && echo high > $G/direction || echo low > $G/direction
  echo "   restored gpio$g=$(cat $G/value)  -> did the LED change? (note it)"
done
echo; echo "== also: blink pattern check (10 s of values)"; for i in 1 2 3 4 5 6 7 8 9 10; do printf '%s%s%s%s ' $(cat /sys/class/gpio/gpio9/value) $(cat /sys/class/gpio/gpio44/value) $(cat /sys/class/gpio/gpio45/value) $(cat /sys/class/gpio/gpio46/value); sleep 1; done; echo
