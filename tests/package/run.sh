#!/bin/bash
# run.sh - install the binary package as a user would, load plugins with it, remove it
#
# Usage:  tests/package/run.sh <binary tarball> <source tarball>
#
# Builds plugin.cpp (64-bit and 32-bit) and host.cpp from the headers in the source
# tarball, sets the plugin up with yabridgectl as VST2, VST3 and CLAP, and streams
# through all of them. The 32-bit plugin needs a Wine with a 32-bit Unix part and is
# left out otherwise. Then: install over another version, --restore, --uninstall,
# and a look at what is left. In a container (setup.sh prepares one) it also puts
# files and a package of the distribution into the system directories.
#
# Uses a home directory and a Wine prefix of its own below $OUT. Environment:
#   WINELOADER   the Wine to use (default: wine in PATH)
#   UPSTREAM     yabridge-5.1.1.tar.gz of upstream, the version to upgrade from
#                (default: ~/upstream.tar.gz)
#   OUT          default: a new directory in /tmp

set -u
here=$(cd "$(dirname "$0")" && pwd)
tarball=$(readlink -f "${1:?usage: run.sh <binary tarball> <source tarball>}")
source=$(readlink -f "${2:?usage: run.sh <binary tarball> <source tarball>}")
upstream=$(readlink -f "${UPSTREAM:-$HOME/upstream.tar.gz}")
OUT=${OUT:-$(mktemp -d /tmp/yabridge-package.XXXXXX)}
wine=${WINELOADER:-$(command -v wine)}
[ -x "$wine" ] || { echo "no Wine"; exit 1; }
wineserver=$(dirname "$(readlink -f "$wine")")/wineserver
[ -x "$wineserver" ] || wineserver=$(command -v wineserver)

unset DISPLAY XDG_DATA_HOME XDG_CONFIG_HOME VST_PATH LXVST_PATH VST3_PATH CLAP_PATH
export HOME="$OUT/home" WINEPREFIX="$OUT/home/a prefix" WAYLAND_DISPLAY=none WINEDEBUG=${WINEDEBUG:--all}
export WINEDLLOVERRIDES='mscoree,mshtml=;winemenubuilder.exe=d' SHELL=/bin/bash
data=$HOME/.local/share target=$HOME/.local/share/yabridge previous=$HOME/.local/share/yabridge-previous
mkdir -p "$HOME" "$OUT/logs" "$OUT/src"
trap 'timeout 20 "$wineserver" -k 2>/dev/null' EXIT

fails=0
ok()   { echo "ok      $*"; }
fail() { echo "FAILED  $*"; fails=$((fails + 1)); }
# expect <exit status> <text in the output or ''> <what> <command...>
n=0
expect() {
    local want=$1 text=$2 what=$3 log rc; shift 3
    n=$((n + 1)); log=$OUT/logs/$(printf %02d $n).log
    { echo "\$ $*"; "$@"; } </dev/null >"$log" 2>&1; rc=$?
    if [ $rc -eq "$want" ] && { [ -z "$text" ] || grep -qF -- "$text" "$log"; }; then ok "$what"; return 0; fi
    fail "$what: exit status $rc, expected $want${text:+ and \"$text\"}"; sed 's/^/        /' "$log"; return 1
}
state() { (cd "$1" 2>/dev/null && find . -mindepth 1 \( -type f -exec sha256sum {} + \) -o -type l -printf '%p -> %l\n' | sort); }
same()  { if [ "$1" = "$2" ]; then ok "$3"; else fail "$3"; diff <(echo "$1") <(echo "$2") | sed 's/^/        /' | head -20; fi; }

tar -C "$OUT" -xf "$tarball" || exit 1
tar -C "$OUT/src" --strip-components=1 -xf "$source" || exit 1
pkg=$(echo "$OUT"/yabridge-*-x86_64)
version=$(cat "$pkg/VERSION")
install_sh() { "$pkg/install.sh" "$@"; }
echo "== yabridge $version, $("$wine" --version), $(. /etc/os-release; echo "$PRETTY_NAME")"

