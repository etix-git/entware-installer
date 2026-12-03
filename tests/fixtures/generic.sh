#!/bin/sh
# Test stand-in for Entware's installer/generic.sh: what it leaves in /opt ($EW_PREFIX/opt).
set -e
O=$EW_PREFIX/opt
mkdir -p "$O/bin" "$O/sbin" "$O/etc/init.d" "$O/tmp" "$O/share/terminfo"
printf '#!/bin/sh\necho "opkg stub $*"\n' > "$O/bin/opkg"
chmod 755 "$O/bin/opkg"
cp "$FIXTURES/opt-profile" "$O/etc/profile"
printf '#!/bin/sh\necho "rc.unslung $1" >> "$FAKE_RC_LOG"\n' > "$O/etc/init.d/rc.unslung"
chmod 755 "$O/etc/init.d/rc.unslung"
echo "Info: Congratulations!"
