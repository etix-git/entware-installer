#!/bin/sh
# entware-webos: installs Entware (https://github.com/Entware/Entware) on a rooted webOS TV, mounts
# it at /opt on every boot and hooks it into root's login shell. Runs as root: from the app through
# Homebrew Channel's exec, from the init.d link at boot, or by hand over ssh.
#
#   entware-webos.sh status                 key=value lines (the app reads them)
#   entware-webos.sh space                  room needed / recommended / free on the target
#   entware-webos.sh install [--arch A]     install in the background (log: log), or adopt
#   entware-webos.sh enable | disable       boot link + ~/.profile block
#   entware-webos.sh start | stop           rc.unslung start/stop + mount/umount /opt
#   entware-webos.sh set opkg|motd on|off   shell options (next login)
#   entware-webos.sh uninstall [--purge]    stop, disable, remove our files (--purge: and Entware)
#   entware-webos.sh packages               counts, and every installed package (the Packages tab)
#   entware-webos.sh open <http(s)://…>     open a page in the TV's browser
#   entware-webos.sh log [N]                the journal's last N lines: every action, the install and
#                                           the boot, each line with the time
#   entware-webos.sh boot                   what the init.d link runs (no arguments there)
#
# Where things are (the layout of the keepalive daemon of WebOCU Settings):
#   $DATA_DIR/<app-id>/        everything of ours: this script's copy, profile.sh, motd.sh, settings
#   $INIT_D_DIR/00_<id>         symlink to the copy; Homebrew Channel runs it at boot
#   <root>/opt                 Entware itself (settings: root=/media/entware), bind-mounted on /opt
# The copy lives outside the app's folder so that it outlives an uninstall of the app: Entware keeps
# being mounted and started at boot, and the ~/.profile block stays, with the app gone. Only when
# both the app and Entware are gone does the copy remove the link, the block and itself.
#
# Every command prints "ew=1" first: the app tells our answer from a shell that never ran us.
# Overrides, for the tests: EW_PREFIX (a fake root), APPS, INIT_D_DIR, DATA_DIR, OPT, HOME_PROFILE,
# RUN_DIR, PROC_DIR, ETC_OPKG_CONF, FEED, GONE_WAIT, APP_ID, EW_SH, EW_KILL.
set -u

EW_VERSION='@VERSION@'
P=${EW_PREFIX:-}
APPS=${APPS:-$P/media/developer/apps/usr/palm/applications}
INIT_D_DIR=${INIT_D_DIR:-$P/var/lib/webosbrew/init.d}
DATA_DIR=${DATA_DIR:-$P/media/developer/apps/var/lib}
OPT=${OPT:-$P/opt}
HOME_PROFILE=${HOME_PROFILE:-$P/home/root/.profile}
RUN_DIR=${RUN_DIR:-$P/tmp}
PROC_DIR=${PROC_DIR:-$P/proc}
ETC_OPKG_CONF=${ETC_OPKG_CONF:-$P/etc/opkg/opkg.conf}
FEED=${FEED:-http://bin.entware.net}
GONE_WAIT=${GONE_WAIT:-15}
EW_SH=${EW_SH:-sh}
EW_KILL=${EW_KILL:-kill}

DEFAULT_ID=webos.entware.installer
# Room kept free on top of what the base install needs, for the packages that come later.
RESERVE_KB=102400
# The installer's own opkg binary and generic.sh, not in the package index.
INSTALLER_KB=1024

# The script as it really is: started through the init.d link, $0 is the link.
SELF=$(readlink -f "$0" 2>/dev/null || echo "$0")
SRC_DIR=$(cd "$(dirname "$SELF")" && pwd)

# The app ID: <apps>/<id>/scripts/entware-webos.sh (the package) or <data>/<id>/entware-webos.sh
# (the copy). APP_ID in the environment wins.
if [ -z "${APP_ID:-}" ]; then
    case "$(basename "$SRC_DIR")" in
        scripts) APP_ID=$(basename "$(dirname "$SRC_DIR")") ;;
        *) APP_ID=$(basename "$SRC_DIR") ;;
    esac
fi
case "$APP_ID" in
    "" | . | / | applications | lib | scripts | tmp) APP_ID=$DEFAULT_ID ;;
esac

