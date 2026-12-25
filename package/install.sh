#!/bin/bash
# install.sh - install the yabridge binary package for the current user
#
#   ./install.sh               install into ~/.local/share/yabridge
#   ./install.sh --sync        the same, then set up the plugins with "yabridgectl sync"
#   ./install.sh --restore     bring back the yabridge that was there before
#   ./install.sh --uninstall   remove what this script installed
#
# Run it as the user who runs the DAW, never with sudo: nothing is written outside
# that user's home directory. $XDG_DATA_HOME takes the place of ~/.local/share.
#
#   --yes        do not ask
#   --dry-run    show what would be done and change nothing
#   --help       this text
#
# A yabridge that is already there is saved to ~/.local/share/yabridge-previous,
# from where --restore takes it. The plugin directories (~/.vst, ~/.vst3, ~/.clap)
# are only touched by yabridgectl, and only with --sync.
#
# Exit status: 0 done, 1 failed or nothing done.

set -eu
here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)

say()  { printf '%s\n' "$*"; }
die()  { printf 'install.sh: %s\n' "$*" >&2; exit 1; }
usage() { sed -n '2,/^$/{s/^# \{0,1\}//;p}' "$0"; }

action=install sync='' yes='' dry=''
for arg in "$@"; do
    case $arg in
        --restore|--uninstall)
            [ "$action" = install ] || die "--restore and --uninstall exclude each other"
            action=${arg#--} ;;
        --sync) sync=1 ;;
        --yes) yes=1 ;;
        --dry-run) dry=1 ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $arg (see --help)" ;;
    esac
done
[ -z "$sync" ] || [ "$action" != uninstall ] || die "--sync and --uninstall exclude each other"

[ "$(uname -m)" = x86_64 ] || die "this package is for x86_64"
[ "$(id -u)" != 0 ] || die "run it as the user who runs the DAW, without sudo"
[ -n "${HOME-}" ] && [ -d "$HOME" ] || die "\$HOME is not a directory"

files=(libyabridge-{clap,vst2,vst3}.so libyabridge-chainloader-{clap,vst2,vst3}.so
       yabridge-host.exe yabridge-host.exe.so yabridge-host-32.exe yabridge-host-32.exe.so yabridgectl)
data=${XDG_DATA_HOME:-$HOME/.local/share}
case $data in /*) ;; *) data=$HOME/.local/share ;; esac      # what the XDG specification says about relative paths
target=$data/yabridge
[ ! -L "$target" ] || target=$(readlink -f "$target")
previous=$data/yabridge-previous
list=INSTALLED.txt                  # version and checksums of what this script installed
version=$(cat "$here/VERSION" 2>/dev/null || true)

# --- helpers -------------------------------------------------------------------------

confirm() {     # confirm <question>
    [ -z "$yes$dry" ] || return 0
    [ -t 0 ] || die "$1 Confirm with --yes."
    local answer
    read -r -p "$1 [y/N] " answer
    case $answer in [yY]*) ;; *) die "nothing changed" ;; esac
}

# The files of a yabridge installation in a directory, older ones included. Other
# files that may lie there are left alone.
yabridge_files() {
    [ -d "$1" ] || return 0
    find "$1/" -maxdepth 1 \( -type f -o -type l \) \( -name 'libyabridge*.so' -o -name 'yabridge-*.exe' \
        -o -name 'yabridge-*.exe.so' -o -name yabridgectl -o -name "$list" \) -printf '%f\n' | sort
}

version_in() {      # version_in <directory>, for messages
    local v=''
    if [ -f "$1/$list" ]; then v=$(head -1 "$1/$list")
    elif [ -f "$1/libyabridge-vst2.so" ]; then
        # A string of its own in the library
        v=$(grep -azoxE '[0-9]+\.[0-9]+\.[0-9]+(-giang17[.0-9]*)?(-[0-9]+-g[0-9a-f]{7,})?' "$1/libyabridge-vst2.so" \
            | tr '\0' '\n' | head -1 || true)
    fi
    printf '%s' "${v:-of unknown version}"
}

run() { if [ -n "$dry" ]; then say "  would run: $*"; else "$@"; fi; }

# put <source> <directory>: through a new file and a rename. A DAW that has the old
# file mapped keeps it until it is restarted.
put() {
    local name; name=$(basename "$1")
    if [ -n "$dry" ]; then say "  would write: $2/$name"; return 0; fi
    rm -f "${2:?}/.${name:?}.new"
    cp -a "$1" "$2/.$name.new" && mv -fT "$2/.$name.new" "$2/$name" || die "cannot write to $2"
}
drop() {            # drop <directory> <file name>
    if [ ! -e "$1/$2" ] && [ ! -L "$1/$2" ]; then return 0; fi
    if [ -n "$dry" ]; then say "  would remove: $1/$2"; return 0; fi
    rm -f "${1:?}/${2:?}"
}

drop_previous() {
    [ -d "$previous" ] || return 0
    local f
    for f in $(yabridge_files "$previous"); do drop "$previous" "$f"; done
    [ -n "$dry" ] || rmdir "$previous" 2>/dev/null || say "Note: $previous has other files and stays"
}

# Programs of this user that have a file of the installation open, as DAWs with
# bridged plugins do. The new library would then meet an old plugin host or vice versa.
in_use() {
    local map pid
    for map in /proc/[0-9]*/maps; do
        grep -qsF "$target/" "$map" 2>/dev/null || continue
        pid=${map#/proc/}; pid=${pid%/maps}
        say "  $(cat "/proc/$pid/comm" 2>/dev/null || echo '?') (process $pid)"
    done
}
check_in_use() {
    local users; users=$(in_use)
    [ -n "$users" ] || return 0
    say "These programs are using yabridge. Close them first:"
    say "$users"
    confirm "Continue anyway?"
}