# --- the test plugin -------------------------------------------------------------------
flags=(-std=c++20 -O1 -DRELEASE=1 -w -I "$OUT/src/src/include" -I "$OUT/src/subprojects/vst3" -I "$OUT/src/subprojects/clap/include")
iids=$OUT/src/subprojects/vst3/pluginterfaces/base/coreiids.cpp
{
    g++ "${flags[@]}" -o "$OUT/host" "$here/host.cpp" "$iids" -ldl \
        && x86_64-w64-mingw32-g++ "${flags[@]}" -shared -static -o "$OUT/test64.dll" "$here/plugin.cpp" "$iids" \
        && i686-w64-mingw32-g++ "${flags[@]}" -shared -static -Wl,--kill-at -o "$OUT/test32.dll" "$here/plugin.cpp" "$iids"
} >"$OUT/logs/compile.log" 2>&1 || { fail "compiling the test plugin"; cat "$OUT/logs/compile.log"; exit 1; }

timeout 120 "$wine" wineboot -i >"$OUT/logs/wineboot.log" 2>&1; rc=$?
if [ $rc -ne 0 ] || ! timeout 60 "$wineserver" -w || [ ! -f "$WINEPREFIX/system.reg" ]; then
    fail "wineboot created no prefix, exit status $rc"; tail -5 "$OUT/logs/wineboot.log"; exit 1
fi

root=$(dirname "$(dirname "$(readlink -f "$wine")")")
bits=64
[ -z "$(find "$root"/lib* -path '*/wine/i386-unix/ntdll.so' 2>/dev/null | head -1)" ] || bits='64 32'
plugins=$WINEPREFIX/drive_c/plugins
mkdir -p "$plugins"
for b in $bits; do
    for f in dll vst3 clap; do cp "$OUT/test$b.dll" "$plugins/test$b.$f"; done
done

# load <version> <what>: stream through every plugin that is set up, and see that
# both sides are this version
load() {
    local b f path log bad
    for b in $bits; do
        for f in vst2 vst3 clap; do
            case $f in
                vst2) path=$HOME/.vst/yabridge/test$b.so ;;
                vst3) path=$HOME/.vst3/yabridge/test$b.vst3/Contents/x86_64-linux/test$b.so ;;
                clap) path=$HOME/.clap/yabridge/test$b.clap ;;
            esac
            n=$((n + 1)); log=$OUT/logs/$(printf %02d $n)-$f-$b.log bad=''
            YABRIDGE_DEBUG_FILE=$log.yabridge timeout 60 "$OUT/host" $f "$path" >"$log" 2>&1 </dev/null || bad="exit status $?"
            grep -qF "Initializing yabridge version $1" "$log.yabridge" 2>/dev/null || bad="$bad, library is not $1"
            grep -qF "Initializing yabridge host version $1" "$log.yabridge" 2>/dev/null || bad="$bad, plugin host is not $1"
            ! grep -qF "does not match" "$log.yabridge" 2>/dev/null || bad="$bad, version mismatch"
            if [ -z "$bad" ]; then ok "$2: $f, $b-bit"
            else fail "$2: $f, $b-bit: ${bad#, }"; cat "$log" "$log.yabridge" 2>/dev/null | sed 's/^/        /' | tail -40; fi
        done
    done
}

# --- a new installation ----------------------------------------------------------------
expect 0 './install.sh --restore' "--help" install_sh --help
expect 1 'unknown option' "unknown option" install_sh --nonsense
expect 0 'would write' "--dry-run" install_sh --dry-run
if [ ! -e "$target" ] && [ ! -e "$previous" ]; then ok "--dry-run changes nothing"; else fail "--dry-run wrote something"; fi
expect 1 'no earlier yabridge' "--restore without an earlier version" install_sh --restore --yes
expect 1 'not installed by this script' "--uninstall without an installation" install_sh --uninstall --yes
if [ "$bits" = 64 ]; then text='no 32-bit Unix part'; else text="$("$wine" --version)"; fi
expect 0 "$text" "install" install_sh && sed '1d;s/^/        /' "$OUT/logs/$(printf %02d $n).log"
same "$(cd "$pkg/yabridge" && sha256sum ./* | sort)" "$(cd "$target" && sha256sum ./lib* ./yabridge* | sort)" "the files are those of the package"
expect 0 "yabridgectl $version" "yabridgectl knows the version" "$target/yabridgectl" --version
if [ -z "$(ls -d "$HOME"/.vst "$HOME"/.vst3 "$HOME"/.clap 2>/dev/null)" ]; then ok "plugin directories not touched"; else fail "plugin directories touched"; fi
expect 0 'installed already' "installing the same version again" install_sh
[ ! -e "$previous" ] && ok "nothing saved for that" || fail "the same version was saved as the previous one"