D=$DATA_DIR/$APP_ID
SETTINGS=$D/settings
COPY=$D/entware-webos.sh
# BusyBox run-parts before 1.34 skips names with anything but [A-Za-z0-9_-]: a dot, for one.
LINK=$INIT_D_DIR/00_$(printf '%s' "$APP_ID" | tr -c 'A-Za-z0-9_' '_')
# The hand-made init script this package replaces (a file, or a link to one).
LEGACY_LINK=$INIT_D_DIR/00_entware
LEGACY_KEEP=$(dirname "$INIT_D_DIR")/00_entware.bak

LOG=$RUN_DIR/entware-webos.log
STATE=$RUN_DIR/entware-webos.state
BOOT_LOG=$RUN_DIR/entware-webos-boot.log

LOG_KEEP=2000

BLOCK_BEGIN='# >>> entware-webos >>>'
BLOCK_END='# <<< entware-webos <<<'

# --- small helpers -------------------------------------------------------------------------------

say() { printf '%s\n' "$*"; }

# The journal ($LOG) is what the app's Log tab shows: what every action did, one line each with the
# time. An action answers the app in key=value lines as well, except in the background jobs
# (IN_JOB=1), whose stdout is the journal itself or the boot log.
jot() {
    [ -d "$RUN_DIR" ] || mkdir -p "$RUN_DIR" 2> /dev/null
    printf '%s %s\n' "$(date +%H:%M:%S)" "$*" >> "$LOG" 2> /dev/null
}

# An action starts: a header with the date. The journal keeps its last LOG_KEEP lines.
begin() {
    if [ -f "$LOG" ] && [ "$(wc -l < "$LOG")" -gt "$LOG_KEEP" ]; then
        tail -n "$LOG_KEEP" "$LOG" > "$LOG.new" && mv -f "$LOG.new" "$LOG"
    fi
    jot "== $* ($(date '+%Y-%m-%d'), entware-webos $EW_VERSION)"
}

note() { [ -n "${IN_JOB:-}" ] || say "note=$*"; jot "$*"; }
err() { [ -n "${IN_JOB:-}" ] || say "error=$*"; jot "error: $*"; }
fail() { err "$*"; exit 1; }
# The end of an action: result=$1 for the app, the rest for the journal.
finish() { [ -n "${IN_JOB:-}" ] || say "result=$1"; shift; jot "$*"; }

# Sizes and counts for the journal.
du_mb() { du -sk "$1" 2> /dev/null | awk '{ printf "%d MB", ($1 + 1023) / 1024 }'; }
pkg_count() { "$OPT/bin/opkg" list-installed 2> /dev/null | wc -l | tr -d ' '; }

# Each line of a command's output into the journal, indented; the command's exit code is kept.
jot_run() {
    rcf=$RUN_DIR/entware-webos.rc
    { "$@"; echo $? > "$rcf"; } 2>&1 | while IFS= read -r l; do [ -n "$l" ] && jot "   $l"; done
    rc=$(cat "$rcf" 2> /dev/null || echo 1)
    rm -f "$rcf"
    return "$rc"
}

# A setting, else its default.
get() {
    v=
    [ -f "$SETTINGS" ] && v=$(sed -n "s/^$1=//p" "$SETTINGS" | tail -n 1)
    if [ -n "$v" ]; then say "$v"; else say "$2"; fi
}

put() {
    mkdir -p "$D" || return 1
    touch "$SETTINGS" || return 1
    awk -v k="$1" -v v="$2" 'BEGIN { done = 0 }
        index($0, k "=") == 1 { if (!done) print k "=" v; done = 1; next }
        { print }
        END { if (!done) print k "=" v }' "$SETTINGS" > "$SETTINGS.new" &&
        mv -f "$SETTINGS.new" "$SETTINGS"
}

arch() { get arch armv7sf-k3.2; }
root_dir() { say "$P$(get root /media/entware)"; }

flag() { if "$@"; then say 1; else say 0; fi; }

is_mountpoint() {
    { command -v mountpoint > /dev/null 2>&1 && mountpoint -q "$1" 2> /dev/null; } ||
        grep -qs " $1 " "$PROC_DIR/mounts"
}

is_mounted() { is_mountpoint "$OPT"; }

installed() { [ -x "$(root_dir)/opt/bin/opkg" ]; }

job_state() {
    s=idle
    [ -f "$STATE" ] && s=$(cat "$STATE")
    if [ "$s" = running ] && ! pgrep -f "entware-webos.sh _install" > /dev/null 2>&1; then
        s=failed
    fi
    say "$s"
}

# --- ~/.profile ----------------------------------------------------------------------------------
# Our part of ~/.profile is one block between markers that sources $D/profile.sh. The file is
# rewritten in place (cat >) so that its owner, mode and a symlink stay as they are.