# --- another yabridge on this system ---------------------------------------------------

# The distribution package a file belongs to, if there is one
owner_of() {
    local f; f=$(readlink -f "$1")
    if command -v dpkg-query >/dev/null; then
        { dpkg-query -S "$1" || dpkg-query -S "$f"; } 2>/dev/null | cut -d: -f1
    elif command -v pacman >/dev/null; then pacman -Qqo "$f" 2>/dev/null
    elif command -v rpm >/dev/null; then rpm -qf --qf '%{NAME}\n' "$f" 2>/dev/null | grep -v ' '
    fi | sort -u | head -1 || true
}
remove_command() {
    if command -v apt-get >/dev/null; then echo "sudo apt remove $*"
    elif command -v dnf >/dev/null; then echo "sudo dnf remove $*"
    elif command -v zypper >/dev/null; then echo "sudo zypper remove $*"
    elif command -v pacman >/dev/null; then echo "sudo pacman -R $*"
    else echo "remove $*"; fi
}

# yabridge and yabridgectl look in the system directories and in $PATH before they
# look in ~/.local/share/yabridge, so another copy there would be used instead of
# this one, or together with it.
check_other_copies() {
    local d f found=() seen=' ' pkg packages=' ' loose=() dirs
    IFS=: read -r -a dirs <<<"/usr/lib:/usr/lib/x86_64-linux-gnu:/usr/lib64:/usr/local/lib:/usr/local/lib/x86_64-linux-gnu:/usr/local/lib64:/usr/bin:/usr/local/bin:${PATH-}"
    for d in "${dirs[@]}"; do
        [ -n "$d" ] && [ -d "$d" ] || continue
        d=$(readlink -f "$d")
        case $seen in *" $d "*) continue ;; esac
        seen="$seen$d "
        [ "$d" != "$(readlink -m "$target")" ] || continue
        for f in "$d"/libyabridge*.so "$d"/yabridge-host.exe "$d"/yabridge-host-32.exe; do
            if [ -e "$f" ]; then found+=("$f"); fi
        done
    done
    [ ${#found[@]} -gt 0 ] || return 0
    for f in "${found[@]}"; do
        pkg=$(owner_of "$f")
        if [ -z "$pkg" ]; then loose+=("$f")
        else case $packages in *" $pkg "*) ;; *) packages="$packages$pkg " ;; esac; fi
    done
    say "There is another yabridge on this system, which would be used instead of this one:"
    printf '  %s\n' "${found[@]}"
    if [ "$packages" != ' ' ]; then
        # shellcheck disable=SC2086
        say "It belongs to the distribution. Remove it, then run this script again:" \
            $'\n'" $(remove_command $packages)"
        say "The plugins that are set up and the settings of yabridgectl stay."
    fi
    [ ${#loose[@]} -eq 0 ] || say "Files that belong to no package have to be removed by hand."
    die "nothing changed"
}

# --- the Wine yabridge will run ----------------------------------------------------------

# yabridge-host.exe runs $WINELOADER if that is an executable, otherwise "wine" from
# $PATH. The DAW's environment counts, which may differ from that of this shell.
report_wine() {
    local wine='' from='' v='' root d dir64='' dir32='' missing
    if [ -n "${WINELOADER-}" ] && [ -x "$WINELOADER" ]; then wine=$WINELOADER from="from \$WINELOADER"
    else
        [ -z "${WINELOADER-}" ] || say "Note: \$WINELOADER ($WINELOADER) is not an executable, yabridge ignores it"
        wine=$(command -v wine || true) from="from \$PATH"
    fi
    if [ -z "$wine" ]; then
        say "  Wine:      none"
        say "Warning: no wine in \$PATH and no \$WINELOADER. yabridge needs Wine to run the plugins."
        return 0
    fi
    v=$(timeout 20 "$wine" --version 2>/dev/null | head -1 || true)
    say "  Wine:      $wine, $from (${v:-does not tell its version})"

    # <Wine>/lib/wine (WineHQ, Arch, a build of one's own), lib64 (Fedora) or
    # lib/<triplet> (Debian, Ubuntu, where the program may be lib/wine/wine itself)
    root=$(dirname "$(dirname "$(readlink -f "$wine")")")
    for d in "$root"/lib{,64,32}/wine "$root"/lib64/wine-wow64/wine "$root"/lib/{x86_64,i386}-linux-gnu/wine \
             "$root"/{x86_64,i386}-linux-gnu/wine; do
        [ ! -f "$d/x86_64-unix/ntdll.so" ] || dir64=$d
        [ ! -f "$d/i386-unix/ntdll.so" ] || dir32=$d
    done
    if [ -n "$dir32" ]; then
        missing=$(missing_libraries yabridge-host-32.exe.so)
        [ -z "$missing" ] || say "Warning: 32-bit plugins will not work, these 32-bit libraries are missing: $missing"
    elif [ -n "$dir64" ]; then
        say "Note: this Wine has no 32-bit Unix part (i386-unix), so 32-bit plugins will not work with yabridge."
        say "      64-bit plugins are not affected."
    else
        say "Note: cannot tell whether this Wine can run 32-bit plugins"
    fi
    missing=$(missing_libraries yabridge-host.exe.so)
    [ -z "$missing" ] || say "Warning: these libraries are missing: $missing"
}
missing_libraries() {
    local out
    if out=$(LC_ALL=C ldd "$here/yabridge/$1" 2>&1); then
        printf '%s\n' "$out" | awk '/not found/ {printf "%s%s", s, $1; s=", "}'
    else echo "all of them, the C library included"; fi
}

# --- what comes after ------------------------------------------------------------------------

config=${XDG_CONFIG_HOME:-$HOME/.config}/yabridgectl/config.toml
finish() {
    local ctl=$target/yabridgectl other home
    home=$(sed -n "s/^yabridge_home *= *[\"']\(.*\)[\"'].*/\1/p" "$config" 2>/dev/null | head -1 || true)
    if [ -n "$home" ] && [ "$(readlink -m "$home")" != "$(readlink -m "$target")" ]; then
        say "Warning: yabridgectl is set to the yabridge in $home."
        say "         To use this one: $ctl set --path-auto"
    fi
    other=$(command -v yabridgectl || true)
    if [ -n "$other" ] && [ "$(readlink -f "$other")" != "$(readlink -m "$ctl")" ]; then
        say "Note: \"yabridgectl\" in this shell is another one, $other. The one of this package is $ctl"
    fi
    if [ -n "$sync" ]; then
        say "Setting up the plugins"
        run "$ctl" sync || die "yabridge is in place, but \"yabridgectl sync\" failed"
        return 0
    fi
    say
    if [ -f "$config" ] && ! grep -qs '^plugin_dirs *= *\[ *\]' "$config"; then
        say "To set up your plugins with this version:"
    else
        say "Next, tell yabridgectl where the Windows plugins are, and set them up, for example:"
        say "  $ctl add ~/.wine/drive_c/Program\\ Files/Common\\ Files/VST3"
    fi
    say "  $ctl sync"
}

# --- install -----------------------------------------------------------------------------------

do_install() {
    local f old same=1
    for f in "${files[@]}"; do
        [ -f "$here/yabridge/$f" ] || die "$f is not next to this script. It belongs to the binary package (yabridge-<version>-x86_64.tar.xz)"
        cmp -s "$here/yabridge/$f" "$target/$f" || same=''
    done
    [ -n "$version" ] || die "no VERSION next to this script"
    say "yabridge $version"
    say "  Directory: $target"
    check_other_copies
    report_wine
    old=$(yabridge_files "$target")
    if [ -n "$same" ]; then
        say "This version is installed already."
    else
        check_in_use
        if [ -n "$old" ]; then
            confirm "Replace the installed yabridge $(version_in "$target")?"
            say "Saving the installed yabridge $(version_in "$target") to $previous"
            save_previous
        fi
        say "Copying yabridge"
        run mkdir -p "$target" || die "cannot create $target"
        for f in "${files[@]}"; do put "$here/yabridge/$f" "$target"; done
        for f in $old; do       # of an older version, saved above
            case " ${files[*]} $list " in *" $f "*) ;; *) drop "$target" "$f" ;; esac
        done
    fi
    if [ -z "$dry" ]; then
        { echo "$version"; (cd "$target" && sha256sum "${files[@]}"); } > "$target/.$list.new" \
            && mv -f "$target/.$list.new" "$target/$list" || die "cannot write $target/$list"
    fi
    finish
}

