#!/bin/sh
# mtd_backup.sh - read-only full flash backup to the SD card (every MTD partition, bad blocks padded).
# Restore needs a programmer or a per-partition flash_erase+nandwrite; FAC holds Wi-Fi MAC + RF calibration.
SD=/mnt/sdcard
mount | grep -q " $SD " || { echo "no SD card mounted at $SD"; exit 1; }
O=$SD/e1_backup_$(date +%Y%m%d_%H%M); mkdir -p $O || exit 1
cat /proc/mtd | tee $O/proc_mtd.txt
fw_printenv > $O/uboot_env.txt 2>&1
tail -n +2 /proc/mtd | while read dev size esz name; do
  d=${dev%:}; n=$(echo $name | tr -d '"')
  printf '%-6s %-12s ' $d $n
  nanddump --bb=padbad -f $O/${d}_$n.bin /dev/$d >/dev/null 2>>$O/errors.txt || cat /dev/$d > $O/${d}_$n.bin 2>>$O/errors.txt
  ls -l $O/${d}_$n.bin | awk '{printf "%10s bytes  ", $5}'; echo "(expected $((0x$size)))"
done
( cd $O && sha256sum *.bin > SHA256SUMS ); sync
echo "== done: $O ($(du -sh $O | cut -f1)); errors: $(wc -l < $O/errors.txt) lines"; cat $O/errors.txt | head
