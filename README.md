# Entware Installer for webOS

An app for rooted LG webOS TVs. It installs Entware (<https://github.com/Entware/Entware>) and mounts it on `/opt` at every boot. It also connects Entware to root's ssh shell, so `opkg install mc htop nano …` just works. You set it up with the remote. No hand-edited `~/.profile` and no init scripts to copy around.

![Entware Installer on a TV: the room check before the install, the Log tab with the journal of an install and a removal, and the switches once Entware is installed](docs/preview.gif)

This is an unofficial project. It is not made by, endorsed by or affiliated with the Entware team. It only downloads and runs Entware's own installer; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Requirements

- A rooted TV with [Homebrew Channel](https://github.com/webosbrew/webos-homebrew-channel). The app runs every command as root through Homebrew Channel's `exec`.
- An empty `/opt` directory on the TV. Most webOS firmwares have one.
- A network connection for the install, plus room for Entware's base system (≈ 13 MB today). The app recommends another 100 MB for packages.

## Install

Install **Entware Installer** from Homebrew Channel, or install the ipk from the [releases](../../releases) yourself. Open the app and press **Install Entware**.

The app has three tabs. **Overview** shows the state, the room check and the switches. **Packages** says what Entware is, with links that open in the TV's browser (entware.net, the full package list for your architecture, the Entware wiki), and shows what is on this TV: how many packages are installed and how many you asked for yourself, how many the repository offers, how much room Entware takes, and every installed package with its version and description. It only reads opkg's own files; packages are installed over ssh. **Log** is a journal of everything the app does, each line with the time: the install as it runs (with the output of Entware's installer), every switch, the removal (which services and processes were stopped, what was unmounted and deleted, what was kept) and what happened at boot. Scroll it with Up/Down, or a page at a time with Channel +/−. It lives in `/tmp/entware-webos.log`, so a reboot clears it. **Refresh**, at the bottom right, reads the state again and shows when it last did.

Before installing, the app works out how much room Entware's base system needs. It reads the current package index, so the figure follows the feed. Then it compares that with the free space on the target:

| Free space | What the app does |
|---|---|
| Base system + 100 MB or more | Installs without a warning. |
| Less than that, but the base system fits | Shows a yellow warning. You can still install. |
| The base system does not fit, or the TV is offline | Disables the button and says why. |

The install runs Entware's `generic.sh` for `armv7sf-k3.2`, which runs on every webOS TV. It then:

- bind-mounts `/media/entware/opt` on `/opt`;
- links a boot script into Homebrew Channel's `init.d`;
- adds one block to `/home/root/.profile`.

If `/media/entware/opt` already holds Entware, the app adopts it and downloads nothing.

## What it changes on the TV

| Where | What |
|---|---|
| `/media/entware/opt` | Entware itself, bind-mounted on `/opt` |
| `/media/developer/apps/var/lib/webos.entware.installer/` | a copy of `entware-webos.sh`, `profile.sh`, `motd.sh`, `settings` |
| `/var/lib/webosbrew/init.d/00_webos_entware_installer` | symlink to the copy. At boot it mounts `/opt` and runs `/opt/etc/init.d/rc.unslung start`, without holding up the other init scripts |
| `/home/root/.profile` | one block between `# >>> entware-webos >>>` and `# <<< entware-webos <<<` (a backup goes to `.profile.entware-bak` first) |

The `.profile` block sources `profile.sh`, which does nothing unless Entware is mounted. When it is, `profile.sh`:

- sources Entware's own `/opt/etc/profile` (TERMINFO, TMP, locale, no `LD_*` from the system);
- appends `/opt/bin:/opt/sbin` to PATH, so the system's tools stay first, and keeps the TERM you set;
- defines `epkg` and, unless switched off, `opkg` as Entware's opkg;
- shows the welcome screen (`motd.sh`) if you switched it on.

Shell options take effect at the next ssh login.

### Replacing a hand-made setup

When the app takes over an existing hand-made setup:

- it removes the old `PATH=…` and `alias opkg/epkg` lines from `.profile`, only on an exact match;
- it removes a `/var/lib/webosbrew/init.d/00_entware` link;
- it moves an old `00_entware` script file to `/var/lib/webosbrew/00_entware.bak`;
- it unmounts a bind of Entware's `opkg.conf` over `/etc/opkg/opkg.conf`, so the system's opkg gets its own configuration back.

## Uninstalling

There are two ways to remove things, and they remove different amounts.

### Remove Entware completely

Use **Remove Entware completely** in the app (it asks you to confirm), or run `uninstall --purge` over ssh. It:

1. stops Entware's services (`rc.unslung stop`);
2. stops every process still running from `/opt`: TERM first, then KILL after 5 seconds;
3. unmounts `/opt`. If something still holds it, the unmount is lazy: `/opt` is empty at once, and the mount is released when the last process using it ends;
4. undoes the old `opkg.conf` bind, if there is one;
5. removes the boot link, the `.profile` block and the app's folder in `/media/developer/apps/var/lib/`;
6. deletes `/media/entware`. It refuses if that folder holds anything besides `opt/`, or is not under `/media`.

**Remove from this TV** does steps 1–5 and keeps `/media/entware`. Installing again adopts it.

Two files of yours are kept: `/home/root/.profile.entware-bak` (your `.profile` before the app first changed it) and `/var/lib/webosbrew/00_entware.bak` (an old hand-made init script, if there was one). Delete them yourself if you don't need them.

### Remove the app

You can uninstall the app from Homebrew Channel and keep using Entware: nothing breaks. The boot script lives outside the app, in `/media/developer/apps/var/lib/webos.entware.installer/`. Without the app it still mounts `/opt` and starts Entware's services at every boot, and the `.profile` block still adds Entware to the shell.

To remove Entware later, do one of these:

- use **Remove Entware completely** before you uninstall the app;
- install the app again and use the button;
- over ssh, run the script the app left behind:

```sh
sh /media/developer/apps/var/lib/webos.entware.installer/entware-webos.sh uninstall --purge
```

If you delete `/media/entware` by hand, with the app already gone, the next boot removes the boot link, the `.profile` block and the script's folder.

## Over ssh

The same script works by hand:

```sh
S=/media/developer/apps/usr/palm/applications/webos.entware.installer/scripts/entware-webos.sh
sh $S status              # key=value
sh $S space               # room needed / recommended / free
sh $S install             # in the background; follow it with: sh $S log
sh $S log 100             # the journal's last 100 lines
sh $S packages            # counts, and the installed packages (tab-separated)
sh $S open https://entware.net/   # a page in the TV's browser
sh $S set opkg off        # keep the system's opkg; Entware's stays as epkg
sh $S set motd on
sh $S stop | start
sh $S disable | enable
sh $S uninstall [--purge]
```

## Building

Docker and make are all you need:

```sh
make check                         # shellcheck, sh -n, tests under busybox sh and dash, the ipk
make deploy TV=1.2.3.4 TV_PASS=…   # install and launch on a TV
make tv-info TV=1.2.3.4            # how Entware is set up there (read only)
```

To release, tag `v<VERSION>`. The release workflow builds the ipk and attaches it to a GitHub release.

## License

MIT, see [LICENSE](LICENSE). For third-party components, including Entware, see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
