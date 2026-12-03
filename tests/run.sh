#!/bin/sh
# Tests of scripts/entware-webos.sh and scripts/profile.sh on a fake root, under the shell given
# (the TV has BusyBox sh; Debian's sh is dash):
#   sh tests/run.sh "busybox sh"
#   sh tests/run.sh dash
# mount, umount, mountpoint, df, wget and sleep are stubs (tests/stubs); generic.sh is a stand-in
# (tests/fixtures/generic.sh); the package index is a cut of the real one (tests/fixtures/Packages:
# entware-opt's 18 packages and two that are not its).
set -u

SH=${1:-sh}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$ROOT/tests
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
REAL_SLEEP=$(command -v sleep)
PATH=$T/stubs:$PATH
export PATH
export FIXTURES=$T/fixtures
ID=webos.entware.installer
PASS=0
FAILS=0
NAME=

ok() { PASS=$((PASS + 1)); }
bad() { FAILS=$((FAILS + 1)); echo "  FAIL [$NAME] $*"; }
check() {   # check <description> <command...>
    d=$1; shift
    if "$@"; then ok; else bad "$d"; fi
}
eq() {      # eq <description> <expected> <actual>
    if [ "$2" = "$3" ]; then ok; else bad "$1: expected '$2', got '$3'"; fi
}
has() { printf '%s\n' "$2" | grep -qxF "$1"; }
contains() { grep -qF "$1" "$2" 2> /dev/null; }
# The journal has a line with this text after its time.
journal() { grep -qF " $1" "$R/tmp/entware-webos.log" 2> /dev/null; }

# A fresh fake TV: the app installed, /opt empty, a feed with the cut index and the stand-in.
new_tv() {
    NAME=$1
    R=$WORK/$1
    mkdir -p "$R/opt" "$R/home/root" "$R/media" "$R/tmp" "$R/var/lib/webosbrew/init.d"
    A=$R/media/developer/apps/usr/palm/applications/$ID
    mkdir -p "$A/scripts"
    echo '{"id":"webos.entware.installer"}' > "$A/appinfo.json"
    sed 's/@VERSION@/0.0.0-test/' "$ROOT/scripts/entware-webos.sh" > "$A/scripts/entware-webos.sh"
    cp "$ROOT/scripts/profile.sh" "$ROOT/scripts/motd.sh" "$A/scripts/"
    F=$R/feed
    mkdir -p "$F/armv7sf-k3.2/installer"
    gzip -c "$FIXTURES/Packages" > "$F/armv7sf-k3.2/Packages.gz"
    cp "$FIXTURES/generic.sh" "$F/armv7sf-k3.2/installer/generic.sh"
    D=$R/media/developer/apps/var/lib/$ID
    LINK=$R/var/lib/webosbrew/init.d/00_webos_entware_installer
    PROFILE=$R/home/root/.profile
    export EW_PREFIX=$R FEED=http://fake.feed FAKE_FEED_DIR=$F FAKE_MOUNTS=$R/.mounts \
        FAKE_DF_ASKED=$R/.df FAKE_RC_LOG=$R/.rc FAKE_DF_FREE=999999 FAKE_NET=1 FAKE_UMOUNT_FAIL=0 \
        GONE_WAIT=0 EW_SH="$SH" PROC_DIR=$R/proc ETC_OPKG_CONF=$R/etc/opkg/opkg.conf \
        EW_KILL=fakekill FAKE_KILL_LOG=$R/.kill FAKE_LUNA_LOG=$R/.luna
    unset FAKE_SLEEP_HOOK FAKE_SLEEP_REAL FAKE_KILL_STUBBORN
    mkdir -p "$R/proc" "$R/etc/opkg"
    echo 'src/gz system http://example.invalid/feed' > "$ETC_OPKG_CONF"
    : > "$FAKE_KILL_LOG"
    : > "$FAKE_MOUNTS"
    : > "$FAKE_RC_LOG"
}

