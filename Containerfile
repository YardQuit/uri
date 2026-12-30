## Containerfile - the recipe for uri: Fedora Kinoite with MGEM installed.
##
##   1. "ctx" holds the build scripts and package lists, available during the
##      build and never part of the image.
##   2. "frame" builds mgem-frame, MGEM's plugin for Hyprland, and "terminal"
##      mgem-terminal. "mgem" builds MGEM's RPM and gathers it with both, Hyprland,
##      Quickshell and Gliff.
##   3. The image: the base and whatever build.sh does to it.

## The commit of MGEM to install. A newer one is taken by changing this line.
ARG MGEM_REF=3547122c313d5ffcd964a7c1557320c5defab971

## Hyprland, Quickshell and Gliff, from YardQuit/mgem-packages. Quickshell works only
## with the Qt it was built for, so when Fedora updates Qt the build stops until
## the new tag is set here. Its scripts/packages-key.sh prints it.
ARG PACKAGES_IMAGE=ghcr.io/yardquit/mgem-packages:5c019bacbbd6f462@sha256:a0e98447ccfe0389fc07ee71e33b95a980e0e612bfa5fdff7e90e90f0175d332

## The Tailscale applet for MGEM's menu bar, a release and the checksum of its RPM.
ARG TAILSCALE_APPLET=0.1.1
ARG TAILSCALE_APPLET_SHA256=54c812d23fea6a5b51d1c2a73c872f0b2e1a26165345b88c658e93c2f859f148

## VSCodium, to test MGEM with a program built on Electron: a release and the
## checksum of its RPM.
ARG VSCODIUM=1.143.17232
ARG VSCODIUM_SHA256=2e7a6ca072782a22f19deae29d9c6ded3b63c723565264c7d2ea38c295d14323

## The themes of Tuatara, the text editor: a commit of Tuatara-Editor/tuatara-themes.
ARG TUATARA_THEMES=99ab62fcb5012a678c31eebbe42447ec4d70fda8

## Stage 1: build context.
FROM scratch AS ctx
COPY build_files /

## Stage 2: the RPMs.
FROM ${PACKAGES_IMAGE} AS packages

## The plugin works only with the very Hyprland whose headers it is built with, so
## both come from the same image. The headers of cpptrace and hyprtoolkit are not
## needed.
FROM registry.fedoraproject.org/fedora:45 AS frame
ARG MGEM_REF
COPY --from=packages /rpms /packages
COPY --from=packages /devel /devel
RUN rm /devel/{cpptrace,hyprtoolkit}-* \
    && dnf -y install --setopt=install_weak_deps=False cmake gcc-c++ git-core glslang-devel \
        libeis-devel lua-devel ninja-build pango-devel rpm-build /devel/*.rpm \
        /packages/{aquamarine,hyprcursor,hyprgraphics,hyprland-[0-9],hyprlang,hyprutils,hyprwire}*.rpm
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

FROM registry.fedoraproject.org/fedora:45 AS mgem
ARG MGEM_REF
ARG TAILSCALE_APPLET
ARG TAILSCALE_APPLET_SHA256
ARG VSCODIUM
ARG VSCODIUM_SHA256
RUN dnf -y install --setopt=install_weak_deps=False git-core rpm-build
RUN git clone --quiet https://github.com/YardQuit/mgem /mgem \
    && git -C /mgem checkout --quiet --detach "${MGEM_REF}" \
    && /mgem/packaging/build-rpm.sh /rpms
COPY --from=packages /rpms /packages
RUN cd /packages && cp aquamarine-* cpptrace-* gliff-* hyprcursor-* hyprgraphics-* hyprland-* \
        hyprlang-* hyprtoolkit-* hyprutils-* hyprwire-* quickshell-* xdg-desktop-portal-hyprland-* /rpms/
COPY --from=frame /rpms /rpms
COPY --from=terminal /rpms /rpms

RUN rpm="tailscale-applet-${TAILSCALE_APPLET}-1.fc45.noarch.rpm" \
    && curl --fail --silent --show-error --location --retry 3 --output "/rpms/${rpm}" \
        "https://github.com/YardQuit/tailscale-applet/releases/download/v${TAILSCALE_APPLET}/${rpm}" \
    && echo "${TAILSCALE_APPLET_SHA256}  /rpms/${rpm}" | sha256sum --check
RUN rpm="codium-${VSCODIUM}-el8.x86_64.rpm" \
    && curl --fail --silent --show-error --location --retry 3 --output "/rpms/${rpm}" \
        "https://github.com/VSCodium/vscodium/releases/download/${VSCODIUM}/${rpm}" \
    && echo "${VSCODIUM_SHA256}  /rpms/${rpm}" | sha256sum --check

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
    --mount=type=cache,dst=/var/cache \
    --mount=type=cache,dst=/var/log \
    --mount=type=tmpfs,dst=/tmp \
    /ctx/build.sh

## Fails the build if the image is not a valid bootable container. Its warnings
## do not fail it; the workflow puts them on the run summary.
RUN bootc container lint