profile_has_block() { [ -f "$HOME_PROFILE" ] && grep -qxF "$BLOCK_BEGIN" "$HOME_PROFILE"; }

# Lines the hand-made setup appended; removed only when they match exactly.
profile_has_legacy() {
    [ -f "$HOME_PROFILE" ] && grep -qxF -e 'PATH=$PATH:/opt/sbin:/opt/bin' \
        -e 'alias opkg="/opt/bin/opkg "' -e 'alias epkg="/opt/bin/opkg "' "$HOME_PROFILE"
}

profile_write() {   # stdin -> ~/.profile
    cat > "$HOME_PROFILE.ew-new" && cat "$HOME_PROFILE.ew-new" > "$HOME_PROFILE"
    rc=$?
    rm -f "$HOME_PROFILE.ew-new"
    return $rc
}

profile_add() {
    mkdir -p "$(dirname "$HOME_PROFILE")"
    [ -f "$HOME_PROFILE" ] || : > "$HOME_PROFILE"
    if [ ! -f "$HOME_PROFILE.entware-bak" ]; then
        cp -p "$HOME_PROFILE" "$HOME_PROFILE.entware-bak" &&
            jot "saved $HOME_PROFILE.entware-bak: your .profile as it was"
    fi
    profile_has_legacy && jot "removing the old PATH and alias lines from $HOME_PROFILE"
    had=0
    profile_has_block && had=1
    line="[ -r $D/profile.sh ] && . $D/profile.sh"
    awk -v b="$BLOCK_BEGIN" -v e="$BLOCK_END" -v l="$line" '
        $0 == "PATH=$PATH:/opt/sbin:/opt/bin" { next }
        $0 == "alias opkg=\"/opt/bin/opkg \"" { next }
        $0 == "alias epkg=\"/opt/bin/opkg \"" { next }
        $0 == b { print b; print l; print e; done = 1; skip = 1; next }
        skip && $0 == e { skip = 0; next }
        skip { next }
        { print }
        END { if (!done) { print b; print l; print e } }' "$HOME_PROFILE" | profile_write || return 1
    if [ $had = 1 ]; then jot "$HOME_PROFILE: the entware-webos block is there"; else jot "$HOME_PROFILE: added the entware-webos block"; fi
}

profile_remove() {
    profile_has_block || return 0
    awk -v b="$BLOCK_BEGIN" -v e="$BLOCK_END" '
        $0 == b { skip = 1; next }
        skip && $0 == e { skip = 0; next }
        skip { next }
        { print }' "$HOME_PROFILE" | profile_write || return 1
    jot "$HOME_PROFILE: removed the entware-webos block"
}

# --- init.d --------------------------------------------------------------------------------------

# The old hand-made init script, if it is an Entware one: a link goes, a file is moved next to
# init.d (out of run-parts' sight), never deleted.
legacy_initd_remove() {
    if [ -L "$LEGACY_LINK" ]; then
        rm -f "$LEGACY_LINK" && note "removed the old link $LEGACY_LINK"
    elif [ -f "$LEGACY_LINK" ] && grep -qi entware "$LEGACY_LINK"; then
        mv -f "$LEGACY_LINK" "$LEGACY_KEEP" && note "moved the old $LEGACY_LINK to $LEGACY_KEEP"
    fi
}

# Our files into $D: copied as a whole and then renamed, so that a shell running the old copy
# never reads half of the new one. run-parts skips a target without the x bit.
copy_files() {
    mkdir -p "$D" || return 1
    if [ "$SRC_DIR" != "$D" ]; then
        cp "$SRC_DIR/entware-webos.sh" "$COPY.new" && chmod 755 "$COPY.new" &&
            mv -f "$COPY.new" "$COPY" || return 1
        [ -f "$SRC_DIR/motd.sh" ] && { cp "$SRC_DIR/motd.sh" "$D/motd.sh.new" &&
            mv -f "$D/motd.sh.new" "$D/motd.sh" || return 1; }
        sed -e "s|@DIR@|$D|g" -e "s|@OPT@|$OPT|g" "$SRC_DIR/profile.sh" > "$D/profile.sh.new" &&
            mv -f "$D/profile.sh.new" "$D/profile.sh" || return 1
        jot "copied entware-webos.sh, profile.sh and motd.sh to $D"
    fi
    # Defaults for the keys that are not there yet; set values stay.
    for kv in opkg=1 motd=0 "arch=$(arch)" "root=$(get root /media/entware)"; do
        k=${kv%%=*}
        { [ -f "$SETTINGS" ] && grep -q "^$k=" "$SETTINGS"; } || put "$k" "${kv#*=}" || return 1
    done
}