ew() { $SH "$A/scripts/entware-webos.sh" "$@"; }
val() { printf '%s\n' "$1" | sed -n "s/^$2=//p"; }

# Starts an install and waits for the background job.
install_wait() {
    ew install "$@" > /dev/null
    i=0
    while [ "$(cat "$R/tmp/entware-webos.state" 2> /dev/null)" = running ] && [ $i -lt 100 ]; do
        "$REAL_SLEEP" 0.1; i=$((i + 1))
    done
    cat "$R/tmp/entware-webos.state"
}

# Runs the init.d link the way run-parts does (no arguments) and waits for the detached part.
boot_wait() {
    $SH "$LINK" > /dev/null 2>&1
    i=0
    "$REAL_SLEEP" 0.2
    while pgrep -f "entware-webos.sh _boot" > /dev/null 2>&1 && [ $i -lt 100 ]; do
        "$REAL_SLEEP" 0.1; i=$((i + 1))
    done
}

# Expected room for the cut index: installed + download (bytes, summed by hand from the fixture)
# + the unpacked index, in KB rounded up, + 1024 KB for the installer.
LIST=$(wc -c < "$FIXTURES/Packages")
NEED=$(((8048640 + 3278235 + LIST + 1023) / 1024 + 1024))
WANT=$((NEED + 102400))

# --- install --------------------------------------------------------------------------------------

new_tv install
s=$(ew status)
eq "first line" "ew=1" "$(printf '%s\n' "$s" | head -n 1)"
eq "not installed" 0 "$(val "$s" installed)"
eq "job idle" idle "$(val "$s" job)"
eq "install done" "done" "$(install_wait)"
s=$(ew status)
for k in installed mounted boot profile opt_dir; do eq "$k" 1 "$(val "$s" $k)"; done
eq "opkg default" 1 "$(val "$s" opkg)"
eq "motd default" 0 "$(val "$s" motd)"
check "data in /media/entware" test -x "$R/media/entware/opt/bin/opkg"
check "the link is a symlink to the copy" test "$(readlink "$LINK")" = "$D/entware-webos.sh"
check "the copy is executable" test -x "$D/entware-webos.sh"
check "profile.sh rendered" contains "$D/settings" "$D/profile.sh"
check "no placeholders left" sh -c "! grep -q '@DIR@\|@OPT@' '$D/profile.sh'"
check "motd.sh copied" test -f "$D/motd.sh"
check "rc.unslung started" contains "rc.unslung start" "$FAKE_RC_LOG"
check "one block" test "$(grep -c '^# >>> entware-webos >>>$' "$PROFILE")" = 1
check "backup made" test -f "$PROFILE.entware-bak"
check "df asked about /media" test "$(cat "$FAKE_DF_ASKED")" = "$R/media"
cp "$PROFILE" "$WORK/profile.1"
cp "$D/settings" "$WORK/settings.1"
eq "second install done" "done" "$(install_wait)"
check "second install: .profile unchanged" cmp -s "$PROFILE" "$WORK/profile.1"
check "second install: settings unchanged" cmp -s "$D/settings" "$WORK/settings.1"
check "second install: one mount" test "$(grep -c . "$FAKE_MOUNTS")" = 1
s=$(ew log)
check "log shows adopting" sh -c "printf '%s\n' \"\$1\" | grep -qF 'Entware is already in $R/media/entware: adopting it'" _ "$s"
check "journal: lines carry the time" sh -c "printf '%s\n' \"\$1\" | sed 1d | grep -qvE '^[0-9][0-9]:[0-9][0-9]:[0-9][0-9] ' && exit 1 || exit 0" _ "$s"
check "journal: base system counted" journal "base system: 18 packages"
check "journal: generic.sh output kept" journal "   Info: Congratulations!"
check "journal: boot link named" journal "boot link: $LINK ->"
s=$(ew enable)
eq "enable again" enabled "$(val "$s" result)"
check "enable again: .profile unchanged" cmp -s "$PROFILE" "$WORK/profile.1"

