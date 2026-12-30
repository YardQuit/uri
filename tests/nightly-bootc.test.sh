#!/usr/bin/bash
#
# Checks the workflow that starts the nightly build of the branch fedora-bootc.
#
# Usage:
#   ./tests/nightly-bootc.test.sh
#
# The step's script is run as the workflow has it, with stand-ins for git and
# gh. No network, podman or root.
#
# set -e is deliberately absent: this reports every failure.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1

PASSED=0
FAILED=0
ok()  { printf '  ok    %s\n' "$1"; PASSED=$((PASSED + 1)); }
bad() { printf '  FAIL  %s\n' "$1"; FAILED=$((FAILED + 1)); }

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
trap 'exit 130' HUP INT TERM

python3 - > "${WORK}/step.sh" <<'PY' || exit 1
import yaml
print(yaml.safe_load(open(".github/workflows/nightly-bootc.yml"))["jobs"]["start"]["steps"][0]["run"])
PY

# REMOTE is the status git ends with: 0 the branch is there, 2 it is not.
printf '#!/usr/bin/bash\nexit "${REMOTE}"\n' > "${WORK}/git"
printf '#!/usr/bin/bash\necho "$*" >> "%s/asked"\n' "${WORK}" > "${WORK}/gh"
chmod +x "${WORK}/git" "${WORK}/gh"

# check NAME REMOTE STATUS ASKED
check() {
    : > "${WORK}/asked"
    REMOTE="$2" PATH="${WORK}:${PATH}" GITHUB_SERVER_URL=https://github.com GITHUB_REPOSITORY=Some/uri \
        bash -e "${WORK}/step.sh" > /dev/null 2>&1
    local status=$?
    if [ "${status}" -eq "$3" ] && [ "$(cat "${WORK}/asked")" = "$4" ]; then
        ok "$1"
    else
        bad "$1: status ${status}, asked '$(cat "${WORK}/asked")'"
    fi
}

check "the build of the branch is started" 0 0 "workflow run build.yml --ref fedora-bootc --repo Some/uri"
check "without the branch nothing happens" 2 0 ""
check "a failed lookup fails the run" 128 128 ""

echo
printf '%s passed, %s failed\n' "${PASSED}" "${FAILED}"
[ "${FAILED}" -eq 0 ]
