# The copy of an Echo's eMMC on this PC that has to be there before the guided setup writes to it: backup_partitions
# (a model's step_flash, before its wipe), backup_before (scripts/setup.sh, before the other steps that write).  And what
# scripts/restore-partition.sh puts a partition back with.  What it is and is not: docs/BACKUP.md.
# Never tried on an Echo: tests/unit/setup_backup_test.sh has a made-up one, docs/BACKUP.md says what is assumed.
#
# backups/<codename>-<the eMMC's ID>-<date>/: one <name>.img a partition, each with the checksum the Echo computed of the
# partition itself (SHA256SUMS); partitions.txt, the Echo's list; VERIFIED, once all of it is there and right; WRITTEN,
# from just before the setup's first write on (backup_writing), so never after a backup made by hand.  Whose it is goes
# by the eMMC's ID (cid: the chip's own, burnt in where it was made), never by a serial: a TWRP may report none, or the
# same for every Echo.  That the Echo is the model chosen in the menu goes by what Amazon put on it: the factory's code,
# and the Fire OS in its system partitions (_model_code, _model_image).
#
# Sourced by scripts/lib/setup.sh (bash).
BACKUP_DIR=backups
BACKUP_SKIP=" userdata cache "           # the flash wipes both; userdata is most of the eMMC
BACKUP_PIECE=32                          # MB: one goes through /tmp, which is RAM in TWRP
BACKUP_TMP=/tmp/hm-piece
BACKUP_DD=                               # the Echo's dd, by _backup_tools

# _b_sh SECONDS COMMAND: on the Echo, with an end to it: over a link that breaks adb may never come back.  Nothing on its
# stdin: adb shell takes what is there, in a loop that reads a list the rest of that list
_b_sh() { timeout $1 adb shell "$2" < /dev/null | tr -d '\r'; }
_b_sum() { sha256sum "$@" | cut -c1-64; }

# --- what there is

# On the Echo's own word: the eMMC's ID, its kernel's list of the eMMC's parts ("dev", sectors: the Echo's sh counts in
# 32 bits) and the names ("name").  The list decides what is copied, so a partition without a name is copied too, under
# its device's.  "end": adb gone half way gives a shorter list and, through a pipe, no error.
_backup_list() {
    _b_sh 60 'echo "cid $(cat /sys/class/block/mmcblk0/device/cid)"
        for b in /dev/block/platform/*/by-name /dev/block/platform/*/*/by-name; do
            [ -d "$b" ] && for l in "$b"/*; do echo "name ${l##*/} $(readlink -f "$l")"; done; done
        for s in /sys/class/block/mmcblk0*; do echo "dev ${s##*/} $(cat "$s/size")"; done
        echo end'
}

# _backup_plan: that list on stdin -> "cid ID", then a line for each copy, "NAME DEVICE BYTES BLOCK SKIP" (from block SKIP
# of BLOCK bytes on), "skip ..." for what is left out, "nowhere NAME" for a name that points at /dev/null: the TWRP of the
# Echo Shows does that to lk and tee, against writes (devices/crown/setup.sh).  What such a name stood for is in the
# kernel's list all the same, and is copied under its device's name.  Fails, saying why, on anything not understood
_backup_plan() {
    awk -v skip="$BACKUP_SKIP" '
        function no(why) { print why > "/dev/stderr"; bad = 1; exit 1 }
        ended { no("the list goes on after its end: " $0) }
        $1 == "cid" && !cid && NF == 2 && length($2) == 32 && $2 ~ /^[0-9a-f]+$/ {
            c = $2; gsub(substr(c, 1, 1), "", c); if (c == "") no("the eMMC gives no ID of its own: " $2)
            cid = $2; next }
        $1 == "name" && NF == 3 && $2 ~ /^[A-Za-z0-9_.-]+$/ && $3 == "/dev/null" {
            if ($2 ~ /^(system|boot|vendor)(_[ab])?$/) no($2 " points at /dev/null in this TWRP: it could be neither flashed nor put back")
            nowhere[++m] = $2; next }
        $1 == "name" && NF == 3 && $2 ~ /^[A-Za-z0-9_.-]+$/ && $3 ~ /^\/dev\/block\/mmcblk0[a-z0-9]+$/ {
            d = substr($3, 12); links[$2] = d; if (!(d in name)) name[d] = $2; next }
        $1 == "dev" && NF == 3 && $2 ~ /^mmcblk0[a-z0-9]*$/ && $3 ~ /^[0-9]+$/ && $3 > 0 { dev[++n] = $2; sectors[$2] = $3; next }
        $0 == "end" { ended = 1; next }
        { no("not understood: " $0) }
        END {
            if (bad) exit 1
            if (!ended) no("the list broke off (adb gone?)")
            if (!cid) no("no ID of the eMMC")
            for (l in links) if (!(links[l] in sectors)) no(l " is " links[l] ", which the Echo does not have")
            if (sectors["mmcblk0"] < 16384 || !("mmcblk0boot0" in sectors) || !("mmcblk0boot1" in sectors))
                no("no eMMC, or not both of its boot areas (the preloader, the IDs)")
            if (!("userdata" in links)) no("no partition is called userdata: the names are not what this knows")
            print "cid", cid
            for (i = 1; i <= m; i++) print "nowhere", nowhere[i]
            for (i = 1; i <= n; i++) {
                d = dev[i]; l = d in name ? name[d] : d
                if (d == "mmcblk0") {           # the partition table, and the spare one in the last 33 sectors
                    print "mmcblk0-head /dev/block/mmcblk0 4194304 1048576 0"
                    printf "mmcblk0-tail /dev/block/mmcblk0 16896 512 %.0f\n", sectors[d] - 33
                    continue
                }
                # the replay protected block answers only signed requests, never a plain read
                out = d ~ /rpmb$/ || index(skip, " " l " ") ? "skip " : ""
                if (l in used) no("two partitions called " l)
                used[l] = 1
                printf "%s%s /dev/block/%s %.0f 1048576 0\n", out, l, d, sectors[d] * 512
            }
        }'
}

