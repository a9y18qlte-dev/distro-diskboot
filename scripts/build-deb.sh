#!/usr/bin/env bash
#
# Build an apt-installable .deb package for distro-diskboot.
# No root required. Uses dpkg-deb when available, otherwise falls back to
# assembling the ar archive with tar/ar (so it also works on Arch/fedora).
#
# Usage: scripts/build-deb.sh [--outdir DIR]
#
set -Eeuo pipefail

ROOT_DIR=$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd)
OUTDIR="$ROOT_DIR/dist"
VERSION=$(make -s -C "$ROOT_DIR" version)

while (($#)); do
  case $1 in
    --outdir) OUTDIR=${2:?--outdir requires a value}; shift 2 ;;
    --outdir=*) OUTDIR=${1#*=}; shift ;;
    -h | --help)
      printf 'Usage: scripts/build-deb.sh [--outdir DIR]\n'
      exit 0
      ;;
    *) printf 'error: unknown option: %s\n' "$1" >&2; exit 1 ;;
  esac
done

STAGE=$(mktemp -d)
trap 'rm -rf "${STAGE:?}"' EXIT
mkdir -p "$STAGE/pkg/DEBIAN" "$OUTDIR"

make -C "$ROOT_DIR" install PREFIX=/usr DESTDIR="$STAGE/pkg" >/dev/null
sed "s/^Version: .*/Version: $VERSION/" \
  "$ROOT_DIR/packaging/deb/DEBIAN/control" >"$STAGE/pkg/DEBIAN/control"

DEB="$OUTDIR/distro-diskboot_${VERSION}_all.deb"

if command -v dpkg-deb >/dev/null 2>&1; then
  dpkg-deb --build --root-owner-group "$STAGE/pkg" "$DEB" >/dev/null
else
  # Standard .deb without dpkg-deb: debian-binary + control.tar.gz + data.tar.gz
  mkdir -p "$STAGE/deb"
  printf '2.0\n' >"$STAGE/deb/debian-binary"
  ( cd "$STAGE/pkg/DEBIAN" && tar -czf "$STAGE/deb/control.tar.gz" ./control )
  (
    cd "$STAGE/pkg"
    tar --owner=0 --group=0 --numeric-owner -czf "$STAGE/deb/data.tar.gz" \
      --exclude=./DEBIAN .
  )
  ( cd "$STAGE/deb" && ar rcs "$DEB" debian-binary control.tar.gz data.tar.gz )
fi

printf 'Built %s (%s bytes)\n' "$DEB" "$(stat -c %s "$DEB")"
printf 'Install on Debian/Ubuntu/Mint with: sudo apt install ./%s\n' "$(basename "$DEB")"