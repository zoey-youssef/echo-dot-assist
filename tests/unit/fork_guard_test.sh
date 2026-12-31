#!/bin/bash
# This tree is a fork (keys/release.conf UPSTREAM_REPO): its setup offers a build here or the fork's own signed releases,
# never upstream's, and nothing makes upstream the place updates come from.  In a git repository of its own, with a
# stand-in curl to which every tag, release and file is there, as if GitHub had all of it.
cd "$(dirname "$0")/../.." || exit 1; ROOT=$PWD; Q=$(mktemp -d) && [ -n "$Q" ] || exit 1; trap 'rm -rf "${Q:?}"' EXIT; fail=0
ok_() { if [ "$1" = 0 ]; then echo "ok   $2"; else echo "FAIL $2"; fail=1; fi; }
mkdir -p $Q/r/build/donut $Q/bin; cp -R scripts keys devices $Q/r/; cp Makefile .gitignore $Q/r/; cd $Q/r || exit 1
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null; unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
g() { git -c user.name=t -c user.email=t@example.invalid "$@"; }
g init -q . && g add -A && g commit -qm x && g tag "v$(TZ=UTC0 git log -1 --format=%cd --date=format-local:%Y.%m.%d.%H%M%S)" && g tag v2020.01.01.000000
# the rest of the tree as links git does not see: what a bundle and its NOTICE are made of
for e in "$ROOT"/*; do n=${e##*/}; case $n in secrets|build) ;; *) [ -e "$n" ] || { ln -s "$e" "$n"; echo "/$n" >> .git/info/exclude; };; esac; done
cat > $Q/bin/curl <<X
#!/bin/sh
echo "\$*" >> $Q/asked
case "\$*" in *api.github.com*) echo '{"object": {"sha": "$(git rev-parse HEAD)", "type": "commit"}}';; esac
X
chmod +x $Q/bin/curl; export PATH=$Q/bin:$PATH
. keys/release.conf
libs='. scripts/lib/setup.sh; . scripts/lib/device.sh; . scripts/lib/build.sh; release_load'
low() { printf %s "$1" | tr A-Z a-z; }
[ -n "$UPSTREAM_REPO" ] && [ "$(low "$UPDATE_REPO")" != "$(low "$UPSTREAM_REPO")" ]; ok_ $? "updates come from $UPDATE_REPO, not $UPSTREAM_REPO"

( eval "$libs" 2> /dev/null; type build_mode prebuilt_tag prebuilt_fetch release_load ) > /dev/null; ok_ $? "the scripts' functions are there"

# build_mode as a person at a terminal gets it: whatever is offered, the first choice taken; -> mode and the words
mode() { rm -f build/donut/setup.build $Q/asked; ( DEVICE=donut OUT=build/donut; eval "$libs"
    TTY=1 DRY= WINDOWS=$1 LOG=/dev/null; menu() { echo "offered: $2"; printf -v "$1" 0; }; build_path_ok() { :; }
    build_mode; r=$?; echo "mode ${BUILD_MODE:-none} $r" ) 2>&1; }
o=$(mode ""); echo "$o" | grep -q '^mode source 0' && ! echo "$o" | grep -q offered; ok_ $? "no key of its own: built here, nothing offered"
[ ! -s $Q/asked ]; ok_ $? "...and GitHub not even asked"
o=$(mode 1); echo "$o" | grep -q "publishes no builds" && ! echo "$o" | grep -q "git checkout"; ok_ $? "on Windows: said that nothing can be built, no release named"
load() { bash -c 'DEVICE=donut OUT=build/donut; '"$libs; $1" 2>&1; }
o=$(load 'PREBUILT=1; build_binaries'); [ $? != 0 ] && [ ! -s $Q/asked ]; ok_ $? "PREBUILT=1: refused, nothing downloaded"
o=$(load 'prebuilt_fetch v2020.01.01.000000'); [ $? != 0 ] && [ ! -s $Q/asked ]; ok_ $? "a release by its tag: refused, nothing downloaded"
printf 'v1 %s v1\nhassmic\n' "$(git rev-parse HEAD)" > build/donut/PREBUILT
load 'prebuilt_current' > /dev/null; [ $? != 0 ]; ok_ $? "an upstream build left in build/: not taken for current"; rm build/donut/PREBUILT