# _b_images: of a plan on stdin, the lines of what is copied
_b_images() { awk 'NF == 5 && $2 ~ "^/dev/block/"'; }

# --- which model

# The setup asks for the model in a menu, and the wrong one's firmware is what turns a flash into a brick.  Two words of
# the Echo's own, neither TWRP's (its properties are its builder's, and the person chose which TWRP went on it):
#   - device_type_id, written into the idme area where it was made: /proc/idme, of Amazon's kernel, which TWRP starts too.
#     Of the four codes in device.conf (FACTORY_CODES) only biscuit's was read off an Echo here, so a code can say no, and
#     none, or the right one, is not yet a yes
#   - ro.product.device in build.prop, inside the system partitions: what device.conf's PRODUCT was taken from.  Read in
#     the backup's copies, on this PC, so nothing depends on the tools in TWRP; and before anything is wiped all the same

_model_name() { ( . "devices/$1/device.conf" && echo "$MODEL_NAME ($1)" ) 2>/dev/null; }
_model_codes() { ( FACTORY_CODES=; . "devices/$1/device.conf"; echo $FACTORY_CODES ) 2>/dev/null; }

# _model_code: what the factory wrote, of the Echo in TWRP: sets FACTORY ("unread" where it says nothing this can read) and
# FACTORY_RAW, the answer as it came; fails where it is another model's or none this knows
_model_code() {
    local d c raw
    [[ $DEVICE =~ ^[a-z]+$ ]] && [ -f devices/$DEVICE/device.conf ] || { fail "No model is chosen ('$DEVICE')."; return 1; }
    raw=$(_b_sh 20 'cat /proc/idme/device_type_id 2>/dev/null; echo " end"' | tr '\0\n' '  ')
    [[ $raw == *" end"* ]] || { fail "The Echo does not answer."; return 1; }
    FACTORY_RAW=$(printf %s "${raw% end*}" | LC_ALL=C tr -c '[:print:]' . | cut -c1-200)
    FACTORY_RAW=${FACTORY_RAW%"${FACTORY_RAW##*[! ]}"}
    echo "device_type_id on the Echo: '$FACTORY_RAW'" >> "$LOG"
    # how the kernel writes it is not known for every model ("device_type_id: A7WX...", small letters): another model's
    # code counts wherever it stands in the answer, the chosen model's only as a word of its own
    raw=$(tr a-z A-Z <<< "$FACTORY_RAW")
    for d in devices/*/device.conf; do
        d=${d#devices/}; d=${d%/*}
        [ $d != $DEVICE ] || continue
        for c in $(_model_codes $d); do [[ $raw != *$c* ]] || break; c=; done
        [ -n "$c" ] || continue
        fail "This Echo is not the model you chose: you chose the $(_model_name $DEVICE), its factory code is that of the $(_model_name $d)."
        info "Start the setup again and choose the model on the Echo's label."; return 1
    done
    for c in $(_model_codes $DEVICE); do [[ " ${raw//[^A-Z0-9]/ } " != *" $c "* ]] || { FACTORY=$c; return 0; }; done
    if [[ ! $raw =~ ^[A-Z0-9]+$ ]]; then
        FACTORY=unread
        info "This TWRP does not show the factory's code for the model in a way known here (it says '$FACTORY_RAW'): the Fire OS on the Echo has to say it."
        return 0
    fi
    fail "This Echo's factory code, $FACTORY_RAW, is not one known of the $(_model_name $DEVICE)."
    info "Look at the model number on the Echo's label. If it is the right one, please report the code: docs/BACKUP.md"
    return 1
}

# _model_image DIR: the Fire OS in the backup's system images is the chosen model's, by every name found there.  Before
# Fire OS 6 the Dot 2 and the Echo 2 went by the codename alone, without _puffin
_model_image() {
    local img v p seen= bad=
    p=$(. "devices/$DEVICE/device.conf" && echo "$PRODUCT") && [ -n "$p" ] || return 1
    for img in "$1"/system*.img; do
        [ -f "$img" ] || continue
        while IFS= read -r v; do                   # the whole line: "donut_puffin-x" is not donut_puffin
            v=${v#*=}; seen="$seen $v"
            [ "$v" = "$p" ] || [ "$v" = "$DEVICE" ] || bad="$bad $v"
        done < <(LC_ALL=C grep -a -o '^ro\.product\.device=[^[:cntrl:]]\{1,\}' "$img" | LC_ALL=C sort -u)
    done
    if [ -n "$bad" ]; then
        fail "This Echo is not the model you chose: you chose the $(_model_name $DEVICE), the Fire OS on it is for:$bad."
        info "Start the setup again and choose the model on the Echo's label."; return 1
    fi
    [ -n "$seen" ] && return 0
    fail "Cannot tell which model this Echo is: neither system partition names one. It may be empty."
    info "Please report it: docs/BACKUP.md"; return 1
}

# --- reading

# _b_dd DEVICE BYTES BLOCK SKIP: the Echo's command for that part of it
_b_dd() { echo "$BACKUP_DD if=$1 bs=$3 skip=$4 count=$((($2 + $3 - 1) / $3))"; }
# _b_echo_sum DEVICE BYTES BLOCK SKIP: its checksum as the Echo reads it now.  2 s a MB at the slowest
_b_echo_sum() {
    local s; s=$(_b_sh $((120 + $2 / 500000)) "$(_b_dd "$@") 2>/dev/null | sha256sum" | cut -c1-64)
    case $s in *[!0-9a-f]*|e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855) return 1;; esac      # (of nothing)
    [ ${#s} = 64 ] && echo "$s"
}

# _backup_tools: which dd this TWRP has.  The Shows' own /sbin/dd refuses options that toybox's takes (devices/crown/
# setup.sh); not head -c, which toybox lacks on some Echos (scripts/system/main.sh tz_set)
_backup_tools() {
    for BACKUP_DD in "toybox dd" dd; do _b_echo_sum /dev/block/mmcblk0 512 512 0 > /dev/null && return 0; done
    BACKUP_DD=
    echo "the Echo has no dd or no sha256sum that work: '$(_b_sh 20 'toybox dd --help 2>&1 | head -1; sha256sum --help 2>&1 | head -1')'"
    return 1
}

# _b_piece DEVICE BYTES BLOCK SKIP FILE: that part of it, at most BACKUP_PIECE, into FILE.  As a file through the Echo's
# /tmp: a stream out of adb shell or exec-out may come through a terminal there, which adds a CR to every LF, and one
# into TWRP stalled for good (devices/crown/setup.sh).  5 min a piece: USB at its slowest speed takes one or two
_b_piece() {
    local try want got
    for try in 1 2 3; do
        want=$(_b_sh 300 "rm -f $BACKUP_TMP; $(_b_dd "$1" "$2" "$3" "$4") of=$BACKUP_TMP 2>/dev/null; sha256sum $BACKUP_TMP" | cut -c1-64)
        rm -f "$5"; timeout 300 adb pull $BACKUP_TMP "$5" > /dev/null || echo "adb pull ended with an error"
        got=$(wc -c 2>/dev/null < "$5" | tr -d ' ')
        [ "$got" = "$2" ] || { echo "${got:-no} bytes came, not $2"; continue; }
        got=$(_b_sum < "$5"); [ "$got" = "$want" ] && return 0
        echo "the Echo says '$want', the copy is '$got'"
    done
    return 1
}

# _backup_probe: before any copy, the way one is made, on the eMMC's first 4 MB: the same twice over, whole on this PC,
# and a part from the middle where it belongs
_backup_probe() {
    local d a b r=1; d=$(mktemp -d) || return 1
    a=$(_b_echo_sum /dev/block/mmcblk0 4194304 1048576 0) b=$(_b_echo_sum /dev/block/mmcblk0 4194304 1048576 0)
    if [ -z "$a" ] || [ "$a" != "$b" ]; then echo "probe: read twice, two checksums: '$a' '$b'"
    elif ! _b_piece /dev/block/mmcblk0 4194304 1048576 0 "$d/whole"; then echo "probe: a copy does not arrive as it is"
    elif [ "$(_b_sum < "$d/whole")" != "$a" ]; then echo "probe: what came is not what the Echo reads"
    elif ! _b_piece /dev/block/mmcblk0 1048576 1048576 2 "$d/part"; then echo "probe: a part from the middle does not arrive"
    elif ! dd if="$d/whole" bs=1048576 skip=2 count=1 2>/dev/null | cmp -s - "$d/part"; then echo "probe: dd's skip lands elsewhere"
    else r=0; fi
    _b_sh 20 "rm -f $BACKUP_TMP"; rm -rf "${d:?}"
    return $r
}

# --- a backup

# _backup_one NAME DEVICE BYTES BLOCK SKIP DIR: one copy, piece by piece, then held against the whole as the Echo reads
# it once more: its line in DIR/SHA256SUMS
_backup_one() {
    local name=$1 dev=$2 bytes=$3 bs=$4 skip=$5 dir=$6 img="$6/$1.img" at=0 n step=$((BACKUP_PIECE * 1048576)) want have
    : > "$img" || return 1
    while [ $at -lt $bytes ]; do
        n=$((bytes - at)); [ $n -le $step ] || n=$step
        _b_piece $dev $n $bs $((skip + at / bs)) "$dir/piece" || { echo "$name: broke off at $at of $bytes bytes"; return 1; }
        cat "$dir/piece" >> "$img" || return 1
        at=$((at + n))
    done
    rm -f "$dir/piece"
    want=$(_b_echo_sum $dev $bytes $bs $skip) have=$(_b_sum < "$img")
    [ -n "$want" ] && [ "$want" = "$have" ] || { echo "$name: the Echo says '$want', the copy is '$have'"; return 1; }
    echo "$want  $name.img" >> "$dir/SHA256SUMS" || return 1
    echo "$name: $bytes bytes, $want"
}

# _backup_whole DIR: finished, and every image there as SHA256SUMS has it, as many as partitions.txt lists
_backup_whole() {
    local n; n=$(_b_images < "$1/partitions.txt" | grep -c .)
    [ "$n" -gt 0 ] 2>/dev/null && [ "$(wc -l < "$1/SHA256SUMS" | tr -d ' ')" = "$n" ] || { echo "$1/SHA256SUMS does not name $n images"; return 1; }
    ( cd "$1" && sha256sum -c SHA256SUMS )
}

# _backup_matches DIR PLAN: the Echo on USB, now, is the one in DIR.  Always the same chip and the same partitions.  What
# is in them only until the setup's first write (WRITTEN), and then all of it.  After that nothing is: the firmware's
# payload has a preloader in it (docs/re-cupcake.md), and that no TWRP lets it into the boot areas is not proven
_backup_matches() {
    local dir=$1 r=0 name dev bytes bs skip now
    now=$(sed -n 's/^model //p' "$dir/partitions.txt")
    [ "$now" = "$DEVICE" ] || { echo "the backup was made as a ${now:-model it does not name}, and $DEVICE is chosen now"; return 1; }
    now=$(sed -n 's/^factory //p' "$dir/partitions.txt")
    [ "$now" = "$FACTORY" ] || { echo "the factory's code for the model was '$now' and is '$FACTORY' now"; return 1; }
    [ "$(grep -v '^#' "$dir/partitions.txt")" = "$2" ] || { echo "the Echo's ID or its partitions are not those in $dir/partitions.txt"; return 1; }
    [ ! -e "$dir/WRITTEN" ] || return 0
    while read -r name dev bytes bs skip; do
        now=$(_b_echo_sum $dev $bytes $bs $skip)
        [ -n "$now" ] && grep -qx "$now  $name\.img" "$dir/SHA256SUMS" || { echo "$name on the Echo is not what the backup has"; r=1; }
    done < <(_b_images <<< "$2")
    return $r
}

# _backup_mark FILE TEXT: whole or not at all (a full disk leaves an empty file behind a plain >)
_backup_mark() { echo "$2, $(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$1.new" && [ -s "$1.new" ] && sync && mv "$1.new" "$1"; }

_backup_undone() {
    fail "The backup is not complete."
    info "Delete or move $1, then try again. Copies that keep breaking off: the USB wires, a shorter cable, another port."
}

# _backup_make DIR PLAN
_backup_make() {
    local dir=$1 name dev bytes bs skip total=0 n=0 v
    while read -r name dev bytes bs skip; do total=$((total + bytes)); done < <(_b_images <<< "$2")
    need_space $((total / 1000000 + 200)) "The backup of the Echo's partitions" || return 1
    mkdir -p $BACKUP_DIR && mkdir -m 700 "$dir" && echo "$2" > "$dir/partitions.txt" || { fail "Could not write to $dir."; return 1; }
    while read -r name dev bytes bs skip; do
        TASK_NOTE="[ ! -f '$dir/$name.img' ] || echo \$((\$(wc -c < '$dir/$name.img') / 1000000)) MB" \
            task "Copying $name ($(((bytes + 999999) / 1000000)) MB)" _backup_one $name $dev $bytes $bs $skip "$dir" || { n=-1; break; }
        n=$((n + 1))
    done < <(_b_images <<< "$2")
    [ $n -ge 1 ] || { _backup_undone "$dir"; return 1; }       # before anything is read out of images that are not whole
    echo "# factory raw: $FACTORY_RAW" >> "$dir/partitions.txt"
    # which firmware it is, out of the images: the Echo may have been flashed before, without a backup
    for v in "$dir"/system*.img; do
        [ -f "$v" ] && for name in product.device build.version.incremental; do
            echo "# ${v##*/}: $(LC_ALL=C grep -a -o -m1 "ro\.${name//./\\.}=[^[:cntrl:]]*" "$v" | head -1)" >> "$dir/partitions.txt"
        done
    done
    _model_image "$dir" || { info "This copy is not finished. Delete $dir before you try again."; return 1; }
    # a dd that does not get as far as the eMMC's end would read the same wrong place every time, and every checksum agree
    for v in head:1 tail:32; do
        [ "$(dd if="$dir/mmcblk0-${v%:*}.img" bs=512 skip=${v#*:} count=1 2>/dev/null | head -c 8 | tr -d '\0')" = "EFI PART" ] && continue
        echo "# mmcblk0-${v%:*}.img: no partition table in it" >> "$dir/partitions.txt"
        warn "mmcblk0-${v%:*}.img has no partition table in it (GPT). The partitions themselves are not affected."
    done
    if ! task "Reading the backup back" _backup_whole "$dir" ||
        ! chmod a-w "$dir"/*.img "$dir/SHA256SUMS" "$dir/partitions.txt" || ! _backup_mark "$dir/VERIFIED" "$n images, each as the Echo read its partition"; then
        _backup_undone "$dir"; return 1
    fi
    ok "Backup: $dir ($n images, $((total / 1000000)) MB)"
    info "This Echo's own IDs and keys are in it: keep it, share it with nobody. Putting it back: docs/BACKUP.md"
}

# _backup_look: the Echo in TWRP, its model, read and probed: sets PLAN and FACTORY.  Not in a task's process: they and
# BACKUP_DD stay
_backup_look() {
    local list line name dev bytes odd=
    [ "$(adb get-state 2>/dev/null)" = recovery ] || { fail "The Echo is not in TWRP: a system that runs changes what is copied."; return 1; }
    _model_code || return 1
    list=$(_backup_list | _backup_plan 2>> "$LOG") && [ -n "$list" ] ||
        { fail "The Echo's list of partitions is not as expected."; info "why: $(tail -n 1 "$LOG")"; info "Please report that line: docs/BACKUP.md"; return 1; }
    _backup_tools >> "$LOG" || { fail "This TWRP lacks dd or sha256sum, which the backup needs."; info "why: the end of $LOG"; return 1; }
    # one that gives nothing, of an Echo that is still there: a bootloader partition is named and left out, since it is
    # never put back here; without any other the backup would not be one
    PLAN=
    while read -r line; do
        read -r name dev bytes _ <<< "$line"
        if [ -n "$(_b_images <<< "$line")" ] && ! _b_echo_sum $dev 512 512 0 > /dev/null; then
            _b_echo_sum /dev/block/mmcblk0 512 512 0 > /dev/null || { fail "The Echo no longer answers."; return 1; }
            case $name in
            lk|lk_*|tee|tee[12_]*|tz|tz_*|preloader|preloader_*) line="unread $name $dev $bytes"; odd="$odd $name";;
            *) fail "This TWRP cannot read $name ($dev): without it there is no backup to go back to."
               info "Please report it: docs/BACKUP.md"; return 1;;
            esac
        fi
        PLAN=$PLAN${PLAN:+$'\n'}$line
    done <<< "$list"
    PLAN=$PLAN$'\n'"model $DEVICE"$'\n'"factory $FACTORY"
    [ -z "$odd" ] || warn "This TWRP cannot read:$odd (bootloader). The backup is made without. Please report it: docs/BACKUP.md"
    line=$(sed -n 's/^nowhere //p' <<< "$PLAN" | tr '\n' ' ')
    [ -z "$line" ] || info "This TWRP points these names at nothing: $line- what is there is copied under its device's name (mmcblk0p...)."
    task "Trying out how copies are made" _backup_probe
}

# backup_partitions: 0 only with a finished backup of the Echo on USB as it is at this moment, or as it was before the
# setup's first write.  Writes nothing itself: whoever goes on to write calls backup_writing first
backup_partitions() {
    local PLAN FACTORY FACTORY_RAW old dir= cid
    BACKUP_NOW=
    if [ -n "$DRY" ]; then task "Copying every partition but userdata and cache to $BACKUP_DIR/, checked" backup_partitions; return 0; fi
    _backup_look || { info "Nothing was wiped or written."; return 1; }
    cid=${PLAN#cid }; cid=${cid%%[!0-9a-f]*}
    for old in $BACKUP_DIR/*-$cid-*/; do
        [ -d "$old" ] || continue
        # One that was started and not finished is neither used nor written over: it may be the only copy of something
        if [ ! -s "$old/VERIFIED" ]; then
            fail "${old%/} is a backup of this Echo that was never finished. Nothing was wiped or written."
            info "Move that folder out of $BACKUP_DIR/ (or delete it, if the Echo has not been wiped since), then try again."
            return 1
        fi
        # the one from before the first write, should there be a later one beside it
        [ -n "$dir" ] && { [ -e "$dir/WRITTEN" ] || [ ! -e "$old/WRITTEN" ]; } || dir=${old%/}
    done
    if [ -n "$dir" ]; then
        task "Checking this Echo's backup, $dir" _backup_whole "$dir" || {
            info "It is no longer what was copied. Nothing was wiped or written."
            if [ -e "$dir/WRITTEN" ]; then
                info "The Echo was written to since, so a new backup would not be the old Echo: put the damaged file back from your second copy."
            else info "Move that folder out of $BACKUP_DIR/, then try again."; fi
            return 1; }
        _model_image "$dir" || { info "Nothing was wiped or written."; return 1; }
    else
        dir=$BACKUP_DIR/$DEVICE-$cid-$(date +%Y-%m-%d)
        _backup_make "$dir" "$PLAN" || { info "Nothing was wiped or written."; return 1; }
    fi
    task "Comparing the Echo with its backup" _backup_matches "$dir" "$PLAN" || {
        fail "The Echo is not what its backup $dir has. Nothing was wiped or written."
        if [ -e "$dir/WRITTEN" ]; then
            info "Keep that backup where it is: it is the one from before the setup wrote to the Echo. Please report what differs: docs/BACKUP.md"
        else info "What differs is above. To back it up as it is now: move that folder out of $BACKUP_DIR/ (keep it), then try again."; fi
        return 1; }
    if [ -e "$dir/WRITTEN" ]; then
        info "Same storage chip, same partitions. Not compared: what is in them, the boot areas (preloader, IDs) included, since"
        info "the setup has begun to write to this Echo ($(sed 's/.*, //' "$dir/WRITTEN")). Keep $dir: it is the one from before that."
    fi
    BACKUP_NOW=$dir
}

