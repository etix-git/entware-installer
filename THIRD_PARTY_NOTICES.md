# Third-party notices

Entware Installer for webOS is MIT-licensed (see LICENSE). It is an unofficial project. It is not made by, endorsed by or affiliated with the Entware team.

The ipk ships only this project's own files: the app (HTML, JavaScript, CSS, icons) and `scripts/` (`entware-webos.sh`, `profile.sh`, `motd.sh`). Everything below is either fetched or used on the TV at run time, or used only to build and test.

| Component | Licence | Where |
|---|---|---|
| [Entware](https://github.com/Entware/Entware): the installer `generic.sh`, opkg and the packages from `bin.entware.net` | The Entware build system: GPL-2.0-only (its `COPYING`; Entware is based on OpenWrt). Each package has its own licence, given in the `License:` field of the package index (for example GPL-3.0-or-later, BSD-3-Clause). | **Not in the ipk.** Downloaded on the TV when you press Install, from Entware's own servers. |
| `tests/fixtures/opt-profile`: a verbatim copy of `/opt/etc/profile` from the Entware package `entware-opt` 227000-3 | GPL-2.0-only (Entware) | In the repository, for the tests only. Not in the ipk. |
| `tests/fixtures/Packages`: an excerpt of Entware's `armv7sf-k3.2` package index (the metadata of 20 packages) | Entware's data. Each record names its package's licence. | In the repository, for the tests only. Not in the ipk. |
| [Homebrew Channel](https://github.com/webosbrew/webos-homebrew-channel): its `exec` method runs the script as root | MIT | Not in the ipk. Called on the TV. |
| [ares-cli-rs](https://github.com/webosbrew/ares-cli-rs) (`ares-package`) | Apache-2.0 | Build tool. Not in the ipk. |
| [DejaVu Sans Mono Bold](https://dejavu-fonts.github.io/): draws the `>_` prompt in `app/icon.png` and `app/largeIcon.png` | DejaVu Fonts licence (Bitstream Vera licence with DejaVu changes) | Used by `make icons`. The font is not in the ipk; the icons are rendered images. |

The app names "DejaVu Sans" and "DejaVu Sans Mono" in its CSS as fallback fonts, after the TV's own. No font files are shipped.