expect 0 '' "yabridgectl add" "$target/yabridgectl" add "$plugins"
expect 0 'Finished setting up' "install --sync" install_sh --sync
grep -q 'Warning' "$OUT/logs/$(printf %02d $n).log" && fail "yabridgectl warns:" && cat "$OUT/logs/$(printf %02d $n).log"
load "$version" "new installation"

expect 1 'another one' "another yabridgectl in PATH: note" bash -c "
    mkdir -p '$OUT/bin'; ln -sf /bin/true '$OUT/bin/yabridgectl'; PATH='$OUT/bin':\$PATH '$pkg/install.sh'; echo \"status \$?\"; exit 1"
mkdir -p "$OUT/nowine"
find /usr/bin/ /usr/sbin/ -maxdepth 1 ! -name '*wine*' -not -type d -exec ln -sf -t "$OUT/nowine" {} + 2>/dev/null
expect 0 'Warning: no wine' "no Wine: warning" env -u WINELOADER PATH="$OUT/nowine" "$pkg/install.sh"
expect 0 'is not an executable' "\$WINELOADER that does not exist: note" env WINELOADER=/nonexistent "$pkg/install.sh"
expect 0 "$wine, from \$WINELOADER" "\$WINELOADER is named" env WINELOADER="$wine" PATH="$OUT/nowine" "$pkg/install.sh"

expect 0 'Not touched' "uninstall" install_sh --uninstall --yes
[ ! -e "$target" ] && [ ! -e "$previous" ] && ok "no files left" || fail "files left: $(ls -d "$data"/yabridge* )"

# --- over upstream's release, and back ----------------------------------------------------
tar -C "$data" -xzf "$upstream" || fail "unpacking upstream's release"
echo mine > "$target/notes.txt"
before=$(state "$target") bridged=$(state "$HOME/.vst3")
inode=$(stat -c %i "$target/libyabridge-vst3.so")
expect 1 'Confirm with --yes' "existing yabridge: asks" install_sh
same "$before" "$(state "$target")" "nothing changed without an answer"
LD_PRELOAD=$target/libyabridge-vst2.so sleep 60 & holder=$!
sleep 0.3
expect 1 "sleep (process $holder)" "a program is using yabridge: asks" install_sh
kill $holder; wait $holder 2>/dev/null
expect 0 'Saving the installed yabridge 5.1.1 to' "install over upstream's 5.1.1" install_sh --yes
[ "$inode" != "$(stat -c %i "$target/libyabridge-vst3.so")" ] && ok "files are replaced by a rename" || fail "file was overwritten in place"
same "$bridged" "$(state "$HOME/.vst3")" "bridged plugins not touched"
expect 0 '' "yabridgectl sync" "$target/yabridgectl" sync
load "$version" "after the upgrade"
expect 0 'Restoring yabridge 5.1.1' "--restore" install_sh --restore --yes
same "$before" "$(state "$target")" "the files are those from before"
[ ! -e "$previous" ] && ok "nothing left of the saved copy" || fail "$previous is still there"
expect 1 'not installed by this script' "--uninstall leaves upstream's version alone" install_sh --uninstall --yes
same "$before" "$(state "$target")" "still the files from before"

# --- a file that was changed, and another data directory ------------------------------------
expect 0 '' "install again" install_sh --yes
echo x >> "$target/yabridgectl"
expect 0 'left in place, changed since' "--uninstall leaves a changed file" install_sh --uninstall --yes
# upstream's archive has CHANGELOG.md and README.md next to its programs
[ "$(LC_ALL=C ls -A "$target" | paste -sd' ')" = 'CHANGELOG.md README.md notes.txt yabridgectl' ] \
    && ok "only that and files of others are left" || fail "left: $(ls -A "$target" | paste -sd' ')"