# backup_writing: right before the first write to what is in the backup.  From here on the Echo differs from it
backup_writing() {
    [ -z "$DRY" ] || return 0
    [ -n "$BACKUP_NOW" ] && [ -s "$BACKUP_NOW/VERIFIED" ] || { fail "No backup was made or compared just now. Nothing was written."; return 1; }
    [ -s "$BACKUP_NOW/WRITTEN" ] || _backup_mark "$BACKUP_NOW/WRITTEN" "the setup writes to the Echo from here on" ||
        { fail "Could not write to $BACKUP_NOW. Nothing was written to the Echo."; return 1; }
}

# _backup_known: the Echo on adb, in TWRP or running, has a finished backup that was compared with it before the first
# write (WRITTEN), as the model chosen now.  By the eMMC's ID: what is in the partitions the setup has changed since
_backup_known() {
    local cid d; cid=$(_b_sh 20 'cat /sys/class/block/mmcblk0/device/cid' 2>/dev/null)
    [ ${#cid} = 32 ] || return 1
    for d in $BACKUP_DIR/*-$cid-*/; do
        [ -s "$d/VERIFIED" ] && [ -s "$d/WRITTEN" ] && grep -qx "cid $cid" "$d/partitions.txt" &&
            grep -qx "model $DEVICE" "$d/partitions.txt" && task "Checking this Echo's backup" _backup_whole "$d" && return 0
    done
    return 1
}

# backup_before STEP: what scripts/setup.sh asks before every step, however it came there ("skip this step", "Keep it as it
# is", --from): the steps that write to the Echo's partitions do not start without its backup.  Models with BACKUP=1
backup_before() {
    local a p FACTORY FACTORY_RAW
    [ "$BACKUP" = 1 ] && [ -z "$DRY" ] || return 0
    case $1 in root|network|install) ;; *) return 0;; esac         # (flash: its own step_flash, after its other checks)
    pick_serial
    waitfor "Waiting for the Echo on adb|The Echo is on adb" 'adb_is recovery || adb_is device' "$TWRP_HINT" || return 1
    if adb_is device; then
        a=$(_b_sh 20 'getprop ro.product.device'); p=$(. "devices/$DEVICE/device.conf" && echo "$PRODUCT")
        [ -n "$a" ] && { [ "$a" = "$p" ] || [ "$a" = "$DEVICE" ]; } ||
            { fail "The Echo on adb says it is '${a:-nothing}', not the $(_model_name $DEVICE) you chose. Nothing was written."; return 1; }
    else _model_code || return 1; fi
    _backup_known && return 0
    warn "No backup of this Echo here was compared with it yet. Nothing is written to it before that."
    if ! adb_is recovery; then
        [[ $ANDROID_SERIAL != *:* ]] || { fail "It is made from TWRP, over USB: connect the Echo to this PC, and start again without ANDROID_SERIAL."; return 1; }
        task "Restarting into TWRP" adb reboot recovery && wait_adb recovery "$TWRP_HINT" || return 1
    fi
    backup_partitions && backup_writing || return 1
    [ "$1" = root ] || { task "Restarting the Echo" adb reboot && wait_adb device; }
}

