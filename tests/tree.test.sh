#!/usr/bin/bash
##
## Checks that the tests which copy the repository leave built disks and private
## folders where they are, and leave nothing behind when stopped.
##
##   ./tests/tree.test.sh
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
# shellcheck source=tests/tree.sh
. tests/tree.sh

SUITES=(build-disk-guard set-image-name)
PASSED=0
FAILED=0
ok()  { printf '  ok    %s\n' "$1"; PASSED=$((PASSED + 1)); }
bad() { printf '  FAIL  %s\n' "$1"; FAILED=$((FAILED + 1)); }

# A repository with a marked file in each folder that no copy may hold.
FAKE="$(tree repository)"
for folder in .git .project output dist; do
    mkdir -p "${FAKE}/${folder}"
    touch "${FAKE}/${folder}/left-out-marker"
done

# An "rm" that notes which marked files are in what it is about to remove, and a
# "tar" that says it has started and then waits.
mkdir "${WORK}/noting" "${WORK}/waiting"
cat > "${WORK}/noting/rm" <<'SHIM'
#!/bin/sh
for arg; do
    case "$arg" in "$TMPDIR"/*) find "$arg" -name left-out-marker >> "$NOTED" 2>/dev/null ;; esac
done
exec /usr/bin/rm "$@"
SHIM
printf '#!/bin/sh\ntouch "$STARTED"\nexec sleep 30\n' > "${WORK}/waiting/tar"
chmod +x "${WORK}/noting/rm" "${WORK}/waiting/tar"

for suite in "${SUITES[@]}"; do
    mkdir "${WORK}/${suite}"
    : > "${WORK}/noted"
    ( cd "${FAKE}" && TMPDIR="${WORK}/${suite}" NOTED="${WORK}/noted" PATH="${WORK}/noting:${PATH}" \
        "tests/${suite}.test.sh" >/dev/null 2>&1 )
    if [ -s "${WORK}/noted" ]; then
        bad "${suite} copies $(sed 's|.*/\([^/]*\)/left-out-marker|\1|' "${WORK}/noted" | sort -u | tr '\n' ' ')"
    else
        ok "${suite} leaves those folders out"
    fi

    rm -f "${WORK}/started"
    ( cd "${FAKE}" && TMPDIR="${WORK}/${suite}" STARTED="${WORK}/started" PATH="${WORK}/waiting:${PATH}" \
        exec setsid "tests/${suite}.test.sh" >/dev/null 2>&1 ) &
    running=$!
    for _ in $(seq 100); do [ -e "${WORK}/started" ] && break; sleep 0.1; done
    kill -TERM -- "-${running}" 2>/dev/null
    wait "${running}"
    if [ -e "${WORK}/started" ] && [ -z "$(ls -A "${WORK}/${suite}")" ]; then
        ok "${suite} leaves nothing behind when stopped"
    else
        bad "${suite} left $(ls -A "${WORK}/${suite}") behind, or never started copying"
    fi
done

printf '\n%s passed, %s failed\n' "${PASSED}" "${FAILED}"
[ "${FAILED}" -eq 0 ]
