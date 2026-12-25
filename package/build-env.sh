#!/bin/bash
# build-env.sh - what package.sh needs on top of the build container, as root
#
# For robbert/docker-yabridge:focal, the container upstream's releases are built
# in, pinned by digest in .github/workflows/release.yml. It has GCC 10, Meson and
# WineHQ's Wine 8.1; this adds a pinned Rust toolchain for yabridgectl.

set -eu
rustup=1.29.4
rustup_sha256=dd881cd289f588cae10e098b675fe77e2dc66cba7246a2ef2381f33a0f363c13
rust=1.101.0

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q --no-install-recommends curl ca-certificates xz-utils

tmp=$(mktemp -d)
curl -fsSL --retry 3 -o "$tmp/rustup-init" \
    "https://static.rust-lang.org/rustup/archive/$rustup/x86_64-unknown-linux-gnu/rustup-init"
echo "$rustup_sha256  $tmp/rustup-init" | sha256sum -c -
chmod +x "$tmp/rustup-init"
export RUSTUP_HOME=/opt/rustup CARGO_HOME=/opt/cargo
"$tmp/rustup-init" -y -q --no-modify-path --profile minimal --default-toolchain "$rust"
rm -rf "$tmp"
# The compilers themselves, not rustup's proxies, which want RUSTUP_HOME in the environment
ln -sf /opt/rustup/toolchains/"$rust"-x86_64-unknown-linux-gnu/bin/* /usr/local/bin/
cargo --version
