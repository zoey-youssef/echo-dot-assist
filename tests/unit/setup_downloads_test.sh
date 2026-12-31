#!/bin/bash
# What the guided setup downloads (docs/DOWNLOADS.md): only the pinned file is used, any other is deleted.  Stand-ins for
# curl and unzip: nothing is downloaded, nothing installed.  (uv and gamer-firebreak: setup_firebreak_test.sh.)
cd "$(dirname "$0")/../.." || exit 1
Q=$(mktemp -d) && [ -n "$Q" ] || exit 1; trap 'rm -rf "${Q:?}"' EXIT; fail=0; TOP=$PWD
ok_() { if [ "$1" = 0 ]; then echo "ok   $2"; else echo "FAIL $2"; fail=1; fi; }
. scripts/lib/setup.sh > /dev/null 2>&1
LOG=$Q/log TTY= DRY=
curl() { echo "curl $*" >> $Q/calls; while [ $# -gt 0 ]; do [ "$1" != -o ] || cp $Q/served "$2"; shift; done; return ${CURL_EXIT:-0}; }
unzip() {                                  # ... -d DIR: the compiler early on, the rest after it
    echo "unzip $*" >> $Q/calls; local d; while [ $# -gt 0 ]; do [ "$1" != -d ] || d=$2; shift; done
    d=$d/${NDK##*/}; mkdir -p $d/toolchains/llvm/prebuilt/linux-x86_64/bin; cp $Q/served $d/toolchains/llvm/prebuilt/linux-x86_64/bin/clang; chmod +x $d/toolchains/llvm/prebuilt/linux-x86_64/bin/clang
    [ -z "$UNZIP_KILLED" ] || sh -c 'kill -9 $PPID'; [ -z "$UNZIP_EXIT" ] || return $UNZIP_EXIT; echo last > $d/last
}
free_mb() { echo 99999; }
get() { rm -rf "${Q:?}/pc"; mkdir $Q/pc; : > $Q/calls; ( cd $Q/pc && ndk_get ) > $Q/out 2>&1; r=$?; }
clean() { [ ! -e $Q/pc/toolchain/ndk.zip ]; }

# --- the NDK
echo "the real one" > $Q/served; pin=$NDK_SHA256
get; [ $r != 0 ] && clean && ! grep -q unzip $Q/calls && grep -q "not the pinned file" $Q/out; ok_ $? "NDK: another file than the pinned one: deleted, not unpacked"
NDK_SHA256=$(sha256sum < $Q/served | cut -c1-64)
get; [ $r = 0 ] && clean && grep -q unzip $Q/calls; ok_ $? "NDK: the pinned file is unpacked"
( cd $Q/pc && : > $Q/calls && ndk_get ) > $Q/out 2>&1 && [ ! -s $Q/calls ]; ok_ $? "NDK: there already: not downloaded again"
for how in UNZIP_EXIT UNZIP_KILLED; do
    eval "$how=9"; get; [ $r != 0 ] && [ ! -e $Q/pc/$NDK ]; ok_ $? "NDK: an unpacking that broke off ($how), its compiler there: not taken for an NDK"
    eval "$how="; : > $Q/calls; ( cd $Q/pc && ndk_get ) > $Q/out 2>&1 && grep -q curl $Q/calls && [ -e $Q/pc/$NDK/last ] && [ "$(ls $Q/pc/toolchain)" = "${NDK##*/}" ]; ok_ $? "...and fetched and unpacked again the next time, nothing else left"
done
mkdir -p $Q/old/$NDK/bin $Q/old/toolchain/ndk.new/${NDK##*/}; : > $Q/old/$NDK/bin/stray; : > $Q/old/toolchain/ndk.new/${NDK##*/}/half; ( cd $Q/old && ndk_get ) > $Q/out 2>&1 && [ -e $Q/old/$NDK/last ] && [ ! -e $Q/old/$NDK/bin/stray ] && [ ! -e $Q/old/$NDK/half ] && [ "$(ls $Q/old/toolchain)" = "${NDK##*/}" ]; ok_ $? "NDK: a folder without the compiler, and what a setup that was killed left: replaced"
CURL_EXIT=18; get; CURL_EXIT=; [ $r != 0 ] && clean && ! grep -q unzip $Q/calls; ok_ $? "NDK: a download that broke off leaves nothing"
echo "and a byte more" >> $Q/served; get; [ $r != 0 ] && clean && ! grep -q unzip $Q/calls; ok_ $? "NDK: a changed file"
DRY=1; get; DRY=; [ $r = 0 ] && [ ! -s $Q/calls ] && [ ! -e $Q/pc/toolchain ] && grep -q "Downloading Android NDK" $Q/out; ok_ $? "NDK: a dry run names it and does nothing"
[ "$pin" = "$(sed -n 's/^  NDK_SHA256: //p' .github/workflows/build.yml)" ] && [ ${#pin} = 64 ]; ok_ $? "NDK: the same pin as CI's"
s=0; for f in devices/*/setup.sh; do grep -q 'lib/firebreak.sh' $f || grep -q '^ *ndk_get || return 1' $f || { echo "     $f"; s=1; }; done
grep -q '^ *ndk_get || return 1' scripts/lib/firebreak.sh || s=1; ! grep -n 'ndk\.zip\|NDK_URL' devices/*/setup.sh scripts/lib/firebreak.sh || s=1
ok_ $s "NDK: every model takes it that way, none by one of its own"

# --- the rest: a pin where the setup looks for one (an empty sum would let any file through: _good)
hex() { [[ $1 =~ ^[0-9a-f]{64}$ ]]; }
s=0; for c in devices/*/device.conf; do ( FIRMWARE_FILE= FIRMWARE_SHA256=; . $c; [ -z "$FIRMWARE_FILE" ] || hex "$FIRMWARE_SHA256" ) || { echo "     $c"; s=1; }; done
ok_ $s "the firmware of every model has its checksum"
s=0; for m in crown checkers cronos; do ( QEMU_SHA256= ADBD_SHA256=; eval "$(grep '^QEMU_SHA256=' devices/$m/setup.sh)"; . devices/$m/device.conf; hex "$QEMU_SHA256" && hex "$ADBD_SHA256" ) || { echo "     $m"; s=1; }; done
hex $MAGISK_SHA256 && hex $MAGISKPOLICY_SHA256 || s=1; ok_ $s "Magisk's policy tool, the Shows' qemu-arm and adbd too"
# magiskpolicy_get and adbd_get against another file than the pinned one.  Programs, not functions: they run under sh -c
mkdir -p $Q/pc2 $Q/bin; unset -f curl
printf '#!/bin/sh\necho curl >> %s/ran\nwhile [ $# -gt 0 ]; do [ "$1" != -o ] || echo other > "$2"; shift; done\n' $Q > $Q/bin/curl
printf '#!/bin/sh\necho python3 >> %s/ran\necho other > "$4"\n' $Q > $Q/bin/python3; chmod +x $Q/bin/*
for g in magiskpolicy_get:curl adbd_get:python3; do
    : > $Q/ran; ( cd $Q/pc2; PATH=$Q/bin:$PATH SEPOLICY_TOOL=fw/tool ADBD=fw/adbd ADBD_SHA256=$MAGISK_SHA256; ${g%:*} ) > $Q/out 2>&1; r=$?
    [ $r != 0 ] && grep -q ${g#*:} $Q/ran && [ -z "$(find $Q/pc2 -type f)" ]; ok_ $? "${g%:*}: another file than the pinned one: fails, nothing left"
done
exit $fail
