# Entware Installer: sourced by root's ~/.profile (the "entware-webos" block). entware-webos.sh
# writes it to @DIR@ when it enables Entware; edits here are overwritten. Options live in
# @DIR@/settings (entware-webos.sh set opkg|motd on|off) and apply from the next login.
#
# Entware's own @OPT@/etc/profile comes first: TERMINFO for its ncurses programs, TMP, the
# locale, and no LD_PRELOAD / LD_LIBRARY_PATH from the system. Two things it does are undone for
# webOS: it puts @OPT@/bin first in PATH (the system's tools stay first here, Entware's are
# appended) and it sets TERM=xterm (a TERM set before is kept).
if [ -x '@OPT@/bin/opkg' ]; then
    _ew_path=$PATH
    _ew_term=${TERM:-}
    [ -r '@OPT@/etc/profile' ] && . '@OPT@/etc/profile'
    PATH=$_ew_path
    case ":$PATH:" in *':@OPT@/bin:'*) ;; *) PATH=$PATH:'@OPT@/bin' ;; esac
    case ":$PATH:" in *':@OPT@/sbin:'*) ;; *) PATH=$PATH:'@OPT@/sbin' ;; esac
    export PATH
    if [ -n "$_ew_term" ]; then TERM=$_ew_term; export TERM; fi
    _ew_opkg=$(sed -n 's/^opkg=//p' '@DIR@/settings' 2> /dev/null | tail -n 1)
    _ew_motd=$(sed -n 's/^motd=//p' '@DIR@/settings' 2> /dev/null | tail -n 1)
    alias epkg='@OPT@/bin/opkg '
    # Entware's opkg in place of the system's: on unless switched off.
    [ "$_ew_opkg" != 0 ] && alias opkg='@OPT@/bin/opkg '
    [ "$_ew_motd" = 1 ] && [ -r '@DIR@/motd.sh' ] && sh '@DIR@/motd.sh'
    unset _ew_path _ew_term _ew_opkg _ew_motd
fi
