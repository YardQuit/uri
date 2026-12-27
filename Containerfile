## Containerfile - the recipe for uri: Fedora Kinoite with MGEM installed.
##
##   1. "ctx" holds the build scripts and package lists, available during the
##      build and never part of the image.
##   2. "mgem" builds MGEM's RPM from its repository, and "rpms" gathers it with
##      Hyprland and Quickshell.
##   3. The image: the base and whatever build.sh does to it.

## The commit of MGEM to install. A newer one is taken by changing this line.
ARG MGEM_REF=e3b7ba41b3d2ccf57f7d739e1e0dd7b5d2cae11b

## Hyprland and Quickshell, built and published by Niwaniwa. Quickshell works only
## with the Qt it was built for, so when Fedora updates Qt the build stops until
## the new tag is set here. Niwaniwa's scripts/packages-key.sh prints it.
ARG PACKAGES_IMAGE=ghcr.io/yardquit/niwaniwa-packages:12864846217149ca

## Stage 1: build context.
FROM scratch AS ctx
COPY build_files /

## Stage 2: the RPMs.
FROM ${PACKAGES_IMAGE} AS packages

FROM registry.fedoraproject.org/fedora:45 AS mgem
ARG MGEM_REF
RUN dnf -y install --setopt=install_weak_deps=False git-core rpm-build
RUN git clone --quiet https://github.com/YardQuit/mgem /mgem \
    && git -C /mgem checkout --quiet --detach "${MGEM_REF}" \
    && /mgem/packaging/build-rpm.sh /rpms
COPY --from=packages /rpms /packages
RUN cd /packages && cp aquamarine-* cpptrace-* hyprcursor-* hyprgraphics-* hyprland-* \
        hyprlang-* hyprtoolkit-* hyprutils-* hyprwire-* quickshell-* xdg-desktop-portal-hyprland-* /rpms/

## Stage 3: the image. Kinoite brings KDE Plasma and its login screen, so there is
## a desktop to fall back on, and MGEM is tested beside another one built on Qt.
FROM quay.io/fedora-ostree-desktops/kinoite:45

## The repository this image gets published to, passed in by the workflow.
## build.sh section 9c checks the scope of the signature policy it writes
## against this. Empty for local builds, which skip that check.
ARG IMAGE_REPO=""

RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=bind,from=mgem,source=/rpms,target=/rpms \
    --mount=type=cache,dst=/var/cache \
    --mount=type=cache,dst=/var/log \
    --mount=type=tmpfs,dst=/tmp \
    /ctx/build.sh

## Fails the build if the image is not a valid bootable container. Its warnings
## do not fail it; the workflow puts them on the run summary.
RUN bootc container lint
