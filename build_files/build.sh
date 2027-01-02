#!/usr/bin/bash
##
## build.sh - everything that turns the base image into your image.
## It runs inside the container during "podman build", as root.
##
##   -e  stop on the first error
##   -u  error on undefined variables
##   -x  print each command (useful in CI logs)
##   -o pipefail  a failing command in a pipe fails the whole pipe
##
## Comment style, here and in the Containerfile: "##" is commentary, meant
## to be read. A single "#" marks a real command that is commented out -
## uncomment it to enable that feature.
##
## Where enabling something takes more than one command, those commands sit
## together between two "# ----" rulers. Uncomment every line from one ruler to
## the other and the feature is on; there is nothing to find elsewhere in the
## file. A single commented command needs no rulers.
set -euxo pipefail

CTX="/ctx"   # where the Containerfile mounted build_files/

#############################################################################
## 1. Copy files into the image 
#############################################################################
##
## Anything under build_files/sysfiles/ is copied to / with the same layout,
## so build_files/sysfiles/etc/motd.d/10-welcome lands at /etc/motd.d/10-welcome.

if [ -d "${CTX}/sysfiles" ]; then
    cp -rv "${CTX}/sysfiles/." /
fi

## Make sure anything you dropped in these dirs is executable.
## Delete these lines if you don't ship scripts.
chmod -R +x /etc/cron.daily 2>/dev/null || true


#############################################################################
## 2. /opt and /usr/local
#############################################################################
##
## fedora-bootc has them as folders of the image, which cannot be written on an
## installed machine. Here they are links into /var, as on Fedora's Atomic
## desktops: a person can put programs of their own there, and a machine that
## comes from such a desktop keeps what it has in them. The base's own
## tmpfiles.d rules make the folders in /var.

find /opt /usr/local -mindepth 1 -type d -empty -delete
rmdir /opt /usr/local
ln -s var/opt /opt
ln -s ../var/usrlocal /usr/local


#############################################################################
## 3. Install packages
#############################################################################
##
## build_files/rpm_packages is a plain list, one package per line.
## Blank lines and lines starting with # are ignored.
## grep exits 1 when it matches nothing, and under "set -e" with pipefail that
## aborts the build here - silently, with no message, and before the emptiness
## check below can say anything. Commenting out every line is a legitimate way
## to build a bare image, so it has to reach that check.

PACKAGES=$({ grep -vE '^\s*(#|$)' "${CTX}/rpm_packages" || true; } | tr '\n' ' ')

## --skip-unavailable keeps the build going when a package is missing from the
## repos. That is deliberate and worth keeping: a new release renames, merges
## and drops packages, and a hard failure there would block the base upgrade
## itself until every name in rpm_packages had been chased down. Better to get
## the new base first and reconcile the list afterwards.
##
## It only covers packages nothing else depends on, though. Section 8 enables
## tuned, firewalld and crond by name, and section 9b asserts plymouth reached
## the initramfs; lose one of those and the build still stops, just later and
## with a less obvious message. That is the right trade - those four are load-
## bearing here - but it means "the build survives a base bump" holds for the
## long tail of the package list, not for all of it.
##
## The cost is that a missing package is otherwise invisible - the build stays
## green and the tool is simply absent on the machine. So write down what did
## not arrive, both in the build log and in the image itself, where it can be
## read back long after the log has expired:
##
##   /usr/share/image-build/rpm_packages       what this image asked for
##   /usr/share/image-build/skipped-packages   what the repos did not provide
##
## Both files are always present; an empty skipped-packages means everything
## asked for is installed. CI also copies the list into the run summary.
##
## "rpm -q --whatprovides" is what decides, rather than the package name alone,
## so a name satisfied by a virtual provide or by a renamed package still
## counts as installed.
## "dnf" is the right command on every base the Containerfile offers. It
## resolves to /usr/bin/dnf5 on Fedora, Hummingbird and the Atomic Desktops,
## and to /usr/bin/dnf-3 on CentOS Stream and AlmaLinux. So there is no version
## to detect here - only a command to run, provided the flags mean the same to
## both. They do, but not the ones you would reach for first:
##
##   --skip-unavailable   dnf5 only; dnf 4 exits 2, "unknown option".
##   --skip-broken        both, but on dnf5 it covers only the broken half - a
##                        name no repository carries still fails.
##   --setopt=strict=0    both, and on both it covers the pair: a name nothing
##                        provides, and a name whose dependencies cannot be
##                        met. That is what dnf 4 documents it as, and dnf5
##                        honours it - measured, not assumed.
##
## So: one invocation rather than a branch per version. That is worth more than
## tidiness. This was two branches written to be equivalent, and they were not
## - the dnf5 side passed --skip-unavailable alone, so a repository carrying a
## package with an unmeetable dependency built on CentOS and stopped on Fedora.
## Two things that must agree eventually do not; one thing cannot disagree with
## itself.
##
## The risk traded for that is dnf5 someday dropping strict. It fails loudly if
## it does: an unrecognised --setopt is exit 2 on dnf5.
##
## Everything below is spelled "dnf" for the same reason, and it matters more
## there than here: dnf5 is not installed on CentOS Stream or AlmaLinux and is
## not in their repositories either, so a line spelled "dnf5" is not a package
## that fails to install - it is "command not found" before dnf is reached at
## all. Two of them need more than the name changing, and say so where they
## are: a repository file, for one.
##
## A zypper clause would go in the refusal below, and openSUSE is RPM so the
## record further down would still work. It is absent on purpose: there is no
## openSUSE bootc base image to point it at - not on registry.opensuse.org,
## registry.suse.com or quay - and an installer this template can drive is not
## the same thing as a base bootc can boot. A branch nothing can run is a
## branch nothing can test, which is how it would come to be wrong quietly.

if ! command -v dnf >/dev/null 2>&1; then
    echo "ERROR: this base has no dnf, so nothing here can install a package." >&2
    echo "Every base the Containerfile offers has one - on Fedora it is dnf5" >&2
    echo "under that name. If you changed the base, check that it is an RPM" >&2
    echo "one; the list of what is known to work is at the top of that file." >&2
    exit 1
fi

## Both installers clean up after themselves. dnf leaves repo metadata under
## /var/lib/dnf and lock files under /run, both of which land in the image and
## both of which "bootc container lint" flags - as "content in runtime-only
## directories" and "content in /var missing systemd tmpfiles.d entries". That
## used to be a single "rm -rf" in section 7, which was right only while this
## section was the last thing to run dnf. Sections 8 and 9b install too, and an
## install after that point puts the pair straight back. Cleaning inside the
## installer cannot be outlived by an install added later.

pkg_cleanup() {
    rm -rf /var/lib/dnf /run/dnf
}

## The rpm_packages list: a name that cannot be installed is recorded and the
## build carries on.

## Weak dependencies are left out everywhere: the list and the packages' own
## Requires say what is in the image. With them dnf brought about a hundred more,
## parts of Plasma among them.

pkg_install_optional() {
    dnf install --setopt=install_weak_deps=False --setopt=strict=0 -y "$@"
    pkg_cleanup
}

## A package a later section needs by name: no skip flag, so a missing one
## stops the build where the package is named, rather than three sections later
## where only a systemd unit is. Safe to call for something the base already
## has - dnf says so and exits 0.

pkg_install() {
    dnf install --setopt=install_weak_deps=False -y "$@"
    pkg_cleanup
}

## The newest release of a program from its makers' own repository: NAME URL, and
## options for dnf after them. The packages and their list are checked against
## build_files/NAME.pub. The repository is named here only and stays out of the
## image, so the ISO builder of section 12 does not read it. The nightly build
## picks up a new release.