new_tv arch
eq "install --arch done" failed "$(install_wait --arch aarch64-k3.10)"
eq "arch saved" aarch64-k3.10 "$(val "$(ew status)" arch)"
check "the log names the missing index" contains "could not read the package index" "$R/tmp/entware-webos.log"

new_tv no-opt
rmdir "$R/opt"
eq "no /opt: opt_dir" 0 "$(val "$(ew status)" opt_dir)"
eq "no /opt: install fails" failed "$(install_wait)"
check "no /opt: says so" contains "does not exist on this TV" "$R/tmp/entware-webos.log"

new_tv adopt
mkdir -p "$R/media/entware/opt/bin" "$R/media/entware/opt/etc"
printf '#!/bin/sh\n' > "$R/media/entware/opt/bin/opkg"
chmod 755 "$R/media/entware/opt/bin/opkg"
export FAKE_NET=0
eq "adopt without network" "done" "$(install_wait)"
check "adopt: no room check" sh -c "! grep -q '== room' '$R/tmp/entware-webos.log'"
eq "adopt: mounted" 1 "$(val "$(ew status)" mounted)"

# --- room -----------------------------------------------------------------------------------------

new_tv space
export FAKE_DF_FREE=$WANT
s=$(ew space)
eq "need" "$NEED" "$(val "$s" space_need_kb)"
eq "want = need + 100 MB" "$WANT" "$(val "$s" space_want_kb)"
eq "packages counted once" 18 "$(val "$s" space_packages)"
eq "free = want: ok" ok "$(val "$s" space)"
export FAKE_DF_FREE=$((WANT - 1))
eq "free = want - 1: low" low "$(val "$(ew space)" space)"
export FAKE_DF_FREE=$NEED
eq "free = need: low" low "$(val "$(ew space)" space)"
export FAKE_DF_FREE=$((NEED - 1))
eq "free = need - 1: short" short "$(val "$(ew space)" space)"
export FAKE_DF_FREE=999999 FAKE_NET=0
s=$(ew space)
eq "no network: unknown" unknown "$(val "$s" space)"
eq "no network: free still known" 999999 "$(val "$s" space_free_kb)"
# A dependency named by what it provides counts the same.
export FAKE_NET=1
sed '/^Package: entware-opt$/,/^$/ s/^\(Depends: .*\)terminfo,/\1terminfo-any,/' "$FIXTURES/Packages" |
    gzip -c > "$F/armv7sf-k3.2/Packages.gz"
s=$(ew space)
eq "Provides resolved" "$NEED" "$(val "$s" space_need_kb)"
eq "Provides: still 18" 18 "$(val "$s" space_packages)"

new_tv space-low
export FAKE_DF_FREE=$((WANT - 1))
eq "low: install goes on" "done" "$(install_wait)"
check "low: warning in the log" contains "warning: less than 102400 KB" "$R/tmp/entware-webos.log"

new_tv space-short
export FAKE_DF_FREE=$((NEED - 1))
eq "short: install refused" failed "$(install_wait)"
check "short: nothing created" test ! -e "$R/media/entware"
check "short: nothing mounted" test ! -s "$FAKE_MOUNTS"
check "short: no link" test ! -e "$LINK"
check "short: no .profile" test ! -e "$PROFILE"

new_tv space-offline
export FAKE_NET=0
eq "offline: install refused" failed "$(install_wait)"
check "offline: nothing created" test ! -e "$R/media/entware"

# --- ~/.profile and the old setup -----------------------------------------------------------------

new_tv migrate
cat > "$PROFILE" << 'EOF'
PATH=$PATH:/opt/sbin:/opt/bin
alias epkg="/opt/bin/opkg "
alias opkg="/opt/bin/opkg "

export TERM=xterm-256color