rm -r "$target" "$previous"
expect 0 "$OUT/other data/yabridge" "\$XDG_DATA_HOME with a space" env XDG_DATA_HOME="$OUT/other data" "$pkg/install.sh"
expect 0 '' "yabridgectl there" env XDG_DATA_HOME="$OUT/other data" "$OUT/other data/yabridge/yabridgectl" status
expect 0 '' "uninstall there" env XDG_DATA_HOME="$OUT/other data" "$pkg/install.sh" --uninstall --yes
[ -z "$(ls -A "$OUT/other data")" ] && [ ! -e "$target" ] && ok "no files left" || fail "files left"

# --- another yabridge in the system ------------------------------------------------------------
if [ -f /.dockerenv ] && sudo -n true 2>/dev/null; then
    expect 1 'without sudo' "sudo is refused" sudo "$pkg/install.sh"
    lib=/usr/lib; [ ! -d /usr/lib64 ] || [ -L /usr/lib64 ] || ! command -v rpm >/dev/null || lib=/usr/lib64
    sudo touch /usr/local/bin/yabridge-host.exe
    expect 1 'belong to no package' "files in /usr/local: stops" install_sh
    sudo rm /usr/local/bin/yabridge-host.exe
    root=$OUT/package
    mkdir -p "$root$lib" && touch "$root$lib/libyabridge-chainloader-vst2.so"
    distro_package() {      # builds and installs one with that file
        if command -v dpkg-deb; then
            mkdir "$root/DEBIAN"
            printf 'Package: yabridge-test\nVersion: 1\nArchitecture: all\nMaintainer: x <x@example.org>\nDescription: x\n' > "$root/DEBIAN/control"
            dpkg-deb --build --root-owner-group "$root" "$OUT/test.deb" && sudo dpkg -i "$OUT/test.deb"
        elif command -v pacman; then
            printf 'pkgname = yabridge-test\npkgver = 1-1\npkgdesc = x\nbuilddate = 1\npackager = x\nsize = 0\narch = any\n' > "$root/.PKGINFO"
            tar -C "$root" -czf "$OUT/yabridge-test-1-1-any.pkg.tar.gz" .PKGINFO usr \
                && sudo pacman -U --noconfirm "$OUT/yabridge-test-1-1-any.pkg.tar.gz"
        else
            printf 'Name: yabridge-test\nVersion: 1\nRelease: 1\nSummary: x\nLicense: x\nBuildArch: noarch\n%%description\nx\n%%install\ncp -r %s/. %%{buildroot}\n%%files\n%s/libyabridge-chainloader-vst2.so\n' \
                "$root" "$lib" > "$OUT/test.spec"
            rpmbuild -bb --define "_topdir $OUT/rpm" "$OUT/test.spec" && sudo rpm -i --define '_pkgverify_level none' "$OUT"/rpm/RPMS/noarch/*.rpm      # not signed
        fi
    }
    if command -v dpkg-deb >/dev/null; then command='sudo apt remove yabridge-test' remove='dpkg -r yabridge-test'
    elif command -v pacman >/dev/null; then command='sudo pacman -R yabridge-test' remove='pacman -R --noconfirm yabridge-test'
    else command='sudo dnf remove yabridge-test' remove='rpm -e yabridge-test'; fi
    expect 0 '' "a package of the distribution with yabridge in it" distro_package
    expect 1 "$command" "yabridge of the distribution: stops and names \"$command\"" install_sh
    [ ! -e "$target" ] && ok "nothing installed" || fail "installed anyway"
    # shellcheck disable=SC2086
    sudo $remove >/dev/null 2>&1 || fail "$remove"
    expect 0 '' "installs once the package is gone" install_sh
    expect 0 '' "uninstall" install_sh --uninstall --yes
fi

left=$(find "$HOME" -path "$WINEPREFIX" -prune -o -name '*yabridge*' -print | grep -v -E '/\.(vst|vst3|clap)/|/\.config/yabridgectl')
[ -z "$left" ] && ok "nothing left but what yabridgectl made" || fail "left: $left"

echo "== $fails failure(s), logs: $OUT/logs"
[ "$fails" -eq 0 ]