# no release key onto an Echo while the fork has none: in no bundle, no install, and an older one's goes
for f in hassmic runas plugrun otatool; do echo $f > build/donut/$f; done
python3 scripts/otatool.py keygen $Q/k.key $Q/k.pub > /dev/null
packed() { rm -rf $Q/u; DEVICE=donut sh scripts/bundle.sh $Q/k.key 1 > /dev/null 2>&1 && python3 scripts/otatool.py install $Q/k.pub build/donut/hassmic.bundle build/donut/hassmic.bundle.sig $Q/u > /dev/null && [ -f $Q/u/main.sh ]; }
# listed SCRIPT: the release.pub an installer sends; "no list" where its list could not be read from the script
listed() { local l; l=$(load "DDIR=devices/donut; $(sed -n '/^FILES="/,/"$/{p;/"$/q;}' $1); printf '%s\n' \$FILES"); grep -q '/main.sh$' <<< "$l" || { echo "no list"; return; }; grep '/release.pub$' <<< "$l"; }
packed && [ ! -e $Q/u/release.pub ]; ok_ $? "a bundle: no release.pub in it"
for i in system boot; do [ -z "$(listed scripts/install-$i.sh)" ]; ok_ $? "install-$i.sh: sends none"; done
mkdir -p secrets; cp keys/release.pub secrets/release.pub
printf 'UPDATE_REPO=me/fork\nRELEASE_PUB=secrets/release.pub\n' > secrets/fork.conf
o=$(mode ""); echo "$o" | grep -q '^mode source 0' && packed && [ ! -e $Q/u/release.pub ]; ok_ $? "a copy of upstream's key as secrets/release.pub: no key of its own"
cp $Q/k.pub secrets/release.pub
packed && cmp -s $Q/u/release.pub $Q/k.pub; ok_ $? "a key of its own: in the bundle"
for i in system boot; do [ "$(listed scripts/install-$i.sh)" = secrets/release.pub ]; ok_ $? "...and install-$i.sh sends it"; done
mkdir -p $Q/sys $Q/src $Q/run; : > $Q/run/x; echo k > $Q/sys/release.pub
eval "$(grep '^release_pub() ' scripts/system/main.sh)"
[ -z "$(D=$Q/run SYS=$Q/sys release_pub)" ]; ok_ $? "main.sh: a running copy without a key does not take the factory copy's"
echo k > $Q/run/release.pub; [ "$(D=$Q/run SYS=$Q/sys release_pub)" = $Q/run/release.pub ]; ok_ $? "...one with a key has its own"
l=$(grep 'rm -f $H/release.pub' scripts/system/sysinstall.sh); [ -n "$l" ] && ( H=$Q/sys SRC=$Q/src; eval "$l" ); [ ! -e $Q/sys/release.pub ]; ok_ $? "sysinstall.sh: an older build's key goes with it"
echo k > $Q/sys/release.pub; echo k > $Q/src/release.pub; ( H=$Q/sys SRC=$Q/src; eval "$l" ); [ -e $Q/sys/release.pub ]; ok_ $? "...and stays where the build has one"
o=$(mode ""); echo "$o" | grep -q "offered: Use it"; ok_ $? "with a key of its own: the fork's release offered"
grep -q "/me/fork/" $Q/asked && ! grep -qi "$UPSTREAM_REPO" $Q/asked; ok_ $? "...asked of the fork alone"
for r in "$UPSTREAM_REPO" "$(low "$UPSTREAM_REPO")"; do
    printf 'UPDATE_REPO=%s\nRELEASE_PUB=secrets/release.pub\n' "$r" > secrets/fork.conf
    load 'echo loaded' | grep -q "a fork of"; ok_ $? "fork.conf naming $r: the scripts stop"
    make -s -n build/hassmic-host 2>&1 | grep -q "a fork of"; ok_ $? "...and so does make"
done
rm -r "${Q:?}/r/secrets"
make -n build/hassmic-host 2>&1 | grep -q "a fork of"; [ $? != 0 ]; ok_ $? "make as the tree is: not stopped by it"
sh scripts/fork-release.sh "$UPDATE_REPO" 2>&1 | grep -q "this project itself"; [ $? != 0 ]; ok_ $? "fork-release.sh takes this fork's own name"
sh scripts/fork-release.sh "$UPSTREAM_REPO" 2>&1 | grep -q "this project itself"; ok_ $? "...and refuses upstream's"
exit $fail