# my own line
echo hello
EOF
cp "$PROFILE" "$WORK/profile.orig"
printf '#!/bin/sh\n## First run of Entware integration\n' > "$R/var/lib/webosbrew/init.d/00_entware"
s=$(ew status)
eq "legacy lines seen" 1 "$(val "$s" legacy_profile)"
eq "legacy init.d seen" 1 "$(val "$s" legacy_initd)"
eq "migrate: install" "done" "$(install_wait)"
s=$(ew status)
eq "legacy lines gone" 0 "$(val "$s" legacy_profile)"
eq "legacy init.d gone" 0 "$(val "$s" legacy_initd)"
check "old init script kept beside init.d" contains "Entware integration" "$R/var/lib/webosbrew/00_entware.bak"
check "other lines kept" contains "export TERM=xterm-256color" "$PROFILE"
check "other .profile lines kept" contains "echo hello" "$PROFILE"
check "no PATH line" sh -c "! grep -qxF 'PATH=\$PATH:/opt/sbin:/opt/bin' '$PROFILE'"
check "backup is the original" cmp -s "$PROFILE.entware-bak" "$WORK/profile.orig"

new_tv legacy-link
mkdir -p "$R/home/root/my"
printf '#!/bin/sh\n# the user\047s own\n' > "$R/home/root/my/00_entware"
ln -s "$R/home/root/my/00_entware" "$R/var/lib/webosbrew/init.d/00_entware"
install_wait > /dev/null
check "old link removed" test ! -e "$R/var/lib/webosbrew/init.d/00_entware"
check "its target kept" test -f "$R/home/root/my/00_entware"

new_tv foreign-initd
printf '#!/bin/sh\necho something else\n' > "$R/var/lib/webosbrew/init.d/00_entware"
install_wait > /dev/null
check "a 00_entware that is not Entware's stays" test -f "$R/var/lib/webosbrew/init.d/00_entware"

new_tv roundtrip
printf 'export TERM=xterm-256color\n# mine\nalias ll="ls -l"\n' > "$PROFILE"
cp "$PROFILE" "$WORK/profile.rt"
install_wait > /dev/null
check "block added" contains "# >>> entware-webos >>>" "$PROFILE"
eq "disable" disabled "$(val "$(ew disable)" result)"
check "journal: disable" journal "== disable"
check "journal: disable removed the link" journal "removed the boot link $LINK"
check "disable: .profile byte for byte" cmp -s "$PROFILE" "$WORK/profile.rt"
check "disable: link gone" test ! -e "$LINK"
check "disable: settings kept" test -f "$D/settings"

new_tv symlinked-profile
printf '# real file\n' > "$WORK/profile.real"
ln -s "$WORK/profile.real" "$PROFILE"
install_wait > /dev/null
check "a symlinked .profile stays a symlink" test -L "$PROFILE"
check "and its target got the block" contains "# >>> entware-webos >>>" "$WORK/profile.real"

# --- profile.sh -----------------------------------------------------------------------------------

new_tv profile
install_wait > /dev/null
O=$R/opt
login() {   # a login shell's view after ~/.profile: env PATH TERM TERMINFO LD_LIBRARY_PATH, aliases
    env -i HOME="$R/home/root" PATH=/usr/bin:/bin TERM=xterm-256color LD_LIBRARY_PATH=/x \
        $SH -c ". '$PROFILE'; echo \"PATH=\$PATH\"; echo \"TERM=\$TERM\"; echo \"TERMINFO=\${TERMINFO:-}\";
            echo \"LD=\${LD_LIBRARY_PATH:-unset}\"; echo \"TMP=\${TMP:-}\";
            alias opkg > /dev/null 2>&1 && echo opkg=alias || echo opkg=none;
            alias epkg > /dev/null 2>&1 && echo epkg=alias || echo epkg=none"
}
s=$(login)
eq "PATH: system first, Entware appended" "/usr/bin:/bin:$O/bin:$O/sbin" "$(val "$s" PATH)"
eq "TERM kept" xterm-256color "$(val "$s" TERM)"
eq "TERMINFO from Entware" /opt/share/terminfo "$(val "$s" TERMINFO)"
eq "TMP from Entware" /opt/tmp "$(val "$s" TMP)"
eq "LD_LIBRARY_PATH unset" unset "$(val "$s" LD)"
eq "opkg alias (default)" alias "$(val "$s" opkg)"
eq "epkg alias" alias "$(val "$s" epkg)"
eq "set opkg off" 0 "$(val "$(ew set opkg off)" opkg)"
check "journal: setting" journal "setting: opkg is the system's"
s=$(login)
eq "opkg off: no alias" none "$(val "$s" opkg)"
eq "opkg off: epkg stays" alias "$(val "$s" epkg)"
printf 'echo MOTD-RAN\n' > "$D/motd.sh"
check "motd off by default" sh -c "! printf '%s\n' \"\$1\" | grep -q MOTD-RAN" _ "$(login)"
ew set motd on > /dev/null
check "motd on: runs" has MOTD-RAN "$(login)"
check "bad set refused" sh -c "! $SH '$A/scripts/entware-webos.sh' set motd maybe > /dev/null"
eq "a second login does not double PATH" "/usr/bin:/bin:$O/bin:$O/sbin" \
    "$(env -i PATH="/usr/bin:/bin:$O/bin:$O/sbin" $SH -c ". '$PROFILE'; echo \"\$PATH\"" | tail -n 1)"