# --- a partition back (scripts/restore-partition.sh)

# restore_partition DIR NAME: refuses everything but the partitions an install writes: a wrong lk, tee or preloader and
# the Echo may not start again.  Where it goes is asked of the Echo, never typed
restore_partition() {
    local dir=${1%/} name=$2 PLAN FACTORY FACTORY_RAW DEVICE line dev bytes sum img a
    case $name in system_[ab]|boot_[ab]|vendor_[ab]) ;; *) fail "$name: only system, boot and vendor, of slot _a or _b, are put back here (docs/BACKUP.md)."; return 1;; esac
    [ -s "$dir/VERIFIED" ] || { fail "$dir is not a finished backup."; return 1; }
    DEVICE=$(sed -n 's/^model //p' "$dir/partitions.txt")            # as it was made: nothing is chosen here
    [[ $DEVICE =~ ^[a-z]+$ ]] || { fail "$dir names no model. Nothing was written."; return 1; }
    task "Checking the backup" _backup_whole "$dir" && _model_image "$dir" || return 1
    _backup_look || return 1
    [ "$BACKUP_DD" = "toybox dd" ] || { fail "This TWRP has no toybox dd, the only one seen to write here."; return 1; }
    [ "$(grep -v '^#' "$dir/partitions.txt")" = "$PLAN" ] || { fail "This is not the Echo in $dir, or its partitions are others now. Nothing was written."; return 1; }
    line=$(grep "^$name " <<< "$PLAN") img=$dir/$name.img
    read -r _ dev bytes _ <<< "$line"; sum=$(sed -n "s/^\([0-9a-f]*\)  $name\.img\$/\1/p" "$dir/SHA256SUMS")
    [ -n "$dev" ] && [ ${#sum} = 64 ] && [ "$(wc -c < "$img" | tr -d ' ')" = "$bytes" ] || { fail "$name is not in $dir as it should be. Nothing was written."; return 1; }
    task "Unmounting $name" _restore_umount $dev || { fail "$name is in use on the Echo. Nothing was written."; info "adb reboot recovery, then try again."; return 1; }
    warn "$name ($dev, $((bytes / 1000000)) MB) is written over with $img."
    prompt a "Type $name to go on:"
    [ "$a" = "$name" ] || { info "Nothing was written."; return 1; }
    RESTORING=$name
    task "Writing $name" _restore_write $dev $bytes "$img" && [ "$(_b_echo_sum $dev $bytes 1048576 0)" = "$sum" ] ||
        { fail "$name on the Echo is not as in the backup now. Do not restart the Echo: run this again."; return 1; }
    RESTORING=
    ok "$name is as in the backup, read back from the Echo"
}

# restore_stopped: Ctrl-C.  A task runs in the background, where bash has it ignore Ctrl-C: it and what it started are
# ended here, and the piece the Echo is writing at that moment is waited for, before this says that it stopped
restore_stopped() {
    trap '' INT TERM
    [ -z "$RESTORING" ] || say "Stopping: still writing, until the piece on its way is done ..."
    if [ -n "$TASK_PID" ]; then _kill_tree $TASK_PID; wait $TASK_PID 2>/dev/null; fi
    _b_sh 330 "while pidof dd > /dev/null 2>&1; do sleep 1; done; sync; rm -f $BACKUP_TMP" > /dev/null
    [ -n "$TTY" ] && printf '\e[?25h\e[?7h\r\e[K'
    if [ -n "$RESTORING" ]; then fail "Stopped. $RESTORING may be half written. Leave the Echo in TWRP and run this again."
    else say "Stopped. Nothing was being written."; fi
    exit 130
}
_kill_tree() { local c; kill -STOP $1 2>/dev/null; for c in $(pgrep -P $1); do _kill_tree $c; done; kill $1 2>/dev/null; kill -CONT $1 2>/dev/null; }

# _restore_umount DEVICE: whatever is mounted from it, under any of its names; nothing may be left, nor a layer above it
_restore_umount() {
    local left
    left=$(_b_sh 60 "held() { while read -r s m _; do case \$s in /*) [ \"\$(readlink -f \"\$s\")\" != $1 ] || echo \"\$m\";; esac; done < /proc/mounts; }
        for m in \$(held); do umount \"\$m\" 2>&1; done
        held; ls /sys/class/block/${1##*/}/holders; echo end")
    [ "$left" = end ] || { echo "still in use: $left"; return 1; }
}

# _restore_write DEVICE BYTES IMAGE: as write_system does on the Shows (devices/crown/setup.sh), in pieces: one that is
# there already is passed over, so a write cut short goes on where it stopped
_restore_write() {
    local dev=$1 bytes=$2 img=$3 mb=$BACKUP_PIECE at=0 n want tmp; tmp=$(mktemp) || return 1
    while [ $((at * 1048576)) -lt $bytes ]; do
        n=$((bytes - at * 1048576)); [ $n -le $((mb * 1048576)) ] || n=$((mb * 1048576))
        dd if="$img" of="$tmp" bs=1048576 skip=$at count=$mb 2>/dev/null && [ "$(wc -c < "$tmp" | tr -d ' ')" = $n ] || break
        want=$(_b_sum < "$tmp")
        if [ "$(_b_echo_sum $dev $n 1048576 $at)" != "$want" ]; then
            timeout 300 adb push "$tmp" $BACKUP_TMP > /dev/null && [ "$(_b_sh 60 "sha256sum $BACKUP_TMP" | cut -c1-64)" = "$want" ] ||
                { echo "at $at MB: arrived damaged"; break; }
            _b_sh 300 "toybox dd if=$BACKUP_TMP of=$dev bs=1048576 seek=$at conv=notrunc 2>&1; sync; echo 3 > /proc/sys/vm/drop_caches"
            [ "$(_b_echo_sum $dev $n 1048576 $at)" = "$want" ] || { echo "at $at MB: reads back different"; break; }
        fi
        at=$((at + mb))
    done
    _b_sh 20 "rm -f $BACKUP_TMP"; rm -f "$tmp"
    [ $((at * 1048576)) -ge $bytes ]
}