pkg_install_from() {
    pkg_install --refresh --repofrompath="$1,$2" --setopt="$1.gpgcheck=1" --setopt="$1.repo_gpgcheck=1" \
        --setopt="$1.gpgkey=file://${CTX}/$1.pub" "${@:3}" "$1"
}

## What a computer cannot do without: a name that is missing stops the build.
required=(
    # Graphics.
    mesa-dri-drivers mesa-vulkan-drivers mesa-libEGL mesa-libGL mesa-libgbm
    # Sound.
    pipewire pipewire-alsa pipewire-pulseaudio wireplumber alsa-ucm alsa-sof-firmware
    # Wi-Fi.
    NetworkManager-wifi wpa_supplicant wireless-regdb
    iwlwifi-mvm-firmware iwlwifi-mld-firmware
    # Passwords of programs, opened with the login password; the Secret portal asks for them there.
    gnome-keyring gnome-keyring-pam
    # Firmware and its updates, which the base has today.
    amd-gpu-firmware amd-ucode-firmware atheros-firmware cirrus-audio-firmware intel-audio-firmware
    intel-gpu-firmware mt7xxx-firmware realtek-firmware microcode_ctl fwupd
)
pkg_install "${required[@]}"

if [ -n "${PACKAGES}" ]; then
    pkg_install_optional ${PACKAGES}
fi

install -d -m 0755 /usr/share/image-build
install -m 0644 "${CTX}/rpm_packages" /usr/share/image-build/rpm_packages

rpm -q --whatprovides ${PACKAGES} 2>&1 \
    | sed -n 's/^no package provides //p' \
    > /usr/share/image-build/skipped-packages || true
chmod 0644 /usr/share/image-build/skipped-packages

if [ -s /usr/share/image-build/skipped-packages ]; then
    echo "### PACKAGES NOT INSTALLED - not in the repos, or not installable:"
    sed 's/^/###   /' /usr/share/image-build/skipped-packages
    echo "### Recorded in the image at /usr/share/image-build/skipped-packages"
fi


#############################################################################
## 3a. Hyprland, Quickshell, Gliff and MGEM
#############################################################################
##
## The Containerfile puts the RPMs in /rpms: Hyprland, Quickshell and Gliff, the
## remote desktop, from the image of mgem-packages, and mgem, mgem-frame, its frame
## on other programs, mgem-terminal, mgem-helpers and mgem-greeter, its login screen,
## from its own repository. dnf pulls in what they need from Fedora. MGEM is the only
## desktop in the image, and the only one the login screen offers. Its Hyprland is in
## a folder of its own and without a session entry.

