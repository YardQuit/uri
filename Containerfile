## Containerfile - the recipe for uri: Fedora Kinoite with MGEM installed.
##
##   1. "ctx" holds the build scripts and package lists, available during the
##      build and never part of the image.
##   2. "frame" builds mgem-frame, MGEM's plugin for Hyprland, "terminal"
##      mgem-terminal, and "helpers" mgem-helpers, its programs in Go. "mgem"
##      builds MGEM's RPM and gathers it with these, Hyprland, Quickshell and Gliff.
##   3. The image: the base and whatever build.sh does to it.

## The commit of MGEM to install. A newer one is taken by changing this line.
ARG MGEM_REF=0f051de34bd5ebb18377ee5f234b5450ebad5614

## Hyprland, Quickshell and Gliff, from YardQuit/mgem-packages. Quickshell works only
## with the Qt it was built for, so when Fedora updates Qt the build stops until
## the new tag is set here. Its scripts/packages-key.sh prints it.
ARG PACKAGES_IMAGE=ghcr.io/yardquit/mgem-packages:71d1f634e383124b@sha256:efc48bc5cd7a88b9df72861d36480c8012208e297644b34742c7a1b9bb2095c6

## The Tailscale applet for MGEM's menu bar, a release and the checksum of its RPM.
ARG TAILSCALE_APPLET=0.1.1
ARG TAILSCALE_APPLET_SHA256=54c812d23fea6a5b51d1c2a73c872f0b2e1a26165345b88c658e93c2f859f148

## The MEGA applet for the menu bar, a release and the checksums of its two RPMs.
## MEGAcmd, which it shows, comes from MEGA's own repository in build.sh.
ARG MEGACMD_APPLET=0.6.1
ARG MEGACMD_APPLET_SHA256=13df08712737fe4506f3a92272bc54bc6e52d2a220821f27ec720c93635f5140
ARG MEGACMD_APPLET_BAR_SHA256=d490638eb52a43128a5194883917fa79ce960d6075b09a4006a7f585fd3a722f

## The themes of Tuatara, the text editor: a commit of Tuatara-Editor/tuatara-themes.
ARG TUATARA_THEMES=663f344ee5890ffea0c9a6c1ef273880e71717f9

## Stage 1: build context.
FROM scratch AS ctx
COPY build_files /

## Stage 2: the RPMs.
FROM ${PACKAGES_IMAGE} AS packages

## The plugin works only with the very Hyprland whose headers it is built with, so
## both come from the same image.
FROM registry.fedoraproject.org/fedora:45 AS frame
ARG MGEM_REF
COPY --from=packages /rpms /packages
COPY --from=packages /devel /devel
RUN dnf -y install --setopt=install_weak_deps=False cmake gcc-c++ git-core glslang-devel \
        libeis-devel lua-devel ninja-build pango-devel rpm-build \
        /devel/mgem-hyprland-devel-*.rpm /packages/mgem-hyprland-*.rpm
RUN git clone --quiet https://github.com/YardQuit/mgem /mgem \
    && git -C /mgem checkout --quiet --detach "${MGEM_REF}" \
    && /mgem/packaging/build-frame-rpm.sh /rpms

## It fetches libghostty-vt and the Zig that compiles it, and checks them against the
## sums in MGEM's terminal/library/pin.
FROM registry.fedoraproject.org/fedora:45 AS terminal
ARG MGEM_REF
RUN dnf -y install --setopt=install_weak_deps=False cmake gcc-c++ git-core libxkbcommon-devel \
        ninja-build qt6-qtbase-devel qt6-qtdeclarative-devel qt6-qtshadertools rpm-build wayland-devel
RUN git clone --quiet https://github.com/YardQuit/mgem /mgem \
    && git -C /mgem checkout --quiet --detach "${MGEM_REF}" \
    && /mgem/packaging/build-terminal-rpm.sh /rpms

## MGEM's programs in Go. They use Go's own library alone, so nothing is fetched for them.
FROM registry.fedoraproject.org/fedora:45 AS helpers
ARG MGEM_REF
RUN dnf -y install --setopt=install_weak_deps=False dbus-daemon git-core golang rpm-build
RUN git clone --quiet https://github.com/YardQuit/mgem /mgem \
    && git -C /mgem checkout --quiet --detach "${MGEM_REF}" \
    && /mgem/packaging/build-helpers-rpm.sh /rpms