ew stop > /dev/null
s=$(login)
eq "not mounted: PATH untouched" /usr/bin:/bin "$(val "$s" PATH)"
eq "not mounted: no alias" none "$(val "$s" opkg)"

# --- packages -------------------------------------------------------------------------------------

new_tv packages
s=$(ew packages)
eq "packages: not installed" not_installed "$(val "$s" pk_state)"
install_wait > /dev/null
E=$R/media/entware/opt
mkdir -p "$E/var/opkg-lists" "$E/lib/opkg"
gzip -c "$FIXTURES/Packages" > "$E/var/opkg-lists/entware"
cat > "$E/lib/opkg/status" << 'EOF'
Package: libc
Version: 2.27-11
Status: install ok installed
Architecture: armv7-3.2

Package: opkg
Version: 2024.10.16~38eccbb1-1
Status: install user installed
Architecture: armv7-3.2

Package: gone
Version: 1.0-1
Status: deinstall ok not-installed
Architecture: armv7-3.2
EOF
s=$(ew packages)
eq "packages: ok" ok "$(val "$s" pk_state)"
eq "packages: arch" armv7sf-k3.2 "$(val "$s" arch)"
eq "packages: available counted from the gzipped list" 20 "$(val "$s" pk_available)"
eq "packages: installed (not the removed one)" 2 "$(val "$s" pk_installed)"
eq "packages: asked for by the user" 1 "$(val "$s" pk_user)"
check "packages: opkg line" sh -c "printf '%s\n' \"\$1\" | grep -q '^pkg=opkg	2024.10.16~38eccbb1-1	1	'" _ "$s"
check "packages: description from the list" sh -c "printf '%s\n' \"\$1\" | grep '^pkg=libc	' | grep -q 'C library'" _ "$s"
check "packages: list time" sh -c "[ -n \"\$(printf '%s\n' \"\$1\" | sed -n 's/^pk_lists_time=//p')\" ]" _ "$s"
check "packages: size" sh -c "[ -n \"\$(printf '%s\n' \"\$1\" | sed -n 's/^pk_size_kb=//p')\" ]" _ "$s"
cp "$FIXTURES/Packages" "$E/var/opkg-lists/entware"
eq "packages: a plain list works too" 20 "$(val "$(ew packages)" pk_available)"
ew stop > /dev/null
eq "packages: not mounted" not_mounted "$(val "$(ew packages)" pk_state)"

s=$(ew open "https://entware.net/")
eq "open: result" opened "$(val "$s" result)"
check "open: the browser launched with the address" contains '"target":"https://entware.net/"' "$R/.luna"
s=$(ew open "javascript:alert(1)")
check "open: only http(s)" sh -c "printf '%s\n' \"\$1\" | grep -q '^error='" _ "$s"
s=$(ew open 'https://x/"}')
check "open: no quotes" sh -c "printf '%s\n' \"\$1\" | grep -q '^error='" _ "$s"