pkg_install /rpms/*.rpm

## Each program starts far enough to print its version, so a library that
## changed in Fedora shows up here and not at the login screen. Quickshell uses
## Qt's private API and has to be built for the very Qt in the image.
/usr/lib64/mgem/hyprland/bin/Hyprland --version
quickshell --version
gliff --version
## The terminal needs a window for that, so its libraries are looked for instead.
find /usr/lib64/qt6/qml/Mgem/Terminal -name '*.so' -exec ldd {} + | tee /tmp/terminal-libraries.log
grep -q libQt6Quick /tmp/terminal-libraries.log
if grep 'not found' /tmp/terminal-libraries.log; then exit 1; fi
install -d -m 0700 -o nobody /tmp/hyprland-check
runuser -u nobody -- env HOME=/tmp/hyprland-check XDG_RUNTIME_DIR=/tmp/hyprland-check \
    /usr/lib64/mgem/hyprland/bin/Hyprland --verify-config --config /usr/share/mgem/hypr/mgem.lua | tee /tmp/hyprland-check.log
grep -qx 'config ok' /tmp/hyprland-check.log


## MGEM's own terminal is the usual one. kitty is here for Tuatara's package of
## that name.
## It would also open folders, texts and pictures, which are for MGEM's programs.
sed -i '/^MimeType=/d' /usr/share/applications/kitty-open.desktop
update-desktop-database -q /usr/share/applications
terminals=$(grep -lE '^Categories=(.*;)?TerminalEmulator(;|$)' /usr/share/applications/*.desktop | xargs -n1 basename | sort | paste -sd' ')
if [ "${terminals}" != "kitty-open.desktop kitty.desktop mgem-terminal.desktop" ]; then
    echo "### OTHER TERMINALS THAN EXPECTED: ${terminals}" >&2
    exit 1
fi

#############################################################################
## 3b. Ladybird, a web browser
#############################################################################
##
## It is an alpha, and its makers promise no security yet, so it is not made the
## usual browser. The fingerprint of its key is
##
##   5C9B 16C6 7BF7 A50B 3EBD 2EE1 72FC 8B30 AFFC ACA6

mkdir -p /var/opt
pkg_install_from ladybird https://rpm.ladybird.org

## The package goes to /opt, which is in /var here. Machines that are installed
## already get nothing new there, so it moves to /usr/lib. sysfiles' tmpfiles.d
## rule makes a link at the old place.
mv /var/opt/ladybird /usr/lib/ladybird
ln -sfn ../lib/ladybird/bin/ladybird /usr/bin/ladybird

## Its programs are built on another Fedora. A library that is missing stops the
## build here.
missing=$(find /usr/lib/ladybird/bin /usr/lib/ladybird/libexec -type f -exec ldd {} + | grep 'not found' || true)
if [ -n "${missing}" ]; then
    echo "### LADYBIRD LACKS LIBRARIES:" >&2
    echo "${missing}" >&2
    exit 1
fi


#############################################################################
## 3c. MEGAcmd, which syncs folders with MEGA
#############################################################################
##
## Its applet for the menu bar is among the RPMs of 3a. The fingerprint of
## MEGA's key is
##
##   B01C 8118 8048 0C85 4C73  EC7E 1A66 4B78 7094 A482

## Its own script is left out: it sets a kernel parameter, which a build may not, and
## adds MEGA's repository to the system, while updates come with the image. The
## parameter is set at boot, from the package's file in /etc/sysctl.d.
pkg_install_from megacmd 'https://mega.nz/linux/repo/Fedora_$releasever/' --setopt=tsflags=noscripts

## /opt is in /var, as for Ladybird. Its programs look for their libraries there,
## by the link that sysfiles' tmpfiles.d rule makes.
mv /var/opt/megacmd /usr/lib/megacmd
missing=$(LD_LIBRARY_PATH=/usr/lib/megacmd/lib ldd /usr/bin/mega-cmd-server | grep 'not found' || true)
if [ -n "${missing}" ]; then
    echo "### MEGACMD LACKS LIBRARIES:" >&2
    echo "${missing}" >&2
    exit 1
fi


#############################################################################
## 3d. Tuatara, a text editor
#############################################################################
##
## The fingerprint of its repositories' key is
##
##   6F43 09AA B2F1 E4B9 B48F 3E0B 8813 D641 00DA 414C

pkg_install_from tuatara https://tuatara-editor.github.io/tuatara-repositories/rpm/

## Its package of themes, at the commit that the Containerfile names. It is loaded
## from here, so nothing is fetched when Tuatara first starts.
pkg_install git-core
git clone --quiet https://github.com/Tuatara-Editor/tuatara-themes /tmp/themes
install -d /usr/share/tuatara-themes
git -C /tmp/themes archive "${TUATARA_THEMES}" -- ':(glob)*.lisp' LICENSE NOTICE README.md \
    | tar -x -C /usr/share/tuatara-themes

## Tuatara reads only a person's own init file, and writes one with every setting
## explained when there is none. Here that one has MGEM's themes too, and
## tuatara-first-init.service copies it, at login, to a home without one.
## This start of Tuatara also shows a library that is missing.
XDG_CONFIG_HOME=/tmp/config tuatara --generate-config
install -D -m 0644 /tmp/config/tuatara/generated-init.lisp /usr/share/tuatara-defaults/init.lisp
cat "${CTX}/tuatara-theme.lisp" >> /usr/share/tuatara-defaults/init.lisp
systemctl --global enable tuatara-first-init.service


#############################################################################
## 3e. 1Password, which keeps passwords
#############################################################################
##
## The fingerprint of its key is
##
##   3FEF 9748 469A DBE1 5DA7  CA80 AC2D 6274 2012 EA22

## The groups come first, with the numbers of sysfiles' sysusers.d file. Its own
## script then gives the helper programs to them.
systemd-sysusers /usr/lib/sysusers.d/10-onepassword.conf
pkg_install_from 1password 'https://downloads.1password.com/linux/rpm/stable/$basearch'
rm /etc/yum.repos.d/1password.repo

## The script writes down who may let other programs, such as ssh, ask 1Password.
## There is nobody in an image, so it is the first person of the machine.
sed -i 's|\(policykit.owner">\)[^<]*<|\1unix-user:1000<|' /usr/share/polkit-1/actions/com.1password.1Password.policy
test "$(grep -c 'owner">unix-user:1000<' /usr/share/polkit-1/actions/com.1password.1Password.policy)" = 2

## /opt is in /var, as for Ladybird. The groups and rights go along.
mv /var/opt/1Password /usr/lib/1Password
test "$(cd /usr/lib/1Password && stat -c '%n %U:%G %a' chrome-sandbox 1Password-BrowserSupport 1password-mcp pam-mcp)" = \
    "chrome-sandbox root:root 4755
1Password-BrowserSupport root:onepassword 2755
1password-mcp root:onepassword-mcp 2755
pam-mcp root:onepassword-mcp 2755"
missing=$(find /usr/lib/1Password -type f \( -perm /111 -o -name '*.node' \) ! -name '*.sh' -exec ldd {} + | grep 'not found' || true)
if [ -n "${missing}" ]; then
    echo "### 1PASSWORD LACKS LIBRARIES:" >&2
    echo "${missing}" >&2
    exit 1
fi


#############################################################################
## 3f. etesync-dav, the way to EteSync's calendars and contacts
#############################################################################
##
## It lets a program that knows CalDAV and CardDAV reach an EteSync account, on this
## computer alone. Fedora does not have it. The Containerfile's stage "etesync" makes
## its folder, with what it needs that Fedora lacks; the rest is Fedora's and gets
## its fixes each night. Its unit is off until a person turns it on.

pkg_install python3-appdirs python3-cryptography python3-defusedxml python3-flask python3-passlib \
    python3-pysocks python3-requests python3-vobject python3-wtforms
cp -a /etesync-dav /usr/lib/etesync-dav
ln -s ../lib/etesync-dav/bin/etesync-dav /usr/bin/etesync-dav

## Another Python than the folder was made for, or a library that changed in Fedora,
## stops the build here.
install -d -m 0700 -o nobody /tmp/etesync-check
runuser -u nobody -- env HOME=/tmp/etesync-check /usr/lib/etesync-dav/bin/python3 -I \
    -c 'import etesync_dav.cli, etesync_dav.radicale.rights, etesync_dav.radicale.storage'


#############################################################################
## 4. The login screen
#############################################################################
##
## MGEM's own, which is mgem-greeter with greetd, and nobody is logged in without a
## password. "sudo mgem-greeter off" goes back to SDDM, which stays installed for that.
##
## SDDM draws on Wayland. Its greeter needs a compositor of its own; that is
## weston, which sddm-wayland-generic brings. SDDM still asks for Qt, a few KDE
## libraries (kf6-kimageformats) and xorg-x11-xinit, but no part of Plasma and no
## X server. sysfiles' /usr/lib/sddm/sddm.conf.d/10-uri.conf turns Wayland on and
## starts weston with the keyboard layout of the system.

pkg_install sddm sddm-wayland-generic
chmod 0755 /usr/libexec/uri-greeter-compositor
systemctl enable sddm.service
systemctl set-default graphical.target

## A package that adds another desktop to the list is noticed here.
test "$(ls /usr/share/wayland-sessions)" = mgem.desktop
test -z "$(ls -A /usr/share/xsessions 2>/dev/null)"

## After SDDM, which it notes as the one to go back to, and once there is a desktop
## to log in to. 80-uri.preset has the same choice for the first start of a machine.
mgem-greeter on


#############################################################################
## 7. Clean up
#############################################################################
##
## There is no "dnf clean all" here, and that is deliberate. The Containerfile
## mounts /var/cache and /var/log as build caches, so dnf's downloads and logs
## never become part of a layer at all - there is nothing there for a clean to
## shrink. What it would do is empty the cache those mounts exist to keep, so
## the next local build re-downloads every package and every repository index
## it had just fetched.
##
## Put it back if you drop the two --mount=type=cache lines from the
## Containerfile: without them /var/cache is ordinary image content, and a few
## hundred megabytes of it.
##
## The state dnf does leave outside those mounts - repo metadata under
## /var/lib/dnf, lock files under /run - is removed by pkg_cleanup, which runs
## as part of every install rather than once here. See section 3 for why: this
## spot is no longer after the last dnf invocation.


#############################################################################
## 8. Enable systemd units
#############################################################################
##
## The units have to exist in the image, so the packages carrying them are
## installed right here rather than left to rpm_packages. That list is one you
## are meant to rewrite, and a rewrite that drops one of these does not fail
## where you edited it - it fails here, with
##
##   Failed to enable unit: Unit tuned.service does not exist
##
## which points at systemd rather than at the line you deleted. Installing them
## beside the enable also means a feature you do not want is two adjacent lines
## to comment out, instead of an edit in two files that have to agree.
##
## podman.socket, fstrim.timer and the bootc timer further down need nothing
## added: every base the Containerfile offers already ships them.

pkg_install tuned firewalld crontabs cronie-anacron

systemctl enable podman.socket
systemctl enable fstrim.timer

## Fedora's presets already enable tuned and firewalld the moment they are
## installed - saying so here is explicit rather than depending on a preset
## that could change under you.

systemctl enable tuned.service
systemctl enable firewalld.service

## A working /etc/cron.daily. The chain is: crond runs /etc/cron.d/0hourly, which
## runs /etc/cron.hourly/0anacron, which runs anacron, which runs run-parts over
## /etc/cron.daily. Leave crond disabled and a script dropped in cron.daily
## simply never runs. Anacron rather than plain cron because a desktop is not on
## 24/7: a job whose window was missed runs at the next opportunity instead of
## being skipped for the day. /var/spool/anacron is recreated on every boot by
## the tmpfiles.d rule the cronie-anacron package ships, so it needs nothing
## from section 10.

systemctl enable crond.service

## Automatic updates. bootc ships this timer in the base image, disabled: it
## fires an hour after boot, then every 8 hours with up to 2 hours of jitter -
## roughly three checks a day, which costs nothing but a manifest fetch when
## nothing has changed.

systemctl enable bootc-fetch-apply-updates.timer

## The stock unit runs "bootc upgrade --apply", and --apply reboots the moment a
## new image has been staged: on a desktop that means losing whatever you were in
## the middle of, at a time you did not choose. The drop-in shipped at
## build_files/sysfiles/usr/lib/systemd/system/bootc-fetch-apply-updates.service.d/10-stage-only.conf
## replaces that command with a plain "bootc upgrade", so an update is fetched
## and staged quietly and goes live at your next reboot, via
## ostree-finalize-staged.service. Delete that file to get the stock
## reboot-as-soon-as-ready behaviour back.
##
## The empty ExecStart= in it is required: without it systemd appends a second
## command rather than replacing the first. Both the unit and the timer come from
## the bootc package itself, and the drop-in leaves the distro's own unit file
## untouched, so a bootc update replaces its unit and the override still applies
## on top.
##
## To check exactly once a day instead of three times, add
## build_files/sysfiles/usr/lib/systemd/system/bootc-fetch-apply-updates.timer.d/10-daily.conf
## containing:
##
##   [Timer]
##   OnBootSec=
##   OnCalendar=daily
##   RandomizedDelaySec=2h
##   Persistent=true
##
## The empty OnBootSec= is load-bearing there: assigning the empty string to any
## of the On*Sec/OnCalendar settings resets the entire trigger list, monotonic and
## calendar alike. Without it the stock 1h-after-boot and 8-hourly triggers keep
## firing alongside the daily one. Persistent=true catches up after the machine
## has been off over the scheduled time rather than skipping that day.

## Fingerprint login, following Framework's Fedora guide
## (framework.kustomer.help/fedora-fingerprint-troubleshooting-SyfIAyCM3).
## Harmless on a machine with no reader: pam_fprintd finds no device and PAM
## moves straight on to the password.
##
## fprintd ships as a static, D-Bus-activated unit with no [Install] section,
## which is why the guide has you add "WantedBy=multi-user.target" to
## /usr/lib/systemd/system/fprintd.service by hand. That file is read-only on an
## installed bootc system and is replaced by every fprintd update, so
## "systemctl add-wants" does the same thing from the outside: it writes the
## multi-user.target.wants symlink in /etc without touching the vendor unit.
##
## authselect then adds pam_fprintd to system-auth, which is what makes the
## login screen and sudo offer the reader. The check after it fails the build
## if the feature did not stick, rather than shipping an image that silently
## asks for a password only. Fingerprints themselves are per-machine data in
## /var/lib/fprint - recreated on boot by fprintd's own tmpfiles.d rule, so
## section 10 needs nothing - and are enrolled after installing, with
## fprintd-enroll.
##
## Measured on cosmic-atomic:44, which ships both packages already, and on
## fedora-bootc:44, which ships neither: both end with pam_fprintd.so in
## /etc/pam.d/system-auth. Not measured on the CentOS, AlmaLinux or
## Hummingbird bases - if one cannot provide fprintd, this pkg_install is
## where its build stops.

pkg_install fprintd fprintd-pam
systemctl add-wants multi-user.target fprintd.service
authselect enable-feature with-fingerprint
authselect apply-changes
authselect current | grep -qx -- '- with-fingerprint'

## One unit is masked rather than enabled. systemd-remount-fs.service reads
## /etc/fstab and remounts / with the options listed there - but on a bootc
## system / is composefs, an overlay mount, and the kernel refuses to remount
## an overlay. The unit therefore fails on every boot: a red entry in
## "systemctl --failed" and a FAILED line during boot, with no functional
## effect - root was already mounted correctly by the initramfs, and fstab
## options for / are moot on a by-design read-only root. Known upstream since
## the Fedora 42 composefs switch and unresolved (fedora-silverblue#605,
## ostree#3193 - closed as "a systemd problem" - and fedora-iot#81); it
## reproduces on stock Fedora Atomic images, nothing in this template causes
## it. On composefs the unit can never do anything useful, so masking trades
## a guaranteed failure for a clean skip. This is a workaround, not an
## upstream-blessed fix: remove it if the trackers above resolve, or if you
## ever build this image on a base that does not use composefs for /.
systemctl mask systemd-remount-fs.service

## The base lets others log in over SSH. A laptop is taken to other people's
## networks, so the server is installed and off.
systemctl disable sshd.service

## Finds other machines by their names on the local network, ending in .local.
rpm -q nss-mdns
authselect enable-feature with-mdns4
authselect current | grep -qx -- '- with-mdns4'

## An example. It needs no package: openssh-server is already installed in every
## base the Containerfile offers.

# --- SSH Server: uncomment every line down to the next ruler
# --------------------------------------------------------------------------
# systemctl enable sshd.service
# --------------------------------------------------------------------------

## SSH keys only, no root. With the server enabled above, this stops root from
## logging in over SSH at all and turns password and keyboard-interactive login
## off, so the only way in is a key listed in the account's
## ~/.ssh/authorized_keys. Put your public key there - ssh-copy-id from the
## machine you connect from does it - before you build with this on, or the
## machine cannot be reached over SSH. Logging in at the machine itself still
## takes your password.
##
## The settings go in a drop-in under /etc/ssh/sshd_config.d/ rather than an
## edit to sshd_config, so an openssh update never has to merge them. sshd uses
## the first value it reads for each setting and reads the drop-ins in name
## order, so the 10- prefix puts these ahead of the base's 50-redhat.conf. The
## last lines ask sshd for the settings it would actually run with, using a
## throwaway host key because the real ones are only made on first boot, and
## fail the build if any of the three did not take.

# --- SSH keys only, no root login: uncomment every line down to the next ruler
# --------------------------------------------------------------------------
# printf '%s\n' 'PermitRootLogin no' 'PasswordAuthentication no' 'KbdInteractiveAuthentication no' 'PubkeyAuthentication yes' > /etc/ssh/sshd_config.d/10-keys-only.conf
# chmod 0600 /etc/ssh/sshd_config.d/10-keys-only.conf
# SSH_TEST_KEY="$(mktemp -u)"
# ssh-keygen -q -t ed25519 -N '' -f "${SSH_TEST_KEY}"
# sshd -T -h "${SSH_TEST_KEY}" | grep -cxE 'permitrootlogin no|passwordauthentication no|kbdinteractiveauthentication no' | grep -qx 3
# rm -f "${SSH_TEST_KEY}" "${SSH_TEST_KEY}.pub"
# --------------------------------------------------------------------------

## Tailscale comes from Fedora, as what its applet in /rpms needs (section 3a).
## Its service runs from the start: until someone signs in it joins no tailnet,
## but it listens on UDP port 41641 and sends its logs to Tailscale. What it
## keeps is in /var/lib/tailscale, which sysfiles' tmpfiles.d rule makes. A
## drop-in there keeps its SSH server off; the grep notices when Tailscale no
## longer knows that switch.

rpm -q tailscale tailscale-applet
grep -aq TS_DISABLE_SSH_SERVER /usr/bin/tailscaled
test -f /usr/lib/systemd/system/tailscaled.service.d/10-no-ssh-server.conf
systemctl enable tailscaled.service

# ## Trayscale is the tray icon for the daemon above, and it is a GTK4
# ## application: on a base with no desktop it drags in GTK and Mesa for about
# ## 840 MB - measured on quay.io/fedora/fedora-bootc:44, where tailscale alone
# ## costs 49 MB - and then never runs, because a base with no session never
# ## reads /etc/xdg/autostart. That is why it is a block of its own rather than a
# ## line in the one above. Leave it commented on a server.

# --- Trayscale, the tray icon for it - desktop bases only
# --------------------------------------------------------------------------
# pkg_install trayscale
# ## Trayscale is a tray icon, so it belongs to a desktop session rather than to
# ## systemd - "systemctl enable" has nothing to enable. A session reads
# ## /etc/xdg/autostart, which is the system-wide half of ~/.config/autostart and
# ## the only half a build can write: /home is a symlink into /var and is empty
# ## here, so there is no user directory to put anything in yet.
# ##
# ## /etc/skel would be the other option and is not used, because it only seeds
# ## accounts created after the image is installed. On a machine that upgrades in
# ## place, the accounts that matter already exist and would never see it.
# ##
# ## To switch it off for one account rather than for the image, drop a file of
# ## the same name into ~/.config/autostart containing "Hidden=true" - a user
# ## entry shadows the system one.
# install -d -m 0755 /etc/xdg/autostart
# cat > /etc/xdg/autostart/trayscale.desktop <<'DESKTOP'
# [Desktop Entry]
# Type=Application
# Name=Trayscale
# Icon=dev.deedles.Trayscale
# Exec=sh -c "sleep 5; exec trayscale --hide-window 2>/dev/null"
# Terminal=false
# X-GNOME-Autostart-enabled=true
# DESKTOP
# chmod 0644 /etc/xdg/autostart/trayscale.desktop
# --------------------------------------------------------------------------

# systemctl --global enable some-user-unit.service   # for every user session


#############################################################################
## 9. Optional: tweak configuration
#############################################################################
##
## Edit config files with sed, and keep a .bak so the change is obvious:
##
## Example: make firewalld default to the "drop" zone.
##
## firewalld reads /etc/firewalld/firewalld.conf, but on Fedora that is a symlink
## to one of the shipped presets (firewalld-standard.conf). Editing a preset the
## symlink does not point at - firewalld-workstation.conf, say - changes a file
## nothing reads and the default zone silently stays "public". Editing through
## the symlink with "sed -i" is no good either: that replaces the symlink with a
## regular file. Resolve it first, then edit the real target, then check the
## result - for a firewall setting a silent no-op is the worst outcome.

# --- firewalld default zone: uncomment every line to the next ruler
# --------------------------------------------------------------------------
# FIREWALLD_CONF="$(readlink -f /etc/firewalld/firewalld.conf)"
# cp "${FIREWALLD_CONF}" "${FIREWALLD_CONF}.bak"
# if grep -q '^DefaultZone=' "${FIREWALLD_CONF}"; then
#     sed -i 's/^DefaultZone=.*/DefaultZone=drop/' "${FIREWALLD_CONF}"
# else
#     echo 'DefaultZone=drop' >> "${FIREWALLD_CONF}"
# fi
# firewall-offline-cmd --get-default-zone | grep -qx drop
# --------------------------------------------------------------------------

