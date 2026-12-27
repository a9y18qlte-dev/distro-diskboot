#!/usr/bin/env bash
# shellcheck shell=bash
# shellcheck disable=SC2034 # globals shared with the other sourced modules
#
# Limine backend (UEFI and BIOS).

limine_fat_partition() {
  if [[ -n ${ESP:-} ]]; then printf '%s' "$ESP"; else printf '%s' "$STORE"; fi
}

limine_conf_file() {
  local -a candidates=()
  local file
  [[ -n ${ESP:-} ]] && candidates+=("$ESP/limine.conf" "$ESP/EFI/limine/limine.conf")
  [[ -n ${BOOT:-} ]] && candidates+=("$BOOT/limine.conf" "$BOOT/limine/limine.conf")
  [[ -n ${STORE:-} ]] && candidates+=("$STORE/limine.conf")
  for file in "${candidates[@]}"; do
    [[ -f $file ]] && { printf '%s' "$file"; return 0; }
  done
  printf '%s/limine.conf' "$(limine_fat_partition)"
}

_limine_entry() {
  local kernel=$1 label=$2 options=$3
  local base="uuid(${STORE_UUID}):/distro/$TAG"
  local member

  printf '/%s\n' "$(menu_title "$label")"
  printf '    protocol: linux\n'
  printf '    path: %s/%s\n' "$base" "$(staged_kernel_name "$kernel")"
  printf '    cmdline: %s\n' "$options"
  if ((WITH_UCODE)); then
    for member in "${ISO_UCODES[@]}"; do
      printf '    module_path: %s/%s\n' "$base" "${member##*/}"
    done
  fi
  printf '    module_path: %s/%s\n' "$base" "$(staged_initrd_name "$kernel")"
}

loader_limine_add() {
  stage_kernels_on_store

  local conf content="" kernel
  conf=$(limine_conf_file)
  if [[ ! -f $conf ]]; then
    printf 'timeout: %s\ndefault_entry: 1\n' "$TIMEOUT" | write_file "$conf"
  fi
  for kernel in "${ISO_KERNELS[@]}"; do
    content+=$(_limine_entry "$kernel" "${DISTRO_EDITION:-$kernel}" "$CMDLINE")$'\n'
  done
  if ((LEGACY)); then
    content+=$(_limine_entry "${ISO_KERNELS[0]}" "compatibility mode" "$CMDLINE_LEGACY")$'\n'
  fi
  write_block "$conf" "$TAG" "$content"
}

loader_limine_remove() {
  local conf
  conf=$(limine_conf_file)
  remove_block "$conf" "$TAG"
}

loader_limine_install() {
  local share=${LIMINE_SHARE_DIR:-/usr/share/limine}
  local fat
  fat=$(limine_fat_partition)
  if ((${UEFI:-0})); then
    [[ -n ${ESP:-} ]] || die "UEFI Limine needs a mounted ESP (use --esp)"
    [[ -f $share/BOOTX64.EFI ]] || die "missing $share/BOOTX64.EFI; reinstall the limine package"
    run install -d "$ESP/EFI/limine"
    run install -Dm644 "$share/BOOTX64.EFI" "$ESP/EFI/limine/BOOTX64.EFI"
    efi_create_entry "${LOADER_ID:-Distro} Limine" "$ESP_DISK" "$ESP_PARTNUM" \
      '\EFI\limine\BOOTX64.EFI'
  else
    [[ -f $share/limine-bios.sys ]] || die "missing $share/limine-bios.sys; reinstall the limine package"
    [[ -n ${DISK:-} ]] || die "cannot determine the disk for 'limine bios-install' (use --disk)"
    run install -Dm644 "$share/limine-bios.sys" "$fat/limine-bios.sys"
    run limine bios-install "$DISK"
  fi
}