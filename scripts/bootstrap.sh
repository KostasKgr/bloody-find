#!/usr/bin/env bash
# Fills .toolchain/ with the pinned Blood release, a C compiler, strace and the test images.
# Needs no root and changes nothing outside the checkout. Removing .toolchain/ undoes it.
set -euo pipefail
# The wrapper refuses a backend below group-writable directories, so the images must not have them.
umask 022

blood_version=0.0.22
blood_sha256=f2189452575967f00d754e8a9c67dc6a915f9d8e8110b65514dcf52547e20b7b
ubuntu_24_url=https://cdimage.ubuntu.com/ubuntu-base/releases/24.04/release/ubuntu-base-24.04.5-base-amd64.tar.gz
ubuntu_24_sha256=e77b6f10c2590cef872b33ee9f635a0e3fd1f57fb074c0e52b5c7f56147a0c86
ubuntu_26_url=https://cdimage.ubuntu.com/ubuntu-base/releases/26.04/release/ubuntu-base-26.04.1-base-amd64.tar.gz
ubuntu_26_sha256=a496a960472ce474a59590b8987d3a1135d3cbef1991f3b1abe8cacfea8bf85a
debian_url=https://raw.githubusercontent.com/debuerreotype/docker-debian-artifacts/487d9833dca11a746bb161bf9c7d7277a17c41b3/trixie/slim/oci/blobs/rootfs.tar.gz
debian_sha256=95e67d9a68c49a4851abf3fb57c4ce47e2062edebb16dd0a4bd711b40f37a13b

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tools=$root/.toolchain
mkdir -p "$tools/download"

[[ $(uname -sm) == "Linux x86_64" ]] || { echo "bootstrap: only Linux x86-64 is supported" >&2; exit 1; }
for program in curl tar sha256sum; do
    command -v "$program" >/dev/null || { echo "bootstrap: $program is required" >&2; exit 1; }
done

# fetch URL SHA256 FILE: downloads once and refuses a file whose digest differs.
fetch() {
    local file=$tools/download/$3
    if [[ ! -f $file ]]; then
        curl -fsSL --retry 3 "$1" -o "$file.part"
        mv "$file.part" "$file"
    fi
    echo "$2  $file" | sha256sum --check --quiet || { rm -f "$file"; echo "bootstrap: $3 has an unexpected digest" >&2; exit 1; }
}

# unpack FILE DIRECTORY: extracts into a new directory, and replaces a partial extraction.
unpack() {
    [[ -d $tools/$2 ]] && return
    rm -rf "$tools/$2.part"
    mkdir "$tools/$2.part"
    # Device nodes need root, and bwrap supplies its own /dev.
    tar -xzf "$tools/download/$1" -C "$tools/$2.part" --no-same-owner --same-permissions --exclude='dev/*' --exclude='./dev/*'
    mv "$tools/$2.part" "$tools/$2"
}

fetch "https://github.com/anomalyco/blood/releases/download/v$blood_version/blood-$blood_version-linux-x86_64.tar.gz" "$blood_sha256" blood.tar.gz
unpack blood.tar.gz blood
fetch "$ubuntu_24_url" "$ubuntu_24_sha256" ubuntu-24.04.tar.gz
unpack ubuntu-24.04.tar.gz ubuntu-24.04
fetch "$ubuntu_26_url" "$ubuntu_26_sha256" ubuntu-26.04.tar.gz
unpack ubuntu-26.04.tar.gz ubuntu-26.04
fetch "$debian_url" "$debian_sha256" debian-13.tar.gz
unpack debian-13.tar.gz debian-13

# Clang and strace come from the host's own package archive, which apt authenticates. They are
# extracted, not installed.
if [[ ! -d $tools/packages ]]; then
    command -v apt-get >/dev/null || { echo "bootstrap: apt-get is required to obtain Clang and strace" >&2; exit 1; }
    for clang in 19 18 17 16; do
        apt-cache show "clang-$clang" >/dev/null 2>&1 && break
    done
    rm -rf "$tools/packages.part" "$tools/download/deb"
    mkdir "$tools/packages.part" "$tools/download/deb"
    (
        cd "$tools/download/deb"
        apt-get download -q "clang-$clang" "libclang-cpp$clang" "libllvm$clang" "libclang-common-$clang-dev" \
            strace libz3-4 libedit2 libunwind8
    )
    for deb in "$tools"/download/deb/*.deb; do dpkg-deb -x "$deb" "$tools/packages.part"; done
    mv "$tools/packages.part" "$tools/packages"
fi

mkdir -p "$tools/bin"
wrap() {
    printf '#!/bin/sh\nLD_LIBRARY_PATH=%s exec %s "$@"\n' \
        "'$tools/packages/usr/lib/x86_64-linux-gnu'" "'$2'" >"$tools/bin/$1"
    chmod +x "$tools/bin/$1"
}
clang=$(echo "$tools"/packages/usr/lib/llvm-*/bin/clang)
wrap clang "$clang"
wrap strace "$tools/packages/usr/bin/strace"

"$tools/bin/clang" --version | head -1
"$tools/bin/strace" --version | head -1
"$root/scripts/blood" --version
