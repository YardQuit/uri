# uri

A bootable Fedora image for testing [MGEM](https://github.com/YardQuit/mgem), a
desktop for Hyprland with the character of GEM. It is Fedora Kinoite 45 with
MGEM beside KDE Plasma, made from
[bootc-image-template](https://github.com/YardQuit/bootc-image-template).

MGEM has had no release yet. Use uri on a virtual machine or a spare computer.

## Install

The *Build ISO* workflow under Actions makes an installer. Download the file it
attaches, unpack it and boot it, in a virtual machine or from a USB stick. The
installer can erase the disk it installs on.

`./scripts/run-vm.sh uri.iso` installs it in a virtual machine with QEMU, and
`./scripts/run-vm.sh` starts that machine again.

A computer that already runs a bootc system can switch instead, and go back
with `sudo bootc rollback`:

```bash
sudo bootc switch ghcr.io/yardquit/uri:latest
```

At the login screen, choose *MGEM* in the list of sessions before logging in.

## Use

The menu bar is at the top, and the Control Panel is in its Desk menu. Some keys
to begin with; Shortcuts in the Control Panel has them all:

| Keys                          | What they do                       |
| ----------------------------- | ---------------------------------- |
| Super+Return                  | Open a terminal                    |
| Super+Space                   | Start a program by its name        |
| Super+F                       | Open a file window                 |
| Super+Q                       | Close the window                   |
| Super+1, 2, 3                 | Go to Desktop, Strip or Grid       |
| Super+Shift+1, 2, 3           | Take the window there              |
| Super+arrows                  | Go to the window on that side      |
| Super+left or right button    | Move or resize a window            |
| Super+Shift+E                 | Log out                            |

Settings of your own, such as a keyboard layout, go in
`~/.config/mgem/hyprland.lua`:

```lua
hl.config({ input = { kb_layout = "no" } })
```

Only root and the one account that Tailscale calls its operator can turn it on
and off or sign in. "Allow this account to control Tailscale", under its icon in
the menu bar, makes that your account and asks for an administrator's password.
In a terminal it is `sudo tailscale set --operator=$USER`. Sign in with the
switch there or with `tailscale up`: `tailscale login` begins a new profile, in
which the operator has to be set again.

## Programs

Chromium is in the image, to try MGEM's frame on other programs. So is Fedora Media Writer, which
writes Fedora and other images to USB sticks. For a YubiKey there are `ykman`, which sets up the key,
and pam-u2f, which can sign in with one. Nothing is signed in to by a key until you set it up.
More come from [Flathub](https://flathub.org), in Discover or in a terminal.
Steam is one of them:

```bash
flatpak install flathub com.valvesoftware.Steam
```

That Steam is packaged by Flathub's volunteers and not by Valve, which makes a
package for Debian and Ubuntu only. The rules that let it use game controllers
are in the image.

[Ladybird](https://ladybird.org) is in the image from its own repository, each night in its newest
release. It is an alpha whose makers promise no security yet, so use another browser for anything
you log in to.

The [MEGA applet](https://github.com/YardQuit/megacmd-applet) shows the folders that MEGAcmd syncs, in the
menu bar. MEGAcmd is from MEGA's own repository. Turn it on for your account, then choose *Log in to
MEGA* under the cloud icon:

```bash
systemctl --user enable --now mega-cmd-server.service
```

[1Password](https://1password.com) is in the image from its makers' own repository, each night in its
newest release. You install its browser extension yourself, in the browser. The first person of the
machine, the one with the number 1000, can let `ssh` and other programs ask it for keys. A machine that
comes from another image with 1Password can have other numbers for its two groups, and the extension
then does not reach the program. This gives them the image's, from the next restart:

```bash
sudo groupmod -g 61001 onepassword && sudo groupmod -g 61002 onepassword-mcp
```

[Tuatara](https://github.com/Tuatara-Editor/tuatara), a text editor, is in the image from its own
repository too, each night in its newest release. Its colour themes are there as well. Its window has
MGEM's green theme, light or dark as the desktop is, and in a terminal it starts with the dark one;
`M-x load-theme` lists the others. That is set at the end of `~/.config/tuatara/init.lisp`, which is
put there when you log in, unless you have one already.

What Tuatara's README lists under "What to install beside it" is in the image: among others
LibreOffice, for Office documents, and LaTeX, for Org documents as PDF. So is kitty, for Tuatara's
package of that name; MGEM's terminal stays the usual one. Language servers are not.

[etesync-dav](https://github.com/etesync/etesync-dav) lets the programs on this computer reach the
calendars and contacts of an [EteSync](https://www.etesync.com) account. It is off until you add your
account, which asks for your EteSync password and then prints another one, for your programs:

```bash
etesync-dav manage add YOUR-USERNAME
systemctl --user enable --now etesync-dav
```

In Thunderbird, which Flathub has, choose *New Calendar*, *On the Network*, and then *New Address Book*,
*Add CardDAV Address Book*. For both, give your EteSync username, the address
`http://localhost:37358/YOUR-USERNAME/` and the password that was printed.
`etesync-dav manage get YOUR-USERNAME` prints it again. In Evolution it is *New*, *Collection Account*,
with that address as the server under *Advanced Options*.

Its web page is turned off, since every account on the computer could add to it there.

## Update

The machine looks for a new image about an hour after it starts and a few times a
day, and uses it from the next restart. To have it at once:

```bash
sudo bootc upgrade && systemctl reboot
```

If the new one is no good, `sudo bootc rollback` and a restart bring back the last.

## Build

`./scripts/build.sh` builds the image locally, and `./scripts/build-disk.sh`
makes an ISO or a disk from it. The commit of MGEM in the image is `MGEM_REF` at
the top of the `Containerfile`.

GitHub builds the image every night and after each push, signs it and publishes
it. The machines check the signature against `build_files/cosign.pub`.

## License

See [LICENSE](LICENSE).
