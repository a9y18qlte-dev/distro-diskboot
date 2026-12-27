#!/usr/bin/env bash
#
# Optional integration test against a real ISO and a real FAT32 partition.
#
# It is read-only: every command runs with --dry-run, so no boot entry, kernel
# or NVRAM entry is written. Root is required because the tool validates the
# mountpoint and the ESP.
#
# Usage:
#   sudo DISTRO_DISKBOOT_ISO=/path/to/distro.iso \
#        DISTRO_DISKBOOT_STORE=/mnt/isostore \
#        tests/integration.sh
#
# Optional:
#   DISTRO_DISKBOOT_ESP=/boot/efi             ESP mountpoint
#   DISTRO_DISKBOOT_LOADERS="grub limine"     only these loaders
#
set -Eeuo pipefail

ROOT_DIR=$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd)
BIN="$ROOT_DIR/bin/distro-diskboot"

ISO=${DISTRO_DISKBOOT_ISO:-}
STORE=${DISTRO_DISKBOOT_STORE:-}
ESP=${DISTRO_DISKBOOT_ESP:-}
LOADERS=${DISTRO_DISKBOOT_LOADERS:-"systemd-boot grub limine refind efistub"}

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

((EUID == 0)) || die "run this test as root (sudo ...)"
[[ -n $ISO ]] || die "set DISTRO_DISKBOOT_ISO=/path/to/distro.iso"
[[ -f $ISO ]] || die "ISO not found: $ISO"
[[ -n $STORE ]] || die "set DISTRO_DISKBOOT_STORE=/mnt/your-fat32-partition"
mountpoint -q "$STORE" || die "store is not a mountpoint: $STORE"
[[ $(findmnt -no FSTYPE --target "$STORE") == vfat ]] ||
  die "store is not vfat: $STORE"

PASS=0
FAIL=0

ok() {
  PASS=$((PASS + 1))
  printf 'ok   - %s\n' "$1"
}

not_ok() {
  FAIL=$((FAIL + 1))
  printf 'FAIL - %s\n' "$1"
}

run_dry() {
  local loader=$1
  shift
  local -a extra=()
  if [[ -n $ESP ]]; then
    extra=(--esp "$ESP")
  fi
  "$BIN" add "$loader" --iso "$ISO" --store "$STORE" --dry-run --yes \
    "${extra[@]}" "$@" 2>&1
}

printf 'ISO   : %s\n' "$ISO"
printf 'Store : %s (%s)\n' "$STORE" "$(findmnt -no SOURCE --target "$STORE")"
printf 'ESP   : %s\n\n' "${ESP:-auto}"

# Detection must work before anything else.
if "$BIN" detect >/dev/null 2>&1; then
  ok "detect runs against the real system"
else
  not_ok "detect runs against the real system"
fi

for loader in $LOADERS; do
  if output=$(run_dry "$loader"); then
    ok "dry-run add $loader"
  else
    not_ok "dry-run add $loader"
    printf '%s\n' "$output" | sed 's/^/     /' >&2
    continue
  fi

  case $loader in
    grub)
      # shellcheck disable=SC2016 # literal GRUB syntax
      if [[ $output == *'loopback loop $isofile'* ]]; then
        ok "grub entry uses loopback"
      else
        not_ok "grub entry uses loopback"
      fi
      ;;
    systemd-boot | refind | efistub)
      if [[ $output == *"iso-scan/filename=/distro/"* ]]; then
        ok "$loader entry has iso-scan/filename"
      else
        not_ok "$loader entry has iso-scan/filename"
      fi
      ;;
    limine)
      if [[ $output == *"uuid("* ]]; then
        ok "limine entry uses uuid()"
      else
        not_ok "limine entry uses uuid()"
      fi
      ;;
  esac
done

# The ISO must be a real Linux live ISO (archiso, casper or dracut).
if output=$(run_dry grub 2>&1); then
  if [[ $output == *"Distro"* && $output == *"Cmdline"* ]]; then
    ok "ISO layout is detected in the real ISO"
  else
    not_ok "ISO layout is detected in the real ISO"
  fi
fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
((FAIL == 0))
