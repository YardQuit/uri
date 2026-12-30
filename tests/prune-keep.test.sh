#!/usr/bin/bash
#
# Checks the step of build.yml that names the versions of the tag bootc, which
# the job deleting old versions must leave alone.
#
# Usage:
#   ./tests/prune-keep.test.sh
#
# The step's script is run as the workflow has it, with a stand-in for skopeo.
# No network, podman or root.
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
steps = yaml.safe_load(open(".github/workflows/build.yml"))["jobs"]["prune"]["steps"]
print(next(step["run"] for step in steps if step.get("id") == "keep"))
PY

# DOWN names what cannot be read: list, image or signature. TAGS is the list.
cat > "${WORK}/skopeo" <<'SH'
#!/usr/bin/bash
case "$1" in
    login) cat > /dev/null ;;
    list-tags)
        [ "${DOWN}" != list ] || exit 1
        printf '{"Tags": [%s]}\n' "${TAGS}" ;;
    inspect)
        ref="${!#}"
        case "${ref}" in
            *.sig) what=signature ;;
            *) what=image ;;
        esac
        [ "${DOWN}" != "${what}" ] || exit 1
        printf '%s manifest' "${what}" ;;
esac
SH
chmod +x "${WORK}/skopeo"

digest_of() { printf 'sha256:%s' "$(printf '%s manifest' "$1" | sha256sum | cut -d' ' -f1)"; }

# run DOWN TAGS: the step as GitHub runs it. Leaves its status in STATUS and
# what it told the next step in OUTPUT.
run() {
    : > "${WORK}/output"
    DOWN="$1" TAGS="$2" PATH="${WORK}:${PATH}" RUNNER_TEMP="${WORK}" GITHUB_OUTPUT="${WORK}/output" \
        GITHUB_ACTOR=someone REGISTRY_TOKEN=token IMAGE=ghcr.io/Some/uri \
        bash -e "${WORK}/step.sh" > /dev/null 2>&1
    STATUS=$?
    OUTPUT="$(cat "${WORK}/output")"
}

# stops NAME DOWN: the step fails and names nothing, so nothing is deleted.
stops() {
    run "$2" '"latest", "bootc"'
    if [ "${STATUS}" -ne 0 ] && [ -z "${OUTPUT}" ]; then
        ok "$1"
    else
        bad "$1: status ${STATUS}, output '${OUTPUT}'"
    fi
}

# names NAME TAGS EXPECTED
names() {
    run none "$2"
    if [ "${STATUS}" -eq 0 ] && [ "${OUTPUT}" = "ignore=$3" ]; then
        ok "$1"
    else
        bad "$1: status ${STATUS}, output '${OUTPUT}'"
    fi
}

names "the image and its signature are named" '"latest", "bootc"' \
    "^($(digest_of image)|$(digest_of signature))\$"
names "without the tag bootc nothing is held back" '"latest"' '^(latest)$'
stops "the image cannot be read" image
stops "only the signature cannot be read" signature
stops "the tags cannot be listed" list

echo
printf '%s passed, %s failed\n' "${PASSED}" "${FAILED}"
[ "${FAILED}" -eq 0 ]
