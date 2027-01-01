#!/bin/bash
# No write to an Echo without its backup (scripts/lib/backup.sh): the real step_flash of each model that has one, the real
# loop of scripts/setup.sh, and the way back (restore_partition), with a made-up Echo behind adb.  Its partitions, /proc,
# /sys and /tmp are files, and the commands sent to it are run, on those files.  Whatever writes to a partition is noted.
cd "$(dirname "$0")/../.." || exit 1
exec < /dev/null
TOP=$PWD; Q=$(mktemp -d) && Q=$(cd "$Q" && pwd -P) && [ -n "$Q" ] || exit 1
trap 'chmod -R u+w "${Q:?}"; rm -rf "${Q:?}"' EXIT; fail=0
ok_() { if [ "$1" = 0 ]; then echo "ok   $2"; else echo "FAIL $2"; fail=1; fi; }
LOG=$Q/log; : > $LOG
. scripts/lib/setup.sh > /dev/null 2>&1
NOREAD= DRY= TTY= FW=x FILE= TWRP_HINT= TASK_NOTE=
wait_adb() { [ "$(adb get-state)" = $1 ]; }; twrp_check() { :; }; sleep() { :; }; pick_serial() { :; }
adb_is() { [ "$(adb get-state)" = $1 ]; }; waitfor() { eval "$2"; }
# need_files waiting for a download: MEANWHILE is what happens then; nothing set: the person gives up
_tick() { case $1 in "Waiting for you to save"*) [ -n "$MEANWHILE" ] || exit 1; eval "$MEANWHILE";; esac; }
HOME=$Q/home; mkdir -p $HOME/Downloads; MEANWHILE=
# (the real one keeps what it saw in an associative array, which a Mac's bash 3 lacks)
[ ${BASH_VERSINFO[0]} -ge 4 ] || _pickup() { [ -s "$HOME/Downloads/${1##*/}" ] && _good "$HOME/Downloads/${1##*/}" $2 && mv "$HOME/Downloads/${1##*/}" "$1"; }
timeout() { shift; "$@"; }                 # (coreutils' would run the real adb)
slot() { cat $E/slot; }
CID_A=150100424a4e42344b3a1f7d22c0a5f3 CID_B=150100424a4e42344b3a1f7d22c0a5f4
mkdir $Q/bin; printf '#!/bin/sh\nexec "$@"\n' > $Q/bin/toybox; chmod +x $Q/bin/toybox
# umount POINT: out of the made-up /proc/mounts, but for one that is in use
printf '#!/bin/sh\n[ ! -e $E/busy ] || { echo "umount: busy"; exit 1; }\ngrep -v " $1 " $E/proc/mounts > $E/m; cat $E/m > $E/proc/mounts\n' > $Q/bin/umount; chmod +x $Q/bin/umount