# --- start, stop, uninstall -----------------------------------------------------------------------

new_tv uninstall
install_wait > /dev/null
eq "stop" stopped "$(val "$(ew stop)" result)"
check "stop: rc.unslung stopped" contains "rc.unslung stop" "$FAKE_RC_LOG"
eq "stop: unmounted" 0 "$(val "$(ew status)" mounted)"
eq "start" started "$(val "$(ew start)" result)"
eq "start: mounted" 1 "$(val "$(ew status)" mounted)"
eq "uninstall" uninstalled "$(val "$(ew uninstall)" result)"
check "uninstall: link gone" test ! -e "$LINK"
check "uninstall: block gone" sh -c "! grep -q entware-webos '$PROFILE'"
check "uninstall: our folder gone" test ! -e "$D"
check "uninstall: Entware kept" test -x "$R/media/entware/opt/bin/opkg"
check "journal: uninstall header" journal "== remove from this TV"
check "journal: uninstall unmounted" journal "unmounted $R/opt"
check "journal: uninstall says what is kept" journal "kept Entware's files in $R/media/entware"
eq "reinstall adopts" "done" "$(install_wait)"
eq "uninstall --purge" uninstalled "$(val "$(ew uninstall --purge)" result)"
check "purge: Entware deleted" test ! -e "$R/media/entware"
check "journal: purge header" journal "== remove Entware completely"
check "journal: purge deleted" journal "deleted $R/media/entware ("
check "journal: purge result" journal "Entware is removed from this TV"
check "purge: /opt is a plain empty directory again" test -d "$R/opt" -a ! -L "$R/opt"
s=$(ew uninstall --purge)
eq "purge again: nothing to do" uninstalled "$(val "$s" result)"

new_tv uninstall-procs
install_wait > /dev/null
E=$R/media/entware/opt
mkdir -p "$R/proc/123" "$R/proc/124" "$R/proc/125" "$R/proc/126"
ln -s "$R/opt/bin/foo" "$R/proc/123/exe"         # started as /opt/bin/foo
ln -s "$E/tmp" "$R/proc/124/cwd"                  # working in Entware's folder
ln -s /usr/bin/x "$R/proc/125/exe"                # the system's
ln -s "$R/opt/bin/bar" "$R/proc/126/exe"          # ignores TERM
ln -s /usr/bin/x "$R/proc/126/cwd"
export FAKE_KILL_STUBBORN=126
s=$(ew uninstall)
eq "procs: uninstalled" uninstalled "$(val "$s" result)"
check "procs: TERM to 123" has "TERM 123" "$(cat "$FAKE_KILL_LOG")"
check "procs: TERM to 124" has "TERM 124" "$(cat "$FAKE_KILL_LOG")"
check "procs: the system's left alone" sh -c "! grep -q ' 125\$' '$FAKE_KILL_LOG'"
check "procs: KILL to the one that stayed" has "KILL 126" "$(cat "$FAKE_KILL_LOG")"
check "procs: no KILL to those that ended" sh -c "! grep -q 'KILL 12[34]' '$FAKE_KILL_LOG'"
eq "procs: counted" "stopped 3 processes running from Entware" "$(val "$s" note | grep stopped)"
check "journal: procs named" journal "stopping the processes running from Entware: 123 (foo) 124 (tmp) 126 (bar)"
check "journal: KILL named" journal "still running after 5 s, killed: 126"

new_tv uninstall-busy
install_wait > /dev/null
export FAKE_UMOUNT_FAIL=1
s=$(ew uninstall --purge 2> /dev/null)
eq "busy: uninstalled anyway" uninstalled "$(val "$s" result)"
check "busy: lazy unmount said" sh -c "printf '%s\n' \"\$1\" | grep -q '^note=lazy unmount'" _ "$s"
check "busy: lazy unmount done" contains "lazy $R/opt" "$FAKE_MOUNTS.lazy"
check "busy: link gone" test ! -e "$LINK"
check "busy: Entware deleted" test ! -e "$R/media/entware"

