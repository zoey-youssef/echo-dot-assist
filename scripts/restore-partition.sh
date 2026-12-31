#!/usr/bin/env bash
# Puts partitions of an Echo back as its backup has them (docs/BACKUP.md): the Echo in TWRP, on USB.
#   scripts/restore-partition.sh backups/<codename>-<ID>-<date> system_a [boot_a ...]
# Only system, boot and vendor of either slot, only onto the Echo the backup was made of, each read back afterwards.
cd "$(dirname "$0")/.." || exit 1
. scripts/lib/setup.sh
case $(uname -s) in MINGW*|MSYS*) WINDOWS=1; export MSYS_NO_PATHCONV=1;; esac
[ $# -ge 2 ] && [ -d "$1" ] || { sed -n '2,4p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
DRY= LOG=$PWD/backups/restore.log; mkdir -p backups && : >> "$LOG" || exit 1
[ -n "$ANDROID_SERIAL" ] || usb_serial || { fail "No Echo on adb over USB, or more than one device."; exit 1; }
RESTORING= TASK_PID=
trap restore_stopped INT TERM
dir=$1; shift
for name; do restore_partition "$dir" "$name" || exit 1; done
