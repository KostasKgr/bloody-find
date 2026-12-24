#!/usr/bin/env bash
# Tests the production build against each supported findutils version in disposable images, then
# against the host's own /usr/bin/find. Usage: tests/integration.sh [SEED [COUNT]]
set -uo pipefail
umask 022
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tools=$root/.toolchain
binary=$root/build/bloody-find
seed=${1:-1} count=${2:-1000}
failures=0
scratch=
trap '[[ -z $scratch ]] || rm -rf "$scratch"' EXIT

images=(debian-13 ubuntu-24.04 ubuntu-26.04)
[[ -x $binary ]] || { echo "run scripts/bootstrap.sh and scripts/build.sh first" >&2; exit 2; }
for name in "${images[@]}"; do
    [[ -d $tools/$name ]] || { echo "the $name test image is missing: run scripts/bootstrap.sh" >&2; exit 2; }
done

# image NAME BWRAP-ARG... -- COMMAND...: a read-only image in private namespaces with no network. The
# caller appears as root there, so the image's files are root-owned as they are when installed.
image() {
    local name=$1; shift
    local mounts=()
    while [[ $1 != -- ]]; do mounts+=("$1"); shift; done
    shift
    # The scratch tmpfs exists so that mount points can be created over the read-only image.
    bwrap --unshare-all --uid 0 --gid 0 --die-with-parent --clearenv --setenv PATH /usr/bin:/bin \
        --ro-bind "$tools/$name" / --dev /dev --proc /proc --tmpfs /tmp --tmpfs /opt \
        --ro-bind "$binary" /opt/bloody-find --ro-bind "$root/tests/suite.sh" /opt/suite.sh \
        "${mounts[@]}" --remount-ro /opt -- "$@"
}

report() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; failures=$((failures + 1)); fi; }

scratch=$(mktemp -d "$root/build/test.XXXXXX")
# A checkout can be group-writable, which the wrapper refuses in a backend.
install -m 755 "$root/tests/logging-find.sh" "$scratch/logging-find"

for name in "${images[@]}"; do
    find=$tools/$name/usr/bin/find
    echo "== $name: $(image "$name" -- /usr/bin/find --version | head -1)"
    image "$name" --ro-bind "$find" /opt/find.real --ro-bind "$scratch/logging-find" /usr/bin/find -- \
        /bin/bash /opt/suite.sh "$seed" "$count" || failures=$((failures + 1))

    echo "# backend checks"
    unsuitable() {
        local label=$1 want=$2 reason=$3 out; shift 3
        out=$(image "$name" "$@" -- /bin/bash -c '/opt/bloody-find /tmp 2>&1; echo "status $?"')
        report "$label" "$(tail -1 <<<"$out")" "status $want"
        report "$label: reason" "$(sed -n 's/^Reason: //p' <<<"$out")" "$reason."
        report "$label: no search" "$(grep -c '^No search was run' <<<"$out")" 1
    }
    fake=$scratch/$name
    mkdir "$fake"
    printf '#!/bin/sh\necho "find (GNU findutils) 4.8.0"\n' >"$fake/old"
    printf '#!/bin/sh\necho "BusyBox v1.37.0"\n' >"$fake/busybox"
    printf '#!/bin/sh\necho "find (GNU findutils) 4.10.0"; exit 1\n' >"$fake/failing"
    printf 'not a program' >"$fake/garbage"
    chmod 755 "$fake"/*
    cp "$find" "$fake/writable"; chmod 775 "$fake/writable"
    cp "$find" "$fake/plain"; chmod 644 "$fake/plain"
    ln -s /opt/find.real "$fake/link"
    version="/usr/bin/find is not GNU findutils 4.9.0 or 4.10.0, the versions this build supports"
    owner="is not controlled by root alone"
    start="/usr/bin/find could not be started to read its version"
    for case in old busybox failing; do unsuitable "$case backend" 126 "$version" --ro-bind "$fake/$case" /usr/bin/find; done
    for case in garbage plain; do unsuitable "$case backend" 126 "$start" --ro-bind "$fake/$case" /usr/bin/find; done
    unsuitable "writable backend" 126 "/usr/bin/find $owner" --ro-bind "$fake/writable" /usr/bin/find
    # A copy of /usr/bin in which find is absent or is a symbolic link.
    unsuitable "missing backend" 127 "/usr/bin/find does not exist" --tmpfs /usr/bin --ro-bind "$tools/$name/usr/bin/bash" /usr/bin/bash --chmod 755 /usr/bin
    unsuitable "linked backend" 126 "/usr/bin/find is not a regular file" --ro-bind "$find" /opt/find.real --tmpfs /usr/bin --ro-bind "$tools/$name/usr/bin/bash" /usr/bin/bash \
        --symlink /opt/find.real /usr/bin/find --chmod 755 /usr/bin
    unsuitable "writable directory" 126 "/usr/bin $owner" --tmpfs /usr/bin --ro-bind "$tools/$name/usr/bin/bash" /usr/bin/bash --ro-bind "$find" /usr/bin/find --chmod 777 /usr/bin
    out=$(bwrap --unshare-all --ro-bind "$tools/$name" / --proc /proc --dev /dev --tmpfs /tmp --ro-bind "$binary" /tmp/bloody-find /tmp/bloody-find /tmp 2>&1; echo "status $?")
    report "backend owned by another user" "$(tail -1 <<<"$out")" "status 126"
    report "backend owned by another user: reason" "$(sed -n 's/^Reason: //p' <<<"$out")" "/ $owner."
done

echo "== host: $(/usr/bin/find --version | head -1), $(uname -r)"
work=$scratch/host
mkdir -p "$work/tree/sub"; touch "$work/tree/a.go" "$work/tree/sub/b.go" "$work/tree/c.md"
(
    cd "$work/tree" || exit 2
    trace() { "$tools/bin/strace" -f -qq -e trace=execve -o "$work/trace" "$binary" "$@" >"$work/out" 2>"$work/err"; }
    execs() { grep -c 'execve(' "$work/trace"; }
    trace . -name '*.go' -type f -print0
    report "host search output" "$(sort -z "$work/out" | tr '\0' ' ')" "$(/usr/bin/find . -name '*.go' -type f -print0 | sort -z | tr '\0' ' ')"
    report "host search starts the wrapper, the version query and find" "$(execs)" 3
    report "host search argv" "$(grep -c 'execve("/usr/bin/find", \["find", ".", "-name", "\*.go", "-type", "f", "-print0"\]' "$work/trace")" 1
    trace . -printf '%p\n' -ls
    report "host output actions start nothing else" "$(execs)" 3
    before=$(/usr/bin/find . -printf '%p %T@ %C@\n' | sort)
    for action in -delete '-exec touch marker ;' '-execdir touch marker ;' '-ok touch marker ;' '-okdir touch marker ;' \
        '-fprint marker' '-fprint0 marker' '-fprintf marker %p' '-fls marker' '-bogus' '-name'; do
        read -r -a words <<<"$action"
        trace . "${words[@]}"
        report "host ${words[0]}: only the wrapper starts" "$(execs)" 1
    done
    report "host fixture unchanged" "$(/usr/bin/find . -printf '%p %T@ %C@\n' | sort)" "$before"
    exit "$((failures > 100 ? 100 : failures))"
)
status=$?
if [[ $status -gt $failures ]]; then failures=$status; fi

if [[ $failures == 0 ]]; then echo "integration tests passed"; else echo "integration tests failed: $failures"; exit 1; fi