## Example: require a YubiKey for sudo (pam_yubico is in rpm_packages already).
##
## PAM treats a missing "required" module as an authentication failure, so if
## pam_yubico.so is not actually in the image this line makes sudo impossible for
## every user - and "bootc container lint" will not catch it. Check the module is
## there and fail the build rather than shipping a system nobody can administer.
##
## You must also enrol a key (ykpamcfg -2) before booting the image, or sudo will
## reject you; /etc/pam.d/sudo.bak is left behind for recovery.

# --- YubiKey for sudo: uncomment every line down to the next ruler
# --------------------------------------------------------------------------
# if ! find /usr/lib64/security /usr/lib/security -name pam_yubico.so -print -quit 2>/dev/null | grep -q .; then
#     echo "ERROR: pam_yubico.so not found - refusing to edit /etc/pam.d/sudo." >&2
#     exit 1
# fi
# cp /etc/pam.d/sudo /etc/pam.d/sudo.bak
# sed -i '/PAM-1.0/a\auth       required     pam_yubico.so mode=challenge-response' /etc/pam.d/sudo
# --------------------------------------------------------------------------

## Touchpad: tap-and-drag lock on for every account. With it, lifting the
## finger in the middle of a tap-and-drag does not drop what is being dragged -
## the drag carries on until the next tap - so a long drag can span several
## swipes across the pad.
##
## This is the image-wide form of
##
##   gsettings set org.gnome.desktop.peripherals.touchpad tap-and-drag-lock true
##
## which only writes to the dconf database in one user's home, where the build
## cannot reach. A gschema override changes the default instead: every account,
## new or existing, starts with it on, and anyone can still switch it off in
## their own session. The zz- prefix sorts it after the overrides the base
## ships, so it wins any disagreement. glib-compile-schemas is what makes GNOME
## see the file at all; it is run without --strict because the base's own
## schemas already raise deprecation warnings that would abort it.
##
## Only where the schema exists. It comes with gsettings-desktop-schemas, which
## the GNOME-based desktops ship and the server and minimal bases (fedora-bootc
## and the rest) do not - there the block is skipped and the build carries on,
## with nothing for a touchpad setting to apply to anyway.
##
## Where it does run, a misspelt key or one renamed in gsettings-desktop-schemas
## is only a warning to glib-compile-schemas, and the setting would silently
## stay off. The last line reads the default back through the in-memory backend
## - no D-Bus or dconf needed during the build - and fails the build if it is
## not "true".

