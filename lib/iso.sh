#!/usr/bin/env bash
# shellcheck shell=bash
# shellcheck disable=SC2034 # globals shared with the other sourced modules
#
# ISO handling: download, checksum verification, volume ID and content
# inspection for archiso, casper and Fedora dracut/live ISOs.

require_archive_tool() {
  need_cmd bsdtar libarchive
}

iso_size() { stat -c %s -- "$1"; }

remote_size() {
  local url=$1 size
  size=$(curl -fsIL -- "$url" 2>/dev/null |
    awk 'BEGIN {IGNORECASE = 1} /^content-length:/ {gsub(/\r/, "", $2); value = $2} END {print value}')
  printf '%s' "${size:-0}"
}

iso_download() {
  local url=$1 dest=$2
  local -a curl_args=(-fL --progress-bar --retry 3 --retry-delay 2 -o "$dest" "$url")
  run install -d "$(dirname "$dest")"
  info "downloading $url"
  if ((DRY_RUN)); then
    run curl "${curl_args[@]}"
    return 0
  fi
  local part="$dest.part"
  curl_args=(-fL --progress-bar --retry 3 --retry-delay 2 -o "$part" "$url")
  if ! curl "${curl_args[@]}"; then
    rm -f "$part"
    die "download failed: $url"
  fi
  mv -f "$part" "$dest"
}

iso_sha256() { sha256sum -- "$1" | awk '{print $1}'; }

# iso_verify FILE ISO_URL - compares against the profile's published checksum file.
iso_verify() {
  local file=$1 url=$2 name=${2##*/} sums expected actual
  sums=$(profile_fetch "${CHECKSUM_URL:-$(profile_checksum_url "$url")}") ||
    die "could not download the checksum file for $url"
  expected=$(profile_checksum_expected "$sums" "$name")
  [[ -n $expected ]] || die "no checksum for $name in the published checksum file"
  actual=$(iso_sha256 "$file")
  if [[ $expected != "$actual" ]]; then
    rm -f -- "$file"
    die "checksum mismatch for $url (expected $expected, got $actual); the download was deleted, retry or use another --mirror"
  fi
  success "checksum verified: $actual"
}

iso_member_exists() {
  grep -qxF -- "$1" <<<"${ISO_LISTING:-}"
}

# Reads the ISO9660 volume identifier (used by Fedora's CDLABEL=).
iso_volume_id() {
  local file=$1
  dd if="$file" bs=1 skip=32808 count=32 status=none 2>/dev/null |
    tr -d '\000' | sed 's/[[:space:]]*$//'
}

iso_inspect() {
  local file=$1
  ISO_FILE=$file
  ISO_LISTING=$(bsdtar -tf "$ISO_FILE" 2>/dev/null) ||
    die "cannot read $ISO_FILE with bsdtar (is it a valid ISO?)"
  ISO_VOLID=$(iso_volume_id "$file")
  profile_detect_from_iso
  profile_inspect_iso
  debug "ISO volume ID: ${ISO_VOLID:-unknown}"
}

iso_extract() {
  local member=$1 dest=$2 tmp
  if ((DRY_RUN)); then
    info "would extract $member to $dest"
    return 0
  fi
  install -d "$(dirname "$dest")"
  tmp=$(mktemp "$(dirname "$dest")/.extract.XXXXXX")
  if ! bsdtar -xOf "$ISO_FILE" "$member" >"$tmp"; then
    rm -f "$tmp"
    die "failed to extract $member from $ISO_FILE"
  fi
  mv -f "$tmp" "$dest"
}

check_store_space() {
  local bytes=$1
  local margin=$((64 * 1024 * 1024))
  if [[ ${STORE_AVAIL:-0} -gt 0 ]] && ((bytes + margin > STORE_AVAIL)); then
    die "not enough space on $STORE: need $(human_size $((bytes + margin))), available $(human_size "$STORE_AVAIL")"
  fi
}

resolve_iso() {
  local size url name source inspect_file

  if ((DOWNLOAD)); then
    if ((DISTRO_AUTO)); then
      die "--download needs --distro (choose from: cachyos, arch, linuxmint, ubuntu, fedora)"
    fi
    EDITION=${EDITION:-$(profile_editions | awk '{print $1}')}
    profile_validate_edition
    profile_validate_release
    url=$(profile_latest_iso) ||
      die "cannot find a $DISTRO '$EDITION' ISO for release '$RELEASE'"
    ISO_URL=$url
    CHECKSUM_URL=$(profile_checksum_url "$url") || die "cannot find the checksum file for $url"
    name=${url##*/}
    validate_iso_name "$name"
    ISO_BASENAME=$name
    ISO_REL="distro/$ISO_BASENAME"
    ISO_FILE="$STORE/$ISO_REL"

    if [[ -f $ISO_FILE ]] && ((!FORCE)); then
      info "using the ISO already present at $ISO_FILE"
      if ((!DRY_RUN)); then
        iso_verify "$ISO_FILE" "$url"
      fi
    else
      size=$(remote_size "$url")
      [[ ${size:-0} -gt 0 ]] && check_store_space "$size"
      iso_download "$url" "$ISO_FILE"
      if ((!DRY_RUN)); then
        iso_verify "$ISO_FILE" "$url"
      fi
    fi
  else
    [[ -n $ISO_SOURCE ]] || die "provide an ISO with --iso PATH, or use --download"
    source=$(realpath -m "$ISO_SOURCE")
    [[ -f $source ]] || die "ISO not found: $ISO_SOURCE"
    ISO_BASENAME=${source##*/}
    validate_iso_name "$ISO_BASENAME"
    ISO_REL="distro/$ISO_BASENAME"
    ISO_FILE="$STORE/$ISO_REL"

    if [[ $source != "$ISO_FILE" ]]; then
      size=$(iso_size "$source")
      check_store_space "$size"
      if [[ -e $ISO_FILE ]] && ((!FORCE)); then
        die "destination already exists: $ISO_FILE (use --force to overwrite)"
      fi
      run install -d "$(dirname "$ISO_FILE")"
      info "copying $(human_size "$size") from $source to $ISO_FILE"
      run cp -f -- "$source" "$ISO_FILE"
    fi
  fi

  if [[ -z ${TAG:-} ]]; then
    TAG=$(sanitize_name "${ISO_BASENAME%.iso}")
  fi
  validate_tag

  inspect_file=""
  if [[ ! -f $ISO_FILE ]] && ((DRY_RUN)); then
    if ((DOWNLOAD)); then
      ISO_PLAN_ONLY=1
      ISO_LISTING=""
      ISO_VOLID=""
      warn "dry-run: the ISO is not downloaded yet; showing the plan only"
      return 0
    fi
    if [[ -n $source && -f $source ]]; then
      inspect_file=$source
      info "dry-run: inspecting $source (it would be copied to $ISO_FILE)"
    fi
  fi

  [[ -n $inspect_file ]] || inspect_file=$ISO_FILE
  [[ -f $inspect_file ]] ||
    die "ISO not available: $ISO_FILE (download it first with: $PROJECT_NAME download --store $STORE)"
  ISO_INSPECT_FILE=$inspect_file

  size=$(iso_size "$inspect_file")
  if ((size >= 4294967296)); then
    die "the ISO is 4 GiB or larger and cannot be stored on FAT32"
  fi

  iso_inspect "$inspect_file"
}