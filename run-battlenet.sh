#!/usr/bin/env bash
#
# Launch Battle.net with the environment required for the CEF login window.
#
#   WAYLAND_DISPLAY is cleared on purpose: the CEF cross-process GPU surface
#   does not render under Wine's native Wayland driver, but works on
#   X11/XWayland.
#
# Any unrecognised arguments are passed to Battle.net.exe (e.g. CEF flags).
#
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: run-battlenet.sh [options] [--] [Battle.net flags...]

Options:
  --wine PATH     wine binary, build directory, or install prefix
                  (default: $BATTLENET_WINE, then known local builds, then PATH)
  --dir PATH      Battle.net directory (default: $BATTLE_NET_DIR or auto-detect)
  --exe NAME      executable name inside --dir (default: auto-detect)
  --kill          stop stale Battle.net processes before launching
  -h, --help      show this help

Environment:
  BATTLENET_WINE  same as --wine
  BATTLE_NET_DIR  same as --dir
  BATTLENET_EXE   same as --exe
  WINEPREFIX      Wine prefix (default: ~/.wine)

Examples:
  ./run-battlenet.sh
  ./run-battlenet.sh --wine ~/wine-bnet/bin/wine
  ./run-battlenet.sh --kill --disable-gpu-compositing
EOF
}

wine_override="${BATTLENET_WINE:-}"
dir_override="${BATTLE_NET_DIR:-}"
exe_name="${BATTLENET_EXE:-}"
do_kill=0

while [ $# -gt 0 ]; do
    case "$1" in
        --wine)   wine_override="${2:?--wine needs a path}"; shift 2 ;;
        --wine=*) wine_override="${1#--wine=}"; shift ;;
        --dir)    dir_override="${2:?--dir needs a path}"; shift 2 ;;
        --dir=*)  dir_override="${1#--dir=}"; shift ;;
        --exe)    exe_name="${2:?--exe needs a name}"; shift 2 ;;
        --exe=*)  exe_name="${1#--exe=}"; shift ;;
        --kill)   do_kill=1; shift ;;
        -h|--help) usage; exit 0 ;;
        --)       shift; break ;;
        *)        break ;;   # remaining flags go to Battle.net / CEF
    esac
done

resolve_wine() {
    local candidate
    if [ -n "$wine_override" ]; then
        if [ -d "$wine_override" ] && [ -x "$wine_override/wine" ]; then
            printf '%s\n' "$wine_override/wine"; return 0
        fi
        if [ -x "$wine_override" ]; then
            printf '%s\n' "$wine_override"; return 0
        fi
        echo "error: no executable wine at '$wine_override'" >&2
        return 1
    fi
    for candidate in \
        "$HOME/softwares/wine/x86_64-linux-gnu/wine/bin/wine" \
        "$HOME/toolchains_build/wine_build/wine"; do
        if [ -x "$candidate" ]; then
            printf '%s\n' "$candidate"; return 0
        fi
    done
    if command -v wine >/dev/null 2>&1; then
        command -v wine; return 0
    fi
    echo "error: wine not found; use --wine or BATTLENET_WINE" >&2
    return 1
}

wine_bin=$(resolve_wine)

if [ -z "$dir_override" ]; then
    for candidate in \
        "$HOME/softwares/Battle.net" \
        "$HOME/Games/Battle.net" \
        "$HOME/.wine/drive_c/Program Files (x86)/Battle.net"; do
        if [ -d "$candidate" ]; then
            dir_override=$candidate; break
        fi
    done
fi
if [ -z "$dir_override" ] || [ ! -d "$dir_override" ]; then
    echo "error: Battle.net directory not found; use --dir" >&2
    exit 1
fi

if [ -z "$exe_name" ]; then
    if [ -f "$dir_override/Battle.net.exe" ]; then
        exe_name="Battle.net.exe"
    elif [ -f "$dir_override/Battle.net Launcher.exe" ]; then
        exe_name="Battle.net Launcher.exe"
    else
        echo "error: no Battle.net executable in '$dir_override'; use --exe" >&2
        exit 1
    fi
fi
if [ ! -f "$dir_override/$exe_name" ]; then
    echo "error: '$dir_override/$exe_name' does not exist" >&2
    exit 1
fi

if [ "$do_kill" = 1 ]; then
    pkill -x Battle.net.exe 2>/dev/null || true
    pkill -x Agent.exe 2>/dev/null || true
    pkill -f 'battle\.net helper\.exe' 2>/dev/null || true
    sleep 1
fi

if [ -z "${DISPLAY:-}" ]; then
    echo "warning: DISPLAY is unset; Battle.net's CEF UI needs X11/XWayland" >&2
fi

# CEF login surface only renders through the X11 driver.
export WAYLAND_DISPLAY=

export WINEDLLOVERRIDES="locationapi=d;winemenubuilder.exe=d${WINEDLLOVERRIDES:+;$WINEDLLOVERRIDES}"

# Avoid Mesa EGL "failed to create dri2 screen" noise on NVIDIA.
egl_vendor=/usr/share/glvnd/egl_vendor.d/10_nvidia.json
if [ -z "${__EGL_VENDOR_LIBRARY_FILENAMES:-}" ] && [ -f "$egl_vendor" ]; then
    export __EGL_VENDOR_LIBRARY_FILENAMES=$egl_vendor
fi

printf 'wine:      %s (%s)\n' "$wine_bin" "$("$wine_bin" --version 2>/dev/null || echo unknown)"
printf 'directory: %s\n' "$dir_override"
printf 'exe:       %s\n' "$exe_name"
if [ $# -gt 0 ]; then
    printf 'flags:     %s\n' "$*"
fi

cd "$dir_override"
exec "$wine_bin" "./$exe_name" "$@"