if [ -f /usr/share/glib-2.0/schemas/org.gnome.desktop.peripherals.gschema.xml ]; then
    cat > /usr/share/glib-2.0/schemas/zz-touchpad.gschema.override <<'OVERRIDE'
[org.gnome.desktop.peripherals.touchpad]
tap-and-drag-lock=true
OVERRIDE
    chmod 0644 /usr/share/glib-2.0/schemas/zz-touchpad.gschema.override
    glib-compile-schemas /usr/share/glib-2.0/schemas
    GSETTINGS_BACKEND=memory gsettings get org.gnome.desktop.peripherals.touchpad tap-and-drag-lock | grep -qx true
else
    echo "touchpad: no GNOME peripherals schema in this base - skipping tap-and-drag-lock"
fi

## Power: no automatic suspend on mains power for every account. A docked
## laptop with the lid closed is idle as far as GNOME can tell whenever nobody
## touches the keyboard, and the stock default suspends it after 15 minutes on
## AC - the same interruption the logind lid setting in
## build_files/sysfiles/usr/lib/systemd/logind.conf.d/10-lid-docked.conf
## prevents. On battery GNOME still suspends when idle.
##
## This is the image-wide form of
##
##   gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-ac-type 'nothing'
##
## done the same way as the touchpad override above, and checked the same way.
## The schema comes with gnome-settings-daemon, so the server and minimal bases
## skip the block.

if [ -f /usr/share/glib-2.0/schemas/org.gnome.settings-daemon.plugins.power.gschema.xml ]; then
    cat > /usr/share/glib-2.0/schemas/zz-power.gschema.override <<'OVERRIDE'
[org.gnome.settings-daemon.plugins.power]
sleep-inactive-ac-type='nothing'
OVERRIDE
    chmod 0644 /usr/share/glib-2.0/schemas/zz-power.gschema.override
    glib-compile-schemas /usr/share/glib-2.0/schemas
    GSETTINGS_BACKEND=memory gsettings get org.gnome.settings-daemon.plugins.power sleep-inactive-ac-type | grep -qx "'nothing'"
else
    echo "power: no GNOME power schema in this base - skipping sleep-inactive-ac-type"
fi


#############################################################################
## 9a. Identify this image in /etc/os-release
#############################################################################
##
## os-release(5) is what hostnamectl, the desktop's About page, fastfetch, the
## bootloader entries and abrt read to decide what this machine is running.
## Untouched, it still says whatever the base says - "COSMIC Atomic", "CentOS
## Stream" - and points every support URL at that project, which is wrong twice
## over: this is not that image, and bug reports about it should not land in
## their tracker.
##
## Enabled by default - the values below are rewritten by set-image-name.sh,
## so after the rename in the Quick start they already point at your image
## and repository. Delete the section to keep the base's identity instead.
## Each field follows the convention it already uses:
##   VARIANT / VARIANT_ID   the edition on top of the distribution, so
##                          "COSMIC Atomic" / cosmic-atomic becomes
##                          "URI Atomic" / uri-atomic
##   VERSION / PRETTY_NAME  carry that same label while keeping the base's build
##                          number, so the version follows the base forward on
##                          its own rather than being hardcoded here
##   IMAGE_ID/IMAGE_VERSION os-release(5) reserves these for exactly this case, a
##                          system "prepared, built, shipped and updated as
##                          comprehensive, consistent OS images"
##   URLs, DEFAULT_HOSTNAME point at your repository instead of the base's
##
## Deliberately left alone: NAME, ID, VERSION_ID, CPE_NAME, LOGO, ANSI_COLOR.
## The distribution underneath really is Fedora (or CentOS) - every package comes
## from it, and vulnerability scanners match its advisories on CPE_NAME.
## Rewriting ID is what forces Universal Blue to patch grub2-switch-to-blscfg and
## /etc/system-release afterwards to undo the fallout; think twice before
## following them there.
##
## /etc/os-release is a symlink to ../usr/lib/os-release, and "sed -i" through a
## symlink replaces the symlink with a regular file, so resolve it first - the
## same trap as firewalld.conf above.