# --- the Echo: use DIR makes it the one on USB
use() { E=$1 B=$1/dev/block BY=$1/dev/block/platform/soc/by-name S=$1/sys/class/block; export E; }
part() { { [ -z "$3" ] || printf '%s\n' "$3"; head -c $2 /dev/urandom; } | head -c $2 > $B/$1; mkdir -p $S/$1/holders; echo $(($2 / 512)) > $S/$1/size; }
product() { sed -n 's/^PRODUCT=\([a-z_]*\).*/\1/p' $TOP/devices/$1/device.conf; }
code() { sed -n 's/^FACTORY_CODES="\{0,1\}\([A-Z0-9]*\).*/\1/p' $TOP/devices/$1/device.conf; }
make_echo() {                              # DIR CID (of the model DEVICE)
    use $1; mkdir -p $BY $E/tmp $E/proc/sys/vm $E/proc/idme; printf '%s \0' $(code $DEVICE) > $E/proc/idme/device_type_id; product $DEVICE > $E/running; : > $E/writes; : > $E/proc/mounts; echo a > $E/slot; echo recovery > $E/state
    [ -e $Q/emmc ] || { head -c 512 /dev/urandom; printf 'EFI PART'; head -c 8404472 /dev/urandom; printf 'EFI PART'; head -c 504 /dev/urandom; } > $Q/emmc
    cp $Q/emmc $B/mmcblk0; mkdir -p $S/mmcblk0/holders; echo 16417 > $S/mmcblk0/size; mkdir -p $S/mmcblk0/device; echo $2 > $S/mmcblk0/device/cid
    part mmcblk0boot0 4096; part mmcblk0boot1 4096; part mmcblk0rpmb 4096
    local i=1 p
    for p in lk_a tee1 boot_a boot_b system_a system_b persist userdata cache; do
        part mmcblk0p$i $([[ $p == system* ]] && echo 2100736 || echo 65536) "$([[ $p != system* ]] || printf '\nro.product.device=%s\nro.build.version.incremental=0013222529668' $(product $DEVICE))"
        ln -s $B/mmcblk0p$i $BY/$p; i=$((i + 1))
    done
    part mmcblk0p$i 1536                   # one that TWRP gives no name
}
# BREAK "<what> <pattern>": what goes wrong with commands that match
adb() {
    local how=$1 cmd c; shift; cmd="$*"
    [ ! -e $E/gone ] || return 1
    c=${cmd//\/tmp\/hm-/$E/tmp/hm-}; c=${c//\/dev\/block/$B}; c=${c//\/sys\/class/$E/sys/class}; c=${c//\/proc\//$E/proc/}; c=${c//\/sdcard\//$E/sdcard/}
    case $how in
    get-state) cat $E/state; return 0;;
    reboot) echo ${cmd:-device} > $E/state; [ ! -e $E/spoil ] || echo x >> $E/sdcard/update.zip; echo "reboot $cmd" >> $E/seen; return 0;;
    push) case $cmd in *" /tmp/hm-"*) cp "$1" "$E$2";; *) echo "push $cmd" >> $E/writes; mkdir -p $E/sdcard; cp "$1" "$E$2"; case $BREAK in push*) head -c 9 "$1" > "$E$2";; esac;; esac; return 0;;
    pull) case $BREAK in pull*) head -c 1000 "$E$1" > "$2"; return 0;; crlf*) sed "s/\$/$(printf '\r')/" "$E$1" > "$2"; return 0;; esac; cp "$E$1" "$2"; return;;
    esac
    [ -z "$NOREAD" ] || [[ $cmd != *of=* ]] || c=${c//$B\/$NOREAD/$B/none}      # dd finds nothing there
    cat > /dev/null                        # adb shell takes what is on its stdin: a loop's list, if left to it
    case $cmd in
    *getprop*ro.product.device*) cat $E/running; return 0;;
    *twrp*|*bcbtool*set*) echo "$cmd" >> $E/writes; [ -z "$BREAK" ] || [[ $cmd != ${BREAK#* } ]] || return 1; case $cmd in *install*) if [ $(slot) = a ]; then echo b > $E/slot; else echo a > $E/slot; fi;; esac; return 0;;
    *of=/dev/block*) echo "$cmd" >> $E/writes;;
    esac
    run() { PATH=$Q/bin:$PATH sh -c "$c" 2>&1 | LC_ALL=C sed "s|$E||g; s/\$/$(printf '\r')/"; }      # adb shell's line ends
    if [ -n "$BREAK" ] && [[ $cmd == ${BREAK#* } ]]; then case ${BREAK%% *} in
        once) [ -e $E/once ] || { : > $E/once; run > /dev/null; echo x > $E/tmp/hm-piece; return 0; };;
        flip) run | tr '0-9' '1-90'; return 0;;                  # another checksum
        nosum) echo "sh: sha256sum: not found"; return 127;;
        cut) run | sed '$d' | grep -v 'mmcblk0p10 '; return 0;;
        gone) : > $E/gone; run | head -c 200; return 1;;
        slow) echo x >> $E/slow; command sleep 5;;
        lost) return 0;;                                         # a write that never lands
    esac; fi
    run
}

