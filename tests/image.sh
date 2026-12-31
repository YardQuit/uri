#!/usr/bin/bash
#
# Checks the login screen in an image that is built. The workflow runs it before
# the image is published. It needs podman and no root.
#
# Usage:
#   ./tests/image.sh localhost/uri:latest
#
# It is not a *.test.sh: those run without an image.
set -euo pipefail

IMAGE="${1:?usage: tests/image.sh IMAGE}"
FAILED=0

# Compares what a command prints in the image with what it should.
check() {
    local what="$1" wanted="$2" got
    shift 2
    got="$(podman run --rm --network=none "${IMAGE}" "$@" 2>&1)" || got="${got} (status $?)"
    if [ "${got}" = "${wanted}" ]; then
        echo "ok    ${what}"
    else
        echo "FAIL  ${what}: '${got}', not '${wanted}'"
        FAILED=1
    fi
}

check "display-manager.service leads to MGEM's login screen" \
    /usr/lib/systemd/system/mgem-greeter.service \
    readlink /etc/systemd/system/display-manager.service
check "the unit is there" "" test -f /usr/lib/systemd/system/mgem-greeter.service
check "SDDM is the one to go back to" sddm.service cat /etc/mgem/login-screen-before
check "and is installed" "" rpm --quiet -q sddm
check "SELinux has a policy for greetd" "" rpm --quiet -q greetd-selinux
check "the image starts with a login screen" graphical.target systemctl get-default

exit "${FAILED}"
