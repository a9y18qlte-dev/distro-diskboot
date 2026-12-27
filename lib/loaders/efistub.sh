#!/usr/bin/env bash
# shellcheck shell=bash
# shellcheck disable=SC2034 # globals shared with the other sourced modules
#
# EFI stub backend (UEFI only).

_efistub_entry() {
  local kernel=$1 label=$2 options=$3
  local dir="\\EFI\\distro\\$TAG"
  local initrd
  ((WITH_UCODE)) && initrd="$(staged_initrd_name "$kernel")-combined.img" || initrd=$(staged_initrd_name "$kernel")

  efi_create_entry "$(menu_title "$label")" "$ESP_DISK" "$ESP_PARTNUM" \
    "$dir\\$(staged_kernel_name "$kernel").efi" \
    "$options initrd=$dir\\$initrd"
}

loader_efistub_add() {
  ((${UEFI:-0})) || die "the EFI stub backend only works on UEFI systems"
  [[ -n ${ESP:-} ]] || die "the EFI stub backend needs a mounted ESP (use --esp)"
  [[ -n ${ESP_DISK:-} && -n ${ESP_PARTNUM:-} ]] ||
    die "cannot determine the ESP disk/partition number"

  local dir="$ESP/EFI/distro/$TAG" kernel
  run install -d "$dir"
  for kernel in "${ISO_KERNELS[@]}"; do
    iso_extract "${ISO_KERNEL_MEMBER[$kernel]}" "$dir/$(staged_kernel_name "$kernel").efi"
    if ((WITH_UCODE)); then
      stage_combined_initramfs "$dir" "$kernel"
    else
      iso_extract "${ISO_INITRAMFS[$kernel]}" "$dir/$(staged_initrd_name "$kernel")"
    fi
    _efistub_entry "$kernel" "${DISTRO_EDITION:-$kernel}" "$CMDLINE"
  done
  if ((LEGACY)); then
    _efistub_entry "${ISO_KERNELS[0]}" "compatibility mode" "$CMDLINE_LEGACY"
  fi
}

loader_efistub_remove() {
  efi_delete_label_prefix "*Live ISO ($TAG"
  run rm -rf "$ESP/EFI/distro/$TAG"
}

loader_efistub_install() {
  need_cmd efibootmgr efibootmgr
}