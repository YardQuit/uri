# uri

A bootable Fedora image for testing [MGEM](https://github.com/YardQuit/mgem), a
desktop for Hyprland with the character of GEM, for laptops and virtual
machines. It is made from fedora-bootc 45 with
[bootc-image-template](https://github.com/YardQuit/bootc-image-template). MGEM is
its only desktop.

It is published as `ghcr.io/yardquit/uri:bootc`. `uri:latest`, made from Fedora
Kinoite by the branch `main`, gets no more updates.

MGEM has had no release yet. Use uri on a virtual machine or a spare computer.

## Install

The *Build ISO* workflow under Actions makes an installer. Download the file it
attaches, unpack it and boot it, in a virtual machine or from a USB stick. The
installer can erase the disk it installs on.

`./scripts/run-vm.sh uri.iso` installs it in a virtual machine with QEMU, and
`./scripts/run-vm.sh` starts that machine again.

## Go over from uri on Kinoite

A machine that follows `uri:latest` stays on Kinoite until you switch it, and gets
no fixes there, neither MGEM's nor Fedora's.

Before you do, save what only Plasma can read. Nothing in this image reads
KWallet, where Plasma keeps passwords:

* Export the passwords saved in Chromium, or in another browser of that family,
  from its password page. It cannot read them without the wallet.
* Export Firefox's passwords and bookmarks. Firefox is not in the image.
* Copy out anything else you need from the wallet. KWalletManager shows what is
  in it.
* Have your Wi-Fi password at hand. A network whose password is in the wallet
  asks for it again.

Look at `rpm-ostree status` as well. `bootc switch` does not carry over
packages that you have layered, removed or replaced with `rpm-ostree`, nor other
changes of its kind that are listed there.

Then keep the Kinoite system from being cleared away by later updates, and
switch:

```bash
sudo ostree admin pin booted
sudo bootc switch ghcr.io/yardquit/uri:bootc
sudo bootc status --format humanreadable
```

`bootc status` shows the image that is staged for the next start. Read its name:
it must be `ghcr.io/yardquit/uri:bootc`. The signature rule covers that
repository only, so an image under a mistyped name would not be checked. Then
restart:

```bash
systemctl reboot
```

The signature is checked as it is for `latest`: a machine with uri refuses an
image of `ghcr.io/yardquit/uri` that is not signed with the project's key. Do
not add `--enforce-container-sigpolicy`. bootc then refuses to switch, because
the machine's policy accepts unsigned images from other places.

`/etc`, `/var` and the home folders stay, with your accounts, Flatpaks and
toolbox containers.

Gone are Plasma and KDE's programs, such as Dolphin, Konsole and Discover,
KWallet, Firefox (Flathub has it), input methods such as those for Chinese and
Japanese, and the screen reader. The login screen is MGEM's in place of
Plasma's.

The firewall changes from the zone `FedoraWorkstation` to `public`. Kinoite let
other computers reach every port from 1025 up, and Samba's client service. Now
they reach only SSH (whose server is off), mDNS and DHCPv6. A program that
others connect to, such as a game you host or a file sharing program, needs its
port opened, in the Firewall window of the Control Panel or in a terminal:

```bash
sudo firewall-cmd --permanent --add-port=22000/tcp
sudo firewall-cmd --reload
```

A default zone that you have chosen yourself stays.

## The login screen

It is MGEM's own, and lists people by their full names. Someone without one, such
as an account from the installer whose "Full name" was left empty, chooses
"Someone else..." and types the login name; when nobody has a full name, the
field for it is there at once. `sudo usermod -c "Full Name" LOGIN` gives an
account one. The keyboard layout is that of the system, which
`localectl set-x11-keymap` sets.

SDDM is installed as well. This goes back to it from the next restart, and
`sudo mgem-greeter on` takes MGEM's again:

```bash
sudo mgem-greeter off
```

If no login screen comes, press Ctrl+Alt+F3 and log in there to type that.
Updates leave a machine that has gone back to SDDM there.

## Go back

Right after the switch:

```bash
sudo bootc rollback
systemctl reboot
```

Plasma is back, with `/etc` as it was when you switched: what was changed there
since, a new account for one, is left behind. `/var` and the home folders are as
they are now.

After a later update, `bootc rollback` goes to the earlier `bootc` image
instead. The Kinoite system that you pinned is still there:

```bash
sudo ostree admin status
```

Count the systems in that list from 0, down to the one marked `Pinned: yes`, and
give its number:

```bash
sudo ostree admin set-default N
systemctl reboot
```

The menu at startup can pick it too, but it shows for only a second and the
choice holds for that one start. Either way your passwords and `/etc` are as
they were when you switched. An account made since is gone, though its home
folder stays.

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

The terminal is MGEM's own, `mgem-terminal`.

Chromium is in the image, to try MGEM's frame on other programs. So is Fedora Media Writer, which
writes Fedora and other images to USB sticks. For a YubiKey there are `ykman`, which sets up the key,
and pam-u2f, which can sign in with one. Nothing is signed in to by a key until you set it up.
More come from [Flathub](https://flathub.org), which is set up; there is no
window for choosing them, so they are installed in a terminal. `flatpak search`
finds them and `flatpak update` updates them. Steam is one of them:

```bash
flatpak install flathub com.valvesoftware.Steam
```

To try programs without adding them to the system, `toolbox create` and
`toolbox enter` give you a Fedora container that shares your home folder and
screen. `distrobox` does the same with other distributions.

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
LibreOffice, for Office documents. So is kitty, for Tuatara's package of that name; MGEM's terminal
stays the usual one. Language servers are not, nor is LaTeX, which Org documents need to become PDFs:
install [TeX Live](https://tug.org/texlive/) yourself for that.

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
day, and uses it from the next restart. The image is built every night, with
Fedora's fixes. To have it at once:

```bash
sudo bootc upgrade && systemctl reboot
```

If the new one is no good, `sudo bootc rollback` and a restart bring back the last.

## Build

`./scripts/build.sh` builds the image locally, and `./scripts/build-disk.sh`
makes an ISO or a disk from it. The commit of MGEM in the image is `MGEM_REF` at
the top of the `Containerfile`.

GitHub builds the image every night and after each push to `fedora-bootc`, signs it
and publishes it as `bootc` and `bootc.YYYYMMDD`. The machines check the
signature against `build_files/cosign.pub`.

The key was changed on 2 January 2027. A machine with an older image refuses the
newer ones until it has the new key, which it needs once:

```bash
sudo curl -fsSL -o /etc/pki/containers/signing-key.pub \
    https://raw.githubusercontent.com/YardQuit/uri/fedora-bootc/build_files/cosign.pub
```

## License

See [LICENSE](LICENSE).