new_tv uninstall-running
install_wait > /dev/null
echo running > "$R/tmp/entware-webos.state"
# A process that looks like the background install to pgrep.
mkdir -p "$WORK/fake-job"
printf '%s 3\n' "$REAL_SLEEP" > "$WORK/fake-job/entware-webos.sh"
sh "$WORK/fake-job/entware-webos.sh" _install &
"$REAL_SLEEP" 0.2
eq "install running: job" running "$(val "$(ew status)" job)"
s=$(ew uninstall)
check "install running: refused" test -n "$(val "$s" error)"
check "install running: link kept" test -L "$LINK"
wait

new_tv purge-guard
install_wait > /dev/null
touch "$R/media/entware/notes.txt"
s=$(ew uninstall --purge)
check "not only opt/: refused" test -n "$(val "$s" error)"
check "not only opt/: nothing deleted" test -f "$R/media/entware/notes.txt" -a -x "$R/media/entware/opt/bin/opkg"
check "not only opt/: link kept" test -L "$LINK"
rm "$R/media/entware/notes.txt"
sed -i 's|^root=.*|root=/media|' "$D/settings"
s=$(ew uninstall --purge)
check "root=/media: refused" test -n "$(val "$s" error)"
check "root=/media: nothing deleted" test -d "$R/media/developer"

new_tv legacy-opkg-conf
mkdir -p "$R/media/entware/opt/bin" "$R/media/entware/opt/etc"
printf '#!/bin/sh\n' > "$R/media/entware/opt/bin/opkg"
chmod 755 "$R/media/entware/opt/bin/opkg"
cp "$ETC_OPKG_CONF" "$ETC_OPKG_CONF.system"
echo 'src/gz entware http://bin.entware.net/armv7sf-k3.2' > "$ETC_OPKG_CONF"
echo "$ETC_OPKG_CONF" >> "$FAKE_MOUNTS"
eq "old opkg.conf bind seen" 1 "$(val "$(ew status)" legacy_opkg_conf)"
install_wait > /dev/null
eq "enable undoes it" 0 "$(val "$(ew status)" legacy_opkg_conf)"
check "system opkg.conf back" cmp -s "$ETC_OPKG_CONF" "$ETC_OPKG_CONF.system"
echo 'src/gz entware http://bin.entware.net/armv7sf-k3.2' > "$ETC_OPKG_CONF"
echo "$ETC_OPKG_CONF" >> "$FAKE_MOUNTS"
ew uninstall > /dev/null
check "uninstall undoes it too" cmp -s "$ETC_OPKG_CONF" "$ETC_OPKG_CONF.system"
echo 'src/gz other http://example.invalid/x' > "$ETC_OPKG_CONF"
echo "$ETC_OPKG_CONF" >> "$FAKE_MOUNTS"
install_wait > /dev/null
check "a bind that is not Entware's stays" grep -qxF "$ETC_OPKG_CONF" "$FAKE_MOUNTS"

new_tv uninstall-notes
printf 'export TERM=xterm-256color\n' > "$PROFILE"
printf '#!/bin/sh\n# Entware\n' > "$R/var/lib/webosbrew/init.d/00_entware"
install_wait > /dev/null
s=$(ew uninstall)
check "kept: the .profile backup" test -f "$PROFILE.entware-bak"
check "kept: said so" sh -c "printf '%s\n' \"\$1\" | grep -q '^note=kept .*entware-bak'" _ "$s"
check "kept: the old init script" test -f "$R/var/lib/webosbrew/00_entware.bak"

# --- boot -----------------------------------------------------------------------------------------

new_tv boot
install_wait > /dev/null
ew stop > /dev/null
: > "$FAKE_RC_LOG"
boot_wait
eq "boot: mounted" 1 "$(val "$(ew status)" mounted)"
check "boot: rc.unslung started" contains "rc.unslung start" "$FAKE_RC_LOG"
check "boot: log written" contains "boot" "$R/tmp/entware-webos-boot.log"

