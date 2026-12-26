#!/bin/bash
# package.sh - write the tarballs of a release to dist/
#
#   package/package.sh [<tag or commit>]        (default: HEAD)
#
# dist/yabridge-<version>-source.tar.xz   the complete source: the tracked files of
#     that commit, the Meson subprojects at the revisions named in subprojects/*.wrap
#     (listed in subprojects/REVISIONS) and the Rust crates of yabridgectl in vendor/.
#     It builds without network access.
# dist/yabridge-<version>-x86_64.tar.xz   the binaries, built from that source tarball
#     and from nothing else, with install.sh and the licences.
# dist/SHA256SUMS.txt
#
# <version> is what "git describe" says: the tag, or tag, number of commits and
# hash. Only annotated tags count, as in yabridge's own version string.
#
# The native libraries and both Wine hosts have to come from one build, since they
# exchange messages whose format changes between versions. The build system decides
# the oldest usable glibc, and the Wine there which Wine versions can run the hosts:
# see .github/workflows/release.yml, and build-env.sh for what has to be installed.

set -eu
umask 022
cd "$(dirname "$(readlink -f "$0")")/.."

ref=${1:-HEAD}
commit=$(git rev-parse --verify --quiet "$ref^{commit}") \
    || { echo "package.sh: no such tag or commit: $ref" >&2; exit 1; }
version=$(git describe "$commit") \
    || { echo "package.sh: no annotated version tag reachable from $ref" >&2; exit 1; }
date=$(git log -1 --format=%ct "$commit")
name=yabridge-$version

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p dist
dist=$PWD/dist

# --- source tarball ----------------------------------------------------------------

src=$work/src/$name-source
mkdir -p "$src"
git archive "$commit" | tar -C "$src" -xf -
[ -f "$src/package/install.sh" ] || { echo "package.sh: $ref has no package/install.sh" >&2; exit 1; }
echo "$version" > "$src/.tarball-version"
echo "$commit" > "$src/COMMIT"

echo "== subprojects"
(cd "$src" && meson subprojects download) > "$work/subprojects.log" 2>&1 \
    || { cat "$work/subprojects.log" >&2; exit 1; }
for wrap in "$src"/subprojects/*.wrap; do
    dir=${wrap%.wrap}
    [ -f "$dir/meson.build" ] || { cat "$work/subprojects.log" >&2; echo "package.sh: ${dir##*/} was not fetched" >&2; exit 1; }
    printf '%s %s %s\n' "${dir##*/}" "$(sed -n 's/^url = //p' "$wrap")" "$(git -C "$dir" rev-parse HEAD)"
done | tee "$src/subprojects/REVISIONS"
find "$src/subprojects" -name .git -prune -exec rm -rf {} +

echo "== crates"
mkdir -p "$src/.cargo"
(
    cd "$src"
    cargo vendor --locked --versioned-dirs vendor > .cargo/config.toml 2> "$work/vendor.log" \
        || { cat "$work/vendor.log" >&2; exit 1; }
    printf '\n[env]\nYABRIDGE_VERSION = "%s"\n' "$version" >> .cargo/config.toml
)

pack() {    # pack <directory> <tarball>
    tar -C "$(dirname "$1")" --sort=name --owner=0 --group=0 --numeric-owner --mtime="@$date" \
        -cf - "$(basename "$1")" | xz -T0 -6 > "$2"
}
pack "$src" "$dist/$name-source.tar.xz"

# --- binaries ----------------------------------------------------------------------

echo "== build"
mkdir "$work/build"
tar -C "$work/build" -xf "$dist/$name-source.tar.xz"
tree=$work/build/$name-source
export WINEPREFIX=$work/prefix
(
    cd "$tree"
    # The options of upstream's build.yml, and nothing from the network
    meson setup build --buildtype=release --cross-file=cross-wine.conf \
        --unity=on --unity-size=10000 -Dbitbridge=true --wrap-mode=nodownload
    ninja -C build
    cargo build --release --locked --offline
) > "$work/build.log" 2>&1 || { tail -60 "$work/build.log" >&2; echo "package.sh: build failed" >&2; exit 1; }
grep -E 'Targetting Wine' "$work/build.log"