## etesync-dav, which Fedora lacks: what it needs beside Fedora's packages, each file
## checked against the sums in build_files/etesync-pins.txt. etebase is built from its
## source, with the crates its Cargo.lock names and with Fedora's OpenSSL.
FROM registry.fedoraproject.org/fedora:45 AS etesync
RUN dnf -y install --setopt=install_weak_deps=False cargo gcc maturin openssl-devel \
        perl-interpreter pkgconf python3-pip python3-setuptools
COPY --from=ctx /etesync-pins.txt /
## With SOURCE_DATE_EPOCH set, Python's compiled files do not depend on dates, which
## an installed computer has otherwise than the image.
RUN export SOURCE_DATE_EPOCH=1577836800 OPENSSL_NO_VENDOR=1 MATURIN_PEP517_ARGS=--locked \
    && python3 -m venv --system-site-packages --without-pip /usr/lib/etesync-dav \
    && python3 -I -m pip --python /usr/lib/etesync-dav install --no-cache-dir --no-deps --no-build-isolation \
        --require-hashes --only-binary :all: --no-binary etebase,etesync --requirement /etesync-pins.txt \
    && sed -i '1s/$/ -I/' /usr/lib/etesync-dav/bin/etesync-dav

FROM registry.fedoraproject.org/fedora:45 AS mgem
ARG MGEM_REF
ARG TAILSCALE_APPLET
ARG TAILSCALE_APPLET_SHA256
ARG MEGACMD_APPLET
ARG MEGACMD_APPLET_SHA256
ARG MEGACMD_APPLET_BAR_SHA256
RUN dnf -y install --setopt=install_weak_deps=False git-core rpm-build
RUN git clone --quiet https://github.com/YardQuit/mgem /mgem \
    && git -C /mgem checkout --quiet --detach "${MGEM_REF}" \
    && /mgem/packaging/build-rpm.sh /rpms
COPY --from=packages /rpms /packages
RUN cd /packages && cp cpptrace-* gliff-* mgem-hyprland-* quickshell-* /rpms/
COPY --from=frame /rpms /rpms
COPY --from=terminal /rpms /rpms
COPY --from=helpers /rpms /rpms
## MGEM's login screen is not in this image: Plasma's is used here.
RUN rm /rpms/mgem-greeter-*.rpm

RUN rpm="tailscale-applet-${TAILSCALE_APPLET}-1.fc45.noarch.rpm" \
    && curl --fail --silent --show-error --location --retry 3 --output "/rpms/${rpm}" \
        "https://github.com/YardQuit/tailscale-applet/releases/download/v${TAILSCALE_APPLET}/${rpm}" \
    && echo "${TAILSCALE_APPLET_SHA256}  /rpms/${rpm}" | sha256sum --check
RUN cd /rpms && release="https://github.com/YardQuit/megacmd-applet/releases/download/v${MEGACMD_APPLET}" \
    && core="megacmd-applet-${MEGACMD_APPLET}-1.fc45.x86_64.rpm" \
    && bar="megacmd-applet-quickshell-${MEGACMD_APPLET}-1.fc45.noarch.rpm" \
    && curl --fail --silent --show-error --location --retry 3 --remote-name-all "${release}/${core}" "${release}/${bar}" \
    && printf '%s  %s\n' "${MEGACMD_APPLET_SHA256}" "${core}" "${MEGACMD_APPLET_BAR_SHA256}" "${bar}" | sha256sum --check

## Stage 3: the image. Kinoite brings KDE Plasma and its login screen, so there is
## a desktop to fall back on, and MGEM is tested beside another one built on Qt.
FROM quay.io/fedora-ostree-desktops/kinoite:45

## The repository this image gets published to, passed in by the workflow.
## build.sh section 9c checks the scope of the signature policy it writes
## against this. Empty for local builds, which skip that check.
ARG IMAGE_REPO=""
ARG TUATARA_THEMES

RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=bind,from=mgem,source=/rpms,target=/rpms \
    --mount=type=bind,from=etesync,source=/usr/lib/etesync-dav,target=/etesync-dav \
    --mount=type=cache,dst=/var/cache \
    --mount=type=cache,dst=/var/log \
    --mount=type=tmpfs,dst=/tmp \
    /ctx/build.sh

## Fails the build if the image is not a valid bootable container. Its warnings
## do not fail it; the workflow puts them on the run summary.
RUN bootc container lint