OS_RELEASE="$(readlink -f /etc/os-release)"
cp "${OS_RELEASE}" "${OS_RELEASE}.bak"

## Substitute a key if the base defines it, append it if not: VARIANT usually
## exists but IMAGE_ID does not, and a plain "sed -i" would silently do nothing
## for the second kind.

os_release_set() {
    if grep -q "^${1}=" "${OS_RELEASE}"; then
        sed -i "s|^${1}=.*|${1}=${2}|" "${OS_RELEASE}"
    else
        printf '%s=%s\n' "${1}" "${2}" >> "${OS_RELEASE}"
    fi
}

## A Fedora base's VERSION reads "44.20260819.0 (COSMIC Atomic)" or "45 (Forty
## Five)": keep the number, drop the label. Read the values through a subshell so the
## sourced variables do not leak into the rest of this script.
##
## Every value is defaulted before use. This script runs under "set -u", so a
## base that does not set one of these would otherwise abort here with
## "VERSION: unbound variable" - and the VERSION_ID fallback on the next line,
## which exists for exactly that base, would never be reached.

OS_NAME="$(. "${OS_RELEASE}"; printf '%s' "${NAME:-}")"
OS_BUILD="$(. "${OS_RELEASE}"; printf '%s' "${VERSION:-}")"
OS_BUILD="${OS_BUILD%% *}"
[ -n "${OS_BUILD}" ] || OS_BUILD="$(. "${OS_RELEASE}"; printf '%s' "${VERSION_ID:-}")"
## fedora-bootc says only the release, so the day of the build is added. The
## machine's About page and the name of the ISO then tell builds apart.
case "${OS_BUILD}" in *.*) ;; *) OS_BUILD="${OS_BUILD}.$(date -u +%Y%m%d).0" ;; esac

os_release_set VARIANT           "\"URI Atomic\""
os_release_set VARIANT_ID        "uri-atomic"
os_release_set VERSION           "\"${OS_BUILD} (URI Atomic)\""
os_release_set PRETTY_NAME       "\"${OS_NAME} ${OS_BUILD} (URI Atomic)\""
os_release_set DEFAULT_HOSTNAME  "\"uri\""
os_release_set HOME_URL          "\"https://github.com/yardquit/uri\""
os_release_set DOCUMENTATION_URL "\"https://github.com/yardquit/uri\""
os_release_set SUPPORT_URL       "\"https://github.com/yardquit/uri/issues\""
os_release_set BUG_REPORT_URL    "\"https://github.com/yardquit/uri/issues\""
os_release_set IMAGE_ID          "uri"
os_release_set IMAGE_VERSION     "\"${OS_BUILD}\""

## On a Fedora base, abrt uses these to file crashes against Fedora's Bugzilla.
## Nobody there can act on a crash in an image they did not build, so drop them.

sed -i '/^REDHAT_BUGZILLA_PRODUCT=/d
/^REDHAT_BUGZILLA_PRODUCT_VERSION=/d
/^REDHAT_SUPPORT_PRODUCT=/d
/^REDHAT_SUPPORT_PRODUCT_VERSION=/d' "${OS_RELEASE}"

## Prove the file still parses and that the edits landed. A malformed os-release
## breaks a great deal more than the About dialog, and an edit that quietly
## matched nothing is the failure mode this whole section is built to avoid.

( . "${OS_RELEASE}"
  [ "${VARIANT_ID:-}" = "uri-atomic" ] || { echo "os-release: VARIANT_ID not applied" >&2; exit 1; }
  [ "${IMAGE_ID:-}" = "uri" ]          || { echo "os-release: IMAGE_ID not applied" >&2; exit 1; }
  case "${PRETTY_NAME:-}" in
      *"URI Atomic"*) ;;
      *) echo "os-release: PRETTY_NAME not applied" >&2; exit 1 ;;
  esac )

## NAME and the leading field of VERSION are left untouched, so the ISO name the
## workflow derives from them is unaffected.


#############################################################################
## 9b. Graphical boot
#############################################################################
##
## A splash screen instead of a wall of kernel messages needs two things, and a
## plain bootc base has neither:
##
##   1. plymouth in the image *and* in the initramfs. Desktop bases such as the
##      fedora-ostree-desktops ones ship both already; fedora-bootc ships
##      neither, and installing the package is not enough on its own - the
##      initramfs is prebuilt in the base and a layered package does not change
##      it, so it has to be regenerated here. (plymouth and
##      plymouth-system-theme are installed just below, for the same reason
##      section 8 installs its own: a rewritten rpm_packages must not be able
##      to take the splash screen with it.)
##   2. the "rhgb" kernel argument, which is what tells plymouth to draw
##      anything. That is shipped as
##      build_files/sysfiles/usr/lib/bootc/kargs.d/00-graphical-boot.toml and
##      applied by bootc when the image is installed or switched to; "bootc
##      container lint" parses the file, so a mistake in it fails the build.

pkg_install plymouth plymouth-system-theme

## A bootc image carries exactly one kernel, so this glob resolves to one entry.
KVER="$(basename /usr/lib/modules/*)"
INITRAMFS="/usr/lib/modules/${KVER}/initramfs.img"

## Regenerating a ~250 MB initramfs costs a couple of minutes of build time, so
## only do it when the base has not already done it for us. A base whose
## initramfs lsinitrd cannot read (it complains about the compression on some)
## simply gets regenerated - the safe direction to be wrong in.

if ! lsinitrd -m "${INITRAMFS}" 2>/dev/null | tr ' ' '\n' | grep -qx plymouth; then
    # --no-hostonly:  the image has to boot on any machine, not just the builder.
    # --add ostree:   the ostree module must be present or the system will not
    #                 boot at all. The bootc bases put it in their own dracut
    #                 config already; say it out loud rather than depend on that.
    # --reproducible: same input, same initramfs, so rebuilds do not churn layers.
    #
    # dracut prints "dracut-install: ERROR: installing '/root'" while it runs.
    # That comes from the base's own dracut configuration - it happens with or
    # without plymouth - and dracut still exits 0 and writes a working
    # initramfs. Not something this build introduced.
    dracut --force --no-hostonly --reproducible --zstd --kver "${KVER}" \
           --add ostree "${INITRAMFS}"
fi

## An initramfs without plymouth boots to a text console and nothing warns you,
## so check rather than hope. This one has to be able to read the file: it is the
## one dracut just wrote.
##
## The list is captured before it is searched rather than piped straight into
## grep. "grep -qx" exits at its first match and closes the pipe; lsinitrd and
## tr then die of SIGPIPE, and under "set -o pipefail" that becomes the status
## of the whole pipeline - so a successful match reads as a failed one. The
## list is small enough today that it is written before grep ever exits, which
## makes this luck rather than a guarantee.
##
## And say what went wrong. As a bare assertion this failed the build with no
## output at all: the last thing in the log was dracut's, and nothing anywhere
## named plymouth.

