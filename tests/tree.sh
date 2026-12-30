# shellcheck shell=bash
## What the tests that work on a copy of the repository share. Source it from the
## repository's root. It sets REPO, and WORK to a temporary folder that is removed
## when the test ends, also when it is stopped by a signal such as a time limit's.

REPO="${PWD}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
trap 'exit 130' HUP INT TERM

# Makes a throwaway copy of the working tree as ${WORK}/$1 and prints its path.
#
# A plain file copy, not "git ls-files": this template is meant to be copied into
# a new repository, and right after that, before the first commit or from a
# downloaded archive, git has nothing to list. Left out is what .gitignore leaves
# out, which can be many gigabytes of built disks, and git's and the project's
# own folders.
tree() {
    local dst="${WORK}/$1"
    rm -rf "${dst}"
    mkdir -p "${dst}"
    tar -cf - -C "${REPO}" \
        --exclude=./.git --exclude=./.project --exclude=./output --exclude=./dist --exclude='./_build*' . \
        | tar -xf - -C "${dst}"
    printf '%s' "${dst}"
}