save_previous() {
    local f new=$previous.new
    if [ -n "$dry" ]; then say "  would copy: $target -> $previous"; return 0; fi
    mkdir -p "$new" || die "cannot create $new"
    for f in $(yabridge_files "$new"); do drop "$new" "$f"; done      # of an interrupted run
    for f in $(yabridge_files "$target"); do cp -a "$target/$f" "$new/" || die "cannot save $f to $new"; done
    drop_previous
    [ ! -e "$previous" ] || die "$previous is in the way"
    mv "$new" "$previous"
}

# --- restore and uninstall --------------------------------------------------------------------------

do_restore() {
    local f saved
    saved=$(yabridge_files "$previous")
    [ -n "$saved" ] || die "no earlier yabridge in $previous"
    say "Restoring yabridge $(version_in "$previous") from $previous"
    say "  Directory: $target"
    check_in_use
    [ -z "$(yabridge_files "$target")" ] || confirm "Replace the installed yabridge $(version_in "$target")?"
    run mkdir -p "$target"
    for f in $saved; do put "$previous/$f" "$target"; done
    for f in $(yabridge_files "$target"); do
        [ -e "$previous/$f" ] || [ -L "$previous/$f" ] || drop "$target" "$f"
    done
    drop_previous
    finish
}

do_uninstall() {
    local f sum d left=()
    [ -f "$target/$list" ] || die "the yabridge in $target was not installed by this script"
    say "Removing yabridge $(version_in "$target") from $target"
    check_in_use
    confirm "Remove it?"
    while read -r sum f; do
        [ -e "$target/$f" ] || continue
        if [ "$(sha256sum < "$target/$f" | cut -d' ' -f1)" = "$sum" ]; then drop "$target" "$f"
        else say "  left in place, changed since: $target/$f"; fi
    done < <(tail -n +2 "$target/$list")
    drop "$target" "$list"
    [ -n "$dry" ] || rmdir "$target" 2>/dev/null || say "Note: $target has other files and stays"
    if [ -n "$(yabridge_files "$previous")" ]; then
        say "The yabridge $(version_in "$previous") from before is still in $previous; --restore brings it back."
    fi
    for d in "$HOME"/.vst/yabridge "$HOME"/.vst3/yabridge "$HOME"/.clap/yabridge "$(dirname "$config")"; do
        [ ! -d "$d" ] || left+=("$d")
    done
    if [ ${#left[@]} -gt 0 ]; then
        say "Not touched, made by yabridgectl. Without yabridge these can be deleted:"
        printf '  %s\n' "${left[@]}"
    fi
}

"do_$action"
[ -z "$dry" ] || say "Nothing was changed (--dry-run)."
