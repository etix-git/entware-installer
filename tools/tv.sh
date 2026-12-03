#!/bin/sh
# Everything this project does on the TV, over ssh as root. Runs in the build container (the
# Makefile's tv-* targets).
#
#   read only:        info | logs | ew status | ew space (downloads the package index to /tmp)
#   changes the TV:   install <ipk> | launch | close | uninstall | ew <any other command>
#
# TV, TV_USER, TV_PORT, APP_ID come from the environment; SSHPASS (optional) is a password for
# sshpass, otherwise the keys in ~/.ssh are used.
#
# luna-send on webOS writes nothing into a pipe over ssh, so a call whose reply we read goes through
# a terminal (-tt) and loses the carriage returns after. Every luna-send gets </dev/null as well.
set -eu

: "${TV:?TV is not set}"
TV_USER=${TV_USER:-root}
TV_PORT=${TV_PORT:-22}
APP_ID=${APP_ID:-webos.entware.installer}
APP_DIR=/media/developer/apps/usr/palm/applications/$APP_ID
ROOT=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$ROOT/build"
SSH_OPTS="-o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=$ROOT/build/known_hosts -o LogLevel=ERROR -o ConnectTimeout=10"

tv() {   # a plain session: binary-safe stdin/stdout
    if [ -n "${SSHPASS:-}" ]; then
        # shellcheck disable=SC2086
        sshpass -e ssh $SSH_OPTS -p "$TV_PORT" "$TV_USER@$TV" "$@"
    else
        # shellcheck disable=SC2086
        ssh $SSH_OPTS -p "$TV_PORT" "$TV_USER@$TV" "$@"
    fi
}

tvt() {  # with a terminal, for luna-send replies
    if [ -n "${SSHPASS:-}" ]; then
        # shellcheck disable=SC2086
        sshpass -e ssh -tt $SSH_OPTS -p "$TV_PORT" "$TV_USER@$TV" "$@" | tr -d '\r'
    else
        # shellcheck disable=SC2086
        ssh -tt $SSH_OPTS -p "$TV_PORT" "$TV_USER@$TV" "$@" | tr -d '\r'
    fi
}

luna() { tvt "luna-send -n 1 '$1' '$2' </dev/null"; }

cmd=${1:-}
[ $# -gt 0 ] && shift
case "$cmd" in
info)
    # Read only: how Entware is set up now, and what the script relies on.
    tv "
echo '== system'; uname -a; grep -m1 PRETTY_NAME /etc/os-release
echo '== /opt'; ls -ld /opt; grep ' /opt ' /proc/mounts || echo 'nothing mounted on /opt'
echo '== /media/entware'; ls -la /media/entware 2>&1 | head; ls /media/entware/opt 2>&1 | head -20
echo '== room'; df -Pk /media /media/developer /tmp 2>&1
echo '== init.d'; ls -la /var/lib/webosbrew/init.d 2>&1
echo '== startup.sh (run-parts)'; grep -n 'init.d\|run-parts' /var/lib/webosbrew/startup.sh 2>&1 | head
echo '== busybox'; busybox 2>&1 | head -1
for c in run-parts nohup pgrep mountpoint gunzip wget awk sed df readlink tr; do printf '%s: ' \$c; command -v \$c || echo missing; done
echo '== ~/.profile'; cat /home/root/.profile 2>&1
echo '== this app'; ls -la $APP_DIR 2>&1 | head; ls -la /media/developer/apps/var/lib/$APP_ID 2>&1
"
    ;;
logs)
    tv "for f in /tmp/entware-webos-boot.log /tmp/entware-webos.log; do echo \"== \$f\"; cat \$f 2>&1; done"
    ;;
ew)
    # The script from the installed app.
    tv "sh $APP_DIR/scripts/entware-webos.sh $*"
    ;;
install)
    # Done when the TV has the package's app.js and script (the version alone is no proof).
    ipk=${1:?ipk}
    stage=$ROOT/build/pkg/$APP_ID
    files="app.js scripts/entware-webos.sh"
    want=$(cd "$stage" && md5sum $files | cut -d' ' -f1 | tr '\n' ' ')
    remote=/media/developer/temp/$(basename "$ipk")
    luna luna://com.webos.service.applicationmanager/closeByAppId "{\"id\":\"$APP_ID\"}" > /dev/null || true
    tv "mkdir -p /media/developer/temp && cat > '$remote'" < "$ipk"
    echo "uploaded $(basename "$ipk")"
    tvt "luna-send -n 1 -f luna://com.webos.appInstallService/dev/install '{\"id\":\"testApp\",\"ipkUrl\":\"$remote\",\"subscribe\":false}' </dev/null" > /dev/null
    i=0; got=
    while [ $i -lt 40 ]; do
        got=$(tv "cd $APP_DIR && md5sum $files 2>/dev/null | cut -d' ' -f1 | tr '\n' ' '" || true)
        if [ "$got" = "$want" ]; then
            tv "rm -f '$remote'" || true
            echo "$APP_ID is installed"
            exit 0
        fi
        i=$((i + 1)); sleep 1
    done
    echo "install did not finish: the TV has ${got:-nothing}, not $want" >&2
    exit 1
    ;;
launch)
    # Right after an install the app manager answers "app is locked" for a moment.
    i=0
    while :; do
        reply=$(luna luna://com.webos.applicationManager/launch "{\"id\":\"$APP_ID\"}")
        echo "$reply"
        case "$reply" in *'app is locked'*) ;; *) break ;; esac
        i=$((i + 1)); [ $i -ge 10 ] && break
        sleep 1
    done
    ;;
close)
    luna luna://com.webos.service.applicationmanager/closeByAppId "{\"id\":\"$APP_ID\"}"
    echo
    ;;
uninstall)
    luna luna://com.webos.appInstallService/dev/remove "{\"id\":\"$APP_ID\"}"
    echo
    ;;
*)
    echo "usage: $0 info|logs|ew <args>|install <ipk>|launch|close|uninstall" >&2
    exit 2
    ;;
esac
