# Changelog

## Unreleased

## 0.1.0

First release.

**Install**
- Installs Entware (`armv7sf-k3.2`, Entware's `generic.sh`) into `/media/entware/opt`, bind-mounted on `/opt`. An existing install there is adopted.
- Checks the room first, from the live package index. Base system + 100 MB is recommended; with less, the app shows a warning but still allows the install.

**App**
- Three tabs: Overview (state, room check, switches), Packages and Log.
- Packages: what Entware is, links that open in the TV's browser (entware.net, the package list, the wiki), and what is on this TV: installed and available counts, the room Entware takes, every installed package with its version and description.
- Log: a scrollable journal of every action with the time: the install, the switches, the removal step by step, the boot.
- In English, driven by the remote. A splash screen with the logo on black while the app starts.

**Boot**
- The boot script in Homebrew Channel's `init.d` mounts `/opt` and runs `rc.unslung start` without holding up the other init scripts.

**Shell**
- A single `~/.profile` block. It sources Entware's `/opt/etc/profile` and keeps the system's tools first in PATH.
- Switches for Entware's opkg as `opkg` (on by default) and the ssh welcome screen (off by default).

**Uninstalling**
- **Remove Entware completely**:
  - stops Entware's services and any processes still running from `/opt`;
  - unmounts `/opt`, lazily if it is still busy;
  - removes the integration and deletes `/media/entware`, only if that folder holds nothing but `opt/`.
- **Remove from this TV** does the same but keeps Entware's files.
- Removing the app keeps Entware installed and running: the boot script and the `.profile` block live outside the app. Over ssh, the script the app left behind removes Entware (`uninstall --purge`). If Entware is deleted by hand, the next boot removes the link, the block and the script's folder.

**Replaces the hand-made setup**
- Replaces the old PATH/alias lines in `.profile` and the old `init.d/00_entware`.
- Undoes the bind of Entware's `opkg.conf` over the system's.