remove_files() {
    [ -d "$D" ] && jot "removing $D (the scripts and the settings)"
    rm -f "$COPY" "$COPY.new" "$D/profile.sh" "$D/profile.sh.new" "$D/motd.sh" "$D/motd.sh.new" \
        "$SETTINGS" "$SETTINGS.new"
    rmdir "$D" 2> /dev/null
    rmdir "$DATA_DIR" 2> /dev/null
    return 0
}

# --- mount and services --------------------------------------------------------------------------

do_mount() {
    is_mounted && return 0
    r=$(root_dir)
    [ -d "$r/opt" ] || { err "no Entware at $r/opt"; return 1; }
    mount -o bind "$r/opt" "$OPT" || { err "could not bind-mount $r/opt on $OPT"; return 1; }
    jot "mounted $r/opt on $OPT"
}

rc_unslung() {
    [ -x "$OPT/etc/init.d/rc.unslung" ] || return 0
    svc=''
    for f in "$OPT"/etc/init.d/S*; do [ -e "$f" ] && svc="$svc ${f##*/}"; done
    jot "rc.unslung $1:${svc:- no services installed}"
    jot_run "$OPT/etc/init.d/rc.unslung" "$1"
}

do_start() {
    begin "start"
    [ -d "$OPT" ] || fail "$OPT does not exist on this TV"
    installed || fail "Entware is not installed in $(root_dir)"
    do_mount || exit 1
    rc_unslung start
    finish started "Entware is running"
}

# Processes still running from Entware (their binary or working directory in it): TERM, up to 5 s,
# then KILL. Ours and our parent's are left alone. Without this /opt stays busy.
stop_procs() {
    eopt=$(root_dir)/opt
    pids='' names=''
    for d in "$PROC_DIR"/[0-9]*; do
        pid=${d##*/}
        case "$pid" in "$$" | "$PPID" | *[!0-9]*) continue ;; esac
        for l in exe cwd; do
            t=$(readlink "$d/$l" 2> /dev/null) || continue
            case "$t" in "$OPT"/* | "$eopt"/*)
                pids="$pids $pid"
                n=$(cat "$d/comm" 2> /dev/null) || n=''
                names="$names $pid (${n:-${t##*/}})"
                break ;;
            esac
        done
    done
    if [ -z "$pids" ]; then jot "no processes running from Entware"; return 0; fi
    jot "stopping the processes running from Entware:$names"
    # shellcheck disable=SC2086 # a list of PIDs
    $EW_KILL -TERM $pids 2> /dev/null
    left=$pids
    i=0
    while [ -n "$left" ] && [ $i -lt 5 ]; do
        sleep 1
        i=$((i + 1))
        now=''
        for pid in $left; do [ -d "$PROC_DIR/$pid" ] && now="$now $pid"; done
        left=$now
    done
    if [ -n "$left" ]; then
        jot "still running after 5 s, killed:$left"
        # shellcheck disable=SC2086
        $EW_KILL -KILL $left 2> /dev/null
    fi
    # shellcheck disable=SC2086
    set -- $pids
    note "stopped $# processes running from Entware"
}

# The hand-made setup also bind-mounted Entware's opkg.conf on the system's; it goes with Entware.
# Only a mount whose file points at Entware's feed is ours to undo.
legacy_opkg_conf() {
    is_mountpoint "$ETC_OPKG_CONF" && grep -qs 'bin\.entware\.net' "$ETC_OPKG_CONF"
}

unbind_legacy_opkg_conf() {
    legacy_opkg_conf || return 0
    umount "$ETC_OPKG_CONF" && note "unmounted Entware's opkg.conf from $ETC_OPKG_CONF: the system's opkg has its own back"
}

# Services, then the processes left, then the mount. A mount still busy after that is detached
# lazily: it leaves /opt at once and is released when its last user ends.
stop_opt() {
    if ! is_mounted; then jot "$OPT is not mounted"; return 0; fi
    rc_unslung stop
    stop_procs
    if umount "$OPT" 2> /dev/null; then jot "unmounted $OPT"; return 0; fi
    umount -l "$OPT" || return 1
    note "lazy unmount: $OPT was busy and is released when its last process ends"
}

