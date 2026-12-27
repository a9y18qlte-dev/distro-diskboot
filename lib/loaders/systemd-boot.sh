#!/usr/bin/env bash
# shellcheck shell=bash
# shellcheck disable=SC2034 # globals shared with the other sourced modules
#
# systemd-boot backend (UEFI).

_systemd_boot_entry() {
  local file=$1 kernel=$2 suffix=$3 options=$4
  local rel=${STAGE_ESP#"$ESP"}
  local kn=${ISO_STAGE_KERNEL:-vmlinuz-$kernel}
  local ir=${ISO_STAGE_INITRD:-initramfs-$kernel.img}
  local initrd_name
  ((WITH_UCODE)) && initrd_name="$(staged_initrd_name "$kernel")-combined.img" || initrd_name=$(staged_initrd_name "$kernel")

  {
    printf 'title   %s\n' "$(menu_title "$suffix")"
    printf 'linux   %s/%s\n' "$rel" "$kn"
    if ((WITH_UCODE)); then
      local ucode
      for ucode in "${ISO_UCODES[@]}"; do
        printf 'initrd  %s/%s\n' "$rel" "${ucode##*/}"
      done
    fi
    printf 'initrd  %s/%s\n' "$rel" "$initrd_name"
    printf 'options %s\n' "$options"
  } | write_file "$file"
}

loader_systemd_boot_add() {
  ((${UEFI:-0})) || die "systemd-boot only works on UEFI systems"
  [[ -n ${ESP:-} ]] || die "systemd-boot needs a mounted ESP (use --esp)"

  stage_kernels_on_esp
  run install -d "$ESP/loader/entries"

  local kernel entry
  for kernel in "${ISO_KERNELS[@]}"; do
    entry="$ESP/loader/entries/distro-$TAG-$kernel.conf"
    _systemd_boot_entry "$entry" "$kernel" "" "$CMDLINE"
  done

  if ((LEGACY)); then
    entry="$ESP/loader/entries/distro-$TAG-legacy.conf"
    _systemd_boot_entry "$entry" "${ISO_KERNELS[0]}" "legacy, compatibility mode" "$CMDLINE_LEGACY"
  fi
}

loader_systemd_boot_remove() {
  run rm -f "$ESP"/loader/entries/distro-"$TAG"-*.conf
}

loader_systemd_boot_install() {
  need_cmd bootctl systemd
  ((${UEFI:-0})) || die "systemd-boot only works on UEFI systems"
  [[ -n ${ESP:-} ]] || die "systemd-boot needs a mounted ESP (use --esp)"
  run bootctl --esp-path="$ESP" install
}