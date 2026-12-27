#!/usr/bin/env bash
# shellcheck shell=bash
# shellcheck disable=SC2034 # globals shared with the other sourced modules
#
# rEFInd backend (UEFI).

_refind_entry() {
  local kernel=$1 label=$2 options=$3
  local rel="/distro/$TAG"
  local initrd
  ((WITH_UCODE)) && initrd="$(staged_initrd_name "$kernel")-combined.img" || initrd=$(staged_initrd_name "$kernel")

  printf 'menuentry "%s" {\n' "$(menu_title "$label")"
  printf '    icon /EFI/refind/icons/os_linux.png\n'
  printf '    loader %s/%s\n' "$rel" "$(staged_kernel_name "$kernel")"
  printf '    initrd %s/%s\n' "$rel" "$initrd"
  printf '    options "%s"\n' "$options"
  printf '    graphics on\n'
  printf '}\n'
}

loader_refind_add() {
  ((${UEFI:-0})) || die "rEFInd only works on UEFI systems"
  [[ -n ${ESP:-} ]] || die "rEFInd needs a mounted ESP (use --esp)"
  [[ -d $ESP/EFI/refind ]] ||
    die "rEFInd is not installed on $ESP; use --install-loader or install the refind package"

  stage_kernels_on_esp
  if ((WITH_UCODE)); then
    local kernel
    for kernel in "${ISO_KERNELS[@]}"; do
      stage_combined_initramfs "$STAGE_ESP" "$kernel"
    done
  fi

  local conf="$ESP/EFI/refind/refind.conf" content="" kernel
  for kernel in "${ISO_KERNELS[@]}"; do
    content+=$(_refind_entry "$kernel" "${DISTRO_EDITION:-$kernel}" "$CMDLINE")$'\n'
  done
  if ((LEGACY)); then
    content+=$(_refind_entry "${ISO_KERNELS[0]}" "compatibility mode" "$CMDLINE_LEGACY")$'\n'
  fi
  write_block "$conf" "$TAG" "$content"
}

loader_refind_remove() {
  remove_block "$ESP/EFI/refind/refind.conf" "$TAG"
}

loader_refind_install() {
  need_cmd refind-install refind
  ((${UEFI:-0})) || die "rEFInd only works on UEFI systems"
  [[ -n ${ESP:-} ]] || die "rEFInd needs a mounted ESP (use --esp)"
  run refind-install --yes
}