INITRAMFS_MODULES="$(lsinitrd -m "${INITRAMFS}" | tr ' ' '\n')"
if ! grep -qx plymouth <<<"${INITRAMFS_MODULES}"; then
    echo "ERROR: the initramfs at ${INITRAMFS} carries no plymouth module," >&2
    echo "so this image would boot to a text console rather than a splash" >&2
    echo "screen. dracut ran but did not pick plymouth up: check that plymouth" >&2
    echo "and plymouth-system-theme are installed. Both are in rpm_packages," >&2
    echo "and section 3 records any name the base's repositories do not carry" >&2
    echo "in /usr/share/image-build/skipped-packages." >&2
    exit 1
fi


#############################################################################
## 9c. Verify our own updates
#############################################################################
##
## Signed updates are on by default, which makes a signing key a
## prerequisite rather than an extra: the build needs your public key at
## build_files/cosign.pub, and the workflow needs the matching private half
## as the SIGNING_SECRET secret. Without them the build fails - deliberately
## and early, rather than publishing an image no machine can update to. The
## README's Signing section shows how to create the pair.
##
## The key is yours alone, so the template ships without one: a repository
## created from it fails its first build until you add yours. That is the
## intended greeting, not a bug - the check below says so in as many words.
##
## Signing alone would change nothing on the machine: "bootc upgrade" pulls
## unsigned images happily unless the system is told to check. That takes
## three things - the public key in the image, a registries.d entry telling
## containers/image to look for a sigstore attachment (shipped in sysfiles,
## inert on its own), and the policy.json rule below that turns "look" into
## "require".
##
## What this commits you to:
##  * Verification is MANDATORY for this repository. If signing ever breaks,
##    "bootc upgrade" refuses to install rather than accept an unverified
##    image - which is the point, but a broken signing step then blocks
##    updates until it is fixed.
##  * The signature must stay in the format containers/image can read -
##    build.yml pins cosign to the 2.x series for exactly that reason.
##
## TO BUILD WITHOUT SIGNATURE VERIFICATION, comment out two things together -
## either one alone leaves the system in a worse state than both:
##   1. every command in this section (the key check, the key install, the
##      policy.json merge, and the check that follows them);
##   2. the three cosign steps in .github/workflows/build.yml.
## Comment out only (1) and the workflow still demands a key it no longer
## needs; comment out only (2) and every machine keeps demanding a signature
## nothing produces, which blocks updates completely.

if [ ! -f "${CTX}/cosign.pub" ]; then
    echo "ERROR: build_files/cosign.pub is missing." >&2
    echo >&2
    echo "This image verifies its own updates, so it needs YOUR signing key -" >&2
    echo "the template ships without one on purpose. To add yours:" >&2
    echo >&2
    echo "  cosign generate-key-pair" >&2
    echo "  mv cosign.pub build_files/cosign.pub    # commit this" >&2
    echo "                                          # never commit cosign.key" >&2
    echo >&2
    echo "Then add the contents of cosign.key as a repository secret named" >&2
    echo "SIGNING_SECRET (Settings -> Secrets and variables -> Actions), so" >&2
    echo "the workflow can sign what this key verifies." >&2
    echo >&2
    echo "To build without signature verification instead, see the comment" >&2
    echo "above this check - two blocks have to go, not one." >&2
    exit 1
fi

## The repository the policy rule guards.
##
## A rule only applies to the repository it names. An image published
## somewhere else matches no rule at all, falls back to the base default
## "insecureAcceptAnything", and is then accepted unverified - silently, with
## nothing anywhere reporting a problem. So the repository is not written
## down here a second time: the workflow already passes the one it really
## publishes to as IMAGE_REPO, and the rule is scoped to that. Two values
## that must agree can drift apart; one value cannot.
##
## The literal is the fallback for local builds, which pass no IMAGE_REPO
## because no registry is involved. scripts/set-image-name.sh keeps it
## current, and "set-image-name.sh --check" - run by build.yml before
## anything else - fails the build if it is ever left stale.

POLICY_SCOPE="${IMAGE_REPO:-ghcr.io/yardquit/uri}"

## The key filename deliberately carries no project name. Nothing outside
## this section reads the path, so naming it after the image would only add
## one more literal to keep in step with a rename, for no gain.

POLICY_KEY="/etc/pki/containers/signing-key.pub"

install -Dm0644 "${CTX}/cosign.pub" "${POLICY_KEY}"

## The policy rule is only half the chain. containers/image does not look for
## a signature at all unless the repository is listed in
## /etc/containers/registries.d, and a listing that does not cover this image
## means the signature is never fetched - so the sigstoreSigned rule above
## fails every upgrade with "A signature was required, but no signature
## exists", on an image that was signed perfectly well.
##
## That listing ships as a plain file through sysfiles, so unlike the scope
## above it cannot follow IMAGE_REPO by itself. Check the two agree here,
## rather than let the machines find out. This is what catches a
## sigstore-attachments.yaml copied down from the template into a repository
## that was renamed long ago.
##
## containers/image matches these entries by namespace prefix, so a broader
## scope ("ghcr.io", or "ghcr.io/<owner>") is a legitimate choice and is
## accepted too.

ATTACH_FILE="/etc/containers/registries.d/sigstore-attachments.yaml"
ATTACH_SCOPE=""

