#!/usr/bin/env bash
# bootstrap-ubuntu.sh - host packages for building GammaOS Next (LineageOS 21 / Android 14)
# inside WSL 2 Ubuntu 22.04. Run once, as your normal user (it calls sudo):
#   bash bootstrap-ubuntu.sh
# Package list: LineageOS build guide (wiki.lineageos.org/devices/*/build), plus the
# ncurses5 libs it lists for Ubuntu older than 23.10, python-is-python3, and the tools
# gen_ota_package.sh and the checks in build-gammaos.sh use (xz-utils, zip, unzip,
# e2fsprogs for debugfs, file).
set -euo pipefail

. /etc/os-release
if [ "${VERSION_ID:-}" != "22.04" ]; then
    echo "warning: written for Ubuntu 22.04, this is ${PRETTY_NAME:-unknown}" >&2
fi
if ! grep -qi microsoft /proc/version 2>/dev/null; then
    echo "note: this does not look like WSL; continuing anyway" >&2
fi

sudo apt-get update
sudo apt-get -y full-upgrade
sudo apt-get install -y \
    bc bison build-essential ccache curl erofs-utils flex g++-multilib gcc-multilib \
    git git-lfs gnupg gperf imagemagick kmod protobuf-compiler python3-protobuf \
    lib32readline-dev lib32z1-dev libdw-dev libelf-dev libgnutls28-dev lz4 \
    libsdl1.2-dev libssl-dev libxml2 libxml2-utils lzop pngcrush rsync schedtool \
    squashfs-tools xsltproc xxd zip zlib1g-dev \
    lib32ncurses5-dev libncurses5 libncurses5-dev \
    python3 python-is-python3 xz-utils unzip e2fsprogs file util-linux

git lfs install --skip-repo

# Keep Windows' PATH (with spaces and parentheses) out of the Linux build environment.
if ! grep -q '^\[interop\]' /etc/wsl.conf 2>/dev/null; then
    printf '\n[interop]\nappendWindowsPath=false\n' | sudo tee -a /etc/wsl.conf >/dev/null
    echo "Added [interop] appendWindowsPath=false to /etc/wsl.conf."
    echo "Run 'wsl --shutdown' in Windows and reopen Ubuntu for it to take effect."
fi

echo
echo "Memory seen by Linux: $(free -g | awk '/^Mem:/{print $2}') GB, swap: $(free -g | awk '/^Swap:/{print $2}') GB"
echo "Physical cores (the build's -j): $(lscpu -b -p=Core,Socket | grep -v '^#' | sort -u | wc -l)"
echo "Free space in \$HOME: $(df -h --output=avail "$HOME" | tail -1)"
echo "Done. Next: bash fetch-source.sh [develop|v1.5.0|<40-char commit sha>]"