do_stop() {
    begin "stop"
    stop_opt || fail "could not unmount $OPT (busy?)"
    finish stopped "Entware is stopped; $OPT is empty until the next start or boot"
}

# --- room for the install ------------------------------------------------------------------------
# What the base install takes is read from the feed's index, not hard-coded: entware-opt and
# everything it depends on, each package once. The peak is installed + downloaded (the ipks wait in
# /opt/tmp, the same filesystem) + the unpacked index (opkg keeps it in /opt/var/opkg-lists) + the
# installer itself. Recommended: that plus RESERVE_KB.

# Sizes in bytes of entware-opt's dependency closure: "<installed> <download> <packages>".
closure_sizes() {
    awk '
        function first(s) { sub(/^[ \t]+/, "", s); sub(/[ \t(|].*$/, "", s); return s }
        /^Package: / { p = $2; next }
        /^Depends: / { dep[p] = substr($0, 10); next }
        /^Provides: / { n = split(substr($0, 11), a, ","); for (i = 1; i <= n; i++) prov[first(a[i])] = p; next }
        /^Installed-Size: / { isz[p] = $2; next }
        /^Size: / { sz[p] = $2; next }
        END {
            q[1] = "entware-opt"; n = 1; seen["entware-opt"] = 1
            for (i = 1; i <= n; i++) {
                x = q[i]
                if (!(x in isz) && (x in prov)) x = prov[x]
                if (!(x in isz) || (x in counted)) continue
                counted[x] = 1; c++; I += isz[x]; S += sz[x]
                m = split(dep[x], a, ",")
                for (j = 1; j <= m; j++) {
                    y = first(a[j])
                    if (y != "" && !(y in seen)) { seen[y] = 1; q[++n] = y }
                }
            }
            if (!c) exit 1
            printf "%d %d %d\n", I, S, c
        }'
}

# The nearest existing directory at or above the target, for df.
existing_parent() {
    d=$1
    while [ ! -d "$d" ] && [ "$d" != / ] && [ -n "$d" ]; do d=$(dirname "$d"); done
    say "$d"
}

free_kb() { df -Pk "$(existing_parent "$1")" 2> /dev/null | awk 'NR == 2 { print $4 }'; }

# Sets SPACE (ok|low|short|unknown), NEED_KB, WANT_KB, FREE_KB.
space_calc() {
    SPACE=unknown NEED_KB='' WANT_KB='' FREE_KB=''
    FREE_KB=$(free_kb "$(root_dir)")
    idx=$RUN_DIR/entware-webos.Packages.gz
    mkdir -p "$RUN_DIR"
    if wget -q -O "$idx" "$FEED/$(arch)/Packages.gz" 2> /dev/null && [ -s "$idx" ]; then
        list=$(gunzip -c "$idx" | wc -c)
        sizes=$(gunzip -c "$idx" | closure_sizes)
        if [ -n "$sizes" ]; then
            # shellcheck disable=SC2086 # three numbers
            set -- $sizes
            NEED_KB=$(((${1} + ${2} + list + 1023) / 1024 + INSTALLER_KB))
            WANT_KB=$((NEED_KB + RESERVE_KB))
            PKGS=$3
        fi
    fi
    rm -f "$idx"
    [ -n "$NEED_KB" ] && [ -n "$FREE_KB" ] || return 0
    if [ "$FREE_KB" -ge "$WANT_KB" ]; then
        SPACE=ok
    elif [ "$FREE_KB" -ge "$NEED_KB" ]; then
        SPACE=low
    else
        SPACE=short
    fi
}

cmd_space() {
    space_calc
    say "space=$SPACE"
    say "space_need_kb=$NEED_KB"
    say "space_want_kb=$WANT_KB"
    say "space_free_kb=$FREE_KB"
    say "space_reserve_kb=$RESERVE_KB"
    say "space_packages=${PKGS:-}"
    say "space_path=$(existing_parent "$(root_dir)")"
}

# --- packages ------------------------------------------------------------------------------------
# What the Packages tab shows, read from opkg's own files (opkg itself is not run): the package lists
# that "opkg update" fetched (plain or gzipped) and the status file of what is installed.

opkg_status_file() {
    for f in "$OPT/lib/opkg/status" "$OPT/var/lib/opkg/status"; do
        [ -f "$f" ] && { say "$f"; return 0; }
    done
    return 1
}

cat_list() { if gunzip -t "$1" 2> /dev/null; then gunzip -c "$1"; else cat "$1"; fi; }

cmd_packages() {
    say "arch=$(arch)"
    if ! installed; then say "pk_state=not_installed"; return 0; fi
    if ! is_mounted; then say "pk_state=not_mounted"; return 0; fi
    say "pk_state=ok"
    r=$(root_dir)
    say "pk_size_kb=$(du -sk "$r/opt" 2> /dev/null | awk '{ print $1 }')"
    say "pk_free_kb=$(free_kb "$r")"
    newest=$(ls -t "$OPT"/var/opkg-lists/* 2> /dev/null | head -n 1)
    [ -n "$newest" ] && say "pk_lists_time=$(date -r "$newest" '+%Y-%m-%d %H:%M' 2> /dev/null)"
    st=$(opkg_status_file) || st=/dev/null
    # One pass: the lists give the descriptions and the count of what is available; then the status
    # file gives what is installed: "pkg=<name> TAB <version> TAB <1: you asked for it> TAB <description>".
    {
        for l in "$OPT"/var/opkg-lists/*; do [ -f "$l" ] && cat_list "$l"; done
        echo '@@status@@'
        cat "$st"
    } | awk '
        function flush() {
            if (p != "" && ok) { n++; nu += u; printf "pkg=%s\t%s\t%d\t%s\n", p, v, u, desc[p] }
            p = ""; v = ""; u = 0; ok = 0
        }
        $0 == "@@status@@" { s = 1; p = ""; next }
        !s && /^Package: / { p = $2; if (!(p in seen)) { seen[p] = 1; avail++ } next }
        !s && /^Description: / { if (!(p in desc)) desc[p] = substr($0, 14); next }
        s && /^Package: / { flush(); p = $2; next }
        s && /^Version: / { v = $2; next }
        s && /^Status: / { u = ($3 == "user"); ok = ($NF == "installed"); next }
        END {
            if (s) flush()
            if (avail) printf "pk_available=%d\n", avail
            printf "pk_installed=%d\npk_user=%d\n", n, nu
        }'
}

# The TV's browser, for the app's links when the app may not launch it itself.
cmd_open() {
    case "${1:-}" in http://?* | https://?*) ;; *) fail "open http(s)://…" ;; esac
    case "$1" in *[\"\\\ \'\`\$]*) fail "unsupported characters in the address" ;; esac
    luna-send -n 1 luna://com.webos.applicationManager/launch \
        "{\"id\":\"com.webos.app.browser\",\"params\":{\"target\":\"$1\"}}" > /dev/null 2>&1 ||
        fail "could not open the browser"
    say "result=opened"
}

# --- commands ------------------------------------------------------------------------------------

cmd_status() {
    say "version=$EW_VERSION"
    say "app_id=$APP_ID"
    say "opt_dir=$(flag test -d "$OPT")"
    say "installed=$(flag installed)"
    say "mounted=$(flag is_mounted)"
    say "boot=$(flag test -L "$LINK")"
    say "profile=$(flag profile_has_block)"
    say "legacy_profile=$(flag profile_has_legacy)"
    say "legacy_initd=$(flag test -e "$LEGACY_LINK" -o -L "$LEGACY_LINK")"
    say "legacy_opkg_conf=$(flag legacy_opkg_conf)"
    say "opkg=$(get opkg 1)"
    say "motd=$(get motd 0)"
    say "arch=$(arch)"
    say "root=$(get root /media/entware)"
    say "job=$(job_state)"
}

cmd_enable() {
    [ -n "${IN_JOB:-}" ] || begin "enable"
    [ -d "$OPT" ] || fail "$OPT does not exist on this TV"
    installed || fail "Entware is not installed in $(root_dir)"
    copy_files || fail "could not copy the scripts to $D"
    mkdir -p "$INIT_D_DIR" || fail "could not create $INIT_D_DIR"
    legacy_initd_remove
    unbind_legacy_opkg_conf
    ln -sf "$COPY" "$LINK" || fail "could not create $LINK"
    jot "boot link: $LINK -> $COPY"
    profile_add || fail "could not update $HOME_PROFILE"
    do_mount || exit 1
    finish enabled "Entware starts at every boot and in root's ssh shell"
}

cmd_disable() {
    begin "disable"
    if [ -L "$LINK" ]; then rm -f "$LINK" && jot "removed the boot link $LINK"; fi
    profile_remove || fail "could not update $HOME_PROFILE"
    finish disabled "Entware no longer starts at boot or in the shell (it stays mounted until stop or reboot)"
}

cmd_set() {
    case "${1:-}" in opkg | motd) ;; *) fail "set opkg|motd on|off" ;; esac
    case "${2:-}" in on | 1) v=1 ;; off | 0) v=0 ;; *) fail "set $1 on|off" ;; esac
    put "$1" "$v" || fail "could not write $SETTINGS"
    case "$1=$v" in
        opkg=1) jot "setting: opkg is Entware's opkg (from the next ssh login)" ;;
        opkg=0) jot "setting: opkg is the system's, Entware's is epkg (from the next ssh login)" ;;
        motd=1) jot "setting: the welcome screen shows at ssh login" ;;
        motd=0) jot "setting: no welcome screen at ssh login" ;;
    esac
    say "$1=$v"
}

# Only a folder under /media that holds nothing but opt/ is deleted: what the install made.
purge_target_ok() {
    case "$1" in "$P"/media/?*) ;; *) return 1 ;; esac
    [ -d "$1/opt" ] && [ "$(ls -A "$1")" = opt ]
}

# Removes the boot link, the ~/.profile block and our folder; with --purge, Entware's files too.
# Left on purpose: the backup of ~/.profile and the old hand-made init script, the user's own.
cmd_uninstall() {
    purge=0
    [ "${1:-}" = --purge ] && purge=1
    if [ $purge = 1 ]; then begin "remove Entware completely"; else begin "remove from this TV"; fi
    [ "$(job_state)" = running ] && fail "an install is running; wait for it to end"
    r=$(root_dir)
    if [ $purge = 1 ] && [ -e "$r" ] && ! purge_target_ok "$r"; then
        fail "refusing to delete $r: it is not an Entware folder under /media"
    fi
    stop_opt || fail "could not unmount $OPT"
    unbind_legacy_opkg_conf
    if [ -L "$LINK" ]; then rm -f "$LINK" && jot "removed the boot link $LINK"; fi
    profile_remove || fail "could not update $HOME_PROFILE"
    remove_files
    if [ $purge = 1 ] && [ -e "$r" ]; then
        size=$(du_mb "$r")
        jot "deleting $r ($size)"
        rm -rf "$r" || fail "could not delete $r"
        note "deleted $r ($size)"
    elif [ -e "$r" ]; then
        jot "kept Entware's files in $r ($(du_mb "$r")); installing again takes them over"
    fi
    [ -f "$HOME_PROFILE.entware-bak" ] && note "kept $HOME_PROFILE.entware-bak (your .profile before the first change)"
    [ -f "$LEGACY_KEEP" ] && note "kept $LEGACY_KEEP (the old init script)"
    if [ $purge = 1 ]; then finish uninstalled "Entware is removed from this TV"; else finish uninstalled "removed from this TV; Entware's files are kept"; fi
}

cmd_install() {
    [ "${1:-}" = --arch ] && { [ -n "${2:-}" ] || fail "--arch <arch>"; put arch "$2" || fail "could not write $SETTINGS"; }
    [ "$(job_state)" = running ] && { say "job=running"; return 0; }
    mkdir -p "$RUN_DIR"
    say running > "$STATE"
    # Detached: Homebrew Channel's exec waits for the command, and the download takes a while.
    # shellcheck disable=SC2086 # EW_SH may be "busybox sh"
    nohup $EW_SH "$SELF" _install >> "$LOG" 2>&1 < /dev/null &
    say "job=running"
}

# The install itself, in the background. Ends with "done" or "failed" in $STATE.
run_install() {
    IN_JOB=1
    trap 'say failed > "$STATE"; jot "== the install failed"' EXIT
    started=$(date +%s)
    begin "install"
    [ -d "$OPT" ] || { err "$OPT does not exist on this TV"; exit 1; }
    r=$(root_dir)
    jot "target: $r/opt, mounted on $OPT; architecture $(arch); feed $FEED"
    if installed; then
        jot "Entware is already in $r: adopting it ($(du_mb "$r/opt"), nothing to download)"
    else
        jot "== room"
        space_calc
        jot "base system: ${PKGS:-?} packages; needed ${NEED_KB:-?} KB, recommended ${WANT_KB:-?} KB"
        jot "free ${FREE_KB:-?} KB on $(existing_parent "$r"): $SPACE"
        case $SPACE in
            unknown) err "could not read the package index from $FEED (no network?)"; exit 1 ;;
            short) err "not enough room in $(existing_parent "$r")"; exit 1 ;;
            low) jot "warning: less than ${RESERVE_KB} KB will be left for packages" ;;
        esac
        if is_mounted; then
            err "something is already mounted on $OPT"; exit 1
        fi
        [ -z "$(ls -A "$OPT" 2> /dev/null)" ] || jot "warning: $OPT is not empty; the bind mount hides it"
        mkdir -p "$r/opt" || { err "could not create $r/opt"; exit 1; }
        do_mount || exit 1
        jot "== generic.sh"
        gs=$RUN_DIR/entware-generic.sh
        url=$FEED/$(arch)/installer/generic.sh
        jot "downloading $url"
        wget -q -O "$gs" "$url" || { err "could not download $url"; exit 1; }
        jot "running generic.sh: it fetches opkg and the base packages into $r/opt"
        # shellcheck disable=SC2086
        jot_run sh -c 'cd "$1" && shift && exec "$@"' _ "$OPT" $EW_SH "$gs"
        rc=$?
        rm -f "$gs"
        if [ $rc != 0 ] || ! installed; then err "generic.sh failed ($rc)"; exit 1; fi
        jot "base system installed: $(pkg_count) packages, $(du_mb "$r/opt")"
    fi
    jot "== enable"
    cmd_enable || exit 1
    rc_unslung start
    trap - EXIT
    say 'done' > "$STATE"
    jot "== done in $(($(date +%s) - started)) s. Next, over ssh as root: opkg update && opkg install mc"
}

# --- boot ----------------------------------------------------------------------------------------

# The app is gone only when the apps folder is there and the app's appinfo.json is not, twice: an
# update replaces the folder for a moment, and storage that is not mounted yet is no verdict.
app_gone() {
    [ -d "$APPS" ] || return 1
    [ -f "$APPS/$APP_ID/appinfo.json" ] && return 1
    sleep "$GONE_WAIT"
    [ -d "$APPS" ] && [ ! -f "$APPS/$APP_ID/appinfo.json" ]
}

cleanup() {
    jot "neither $APP_ID nor Entware is here any more: removing the boot link, the ~/.profile block and $D"
    rm -f "$LINK" && jot "removed the boot link $LINK"
    profile_remove
    remove_files
}

# run-parts waits for each script, so the first run only starts a detached copy and returns. One
# that already runs for this copy is left alone.
cmd_boot() {
    if pgrep -f "$SELF _boot" > /dev/null 2>&1; then
        echo "already running"
        return 0
    fi
    mkdir -p "$RUN_DIR"
    # shellcheck disable=SC2086
    nohup $EW_SH "$SELF" _boot > "$BOOT_LOG" 2>&1 < /dev/null &
}

run_boot() {
    IN_JOB=1
    echo "== entware-webos $EW_VERSION: boot, $(date)"
    begin "boot"
    if ! installed; then
        # Neither the app nor Entware: nothing left to keep, so the link tidies itself away.
        if app_gone; then cleanup; return 0; fi
        jot "no Entware in $(root_dir): nothing to start"
        return 0
    fi
    [ -f "$APPS/$APP_ID/appinfo.json" ] ||
        jot "the app is not installed; this boot script keeps Entware running (to remove it: sh $COPY uninstall --purge)"
    do_mount || return 1
    rc_unslung start
    jot "Entware started at boot"
}

# --- main ----------------------------------------------------------------------------------------

cmd=${1:-}
[ $# -gt 0 ] && shift
# run-parts passes no arguments: through the link, no command means boot.
if [ -z "$cmd" ]; then
    [ "$(basename "$0")" = "$(basename "$LINK")" ] && cmd=boot
fi

case "$cmd" in
    _install) run_install; exit $? ;;
    _boot) run_boot; exit $? ;;
    boot) cmd_boot; exit 0 ;;
esac

say "ew=1"
case "$cmd" in
    status) cmd_status ;;
    space) cmd_space ;;
    install) cmd_install "$@" ;;
    enable) cmd_enable ;;
    disable) cmd_disable ;;
    start) do_start ;;
    stop) do_stop ;;
    set) cmd_set "$@" ;;
    uninstall) cmd_uninstall "$@" ;;
    packages) cmd_packages ;;
    open) cmd_open "$@" ;;
    log) [ -f "$LOG" ] && tail -n "${1:-40}" "$LOG" ;;
    *) fail "usage: $(basename "$0") status|space|install [--arch A]|enable|disable|start|stop|set opkg|motd on|off|uninstall [--purge]|packages|open URL|log [N]" ;;
esac
exit 0
