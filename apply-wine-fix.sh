#!/usr/bin/env bash
#
# Apply the Wine patches for the Battle.net CEF login fix.
#
set -euo pipefail

script_dir=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
patch_dir=$script_dir/patches
use_3way=0

usage() {
    cat <<'EOF'
Usage: apply-wine-fix.sh [-3|--3way] /path/to/wine-source

Applies patches/*.patch (71 commits, derived from Wine 11.23) to a Wine tree.

  -3, --3way   pass -3 to "git am" (three-way merge on conflicts)
  -h, --help   show this help

The patches include the generated server protocol headers and configure, so
no autoconf/make_requests run is required when applying to the base revision.
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        -3|--3way) use_3way=1; shift ;;
        -h|--help) usage; exit 0 ;;
        --) shift; break ;;
        -*) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
        *) break ;;
    esac
done

if [ $# -ne 1 ]; then
    usage >&2
    exit 2
fi
src=${1%/}

if [ ! -f "$src/configure.ac" ] || [ ! -f "$src/server/protocol.def" ]; then
    echo "error: '$src' does not look like a Wine source tree" >&2
    exit 1
fi
if [ ! -d "$patch_dir" ] || ! compgen -G "$patch_dir/*.patch" >/dev/null; then
    echo "error: no patches found in '$patch_dir'" >&2
    exit 1
fi

cd "$src"

if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    if [ -n "$(git status --porcelain)" ]; then
        echo "error: '$src' has uncommitted changes; commit or stash them first" >&2
        exit 1
    fi
    am_args=()
    [ "$use_3way" = 1 ] && am_args+=(-3)
    git am "${am_args[@]}" "$patch_dir"/*.patch
    echo
    echo "Applied $(compgen -G "$patch_dir/*.patch" | wc -l) patches to $src"
    echo "Next:"
    echo "  mkdir -p ../wine-bnet-build && cd ../wine-bnet-build"
    echo "  ../$(basename "$src")/configure --enable-archs=x86_64,i386 --disable-nls --disable-werror --prefix=\"\$HOME/wine-bnet\""
    echo "  make -j\"\$(nproc)\" && make install"
else
    for p in "$patch_dir"/*.patch; do
        echo "applying $(basename "$p")"
        patch -p1 --forward --batch < "$p"
    done
    echo
    echo "Applied $(compgen -G "$patch_dir/*.patch" | wc -l) patches to $src (non-git tree)"
fi
