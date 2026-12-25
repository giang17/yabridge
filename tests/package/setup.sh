#!/bin/bash
# setup.sh - what run.sh needs, in a fresh container (Ubuntu, Fedora or Arch), as root
#
# Installs Wine (Ubuntu: WineHQ's stable package, or that of WINE_BRANCH; Fedora and
# Arch: their own), the compilers for the test plugin and its host, and upstream's
# release 5.1.1 as the version to upgrade from, and creates the user "tester" with
# sudo. For containers and CI machines only.

set -eu
. /etc/os-release
case $ID in
    ubuntu)
        export DEBIAN_FRONTEND=noninteractive
        branch=${WINE_BRANCH:-stable}
        dpkg --add-architecture i386
        apt-get update -q
        apt-get install -y -q --no-install-recommends ca-certificates curl
        mkdir -p /etc/apt/keyrings
        curl -fsSL --retry 3 -o /etc/apt/keyrings/winehq-archive.key https://dl.winehq.org/wine-builds/winehq.key
        curl -fsSL --retry 3 -o "/etc/apt/sources.list.d/winehq-$VERSION_CODENAME.sources" \
            "https://dl.winehq.org/wine-builds/ubuntu/dists/$VERSION_CODENAME/winehq-$VERSION_CODENAME.sources"
        apt-get update -q
        # Without the recommended packages Wine comes without the 32-bit libxcb and
        # libstdc++ that the host for 32-bit plugins needs
        apt-get install -y -q --no-install-recommends "winehq-$branch" libxcb1 libxcb1:i386 libstdc++6 libstdc++6:i386 \
            g++ g++-mingw-w64-x86-64 g++-mingw-w64-i686 xz-utils sudo ;;
    fedora)
        dnf -y -q install --setopt=install_weak_deps=False wine libxcb gcc-c++ mingw64-gcc-c++ mingw32-gcc-c++ \
            mingw64-winpthreads-static mingw32-winpthreads-static rpm-build xz sudo findutils diffutils procps-ng curl ;;
    arch)
        pacman -Syu --noconfirm --needed wine libxcb gcc mingw-w64-gcc xz sudo diffutils procps-ng curl ;;
    *) echo "setup.sh: no recipe for $ID" >&2; exit 1 ;;
esac
id tester >/dev/null 2>&1 || useradd -m tester
echo 'tester ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/tester

curl -fsSL --retry 3 -o /home/tester/upstream.tar.gz \
    https://github.com/robbert-vdh/yabridge/releases/download/5.1.1/yabridge-5.1.1.tar.gz
echo "d11f0307412b5566b09a75ed4aa191266db56d22f4de4d20e4fbde6296cd1a47  /home/tester/upstream.tar.gz" | sha256sum -c -