pkg=$work/pkg/$name-x86_64
install -d "$pkg/yabridge" "$pkg/licenses"
install -m 755 "$tree"/build/libyabridge{,-chainloader}-{clap,vst2,vst3}.so \
               "$tree"/build/yabridge-host{,-32}.exe{,.so} "$tree/target/release/yabridgectl" "$pkg/yabridge/"
strip "$pkg"/yabridge/*.so "$pkg/yabridge/yabridgectl"

# Wrong code from GCC around calls into the plugin, see wine_64bit_compiler_options in meson.build
python3 "$tree/package/msabi-stack-scan.py" "$pkg/yabridge/yabridge-host.exe.so" \
    || { echo "package.sh: yabridge-host.exe.so has miscompiled calls into the plugin" >&2; exit 1; }

# Everything has to carry the version of this package
for f in "$pkg"/yabridge/libyabridge-{clap,vst2,vst3}.so "$pkg"/yabridge/yabridge-host{,-32}.exe.so; do
    grep -qaF "$version" "$f" || { echo "package.sh: ${f##*/} is not version $version" >&2; exit 1; }
done
[ "$("$pkg/yabridge/yabridgectl" --version)" = "yabridgectl $version" ] \
    || { echo "package.sh: yabridgectl is not version $version" >&2; exit 1; }

# --- licences of what is compiled in -------------------------------------------------

for wrap in "$tree"/subprojects/*.wrap; do
    dir=${wrap%.wrap}
    (cd "$dir" && find . -maxdepth 2 \( -iname 'licen[sc]e*' -o -iname 'copying*' \) -type f) | while read -r f; do
        f=${f#./}; install -m 644 "$dir/$f" "$pkg/licenses/${dir##*/}-${f//\//-}"
    done
done
(cd "$tree" && cargo tree --locked --offline -e normal --target x86_64-unknown-linux-gnu --prefix none --format '{p}|{l}') \
    | sed 's/ (\*)$//; s/ (.*)|/|/' | sort -u | while IFS='|' read -r crate licence; do
    crate_name=${crate%% *} crate_version=${crate##* v}
    [ "$crate_name" = yabridgectl ] && continue
    dir=$tree/vendor/$crate_name-$crate_version
    printf '%s %s: %s\n' "$crate_name" "$crate_version" "$licence" >> "$pkg/licenses/crates.txt"
    [ -d "$dir" ] || { echo "package.sh: no $dir" >&2; exit 1; }
    find "$dir" -maxdepth 1 \( -iname 'licen[sc]e*' -o -iname 'copying*' -o -iname 'unlicense*' \) -type f | while read -r f; do
        install -m 644 "$f" "$pkg/licenses/crate-$crate_name-${f##*/}"
    done
done

install -m 755 "$tree/package/install.sh" "$pkg/"
install -m 644 "$tree/COPYING" "$tree/CHANGELOG.md" "$tree/COMMIT" "$pkg/"
install -m 644 "$tree/package/CHANGELOG.md" "$pkg/CHANGELOG-giang17.md"
echo "$version" > "$pkg/VERSION"
# The start page of the fork, with links that work outside the repository
sed "s#](\.\./#](https://github.com/giang17/yabridge/blob/$commit/#g" "$tree/.github/README.md" > "$pkg/README.md"

pack "$pkg" "$dist/$name-x86_64.tar.xz"
(cd "$dist" && sha256sum "$name-source.tar.xz" "$name-x86_64.tar.xz" > SHA256SUMS.txt)

glibc=$(objdump -T "$pkg"/yabridge/*.so "$pkg/yabridge/yabridgectl" | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -1)
glibcxx=$(objdump -T "$pkg"/yabridge/*.so | grep -o 'GLIBCXX_[0-9.]*' | sort -uV | tail -1)
echo "== $name (commit ${commit:0:10}): needs glibc ${glibc#GLIBC_} and libstdc++ with $glibcxx or newer"
(cd "$dist" && ls -l "$name"-*.tar.xz && cat SHA256SUMS.txt)
