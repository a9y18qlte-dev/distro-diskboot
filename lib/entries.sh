#!/usr/bin/env bash
# shellcheck shell=bash
# shellcheck disable=SC2034 # globals shared with the other sourced modules
#
# Shared entry helpers: marked blocks for text configs, kernel staging and
# UEFI NVRAM management. Works with archiso (multiple kernels), casper and
# dracut (single staged kernel/initrd).

block_begin() { printf '# BEGIN distro-diskboot: %s' "$1"; }
block_end() { printf '# END distro-diskboot: %s' "$1"; }

remove_block() {
  local file=$1 tag=$2
  [[ -f $file ]] || return 0
  if ((DRY_RUN)); then
    info "would remove block '$tag' from $file"
    return 0
  fi
  local tmp
  tmp=$(mktemp)
  awk -v b="$(block_begin "$tag")" -v e="$(block_end "$tag")" '
    $0 == b { skip = 1; next }
    $0 == e { skip = 0; next }
    !skip { print }
  ' "$file" >"$tmp"
  cat "$tmp" >"$file"
  rm -f "$tmp"
}

write_block() {
  local file=$1 tag=$2 content=$3
  if ((DRY_RUN)); then
    info "would update $file (block '$tag'):"
    printf '%s\n' "$content" | sed 's/^/    /' >&2
    return 0
  fi
  install -d "$(dirname "$file")"
  remove_block "$file" "$tag"
  {
    if [[ -s $file ]]; then
      printf '\n'
    fi
    printf '%s\n' "$(block_begin "$tag")"
    printf '%s\n' "$content"
    printf '%s\n' "$(block_end "$tag")"
  } >>"$file"
}

staged_kernel_name() {
  if [[ -n ${ISO_STAGE_KERNEL:-} ]]; then
    printf '%s' "$ISO_STAGE_KERNEL"
  else
    printf 'vmlinuz-%s' "$1"
  fi
}

staged_initrd_name() {
  if [[ -n ${ISO_STAGE_INITRD:-} ]]; then
    printf '%s' "$ISO_STAGE_INITRD"
  else
    printf 'initramfs-%s.img' "$1"
  fi
}

stage_kernels_to() {
  local dir=$1 kernel member
  run install -d "$dir"
  for kernel in "${ISO_KERNELS[@]}"; do
    stage_member "${ISO_KERNEL_MEMBER[$kernel]}" "$dir/$(staged_kernel_name "$kernel")"
    stage_member "${ISO_INITRAMFS[$kernel]}" "$dir/$(staged_initrd_name "$kernel")"
  done
  if ((WITH_UCODE)); then
    for member in "${ISO_UCODES[@]}"; do
      stage_member "$member" "$dir/${member##*/}"
    done
  fi
}

stage_member() {
  local member=$1 dest=$2
  if [[ -s $dest ]]; then
    debug "already staged: $dest"
    return 0
  fi
  iso_extract "$member" "$dest"
}

stage_kernels_on_esp() {
  STAGE_ESP="$ESP/distro/$TAG"
  stage_kernels_to "$STAGE_ESP"
}

stage_kernels_on_store() {
  STAGE_STORE="$STORE/distro/$TAG"
  stage_kernels_to "$STAGE_STORE"
}

estimate_esp_staging() {
  local listing total
  listing=$(bsdtar -tvf "${ISO_INSPECT_FILE:-$ISO_FILE}" 2>/dev/null || true)
  total=$(printf '%s\n' "$listing" | awk '
    { members[$NF] = $5 }
    END {
      for (m in members) {
        if (m ~ /(^|\/)(vmlinuz|linux)(\-|$)/ || m ~ /(^|\/)(initrd|initramfs)/ || m ~ /(^|\/)(amd|intel)-ucode\.img$/)
          sum += members[m]
      }
      print sum + 0
    }')
  printf '%s' "$total"
}

# stage_combined_initramfs DIR KERNEL - microcode followed by the initramfs.
# Used by loaders that only accept one initrd path (rEFInd, EFI stub).
stage_combined_initramfs() {
  local dir=$1 kernel=$2
  local out
  out="$dir/$(staged_initrd_name "$kernel")-combined.img"
  [[ -s $out ]] && return 0
  if ((DRY_RUN)); then
    info "would combine microcode and initramfs into $out"
    return 0
  fi
  local tmp
  tmp=$(mktemp -d)
  local -a files=()
  local member
  for member in "${ISO_UCODES[@]}"; do
    iso_extract "$member" "$tmp/${member##*/}"
    files+=("$tmp/${member##*/}")
  done
  iso_extract "${ISO_INITRAMFS[$kernel]}" "$tmp/initramfs"
  files+=("$tmp/initramfs")
  cat "${files[@]}" >"$out"
  rm -rf "$tmp"
}

efi_entries_with_prefix() {
  local prefix=$1
  command -v efibootmgr >/dev/null 2>&1 || return 0
  efibootmgr 2>/dev/null | awk -v p="$prefix" '
    /^Boot[0-9A-Fa-f]+/ {
      num = substr($1, 5)
      sub(/\*$/, "", num)
      line = $0
      sub(/^Boot[0-9A-Fa-f]+\*?[ \t]+/, "", line)
      if (substr(p, 1, 1) == "*") {
        q = substr(p, 2)
        if (index(line, q) > 0) print num "\t" line
      } else if (index(line, p) == 1) {
        print num "\t" line
      }
    }'
}

efi_delete_label_prefix() {
  local prefix=$1
  [[ -n $prefix ]] || return 0
  local num label
  while IFS=$'\t' read -r num label; do
    [[ -n $num ]] || continue
    debug "deleting UEFI entry $num ($label)"
    run efibootmgr --quiet --delete-bootnum --bootnum "$num"
  done < <(efi_entries_with_prefix "$prefix")
}

efi_create_entry() {
  local label=$1 disk=$2 part=$3 loader=$4 options=${5:-}
  [[ -n $disk ]] || die "cannot determine the disk that holds the ESP"
  [[ -n $part ]] || die "cannot determine the ESP partition number"
  need_cmd efibootmgr efibootmgr
  efi_delete_label_prefix "$label"
  if [[ -n $options ]]; then
    run efibootmgr --create --disk "$disk" --part "$part" \
      --label "$label" --loader "$loader" --unicode "$options"
  else
    run efibootmgr --create --disk "$disk" --part "$part" \
      --label "$label" --loader "$loader" --unicode
  fi
}

menu_title() {
  printf '%s Live ISO (%s' "${DISTRO_TITLE:-Linux}" "$TAG"
  [[ -n ${1:-} ]] && printf ', %s' "$1"
  printf ')'
}