# --- step_flash, from a folder of its own (backups/ is made in the current one)
# the firmware file, as FILE says: the pinned one, "other" under its name, none ("gone"); PIN: device.conf's checksum
firmware() {
    . $TOP/devices/$DEVICE/device.conf; FW=x; mkdir -p x; echo "the firmware" > x/$FIRMWARE_FILE; FIRMWARE_SHA256=${PIN-$(sha256sum < x/$FIRMWARE_FILE | cut -c1-64)}
    case $FILE in other) echo "another" > x/$FIRMWARE_FILE;; gone) rm x/$FIRMWARE_FILE;; esac
}
try() {                                    # -> r: step_flash's status
    ( cd $Q/pc && firmware && eval "$(sed -n '/^step_flash() {/,/^}/p' $TOP/devices/$DEVICE/setup.sh)" && step_flash ) > $Q/out 2>&1; r=$?
}
fresh() { chmod -R u+w "${Q:?}/pc" 2>/dev/null; rm -rf "${Q:?}/pc" "${Q:?}/echo" "${Q:?}/echo2"; mkdir $Q/pc; ln -s $TOP/devices $Q/pc/devices; : > $LOG; BREAK=; make_echo $Q/echo $CID_A; }
sealed() { ls $Q/pc/backups/*/VERIFIED > /dev/null 2>&1; }
because() { cat $Q/out $LOG | grep -q -e "$2" || { ok_ 1 "$DEVICE: $1: but not because of \"$2\""; tail -n 5 $Q/out; tail -n 5 $LOG; }; }
# stops WHAT WHY: before any write, and for that reason, by the words on the screen or in the log since fresh
stops() { [ $r != 0 ] && [ ! -s $E/writes ]; ok_ $? "$DEVICE: $1: stopped, nothing written to the Echo"; because "$1" "$2"; }
stops_bare() { stops "$@"; ! sealed; ok_ $? "...and no backup counts as finished"; }

for DEVICE in radar donut biscuit cupcake; do
    fresh; try; d=$(echo $Q/pc/backups/$DEVICE-$CID_A-*)
    [ $r = 0 ] && sealed && head -1 $E/writes | grep -q 'twrp wipe'; ok_ $? "$DEVICE: a good backup, then the wipe and the flash"
    s=0; for p in $BY/*; do case ${p##*/} in userdata|cache) [ ! -e $d/${p##*/}.img ] || s=1;; *) cmp -s $p $d/${p##*/}.img || s=1;; esac; done
    for p in mmcblk0boot0 mmcblk0boot1 mmcblk0p10; do cmp -s $B/$p $d/$p.img || s=1; done
    head -c 4194304 $B/mmcblk0 | cmp -s - $d/mmcblk0-head.img || s=1; tail -c 16896 $B/mmcblk0 | cmp -s - $d/mmcblk0-tail.img || s=1
    [ $(ls $d/*.img | wc -l) = 12 ] || s=1
    ok_ $s "$DEVICE: every partition byte for byte, one without a name and both partition tables too, userdata and cache left out"
    fresh; BREAK="gone *mmcblk0p5*of=*"; try; stops_bare "adb gone in the middle of a copy" "system_a: broke off"
    grep -q "The backup is not complete" $Q/out && ! grep -q "Cannot tell which model" $Q/out; ok_ $? "...and called that, not a doubt about the model"
    [ $DEVICE = donut ] || continue
    fresh; BREAK="gone *mmcblk0p3*of=*"; try; stops_bare "adb gone before any system partition" "boot_a: broke off"
    grep -q "The backup is not complete" $Q/out && ! grep -q "Cannot tell which model" $Q/out; ok_ $? "...called that too: nothing is read out of what is not whole"
    fresh; BREAK="flip *mmcblk0p5*|*"; try; stops_bare "a partition that reads differently the second time" "the Echo says"
    fresh; rm "${B:?}/mmcblk0p5"; try; stops_bare "a partition that cannot be read" "cannot read system_a"
    fresh; NOREAD=mmcblk0p4; try; NOREAD=; stops_bare "one that no longer can: nor the one before it, as large, taken for it" "boot_b: broke off"
    fresh; rm -r "${S:?}/mmcblk0p5"; try; stops_bare "a name without its partition" "which the Echo does not have"
done

DEVICE=donut
fresh; try; grep -q "^# system_a.img: ro.build.version.incremental=0013222529668$" $Q/pc/backups/*/partitions.txt; ok_ $? "the build in it is named"

# --- how copies are made, tried out first
fresh; BREAK="pull x"; try; stops_bare "short copies" "probe: a copy does not arrive"
fresh; BREAK="crlf x"; try; stops_bare "a CR added to every LF on the way" "probe: a copy does not arrive"
fresh; BREAK="nosum *sha256sum*"; try; stops_bare "a TWRP without sha256sum" "lacks dd or sha256sum"
fresh; BREAK="once *of=/tmp/hm-piece*"; try; [ $r = 0 ] && sealed && [ -e $E/once ]; ok_ $? "a piece that broke off once is brought again"
( BACKUP_PIECE=1; fresh; try; cmp -s $B/mmcblk0p6 $Q/pc/backups/*/system_b.img && [ $r = 0 ] ); ok_ $? "a partition in several pieces: whole, in order"

# --- the Echo's list
fresh; BREAK="gone *by-name*"; try; stops_bare "adb gone in the middle of the list" "broke off\\|not understood"
fresh; BREAK="cut *by-name*"; try; stops_bare "a list that ends early, only a partition without a name missing" "broke off"
for c in "" 00000000000000000000000000000000 ffffffffffffffffffffffffffffffff unknown; do
    fresh; echo "$c" > $S/mmcblk0/device/cid; try; stops_bare "'$c' for the eMMC's ID" "ID\\|not understood"
done
fresh; rm -r "${S:?}/mmcblk0boot1"; try; stops_bare "no second boot area" "boot areas"
fresh; rm "${BY:?}"/*; try; stops_bare "no names" "not understood\\|called userdata"
fresh; rm "${BY:?}/userdata"; try; stops_bare "userdata under no name" "called userdata"
fresh; echo device > $E/state; ( wait_adb() { :; }; try; exit $r ); r=$?; stops_bare "Fire OS running, not TWRP" "not in TWRP"

# --- names that lead nowhere, partitions that cannot be read
fresh; ln -sf /dev/null $BY/lk_a; ln -sf /dev/null $BY/tee1; try; d=$(echo $Q/pc/backups/*)
[ $r = 0 ] && cmp -s $B/mmcblk0p1 $d/mmcblk0p1.img && cmp -s $B/mmcblk0p2 $d/mmcblk0p2.img && grep -qx "nowhere lk_a" $d/partitions.txt && grep -q "at nothing: lk_a tee1 " $Q/out
ok_ $? "lk and tee pointing at /dev/null: said, and copied under their devices' names"
fresh; ln -sf /dev/null $BY/lk_a; ln -s $B/mmcblk0p1 $BY/lk_a_real; try; [ $r = 0 ] && cmp -s $B/mmcblk0p1 $Q/pc/backups/*/lk_a_real.img; ok_ $? "...or under the name they were given instead"
for p in system_a boot_b vendor_a; do fresh; ln -sf /dev/null $BY/$p; try; stops_bare "$p pointing at /dev/null" "$p points at /dev/null"; done
fresh; ln -sf /dev/zero $BY/lk_a; try; stops_bare "a name that points anywhere else" "not understood"
fresh; rm "${B:?}/mmcblk0p1"; try; d=$(echo $Q/pc/backups/*); [ $r = 0 ] && [ ! -e $d/lk_a.img ] && grep -q "^unread lk_a " $d/partitions.txt && grep -q "cannot read: lk_a" $Q/out
ok_ $? "lk that cannot be read: named, left out, the rest backed up"
for p in 7:persist 10:mmcblk0p10; do fresh; rm "${B:?}/mmcblk0p${p%:*}"; try; stops_bare "${p#*:} that cannot be read" "cannot read ${p#*:}"; done
fresh; rm "${B:?}/mmcblk0boot1"; try; stops_bare "a boot area that cannot be read" "cannot read mmcblk0boot1"
fresh; try; ! grep -q "no partition table" $Q/out; ok_ $? "both partition tables found where they belong"
fresh; head -c 512 /dev/zero | dd of=$B/mmcblk0 bs=512 seek=16416 conv=notrunc 2> /dev/null; try; [ $r = 0 ] && grep -q "mmcblk0-tail.img has no partition table" $Q/out && ! grep -q "mmcblk0-head.img has" $Q/out
ok_ $? "a tail that is no partition table: said"

# --- the model chosen in the menu, and what the Echo says it is
says() { { LC_ALL=C sed "s/ro.product.device=[a-z_]*/ro.product.device=$1/" $B/$2; head -c 1000 /dev/zero; } | head -c 2100736 > $E/s; cat $E/s > $B/$2; }
factory() { printf '%s \0' "$1" > $E/proc/idme/device_type_id; }
for DEVICE in radar donut biscuit cupcake; do
    for m in radar donut biscuit cupcake; do
        [ $m != $DEVICE ] || continue
        fresh; factory $(code $m); try; stops_bare "a $m by its factory code" "not the model you chose.*($DEVICE).*($m)"
        [ ! -e $Q/pc/backups ]; ok_ $? "...before anything was copied"
        case $DEVICE$m in radardonut|donutcupcake|biscuitradar|cupcakebiscuit) ;; *) continue;; esac      # (a whole copy each)
        fresh; rm $E/proc/idme/device_type_id; says $(product $m) mmcblk0p5; says $(product $m) mmcblk0p6; try; stops_bare "a $m by its Fire OS, no factory code to read" "the Fire OS on it is for: $(product $m)"
    done
    fresh; d=$DEVICE; echo $(product $([ $d = radar ] && echo donut || echo radar)) > $E/running; echo device > $E/state; for s in root network install; do
        ( cd $Q/pc && BACKUP=1 && backup_before $s ) > $Q/out 2>&1; r=$?; stops_bare "running, the $s step, another model's Fire OS" "The Echo on adb says it is"
    done
done
DEVICE=radar
fresh; says donut_puffin mmcblk0p6; try; stops_bare "one slot with another model's Fire OS, the factory code right" "the Fire OS on it is for: donut_puffin"
grep -q "never finished" $Q/out; : > $LOG; try; stops_bare "...and again" "never finished"
fresh; says radar mmcblk0p5; says radar mmcblk0p6; try; [ $r = 0 ]; ok_ $? "Fire OS 5's name for it, without _puffin"
fresh; says radar_puffin2 mmcblk0p5; try; stops_bare "a name that only begins like it" "is for: radar_puffin2"
for v in radar_puffin.x radar_puffin-y "radar_puffin z"; do fresh; says "$v" mmcblk0p5; try; stops_bare "...also with '${v#radar_puffin}' after it" "is for: $v"; done
fresh; part mmcblk0p5 2100736; part mmcblk0p6 2100736; try; stops_bare "no Fire OS that names a model, though the factory code is right" "Cannot tell which model"
fresh; part mmcblk0p6 2100736; try; [ $r = 0 ]; ok_ $? "one slot empty: the other one's word"
fresh; factory A4ZP7ZC4PI6TO; try; stops_bare "a factory code of no model with a flash step" "A4ZP7ZC4PI6TO, is not one known"
fresh; factory ""; try; [ $r = 0 ] && grep -q "does not show the factory's code" $Q/out && grep -qx "factory unread" $Q/pc/backups/*/partitions.txt; ok_ $? "no factory code: said, written down, the Fire OS decides"
grep -qx "# factory raw: " $Q/pc/backups/*/partitions.txt; ok_ $? "...and the answer as it came"
# the same code in another layout than the one this test makes up: nobody has read a radar's or a donut's yet
layout() { printf "$1" > $E/proc/idme/device_type_id; }
c=$(code donut)
for l in "device_type_id: $c\n" "$(tr A-Z a-z <<< $c)\n" "\001$c\002\n" "X$c"; do
    fresh; layout "$l"; try; stops_bare "a donut's code written as '$l'" "not the model you chose.*(radar).*(donut)"
done
c=$(code radar)
for l in "device_type_id: $c\n" "$(tr A-Z a-z <<< $c)" "$c\r\n"; do fresh; layout "$l"; try; [ $r = 0 ] && grep -qx "factory $c" $Q/pc/backups/*/partitions.txt; ok_ $? "radar: its own code written as '$l'"; done
fresh; layout "X$c"; try; stops_bare "a longer code with the model's own in it" "X$c, is not one known"
fresh; layout 'type: unknown\n'; try; [ $r = 0 ] && grep -qx "factory unread" $Q/pc/backups/*/partitions.txt && grep -qx "# factory raw: type: unknown" $Q/pc/backups/*/partitions.txt && grep -q "device_type_id on the Echo: 'type: unknown'" $LOG && grep -q "it says 'type: unknown'" $Q/out
ok_ $? "an answer nobody can read: on the screen, in the log and in the backup as it came"
fresh; BREAK="lost *idme*"; try; stops_bare "adb gone at the factory code" "does not answer"
fresh; try; d=$(echo $Q/pc/backups/*); grep -qx "model radar" $d/partitions.txt && grep -qx "factory $(code radar)" $d/partitions.txt && grep -qx "# system_b.img: ro.product.device=radar_puffin" $d/partitions.txt; ok_ $? "what it said is in the backup's folder"
# again, once it was written to: the first backup's word, not that of a half-made install
: > $E/writes; part mmcblk0p5 2100736; part mmcblk0p6 2100736; try; [ $r = 0 ] && [ -s $E/writes ]; ok_ $? "again after a flash that broke off, no Fire OS left: the backup's word counts"
: > $E/writes; : > $LOG; factory ""; try; stops "again, the factory code gone" "code for the model was"
: > $E/writes; : > $LOG; factory $(code donut); try; stops "again, another factory code" "not the model you chose"
factory $(code radar); : > $E/writes; : > $LOG; DEVICE=biscuit; try; stops "again, another model chosen" "not the model you chose"
rm $E/proc/idme/device_type_id; : > $E/writes; : > $LOG; try; stops "...also without a factory code" "the Fire OS on it is for: radar_puffin"
echo recovery > $E/state; ( cd $Q/pc && BACKUP=1 && backup_before root ) > $Q/out 2>&1; r=$?; stops "...at the root step in TWRP: a radar's backup does not count for a biscuit" "the Fire OS on it is for: radar_puffin"
factory $(code radar); : > $LOG; for s in root network install; do ( cd $Q/pc && BACKUP=1 && backup_before $s ) > $Q/out 2>&1; r=$?; stops "...at the $s step in TWRP" "not the model you chose"; done
DEVICE=donut; fresh; factory A1RABVCI4QCIKC; try; [ $r = 0 ]; ok_ $? "donut: the second of its factory codes"

# --- this PC
fresh; ( free_mb() { echo 3; }; try; exit $r ); r=$?; stops_bare "too little room, seen before the first copy" "GB free"
[ ! -e $Q/pc/backups ]; ok_ $? "...and no folder left behind"
# a disk that fills up half way: writes past 6 MB fail (a limit on a file's size fails them as a full disk does)
fresh; part mmcblk0p5 7340032; ( trap '' XFSZ; ulimit -f 6144; try; exit $r ); r=$?; stops_bare "the disk full half way" "system_a: broke off"
fresh; ( mv() { return 1; }; try; exit $r ); r=$?; stops_bare "VERIFIED cannot be written" "not complete"
try; stops_bare "again after that: the unfinished folder is refused" "never finished"

# --- whose backup it is
backup_only() { ( cd $Q/pc && backup_partitions ) > $Q/out 2>&1; r=$?; }
fresh; backup_only; [ $r = 0 ] && sealed && [ ! -s $E/writes ]; ok_ $? "a backup by itself writes nothing"
make_echo $Q/echo2 $CID_B; try
[ $r = 0 ] && [ $(ls -d $Q/pc/backups/*/ | wc -l) = 2 ] && cmp -s $B/mmcblk0boot1 $Q/pc/backups/*$CID_B*/mmcblk0boot1.img
ok_ $? "a second Echo of the same model: a backup of its own, before its wipe"
[ ! -e $Q/pc/backups/*$CID_A*/WRITTEN ]; ok_ $? "...and is not marked as written to"
fresh; backup_only; part mmcblk0p3 65536; try; stops "the Echo changed since its backup, before any write" "boot_a on the Echo is not"
fresh; backup_only; part mmcblk0p7 65536; try; stops "...any partition of it" "persist on the Echo is not"
fresh; try; : > $E/writes; part mmcblk0p5 2100736; try
[ $r = 0 ] && [ -s $E/writes ] && [ $(ls -d $Q/pc/backups/*/ | wc -l) = 1 ]; ok_ $? "a flash made again: its own first backup stands, not written over"
: > $E/writes; part mmcblk0boot0 4096; try; [ $r = 0 ] && [ -s $E/writes ] && grep -q "Not compared: .*boot areas" $Q/out && ! grep -qi "move" $Q/out
ok_ $? "...also where the flash changed a boot area: said that it is not compared, nobody sent to move the backup"
fresh; ln -s $B/mmcblk0boot0 $BY/preloader_a; ln -s $B/mmcblk0boot1 $BY/preloader_b; backup_only; part mmcblk0boot1 4096; try
stops "boot areas that have names: compared like the others before the first write" "preloader_b on the Echo is not"
fresh; BREAK="fails *twrp?install*"; try; BREAK=; [ $r != 0 ] && [ -e $Q/pc/backups/*/WRITTEN ]; ok_ $? "a first install that breaks off: marked as written to, before it"
fresh; BREAK="fails *twrp?wipe*"; try; BREAK=; [ $r != 0 ] && [ ! -e $Q/pc/backups/*/WRITTEN ]; ok_ $? "a wipe that fails (userdata, cache: not in the backup): not marked"
part mmcblk0p7 65536; : > $E/writes; try; stops "...so all of it is compared again the next time" "persist on the Echo is not"
( cd $Q/pc && BACKUP_NOW= && backup_writing ) > $Q/out 2>&1; [ $? != 0 ]; ok_ $? "writing without a backup made or compared just before: refused"
fresh; try; echo 4000 > $S/mmcblk0p5/size; : > $E/writes; try; stops "another list of partitions" "are not those in"
grep -q "Keep that backup" $Q/out && ! grep -q "move that" $Q/out; ok_ $? "...and told to keep the backup from before the flash"
fresh; try; d=$(echo $Q/pc/backups/*); chmod -R u+w $d; cp -R $d $Q/keep
damaged() { : > $E/writes; : > $LOG; try; stops "a backup with $1" "no longer what was copied"; cp $Q/keep/* $d/; }
echo x >> $d/system_a.img; damaged "an image changed"
rm "${d:?}/boot_a.img"; damaged "an image gone"
sed 1d $Q/keep/SHA256SUMS > $d/SHA256SUMS; damaged "a checksum gone"
grep -q "second copy" $Q/out && ! grep -qi "move that" $Q/out; ok_ $? "...and not told to make a new one of an Echo already written to"
rm -rf "${Q:?}/keep"
fresh; ( DRY=1; try; exit $r ); r=$?; [ $r = 0 ] && [ ! -s $E/writes ] && [ ! -e $Q/pc/backups ] && grep -q "Copying every partition" $Q/out; ok_ $? "--dry-run names it and does nothing"

# --- every way past the flash step: the real loop of scripts/setup.sh, the steps noting that they ran
loop=$(sed -n '/^for ((i = 1; i <= n; i++)); do/,/^done/p' scripts/setup.sh | sed 's|< /dev/tty|<<< "$KEYS"|')
[ -n "$loop" ]; ok_ $? "the steps' loop is found in scripts/setup.sh"
walk() {                                   # DONE KEYS: the steps done already, the key at a failed one.  -> ran
    ( cd $Q/pc; BACKUP=1 DONE_IDS=" $1 " KEYS=$2 STEP_LIST=("flash|f" "root|r" "build|b" "network|w" "install|i") n=5 BUILD_MODE=prebuilt
      header() { :; }; done_ids() { :; }
      step_flash() { return 1; }; for s in root build network install; do eval "step_$s() { echo $s >> $Q/ran; }"; done
      eval "$loop" ) > $Q/out 2>&1
    ran=$(tr '\n' ' ' < $Q/ran)
}
for model in radar donut biscuit cupcake; do grep -q '^BACKUP=1 ' devices/$model/setup.sh; ok_ $? "$model: its steps wait for a backup"; done
fresh; : > $Q/ran; walk "" s; [ "$ran" = "root build network install " ] && sealed; ok_ $? "the flash skipped: the backup is made before root"
fresh; echo device > $E/state; : > $Q/ran; walk "flash root" q; [ "$ran" = "build network install " ] && sealed && [ "$(cat $E/state)" = device ]
ok_ $? "\"Keep it as it is\", --from build: into TWRP for the backup first, then back into the system"
for w in "" "flash" "flash root" "flash root build network"; do
    fresh; [ "$w" = "" ] || echo device > $E/state; BREAK="pull x"; : > $Q/ran; walk "$w" s
    case $ran in ""|"build ") ;; *) false;; esac && ! sealed; ok_ $? "done already: '$w', no backup possible, every step skipped on: nothing that writes ran"
done
fresh; try; echo device > $E/state; : > $E/seen; : > $Q/ran; walk "flash" q; [ "$ran" = "root build network install " ] && ! grep -q recovery $E/seen; ok_ $? "with its backup there: no detour"
fresh; backup_only; echo device > $E/state; : > $E/seen; : > $Q/ran; walk "flash" q; [ "$ran" = "root build network install " ] && grep -q recovery $E/seen && sealed && [ -e $Q/pc/backups/*/WRITTEN ]
ok_ $? "a backup made by hand: into TWRP to compare it first, then marked"
fresh; backup_only; part mmcblk0p3 65536; echo device > $E/state; : > $Q/ran; walk "flash" s; [ "$ran" = "build " ] && [ ! -e $Q/pc/backups/*/WRITTEN ]; ok_ $? "...and an Echo changed since: nothing that writes ran"
make_echo $Q/echo2 $CID_B; echo device > $E/state; BREAK="pull x"; : > $Q/ran; walk "flash root build" s; [ "$ran" = "" ]; ok_ $? "another Echo's backup does not count"

# --- the firmware file, looked at when it is flashed and not only at the files step
installs() { grep -c 'twrp install' $E/writes; }
for DEVICE in radar donut biscuit cupcake; do
    fresh; FILE=other; try; stops "another file under the firmware's name" "is not Fire OS"
    fresh; FILE=gone; try; stops "no firmware file" "is not there"; FILE=
    fresh; BREAK="push x"; try; [ $r != 0 ] && [ $(installs) = 0 ] && [ ! -e $Q/pc/backups/*/WRITTEN ] && grep -q "not the file that was sent" $Q/out; ok_ $? "$DEVICE: a firmware that arrives damaged: not installed, not marked as written to"
    BREAK=; try; [ $r = 0 ] && [ $(installs) = 2 ]; ok_ $? "...and tried again: installed"
    fresh; : > $E/spoil; try; [ $r != 0 ] && [ $(installs) = 1 ] && grep -q "not the file that was sent" $Q/out; ok_ $? "$DEVICE: damaged when TWRP was started anew: not installed a second time"
done
# the real loop with the real step: "s" at the files step, and --from flash (the steps before it count as done)
keyed=$(sed -n '/^for ((i = 1; i <= n; i++)); do/,/^done/p' scripts/setup.sh | sed 's|< /dev/tty|<\&3|')      # each key read once
bash -n <<< "$keyed" && grep -q 'read -r a <&3' <<< "$keyed"; ok_ $? "the steps' loop reads its keys here"
past() {                                   # DONE KEYS.  -> ran
    : > $Q/ran
    ( cd $Q/pc; firmware; BACKUP=1 DONE_IDS=" $1 " STEP_LIST=("files|f" "flash|f" "root|r") n=3 BUILD_MODE=prebuilt
      header() { :; }; done_ids() { :; }; step_files() { return 1; }; step_root() { echo root >> $Q/ran; }
      eval "$(sed -n '/^step_flash() {/,/^}/p' $TOP/devices/$DEVICE/setup.sh)"; exec 3<<< "$2"; eval "$keyed" ) > $Q/out 2>&1; r=$?
    ran=$(tr '\n' ' ' < $Q/ran)
}
# the files step is done and is not run again: the flash step asks for the right file, and goes on with it
save() { echo "the firmware" > $HOME/Downloads/$(. $TOP/devices/$DEVICE/device.conf; echo $FIRMWARE_FILE); }
for DEVICE in radar donut biscuit cupcake; do
    fresh; FILE=other; save; past files q; f=$(ls $Q/pc/x/*.wrong)
    [ $r = 0 ] && [ $(installs) = 2 ] && [ "$ran" = "root " ] && [ "$(cat $f)" = another ] && grep -q "Nothing was wiped or written" $Q/out; ok_ $? "$DEVICE: files step done, another file: moved aside, the right one taken and flashed"
    fresh; FILE=gone; save; past files q; [ $r = 0 ] && [ $(installs) = 2 ]; ok_ $? "$DEVICE: files step done, no file: the right one taken and flashed"
done
DEVICE=donut; fresh; FILE=other; mkdir $Q/pc/x; f=$Q/pc/x/$(. $TOP/devices/donut/device.conf; echo $FIRMWARE_FILE); echo first > $f.wrong; save; past files q
[ $r = 0 ] && [ "$(cat $f.wrong)" = first ] && [ "$(cat $f.wrong1)" = another ]; ok_ $? "one moved aside earlier is not written over"
fresh; make_echo $Q/echo2 $CID_B; use $Q/echo; MEANWHILE='use $Q/echo2; save'; past files q; MEANWHILE=
[ $r = 0 ] && [ ! -s $Q/echo/writes ] && [ ! -e $Q/pc/backups/*$CID_A*/WRITTEN ] && [ -e $Q/pc/backups/*$CID_B*/WRITTEN ]; ok_ $? "another Echo plugged in while it waits for the file: a backup of its own before its wipe"
FILE=
for p in "" 1234; do fresh; PIN=$p; try; unset PIN; stops "'$p' for the firmware's checksum in device.conf" "does not say which firmware"; done
for v in FIRMWARE_ID=NS9999 FIRMWARE_ID= PRODUCT=radar_puffin FIRMWARE_FILE=update-kindle-radar_puffin-NS6572_user_1_1.bin; do
    fresh; ( cd $Q/pc && firmware && eval "$v" && cp x/*.bin x/$FIRMWARE_FILE 2> /dev/null; firmware_checked ) > $Q/out 2>&1; r=$?; stops "$v beside the rest of device.conf" "does not say which firmware"
done
for DEVICE in radar donut biscuit cupcake; do
    fresh; FILE=other; past files q; stops "--from flash with another file" "is not Fire OS"
    fresh; past "" $'s\nq'; stops "\"s\" at the files step, another file" "is not Fire OS"
    fresh; FILE=; past "" s; [ $r = 0 ] && [ $(installs) = 2 ] && [ "$ran" = "root " ]; ok_ $? "$DEVICE: the same with the pinned file: flashed"
done

# --- a partition back
restore() { ( cd $Q/pc; prompt() { printf -v "$1" %s "$TYPED"; }; for p; do restore_partition backups/*$CID_A* $p || exit 1; done ) > $Q/out 2>&1; r=$?; }
flashed() { fresh; cp $B/mmcblk0p5 $Q/was; backup_only; part mmcblk0p5 2100736; cp $B/mmcblk0p6 $Q/other; : > $E/writes; : > $LOG; TYPED=system_a; }
flashed; printf '/dev/block/platform/soc/by-name/system_a /system_root ext4 ro 0 0\nproc /proc proc rw 0 0\n' | sed "s|^/dev/block|$B|" > $E/proc/mounts
restore system_a; [ $r = 0 ] && cmp -s $B/mmcblk0p5 $Q/was && cmp -s $B/mmcblk0p6 $Q/other && ! grep -q system_root $E/proc/mounts && ! grep -v "of=/dev/block/mmcblk0p5 " $E/writes
ok_ $? "restore: unmounted, written, read back, no other partition touched"
flashed; ( BACKUP_PIECE=1; part mmcblk0p5 2100736; head -c 1048576 $Q/was | dd of=$B/mmcblk0p5 conv=notrunc 2>/dev/null; restore system_a; [ $r = 0 ] && cmp -s $B/mmcblk0p5 $Q/was && [ $(wc -l < $E/writes) = 2 ] )
ok_ $? "restore: in pieces, one that is there already passed over"
for p in lk_a tee1 persist recovery userdata preloader mmcblk0boot0 mmcblk0boot1 mmcblk0-head mmcblk0p10 system "system_a.img" "../system_a" ""; do
    flashed; TYPED=$p; restore "$p"; stops "restore '$p'" "only system, boot and vendor"
done
flashed; restore vendor_a; stops "restore vendor_a, which this Echo does not have" "not in .* as it should"
flashed; TYPED=yes; restore system_a; stops "restore, another word typed" "Nothing was written"
flashed; : > $E/busy; echo "$B/mmcblk0p5 /system ext4 rw 0 0" > $E/proc/mounts; restore system_a; stops "restore onto a partition in use" "still in use"
flashed; mkdir $S/mmcblk0p5/holders/dm-0; restore system_a; stops "restore under a layer that uses it" "still in use"
flashed; echo 4000 > $S/mmcblk0p5/size; restore system_a; stops "restore onto a partition of another size" "not the Echo in"
flashed; ln -sf $B/mmcblk0p1 $BY/system_a; restore system_a; stops "restore, the name now on another partition" "not the Echo in"
flashed; chmod u+w $Q/pc/backups/*/system_a.img; echo x >> $Q/pc/backups/*/system_a.img; restore system_a; stops "restore from a changed image" "FAILED"
flashed; rm "${Q:?}"/pc/backups/*/VERIFIED; restore system_a; stops "restore from an unfinished backup" "not a finished backup"
flashed; echo device > $E/state; restore system_a; stops "restore outside TWRP" "not in TWRP"
flashed; make_echo $Q/echo2 $CID_B; restore system_a; stops "restore onto another Echo" "not the Echo in"
flashed; DEVICE=radar; restore system_a; DEVICE=donut; [ $r = 0 ] && cmp -s $B/mmcblk0p5 $Q/was; ok_ $? "restore goes by the backup's model, whatever DEVICE says"
flashed; factory $(code radar); restore system_a; stops "restore onto an Echo with another model's factory code" "not the model you chose"
flashed; chmod u+w $Q/pc/backups/*/partitions.txt; sed -i.b '/^model /d' $Q/pc/backups/*/partitions.txt; restore system_a; stops "restore from a backup that names no model" "names no model"
flashed; BREAK="lost *of=/dev/block*"; restore system_a; [ $r != 0 ] && grep -q "Do not restart" $Q/out; ok_ $? "restore: a write that does not land is noticed"
# Ctrl-C (TERM here: a background process of a script cannot be sent the other) while a restore is writing
flashed; echo stopped > $E/slow; mkfifo $Q/alive
( BACKUP_PIECE=1; BREAK="slow *of=/dev/block*"; RESTORING= TASK_PID=; trap restore_stopped TERM; cd $Q/pc; prompt() { printf -v "$1" %s system_a; }; restore_partition backups/* system_a ) > $Q/out 2>&1 4> $Q/alive &
p=$!; exec 5< $Q/alive; for i in {1..600}; do [ "$(wc -l < $E/slow)" -gt 1 ] && break; command sleep 0.1; done
kill -TERM $p; wait $p; r=$?; n=$(wc -l < $E/writes); s=$(cat $LOG $B/mmcblk0p5 | cksum); cat <&5 > /dev/null; exec 5<&-      # until the last process it left has ended
[ $r = 130 ] && grep -q "still writing" $Q/out && grep -q "may be half written" $Q/out && [ $(wc -l < $E/writes) = $n ] && [ $n = 1 ] && [ "$(cat $LOG $B/mmcblk0p5 | cksum)" = "$s" ]
ok_ $? "stopped while writing: said so, and nothing goes on after it ended"
restore system_a; [ $r = 0 ] && cmp -s $B/mmcblk0p5 $Q/was; ok_ $? "...and run again, it is finished"

# --- by hand: the installer's hint
hint() { ( cd $Q/pc; DDIR=devices/$1; eval "$(sed -n "/^if grep -q '^BACKUP=1'/,/^fi/p" $TOP/scripts/install-system.sh)" ) 2>&1; }
fresh; hint donut | grep -q "no backup of this Echo"; ok_ $? "install-system.sh by hand without a backup: said"
backup_only; [ -z "$(hint donut)" ]; ok_ $? "...with one: nothing"
[ -z "$(hint athena)" ]; ok_ $? "...a model the setup makes none of: nothing"

s=0; for a in "" "backups/none system_a" "$Q/pc"; do bash scripts/restore-partition.sh $a > $Q/out 2>&1; [ $? = 2 ] && grep -q "scripts/restore-partition.sh backups/" $Q/out || s=1; done
ok_ $s "restore-partition.sh without a backup's folder and a name: how to call it, nothing else"
exit $fail