# The app removed, Entware still there: Entware keeps running, everything of ours stays.
new_tv boot-gone
install_wait > /dev/null
ew stop > /dev/null
: > "$FAKE_RC_LOG"
rm -rf "$A"
boot_wait
check "app gone: link kept" test -L "$LINK"
check "app gone: block kept" contains "# >>> entware-webos >>>" "$PROFILE"
check "app gone: our folder kept" test -f "$D/entware-webos.sh"
check "app gone: mounted" test -s "$FAKE_MOUNTS"
check "app gone: rc.unslung started" contains "rc.unslung start" "$FAKE_RC_LOG"
check "app gone: journal says so" journal "the app is not installed; this boot script keeps Entware running"
check "app gone: Entware kept" test -x "$R/media/entware/opt/bin/opkg"

# Removed over ssh afterwards, with the copy that outlived the app.
s=$($SH "$D/entware-webos.sh" uninstall --purge)
eq "copy, --purge: result" uninstalled "$(val "$s" result)"
check "copy, --purge: link gone" test ! -e "$LINK"
check "copy, --purge: block gone" sh -c "! grep -q entware-webos '$PROFILE'"
check "copy, --purge: our folder gone" test ! -e "$D"
check "copy, --purge: Entware gone" test ! -e "$R/media/entware"
check "copy, --purge: not mounted" test ! -s "$FAKE_MOUNTS"

# Neither the app nor Entware: the link tidies itself away.
new_tv boot-all-gone
install_wait > /dev/null
ew stop > /dev/null
rm -rf "$A" "$R/media/entware"
boot_wait
check "all gone: link removed" test ! -e "$LINK"
check "all gone: block removed" sh -c "! grep -q entware-webos '$PROFILE'"
check "all gone: our folder removed" test ! -e "$D"
check "all gone: journal says so" journal "neither webos.entware.installer nor Entware is here any more"

new_tv boot-no-apps
install_wait > /dev/null
ew stop > /dev/null
mv "$R/media/developer/apps/usr" "$R/media/developer/apps/usr.away"
boot_wait
check "apps folder missing: link kept" test -L "$LINK"
check "apps folder missing: mounted" test -s "$FAKE_MOUNTS"

# The wait in app_gone matters only without Entware (with it, the app's absence changes nothing).
new_tv boot-update
install_wait > /dev/null
ew stop > /dev/null
mv "$R/media/entware" "$R/media/entware.away"
mv "$A/appinfo.json" "$WORK/appinfo.json"
export FAKE_SLEEP_HOOK="cp '$WORK/appinfo.json' '$A/appinfo.json'"
boot_wait
unset FAKE_SLEEP_HOOK
check "app back during the wait: link kept" test -L "$LINK"
check "app back during the wait: folder kept" test -f "$D/settings"
check "app back during the wait: block kept" contains "# >>> entware-webos >>>" "$PROFILE"

new_tv boot-twice
install_wait > /dev/null
ew stop > /dev/null
rm -rf "$R/media/entware"
rm -f "$A/appinfo.json"
export FAKE_SLEEP_REAL=2
$SH "$LINK" > /dev/null 2>&1
"$REAL_SLEEP" 0.3
s=$($SH "$LINK" 2>&1)
check "second boot while one runs: not doubled" has "already running" "$s"
unset FAKE_SLEEP_REAL
while pgrep -f "entware-webos.sh _boot" > /dev/null 2>&1; do "$REAL_SLEEP" 0.1; done

# --- misc -----------------------------------------------------------------------------------------

new_tv usage
s=$(ew frobnicate)
check "unknown command: error" test -n "$(val "$s" error)"
check "unknown command: exit 1" sh -c "! $SH '$A/scripts/entware-webos.sh' frobnicate > /dev/null"
check "no command, not via the link: usage" test -n "$(val "$(ew)" error)"

echo "$SH: $PASS passed, $FAILS failed"
[ "$FAILS" = 0 ]