if [ -f "${ATTACH_FILE}" ]; then
    ## The key is everything before the final colon on the line, not before
    ## the first: a registry may carry a port, and "registry.example.com:5000"
    ## is a perfectly ordinary scope. Stopping at the first colon found no key
    ## at all there, and the build then failed claiming nothing covered the
    ## repository while the entry sat in the file.
    for scope in $(sed -n 's/^[[:space:]]\{1,\}\([^[:space:]#].*\):[[:space:]]*$/\1/p' "${ATTACH_FILE}"); do
        case "${POLICY_SCOPE}" in
            "${scope}"|"${scope}"/*) ATTACH_SCOPE="${scope}"; break ;;
        esac
    done
fi

if [ -z "${ATTACH_SCOPE}" ]; then
    echo "ERROR: nothing in ${ATTACH_FILE}" >&2
    echo "covers the repository this image verifies:" >&2
    echo >&2
    echo "  policy scope : ${POLICY_SCOPE}" >&2
    echo >&2
    echo "Without a matching entry containers/image never fetches the" >&2
    echo "signature, and every 'bootc upgrade' fails with \"A signature was" >&2
    echo "required, but no signature exists\" - on a correctly signed image." >&2
    echo >&2
    echo "Line the two up with:" >&2
    echo >&2
    echo "  ./scripts/set-image-name.sh <image-name> <github-owner>" >&2
    echo >&2
    echo "which rewrites both, or edit the scope in" >&2
    echo "build_files/sysfiles/etc/containers/registries.d/sigstore-attachments.yaml" >&2
    echo "by hand." >&2
    echo >&2
    echo "Pass the owner as well: without it a rename changes the image half" >&2
    echo "and leaves the owner as it was, which lands you exactly here." >&2
    exit 1
fi

## policy.json already exists in the base image, so merge into it rather
## than ship a replacement through sysfiles - overwriting it wholesale would
## drop the defaults that let every other image still be pulled.
##
## Where it lives depends on the base. containers-common used to install it at
## /etc/containers/policy.json and now installs it at
## /usr/share/containers/policy.json instead - the move landed in 0.69. The
## reasoning is sound for an image-based system: /etc is machine-local state,
## merged with the machine's own edits on every update, and a default that
## belongs to the image has no business living there.
##
## Both layouts are in the field: a base carrying an older containers-common
## has the old path, a newer one the new path, and this template's Fedora and
## CentOS options between them cover both. So follow whichever the base
## actually ships rather than pick one - and note that /etc wins when a base
## somehow has both, which is the order containers/image itself looks in.
##
## Guessing wrong is not a loud failure: the merge would land in a file the
## running system never reads, every image would match no rule, and
## verification would be off with nothing anywhere saying so.
##
## python3 comes with every base this template lists; a base without it
## needs this merge rewritten (jq, or a shell-side edit).

POLICY_FILE=""

for candidate in /etc/containers/policy.json /usr/share/containers/policy.json; do
    if [ -f "${candidate}" ]; then
        POLICY_FILE="${candidate}"
        break
    fi
done

if [ -z "${POLICY_FILE}" ]; then
    echo "ERROR: this base image ships no policy.json." >&2
    echo >&2
    echo "Looked in:" >&2
    echo "  /etc/containers/policy.json" >&2
    echo "  /usr/share/containers/policy.json" >&2
    echo >&2
    echo "Signature verification is merged into the file the base provides, so" >&2
    echo "that the defaults letting every other image be pulled survive. With" >&2
    echo "no such file there is nothing to merge into - either the base does" >&2
    echo "not carry containers-common, or it has moved the file again. Add the" >&2
    echo "new location to the loop above." >&2
    exit 1
fi

POLICY_SCOPE="${POLICY_SCOPE}" POLICY_KEY="${POLICY_KEY}" POLICY_FILE="${POLICY_FILE}" python3 - <<'POLICY'
import json, os, pathlib
path = pathlib.Path(os.environ["POLICY_FILE"])
policy = json.loads(path.read_text())
policy.setdefault("transports", {}).setdefault("docker", {})[
    os.environ["POLICY_SCOPE"]
] = [
    {
        "type": "sigstoreSigned",
        "keyPath": os.environ["POLICY_KEY"],
        # A cosign signature carries only a repository, never a tag, so
        # matchRepository is the only identity check that can succeed.
        # The default (matchRepoDigestOrExact) rejects every signature.
        "signedIdentity": {"type": "matchRepository"},
    }
]
path.write_text(json.dumps(policy, indent=4) + "\n")
POLICY

## Prove the rule really landed, and that it points at a key that exists -
## a policy naming a keyPath the image does not carry fails at upgrade time
## on the machine, which is far too late to hear about it.

POLICY_SCOPE="${POLICY_SCOPE}" POLICY_KEY="${POLICY_KEY}" POLICY_FILE="${POLICY_FILE}" python3 -c '
import json, os, sys
policy = json.load(open(os.environ["POLICY_FILE"]))
scope, key = os.environ["POLICY_SCOPE"], os.environ["POLICY_KEY"]
rules = policy.get("transports", {}).get("docker", {}).get(scope)
if not rules:
    sys.exit("policy rule missing for %s" % scope)
if rules[0].get("keyPath") != key or not os.path.exists(key):
    sys.exit("policy key %s missing or not installed" % key)
'


#############################################################################
## 10. Directories that must exist at boot
#############################################################################
##
## /var is reset on every deployment, so a directory created during the build
## does not reach a freshly installed system - and "bootc container lint" warns
## about content in /var with no matching tmpfiles.d entry. Ship a rule that
## systemd-tmpfiles applies on every boot instead. This image already does, at
## build_files/sysfiles/usr/lib/tmpfiles.d/10-image-var-dirs.conf:
##
##   d /var/lib/plymouth 0755 root root -
##
## Add your own directories to that file rather than creating them here.
##
## Check before you write a rule, though: a well-packaged RPM brings its own.
## anacron's /var/spool/anacron, for instance, is already covered by
## /usr/lib/tmpfiles.d/cronie-anacron.conf from the cronie-anacron package.

## geoclue and openvpn cannot be in that file: their rules name their own users,
## and a tmpfiles rule naming a user that does not exist is not merely ignored.
## systemd-tmpfiles reports "Failed to resolve user" and exits non-zero, so the
## boot-time systemd-tmpfiles-setup unit ends up FAILED. A rewritten package list
## can leave either out, so their rules are written here, where the build can see
## whether the user is there.

## openvpn's folder is its user's too.
for owned in geoclue:0755 openvpn:0770; do
    name="${owned%:*}"
    if getent passwd "${name}" >/dev/null; then
        printf 'd /var/lib/%s %s %s %s - -\n' "${name}" "${owned#*:}" "${name}" "${name}" \
            > "/usr/lib/tmpfiles.d/20-${name}-var-dir.conf"
    fi
done


#############################################################################
## 11. Build residue
#############################################################################
##
## /run is a tmpfs on a running system, so anything an RPM scriptlet left there
## during the build is dead weight in the image - and "bootc container lint"
## flags it. tuned's scriptlet creates /run/tuned; systemd-tmpfiles recreates it
## on every boot from the rule tuned itself ships, so dropping it here costs
## nothing. The same goes for what the printing, network and login screen
## packages leave there.

rm -rf /run/tuned /run/cups /run/hplip /run/lock /run/openvpn-client /run/openvpn-server /run/pppd \
    /run/sddm /run/selinux-policy

## greetd puts settings in the home of its account. mgem-greeter.service makes that
## home anew at each start.
rm -rf /var/lib/greetd/.config


#############################################################################
## 12. Repositories where the ISO builder looks for them
#############################################################################
##
## From Fedora 45 the fedora-repos package ships its .repo files in
## /usr/share/dnf5/repos.d and leaves /etc/yum.repos.d empty. dnf reads both
## directories, so nothing on the running system notices. bootc-image-builder
## does: to work out the installer's packages for the ISO it reads the image's
## /etc/yum.repos.d and nothing else, finds no repository there, and stops with
##
##   cannot depsolve: DNF error occurred: NoReposError: There was a problem
##   finding repositories: There are no enabled repositories
##
## A link in /etc/yum.repos.d for each of those files puts them where the
## builder looks. The links are relative so they resolve inside the image when
## the builder reads it from outside, and each follows its file, so an update of
## fedora-repos needs nothing from here. dnf takes a file name only once across
## its directories, so it does not see any repository twice. A file already
## present in /etc/yum.repos.d is left alone.
##
## On a Fedora 44 base the files are still in /etc/yum.repos.d, so this changes
## nothing there.

for repo in /usr/share/dnf5/repos.d/*.repo; do
    [ -e "${repo}" ] || continue
    [ -e "/etc/yum.repos.d/${repo##*/}" ] && continue
    ln -s "../../usr/share/dnf5/repos.d/${repo##*/}" /etc/yum.repos.d/
done

#############################################################################
## 13. Units as the presets have them
#############################################################################
##
## A start that systemd counts as the first applies the presets. Where one says
## otherwise than this file, the machine differs from the image, so they are
## applied here and the build stops if they undo anything. What uri wants
## otherwise than Fedora is in the two files called 80-uri.preset.

unit_links() {
    find /etc/systemd -type l -printf '%p %l\n' | sort
}

for scope in --system --global; do
    before="$(unit_links)"
    systemctl "${scope}" preset-all
    undone="$(comm -23 <(printf '%s\n' "${before}") <(unit_links))"
    if [ -n "${undone}" ]; then
        echo "error: the presets undo what the build set:" >&2
        echo "${undone}" >&2
        exit 1
    fi
    echo "### Turned on by the presets (${scope}):"
    comm -13 <(printf '%s\n' "${before}") <(unit_links)
done

for unit in sshd.service sshd.socket; do
    if [ "$(systemctl is-enabled "${unit}")" != disabled ]; then
        echo "error: ${unit} is not off" >&2
        exit 1
    fi
done
