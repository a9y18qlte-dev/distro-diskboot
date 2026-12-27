#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2153 # single-file CLI shares many globals
# distro-diskboot - single-file CLI to boot any Linux distro installer from disk
# Supports Linux Mint, Ubuntu (+ flavors), Fedora (Workstation/Server/Spins),
# CachyOS and Arch Linux. Auto-creates the FAT32 store and configures GRUB/Limine.
set -Eeuo pipefail

SELF=${BASH_SOURCE[0]}
while [[ -L $SELF ]]; do
  _dir=$(cd -P "$(dirname "$SELF")" >/dev/null 2>&1 && pwd)
  SELF=$(readlink "$SELF")
  [[ $SELF == /* ]] || SELF=$_dir/$SELF
done
unset _dir
ROOT_DIR=$(cd -P "$(dirname "$SELF")" >/dev/null 2>&1 && pwd)

INVOKED_AS=$(basename "${BASH_SOURCE[0]}")
case $INVOKED_AS in
  mint-diskboot) DISTRO=linuxmint; DISTRO_AUTO=0 ;;
  ubuntu-diskboot) DISTRO=ubuntu; DISTRO_AUTO=0 ;;
  fedora-diskboot) DISTRO=fedora; DISTRO_AUTO=0 ;;
  cachyos-diskboot) DISTRO=cachyos; DISTRO_AUTO=0 ;;
  arch-diskboot) DISTRO=arch; DISTRO_AUTO=0 ;;
esac


# ===== lib/state.sh =====
# shellcheck shell=bash
# shellcheck disable=SC2034 # shared state, read by the loader libraries and by bin/distro-diskboot
#
# Defaults and shared mutable state.

# Options. The config file and then the command line override them.
COMMAND=""
LOADER_ARG=""
CONFIG_FILE=/etc/distro-diskboot.conf
CONFIG_EXPLICIT=0

# Target ISO profile.
DISTRO=auto
DISTRO_AUTO=1
DISTRO_CMD=""
EDITION=""
RELEASE=latest
MIRROR=""
COW_SIZE=10G
WITH_UCODE=0
COPYTORAM=1

ISO_SOURCE=""
DOWNLOAD=0
STORE=""
ESP=""
BOOT=/boot
TAG=""
TIMEOUT=5
TORAM=0
SPLASH=0
LEGACY=0
EXTRA_KERNEL_PARAMS=""
INSTALL_LOADER=0
GRUB_REGENERATE=1
GRUB_CFG=""
DELETE_ISO=0
FORCE=0
FIRMWARE=auto
DISK=""
LOADER_ID=Distro
PREFIX=/usr
DESTDIR=""
OUTDIR=""
COMPLETIONS_SHELL=""

# Filled by host detection.
HOST_PM=""
HOST_DISTRO=""

# Filled by profile resolution.
LAYOUT=""
DISTRO_TITLE="Linux"
DISTRO_CLASS="linux"
DISTRO_EDITION=""
INSTALLER=0

# Filled by system detection.
UEFI=0
ESP_SRC=""
ESP_UUID=""
ESP_DISK=""
ESP_PARTNUM=""
ESP_AVAIL=""
STORE_SRC=""
STORE_UUID=""
STORE_DISK=""
STORE_PARTNUM=""
STORE_AVAIL=0
STORE_FSTYPE=""
AVAILABLE_LOADERS=()

# Filled by ISO inspection.
ISO_FILE=""
ISO_URL=""
CHECKSUM_URL=""
ISO_INSPECT_FILE=""
ISO_PLAN_ONLY=0
ISO_BASENAME=""
ISO_REL=""
ISO_VOLID=""
ISO_BASEDIR=""
ISO_ARCH=""
ISO_KERNELS=()
declare -A ISO_KERNEL_MEMBER=()
declare -A ISO_INITRAMFS=()
declare -A ISO_FALLBACK=()
ISO_UCODES=()
ISO_STAGE_KERNEL=""
ISO_STAGE_INITRD=""
ISO_LISTING=""

# Filled while building entries.
CMDLINE=""
CMDLINE_LEGACY=""
STAGE_ESP=""
STAGE_STORE=""
LOADERS=()

# ===== lib/common.sh =====
# shellcheck shell=bash
#
# Shared helpers: logging, command execution, file handling and validation.
# This file is sourced by bin/distro-diskboot and by the test suite.

# shellcheck disable=SC2034 # consumed by the CLI help text
readonly PROJECT_NAME="distro-diskboot"
readonly PROJECT_VERSION="0.2.0"
readonly PROJECT_URL="https://github.com/a9y18qlte-dev/distro-diskboot"

DRY_RUN=${DRY_RUN:-0}
ASSUME_YES=${ASSUME_YES:-0}
VERBOSE=${VERBOSE:-0}
NO_COLOR=${NO_COLOR:-}

setup_colors() {
  if [[ -t 2 && -z ${NO_COLOR:-} ]]; then
    C_RESET=$'\033[0m'
    C_RED=$'\033[1;31m'
    C_GREEN=$'\033[1;32m'
    C_YELLOW=$'\033[1;33m'
    C_BLUE=$'\033[1;34m'
    C_DIM=$'\033[2m'
  else
    C_RESET=""
    C_RED=""
    C_GREEN=""
    C_YELLOW=""
    C_BLUE=""
    C_DIM=""
  fi
}
setup_colors

info() { printf '%s==>%s %s\n' "$C_BLUE" "$C_RESET" "$*" >&2; }
success() { printf '%s==>%s %s\n' "$C_GREEN" "$C_RESET" "$*" >&2; }
warn() { printf '%s==>%s %s\n' "$C_YELLOW" "$C_RESET" "$*" >&2; }
error() { printf '%serror:%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; }
die() { error "$@"; exit 1; }

debug() {
  if ((VERBOSE)); then
    printf '%sdebug:%s %s\n' "$C_DIM" "$C_RESET" "$*" >&2
  fi
  return 0
}

# run CMD [ARGS...] - execute a command, or print it in dry-run mode.
run() {
  if ((DRY_RUN)); then
    printf '%s[dry-run]%s' "$C_DIM" "$C_RESET" >&2
    printf ' %q' "$@" >&2
    printf '\n' >&2
    return 0
  fi
  debug "run: $*"
  "$@"
}

# write_file PATH - read stdin and write it to PATH.
write_file() {
  local path=$1
  if ((DRY_RUN)); then
    info "would write $path:"
    sed 's/^/    /' >&2
    return 0
  fi
  install -d "$(dirname "$path")"
  cat >"$path"
}

require_root() {
  if ((EUID != 0)); then
    die "this command must be run as root (try: sudo $PROJECT_NAME ...)"
  fi
}

# need_cmd CMD [PACKAGE] - report the right package name for the host distro.
need_cmd() {
  local cmd=$1 package=${2:-$1}
  if ! command -v "$cmd" >/dev/null 2>&1; then
    package=$(host_package_name "$cmd" "$package")
    die "missing command '$cmd'. Install it with: $(host_install_hint "$package")"
  fi
}

confirm() {
  local prompt=${1:-Proceed?}
  if ((ASSUME_YES)); then
    return 0
  fi
  if [[ ! -t 0 ]]; then
    die "confirmation needed but stdin is not a terminal; re-run with --yes"
  fi
  local answer
  read -r -p "$prompt [y/N] " answer
  [[ $answer =~ ^([yY]|[yY][eE][sS])$ ]]
}

print_version() {
  printf '%s %s\n' "$PROJECT_NAME" "$PROJECT_VERSION"
}

human_size() {
  local bytes=${1:-0}
  numfmt --to=iec-i --suffix=B "$bytes" 2>/dev/null || printf '%s bytes' "$bytes"
}

sanitize_name() {
  printf '%s' "$1" |
    tr '[:upper:]' '[:lower:]' |
    sed -e 's/[^a-z0-9._-]/-/g' -e 's/--*/-/g' -e 's/^-//' -e 's/-$//'
}

validate_timeout() {
  [[ ${TIMEOUT:-} =~ ^[0-9]+$ ]] || die "timeout must be a non-negative integer"
}

validate_tag() {
  [[ ${TAG:-} =~ ^[A-Za-z0-9._-]+$ ]] ||
    die "tag may only contain letters, digits, dots, dashes and underscores"
}

validate_loader_name() {
  case ${1:-} in
    systemd-boot | grub | limine | refind | efistub) return 0 ;;
    *) die "unknown boot loader: ${1:-<empty>} (try: $PROJECT_NAME list)" ;;
  esac
}

validate_iso_name() {
  [[ ${1:-} =~ ^[A-Za-z0-9._+-]+\.iso$ ]] ||
    die "unsupported ISO file name: ${1:-<empty>} (use letters, digits, dots, dashes or underscores)"
}

path_is_mountpoint() { mountpoint -q -- "$1"; }
filesystem_type() { findmnt -no FSTYPE --target "$1" 2>/dev/null || true; }
is_vfat() { [[ $(filesystem_type "$1") == vfat ]]; }

# ===== lib/detect.sh =====
# shellcheck shell=bash
# shellcheck disable=SC2034 # globals shared with the other sourced modules
#
# System detection: firmware, ESP, the FAT partition that stores the ISO,
# free space and the boot loaders that are already installed.

detect_firmware() {
  UEFI=0
  if [[ -d /sys/firmware/efi ]]; then
    UEFI=1
  fi
}

detect_boot() {
  BOOT=${BOOT:-/boot}
  [[ -d $BOOT ]] || die "boot directory does not exist: $BOOT"
  BOOT=$(realpath -m "$BOOT")
}

mount_source() {
  findmnt -no SOURCE --target "$1" 2>/dev/null || true
}

mount_uuid() {
  findmnt -no UUID --target "$1" 2>/dev/null || true
}

mount_fstype() {
  findmnt -no FSTYPE --target "$1" 2>/dev/null || true
}

mount_avail() {
  df -B1 --output=avail "$1" 2>/dev/null | tail -n1 | tr -d '[:space:]'
}

partnum_of() {
  lsblk -no PARTN "$1" 2>/dev/null | head -n1 | tr -d '[:space:]'
}

parent_disk() {
  local dev=$1
  [[ -n $dev ]] || return 1
  lsblk -s -p -n -o PATH,TYPE "$dev" 2>/dev/null | awk '$2 == "disk" {print $1; exit}'
}

detect_esp() {
  local candidate
  if [[ -n ${ESP:-} ]]; then
    ESP=$(realpath -m "$ESP")
    [[ -d $ESP ]] || die "ESP path does not exist: $ESP"
    path_is_mountpoint "$ESP" || die "ESP is not a mountpoint: $ESP (mount it first)"
    is_vfat "$ESP" || die "ESP at $ESP is not FAT32/vfat"
    return 0
  fi

  ESP=""
  for candidate in /boot /boot/efi /efi; do
    if path_is_mountpoint "$candidate" && is_vfat "$candidate"; then
      ESP=$candidate
      return 0
    fi
  done
}

detect_esp_layout() {
  ESP_SRC=""
  ESP_UUID=""
  ESP_DISK=""
  ESP_PARTNUM=""
  ESP_AVAIL=""
  if [[ -n ${ESP:-} ]]; then
    ESP_SRC=$(mount_source "$ESP")
    ESP_UUID=$(mount_uuid "$ESP")
    [[ -n $ESP_UUID ]] || ESP_UUID=$(blkid -s UUID -o value "$ESP_SRC" 2>/dev/null || true)
    ESP_DISK=$(parent_disk "$ESP_SRC" || true)
    ESP_PARTNUM=$(partnum_of "$ESP_SRC")
    ESP_AVAIL=$(mount_avail "$ESP")
  fi
}

# The ISO store must be a mounted FAT32 filesystem. When --store is omitted the
# ESP is used, which is convenient for ESPs large enough to hold the ISO.
detect_store() {
  if [[ -z ${STORE:-} ]]; then
    [[ -n ${ESP:-} ]] || die "no ESP found and no --store given; mount a FAT32 partition and use --store PATH"
    STORE=$ESP
    info "no --store given; using the ESP at $STORE"
  fi

  STORE=$(realpath -m "$STORE")
  [[ -d $STORE ]] || die "store path does not exist: $STORE"
  path_is_mountpoint "$STORE" || die "store is not a mountpoint: $STORE (mount the FAT32 partition first)"

  STORE_FSTYPE=$(mount_fstype "$STORE")
  [[ $STORE_FSTYPE == vfat ]] ||
    die "store at $STORE is '${STORE_FSTYPE:-unknown}', not FAT32/vfat (UEFI loaders and Limine need FAT)"

  STORE_SRC=$(mount_source "$STORE")
  STORE_UUID=$(mount_uuid "$STORE")
  [[ -n $STORE_UUID ]] || STORE_UUID=$(blkid -s UUID -o value "$STORE_SRC" 2>/dev/null || true)
  [[ -n $STORE_UUID ]] || die "cannot determine the UUID of the store filesystem"
  STORE_DISK=$(parent_disk "$STORE_SRC" || true)
  STORE_PARTNUM=$(partnum_of "$STORE_SRC")
  STORE_AVAIL=$(mount_avail "$STORE")
  [[ -n $STORE_AVAIL ]] || STORE_AVAIL=0
}

detect_disk() {
  if [[ -z ${DISK:-} ]]; then
    DISK=$(parent_disk "$(mount_source "$BOOT")" || true)
    if [[ -z $DISK ]]; then
      DISK=$(parent_disk "$(mount_source /)" || true)
    fi
  fi
}

loader_available() {
  case $1 in
    systemd-boot)
      if ((${UEFI:-0})) && [[ -n ${ESP:-} ]]; then
        [[ -f $ESP/EFI/systemd/systemd-bootx64.efi ]] && return 0
      fi
      ;;
    grub)
      [[ -f $BOOT/grub/grub.cfg ]] && return 0
      command -v grub-mkconfig >/dev/null 2>&1 && return 0
      ;;
    limine)
      [[ -f $ESP/EFI/limine/BOOTX64.EFI ]] && return 0
      [[ -f $ESP/limine.conf ]] && return 0
      [[ -f $BOOT/limine.conf ]] && return 0
      command -v limine >/dev/null 2>&1 && return 0
      ;;
    refind)
      [[ -d $ESP/EFI/refind ]] && return 0
      command -v refind-install >/dev/null 2>&1 && return 0
      ;;
    efistub)
      ((${UEFI:-0})) && command -v efibootmgr >/dev/null 2>&1 && return 0
      ;;
  esac
  return 1
}

# Fills AVAILABLE_LOADERS with the loaders that can be used right now.
# The EFI stub is deliberately excluded: it has no menu or config file, so it is
# only used when the user asks for it explicitly (`add efistub`). Otherwise a
# plain `add` would create unexpected NVRAM entries on every UEFI system.
detect_loaders() {
  AVAILABLE_LOADERS=()
  local loader
  for loader in systemd-boot grub limine refind; do
    if loader_available "$loader"; then
      AVAILABLE_LOADERS+=("$loader")
    fi
  done
}

detect_system() {
  detect_firmware
  detect_boot
  detect_esp
  detect_esp_layout
  detect_store
  detect_disk
  detect_loaders
}

print_detection() {
  local firmware="BIOS"
  ((${UEFI:-0})) && firmware="UEFI"

  printf 'Firmware       : %s\n' "$firmware"
  printf 'Boot directory : %s\n' "${BOOT:-unknown}"
  printf 'ESP            : %s\n' "${ESP:-not found}"
  if [[ -n ${ESP:-} ]]; then
    printf 'ESP details    : %s, UUID %s, %s free\n' \
      "${ESP_SRC:-?}" "${ESP_UUID:-?}" "$(human_size "${ESP_AVAIL:-0}")"
  fi
  printf 'ISO store      : %s\n' "${STORE:-not set}"
  if [[ -n ${STORE:-} ]]; then
    printf 'Store details  : %s, UUID %s, %s free\n' \
      "${STORE_SRC:-?}" "${STORE_UUID:-?}" "$(human_size "${STORE_AVAIL:-0}")"
  fi
  [[ -n ${DISK:-} ]] && printf 'Disk           : %s\n' "$DISK"
  printf 'Loaders        : %s\n' "${AVAILABLE_LOADERS[*]:-none detected}"
  printf 'Archive tool   : %s\n' "$(command -v bsdtar 2>/dev/null || echo missing)"

  printf '\nMounted FAT32 partitions (candidates for --store):\n'
  if command -v findmnt >/dev/null 2>&1; then
    findmnt -rno TARGET,SOURCE,FSTYPE,SIZE,AVAIL | awk '$3 == "vfat"' | sed 's/^/  /' || true
  fi
}

list_fat_partitions() {
  lsblk -rno NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT 2>/dev/null | awk '$3 == "vfat"' | sed 's/^/  /'
}

# ===== lib/host.sh =====
# shellcheck shell=bash
# shellcheck disable=SC2034 # globals shared with the other sourced modules
#
# Host distro detection: package manager, required packages and install hints.
# The tool itself is pure bash and runs on any Linux distribution.

HOST_PM=""
HOST_DISTRO=""

detect_host() {
  HOST_DISTRO="unknown"
  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    HOST_DISTRO=${ID:-unknown}
  fi

  if command -v apt-get >/dev/null 2>&1; then
    HOST_PM=apt
  elif command -v pacman >/dev/null 2>&1; then
    HOST_PM=pacman
  elif command -v dnf >/dev/null 2>&1; then
    HOST_PM=dnf
  elif command -v zypper >/dev/null 2>&1; then
    HOST_PM=zypper
  elif command -v apk >/dev/null 2>&1; then
    HOST_PM=apk
  elif command -v emerge >/dev/null 2>&1; then
    HOST_PM=emerge
  elif command -v xbps-install >/dev/null 2>&1; then
    HOST_PM=xbps
  else
    HOST_PM=unknown
  fi
}

# Map a command to the package name on the detected host distribution.
host_package_name() {
  local cmd=$1 fallback=${2:-$1}
  case $HOST_PM in
    apt)
      case $cmd in
        bsdtar) printf 'libarchive-tools' ;;
        numfmt | sha256sum) printf 'coreutils' ;;
        findmnt | lsblk | blkid | mountpoint) printf 'util-linux' ;;
        *) printf '%s' "$fallback" ;;
      esac
      ;;
    pacman | dnf | zypper | apk | emerge | xbps)
      case $cmd in
        bsdtar) printf 'libarchive' ;;
        *) printf '%s' "$fallback" ;;
      esac
      ;;
    *) printf '%s' "$fallback" ;;
  esac
}

# Prints the command that installs the given packages on the host.
host_install_command() {
  local -a pkgs=("$@")
  case $HOST_PM in
    apt) printf 'sudo apt install --no-install-recommends %s' "${pkgs[*]}" ;;
    pacman) printf 'sudo pacman -S --needed %s' "${pkgs[*]}" ;;
    dnf) printf 'sudo dnf install -y %s' "${pkgs[*]}" ;;
    zypper) printf 'sudo zypper --non-interactive install %s' "${pkgs[*]}" ;;
    apk) printf 'sudo apk add %s' "${pkgs[*]}" ;;
    emerge) printf 'sudo emerge %s' "${pkgs[*]}" ;;
    xbps) printf 'sudo xbps-install -S %s' "${pkgs[*]}" ;;
    *) printf 'install these packages with your package manager: %s' "${pkgs[*]}" ;;
  esac
}

host_install_hint() {
  host_install_command "$@"
}

# Packages required by distro-diskboot on the detected host.
host_required_packages() {
  case $HOST_PM in
    apt) printf 'bash coreutils util-linux libarchive-tools curl\n' ;;
    pacman | dnf) printf 'bash coreutils util-linux libarchive curl\n' ;;
    zypper) printf 'bash coreutils util-linux libarchive curl\n' ;;
    apk) printf 'bash coreutils util-linux libarchive curl\n' ;;
    emerge) printf 'app-shells/bash sys-apps/coreutils sys-apps/util-linux app-arch/libarchive net-misc/curl\n' ;;
    xbps) printf 'bash coreutils util-linux libarchive curl\n' ;;
    *) printf 'bash coreutils util-linux libarchive curl\n' ;;
  esac
}

# ===== lib/profiles.sh =====
# shellcheck shell=bash
# shellcheck disable=SC2034,SC2153 # globals shared with the other sourced modules
#
# Distro profiles: mirror layout, editions, releases, checksum files,
# ISO layout detection and auto-detection from ISO contents.
#
# Supported target distros:
#   cachyos    archiso  - desktop, handheld, cli, kde
#   arch       archiso  - latest (rolling)
#   linuxmint  casper   - cinnamon, mate, xfce
#   ubuntu     casper   - desktop, live-server, kubuntu, xubuntu, lubuntu,
#                         ubuntu-mate, ubuntu-budgie
#   fedora     dracut   - workstation, server, xfce, lxqt, budgie,
#                         cinnamon, mate-compiz, sway, cosmic, soas, lxde,
#                         miraclewm, i3, kde-mobile

profile_fetch() {
  curl -fsSL -- "$1"
}

# Normalize relative "./" href prefixes used by some Fedora mirrors.
profile_index() {
  profile_fetch "$1" | sed 's|href="\./|href="|g'
}

profile_default_mirror() {
  case $DISTRO in
    cachyos) printf 'https://mirror.cachyos.org/ISO' ;;
    arch) printf 'https://geo.mirror.pkgbuild.com/iso' ;;
    linuxmint) printf 'https://mirrors.edge.kernel.org/linuxmint/stable' ;;
    ubuntu)
      case ${EDITION:-desktop} in
        desktop | live-server) printf 'https://releases.ubuntu.com' ;;
        *) printf 'https://cdimage.ubuntu.com' ;;
      esac
      ;;
    fedora) printf 'https://download.fedoraproject.org/pub/fedora/linux/releases' ;;
  esac
}

profile_editions() {
  case $DISTRO in
    cachyos) printf 'desktop handheld\n' ;;
    arch) printf 'latest\n' ;;
    linuxmint) printf 'cinnamon mate xfce\n' ;;
    ubuntu) printf 'desktop live-server kubuntu xubuntu lubuntu ubuntu-mate ubuntu-budgie\n' ;;
    fedora) printf 'workstation server xfce lxqt budgie cinnamon mate-compiz sway cosmic soas lxde miraclewm i3 kde-mobile\n' ;;
  esac
}

profile_validate_edition() {
  local e found=0
  for e in $(profile_editions); do
    [[ $e == "$EDITION" ]] && found=1 && break
  done
  ((found)) || die "unknown edition '$EDITION' for $DISTRO (choose from: $(profile_editions | tr '\n' ' '))"
}

profile_validate_release() {
  case $DISTRO in
    cachyos) [[ $RELEASE =~ ^(latest|[0-9]{6}([0-9]{2})?)$ ]] || die "cachyos release must be 'latest' or a date like 260809" ;;
    arch) [[ $RELEASE =~ ^(latest|[0-9]{4}(/[0-9]{2}){2})$ ]] || die "arch release must be 'latest' or YYYY/MM/DD" ;;
    linuxmint) [[ $RELEASE =~ ^(latest|[0-9]+(\.[0-9]+)?)$ ]] || die "mint release must be 'latest' or 27 / 22.3" ;;
    ubuntu) [[ $RELEASE =~ ^(latest|[0-9]+\.[0-9]+(\.[0-9]+)?)$ ]] || die "ubuntu release must be 'latest' or 24.04 / 24.04.4" ;;
    fedora) [[ $RELEASE =~ ^(latest|[0-9]+)$ ]] || die "fedora release must be 'latest' or a number like 43" ;;
  esac
}

profile_set_titles() {
  case $DISTRO in
    cachyos) DISTRO_TITLE="CachyOS"; DISTRO_CLASS="cachyos" ;;
    arch) DISTRO_TITLE="Arch Linux"; DISTRO_CLASS="arch" ;;
    linuxmint) DISTRO_TITLE="Linux Mint"; DISTRO_CLASS="linuxmint" ;;
    ubuntu) DISTRO_TITLE="Ubuntu"; DISTRO_CLASS="ubuntu" ;;
    fedora) DISTRO_TITLE="Fedora"; DISTRO_CLASS="fedora" ;;
    *) DISTRO_TITLE="Linux"; DISTRO_CLASS="linux" ;;
  esac
}

# Prints the download URL of the newest matching ISO for DISTRO/EDITION/RELEASE.
profile_latest_iso() {
  local base=${MIRROR:-$(profile_default_mirror)}
  base=${base%/}
  local index dir release name pattern url_dir

  case $DISTRO in
    cachyos)
      if [[ $RELEASE == latest ]]; then
        index=$(profile_index "$base/$EDITION/") || return 1
        dir=$(printf '%s\n' "$index" | grep -oE 'href="[0-9]{6}/"' |
          sed 's/href="//; s|/"||' | sort -n | tail -n1)
        [[ -n $dir ]] || return 1
      else
        dir=$RELEASE
      fi
      index=$(profile_index "$base/$EDITION/$dir/") || return 1
      name=$(printf '%s\n' "$index" | grep -oE 'href="[^"]+\.iso"' |
        sed 's/href="//; s/"//' | sort | tail -n1)
      [[ -n $name ]] || return 1
      printf '%s/%s/%s/%s\n' "$base" "$EDITION" "$dir" "$name"
      ;;
    arch)
      url_dir="$base/$RELEASE"
      index=$(profile_index "$url_dir/") || return 1
      name=$(printf '%s\n' "$index" | grep -oE 'href="archlinux-[0-9]{4}\.[0-9]{2}\.[0-9]{2}-x86_64\.iso"' |
        sed 's/href="//; s/"//' | sort | tail -n1)
      [[ -n $name ]] || return 1
      printf '%s/%s\n' "$url_dir" "$name"
      ;;
    linuxmint)
      if [[ $RELEASE == latest ]]; then
        index=$(profile_index "$base/") || return 1
        release=$(printf '%s\n' "$index" | grep -oE 'href="[0-9]+(\.[0-9]+)?/"' |
          sed 's/href="//; s|/"||' | sort -V | tail -n1)
        [[ -n $release ]] || return 1
      else
        release=$RELEASE
      fi
      index=$(profile_index "$base/$release/") || return 1
      name=$(printf '%s\n' "$index" |
        grep -oE "href=\"linuxmint-[^\"]+-${EDITION}-64bit\.iso\"" |
        sed 's/href="//; s/"//' | sort -V | tail -n1)
      [[ -n $name ]] || return 1
      printf '%s/%s/%s\n' "$base" "$release" "$name"
      ;;
    ubuntu)
      if [[ $RELEASE == latest ]]; then
        # Release numbers always come from releases.ubuntu.com, even for flavors.
        index=$(profile_index "https://releases.ubuntu.com/") || return 1
        release=$(printf '%s\n' "$index" | grep -oE 'href="[0-9]+\.[0-9]+(\.[0-9]+)?/"' |
          sed 's/href="//; s|/"||' | sort -V | tail -n1)
        [[ -n $release ]] || return 1
      else
        release=$RELEASE
      fi
      case $EDITION in
        desktop)
          url_dir="$base/$release"
          pattern='href="ubuntu-[0-9.]+-desktop-amd64\.iso"'
          ;;
        live-server)
          url_dir="$base/$release"
          pattern='href="ubuntu-[0-9.]+-live-server-amd64\.iso"'
          ;;
        *)
          url_dir="$base/$EDITION/releases/$release/release"
          pattern="href=\"${EDITION}-[0-9.]+-desktop-amd64\.iso\""
          ;;
      esac
      index=$(profile_index "$url_dir/") || return 1
      name=$(printf '%s\n' "$index" | grep -oE "$pattern" |
        sed 's/href="//; s/"//' | sort -V | tail -n1)
      [[ -n $name ]] || return 1
      printf '%s/%s\n' "$url_dir" "$name"
      ;;
    fedora)
      if [[ $RELEASE == latest ]]; then
        index=$(profile_index "$base/") || return 1
        release=$(printf '%s\n' "$index" | grep -oE 'href="[0-9]+/"' |
          sed 's/href="//; s|/"||' | sort -n | tail -n1)
        [[ -n $release ]] || return 1
      else
        release=$RELEASE
      fi
      case $EDITION in
        workstation)
          url_dir="$base/$release/Workstation/x86_64/iso"
          pattern='href="Fedora-Workstation-Live[^"]*\.iso"'
          ;;
        server)
          url_dir="$base/$release/Server/x86_64/iso"
          pattern='href="Fedora-Server-dvd[^"]*\.iso"'
          ;;
        *)
          local spin
          case $EDITION in
            i3) spin=i3 ;;
            xfce) spin=Xfce ;;
            lxqt) spin=LXQt ;;
            budgie) spin=Budgie ;;
            cinnamon) spin=Cinnamon ;;
            mate-compiz) spin=MATE_Compiz ;;
            sway) spin=Sway ;;
            cosmic) spin=COSMIC ;;
            soas) spin=SoaS ;;
            lxde) spin=LXDE ;;
            miraclewm) spin=MiracleWM ;;
            kde-mobile) spin=KDE-Mobile ;;
          esac
          url_dir="$base/$release/Spins/x86_64/iso"
          pattern="href=\"Fedora-${spin}-Live[^\"]*\.iso\""
          ;;
      esac
      index=$(profile_index "$url_dir/") || return 1
      name=$(printf '%s\n' "$index" | grep -oE "$pattern" |
        sed 's/href="//; s/"//' | sort -V | tail -n1)
      [[ -n $name ]] || return 1
      printf '%s/%s\n' "$url_dir" "$name"
      ;;
  esac
}

# Prints the URL of the checksum file that accompanies ISO_URL.
profile_checksum_url() {
  local url=$1 dir=${1%/*}
  case $DISTRO in
    cachyos) printf '%s.sha256\n' "$url" ;;
    arch) printf '%s/sha256sums.txt\n' "$dir" ;;
    linuxmint) printf '%s/sha256sum.txt\n' "$dir" ;;
    ubuntu) printf '%s/SHA256SUMS\n' "$dir" ;;
    fedora)
      local index name
      index=$(profile_index "$dir/") || return 1
      name=$(printf '%s\n' "$index" | grep -oE 'href="[^"]*-CHECKSUM"' |
        sed 's/href="//; s/"//' | tail -n1)
      [[ -n $name ]] || return 1
      printf '%s/%s\n' "$dir" "$name"
      ;;
  esac
}

# Extracts the expected SHA256 for FILENAME from the downloaded checksum text.
profile_checksum_expected() {
  local text=$1 name=$2
  if [[ $DISTRO == fedora ]]; then
    printf '%s\n' "$text" |
      awk -v n="$name" '$1 == "SHA256" && $2 == "(" n ")" {print $4; exit}'
  else
    printf '%s\n' "$text" |
      awk -v n="$name" '$2 == n || $2 == "*" n {print $1; exit}'
  fi
}

# Detects LAYOUT, DISTRO (when auto), DISTRO_TITLE and DISTRO_CLASS from ISO contents.
profile_detect_from_iso() {
  local listing=${ISO_LISTING:-} vol=${ISO_VOLID:-} name=${ISO_BASENAME:-}
  INSTALLER=0

  if grep -qE '^[^/]+/boot/([^/]+/)?vmlinuz-' <<<"$listing"; then
    LAYOUT=archiso
  elif grep -qE '^casper/vmlinuz' <<<"$listing"; then
    LAYOUT=casper
  elif grep -qE '^boot/x86_64/loader/linux$' <<<"$listing"; then
    LAYOUT=dracut
  elif grep -qE '^images/pxeboot/vmlinuz$' <<<"$listing"; then
    LAYOUT=dracut
    INSTALLER=1
  else
    die "$ISO_FILE does not look like a supported live ISO (archiso, casper or Fedora dracut)"
  fi

  if ((DISTRO_AUTO)); then
    case "${vol} ${name}" in
      *[Cc]achy[Oo][Ss]*) DISTRO=cachyos ;;
      *Fedora*|*fedora*) DISTRO=fedora ;;
      *ARCH*|*archlinux*) DISTRO=arch ;;
      *[Ll]inux*[Mm]int*|*linuxmint*) DISTRO=linuxmint ;;
      *[Uu]buntu*|*ubuntu*) DISTRO=ubuntu ;;
      *)
        case $LAYOUT in
          archiso) DISTRO=arch ;;
          casper) DISTRO=ubuntu ;;
          dracut) DISTRO=fedora ;;
        esac
        warn "could not identify the distro from the ISO; assuming $DISTRO (pass --distro to override)"
        ;;
    esac
  fi
  profile_set_titles
  DISTRO_EDITION=${EDITION:-auto}
  debug "detected layout=$LAYOUT distro=$DISTRO installer=$INSTALLER"
}

# Fills ISO_KERNELS, ISO_KERNEL_MEMBER, ISO_INITRAMFS and staging names.
profile_inspect_iso() {
  local listing=${ISO_LISTING:-} member found=() kernel basedir arch

  ISO_KERNELS=()
  declare -gA ISO_KERNEL_MEMBER=()
  declare -gA ISO_INITRAMFS=()
  declare -gA ISO_FALLBACK=()
  ISO_UCODES=()
  ISO_BASEDIR=""
  ISO_ARCH=""
  ISO_STAGE_KERNEL=""
  ISO_STAGE_INITRD=""

  case $LAYOUT in
    archiso)
      while IFS=' ' read -r basedir arch kernel; do
        [[ -n $basedir && -n $kernel ]] || continue
        ISO_BASEDIR=$basedir
        ISO_ARCH=$arch
        found+=("$kernel")
      done < <(printf '%s\n' "$listing" |
        sed -nE 's|^([^/]+)/boot/([^/]+)/vmlinuz-(.+)$|\1 \2 \3|p')
      if ((${#found[@]} == 0)); then
        while IFS=' ' read -r basedir kernel; do
          [[ -n $basedir && -n $kernel ]] || continue
          ISO_BASEDIR=$basedir
          ISO_ARCH=""
          found+=("$kernel")
        done < <(printf '%s\n' "$listing" |
          sed -nE 's|^([^/]+)/boot/vmlinuz-(.+)$|\1 \2|p')
      fi
      ((${#found[@]} > 0)) || die "no vmlinuz found in $ISO_FILE"

      local -a sorted=()
      mapfile -t sorted < <(printf '%s\n' "${found[@]}" | LC_ALL=C sort -u)
      for kernel in "${sorted[@]}"; do
        if [[ -n $ISO_ARCH ]]; then
          member="$ISO_BASEDIR/boot/$ISO_ARCH/initramfs-$kernel.img"
          ISO_KERNEL_MEMBER[$kernel]="$ISO_BASEDIR/boot/$ISO_ARCH/vmlinuz-$kernel"
          ISO_FALLBACK[$kernel]="$ISO_BASEDIR/boot/$ISO_ARCH/initramfs-$kernel-fallback.img"
        else
          member="$ISO_BASEDIR/boot/initramfs-$kernel.img"
          ISO_KERNEL_MEMBER[$kernel]="$ISO_BASEDIR/boot/vmlinuz-$kernel"
          ISO_FALLBACK[$kernel]="$ISO_BASEDIR/boot/initramfs-$kernel-fallback.img"
        fi
        grep -qxF -- "$member" <<<"$listing" || continue
        ISO_KERNELS+=("$kernel")
        ISO_INITRAMFS[$kernel]=$member
      done
      ((${#ISO_KERNELS[@]} > 0)) || die "no bootable kernel/initramfs pair found in $ISO_FILE"

      local uc
      for uc in amd-ucode.img intel-ucode.img; do
        for member in "$ISO_BASEDIR/boot/$uc" "$ISO_BASEDIR/boot/$ISO_ARCH/$uc"; do
          [[ -n $ISO_ARCH || $member != *"//"* ]] || continue
          if grep -qxF -- "$member" <<<"$listing"; then
            ISO_UCODES+=("$member")
            break
          fi
        done
      done
      ;;
    casper)
      local initrd="" candidate
      for candidate in casper/vmlinuz casper/vmlinuz-* casper/hwe-vmlinuz; do
        if grep -qxF -- "$candidate" <<<"$listing"; then
          member=$candidate
          break
        fi
      done
      [[ -n ${member:-} ]] || die "no casper/vmlinuz found in $ISO_FILE"
      local suffix=${member#casper/vmlinuz}
      [[ $member == casper/hwe-vmlinuz ]] && suffix=-hwe
      for candidate in \
        "casper/initrd.lz$suffix" "casper/initrd.gz$suffix" \
        "casper/initrd.img$suffix" "casper/initrd$suffix"; do
        if grep -qxF -- "$candidate" <<<"$listing"; then
          initrd=$candidate
          break
        fi
      done
      [[ -n $initrd ]] || die "no matching initrd found next to $member in $ISO_FILE"
      ISO_KERNELS=(linux)
      ISO_KERNEL_MEMBER[linux]=$member
      ISO_INITRAMFS[linux]=$initrd
      ISO_STAGE_KERNEL=${member##*/}
      ISO_STAGE_INITRD=${initrd##*/}
      ;;
    dracut)
      if ((INSTALLER)); then
        member=images/pxeboot/vmlinuz
        local initrd=images/pxeboot/initrd.img
      else
        member=boot/x86_64/loader/linux
        local initrd=boot/x86_64/loader/initrd
      fi
      grep -qxF -- "$member" <<<"$listing" || die "missing $member in $ISO_FILE"
      grep -qxF -- "$initrd" <<<"$listing" || die "missing $initrd in $ISO_FILE"
      ISO_KERNELS=(linux)
      ISO_KERNEL_MEMBER[linux]=$member
      ISO_INITRAMFS[linux]=$initrd
      ISO_STAGE_KERNEL=${member##*/}
      ISO_STAGE_INITRD=${initrd##*/}
      ;;
  esac

  debug "layout=$LAYOUT kernels=${ISO_KERNELS[*]}"
}

# ===== lib/iso.sh =====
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

# ===== lib/cmdline.sh =====
# shellcheck shell=bash
# shellcheck disable=SC2034 # globals shared with the other sourced modules
#
# Kernel command line dispatcher. Each ISO layout has its own live-boot syntax:
#   archiso - archisobasedir / img_dev / img_loop / cow_spacesize
#   casper  - boot=casper / iso-scan/filename
#   dracut  - root=live:CDLABEL=... / rd.live.image / iso-scan/filename
#             (or inst.stage2=hd:LABEL=... for installer-only media)

_cmdline_join() {
  local IFS=' '
  printf '%s' "$*"
}

DEFAULT_KERNEL_PARAMS=${DEFAULT_KERNEL_PARAMS:-""}
LEGACY_KERNEL_PARAMS=${LEGACY_KERNEL_PARAMS:-""}

build_iso_cmdline() {
  local -a common=() legacy=() extra=() words=() legacy_words=()

  if [[ -n ${EXTRA_KERNEL_PARAMS:-} ]]; then
    read -r -a extra <<<"$EXTRA_KERNEL_PARAMS"
  fi

  case ${LAYOUT:-} in
    archiso)
      common=(
        "archisobasedir=${ISO_BASEDIR}"
        "img_dev=UUID=${STORE_UUID}"
        "img_loop=/${ISO_REL}"
        "cow_spacesize=${COW_SIZE}"
      )
      ((COPYTORAM)) && common+=("copytoram=auto")
      if [[ -n $DEFAULT_KERNEL_PARAMS ]]; then
        read -r -a words <<<"$DEFAULT_KERNEL_PARAMS"
      else
        words=(module_blacklist=pcspkr i915.modeset=1 amdgpu.modeset=1 nvme_load=yes)
      fi
      common+=("${words[@]}")
      legacy=(
        "archisobasedir=${ISO_BASEDIR}"
        "img_dev=UUID=${STORE_UUID}"
        "img_loop=/${ISO_REL}"
        "cow_spacesize=${COW_SIZE}"
      )
      ((COPYTORAM)) && legacy+=("copytoram=auto")
      if [[ -n $LEGACY_KERNEL_PARAMS ]]; then
        read -r -a legacy_words <<<"$LEGACY_KERNEL_PARAMS"
      else
        legacy_words=("module_blacklist=nvidia,nvidia_modeset,nvidia_uvm,nvidia_drm" nomodeset nvme_load=yes)
      fi
      legacy+=("${legacy_words[@]}")
      ;;
    casper)
      common=("boot=casper" "iso-scan/filename=/${ISO_REL}")
      [[ $DISTRO == linuxmint ]] && common+=("username=mint" "hostname=mint")
      ((SPLASH)) && common+=("quiet splash") || common+=("noquiet nosplash")
      ((TORAM)) && common+=("toram")
      if [[ -n $DEFAULT_KERNEL_PARAMS ]]; then
        read -r -a words <<<"$DEFAULT_KERNEL_PARAMS"
        common+=("${words[@]}")
      fi
      legacy=("boot=casper" "iso-scan/filename=/${ISO_REL}")
      [[ $DISTRO == linuxmint ]] && legacy+=("username=mint" "hostname=mint")
      legacy+=("noquiet nosplash")
      ((TORAM)) && legacy+=("toram")
      if [[ -n $LEGACY_KERNEL_PARAMS ]]; then
        read -r -a legacy_words <<<"$LEGACY_KERNEL_PARAMS"
      else
        legacy_words=(noapic noacpi irqpoll nomodeset)
      fi
      legacy+=("${legacy_words[@]}")
      ;;
    dracut)
      if ((INSTALLER)); then
        common=("inst.stage2=hd:LABEL=${ISO_VOLID}" "iso-scan/filename=/${ISO_REL}" "quiet")
        legacy=("inst.stage2=hd:LABEL=${ISO_VOLID}" "iso-scan/filename=/${ISO_REL}" "nomodeset")
      else
        common=("root=live:CDLABEL=${ISO_VOLID}" "rd.live.image" "iso-scan/filename=/${ISO_REL}" "quiet" "rhgb")
        legacy=("root=live:CDLABEL=${ISO_VOLID}" "rd.live.image" "iso-scan/filename=/${ISO_REL}" "nomodeset")
      fi
      if [[ -n $DEFAULT_KERNEL_PARAMS ]]; then
        read -r -a words <<<"$DEFAULT_KERNEL_PARAMS"
        common+=("${words[@]}")
      fi
      if [[ -n $LEGACY_KERNEL_PARAMS ]]; then
        read -r -a legacy_words <<<"$LEGACY_KERNEL_PARAMS"
        legacy+=("${legacy_words[@]}")
      fi
      ;;
    *)
      die "cannot build the command line: unknown ISO layout '${LAYOUT:-<none>}'"
      ;;
  esac

  CMDLINE=$(_cmdline_join "${common[@]}" "${extra[@]}")
  CMDLINE_LEGACY=$(_cmdline_join "${legacy[@]}" "${extra[@]}")
}

# ===== lib/entries.sh =====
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


# ===== lib/loaders/grub.sh =====
# shellcheck shell=bash
# shellcheck disable=SC2034 # globals shared with the other sourced modules
#
# GRUB backend (UEFI and BIOS).

GRUB_CUSTOM_FILE=${GRUB_CUSTOM_FILE:-/etc/grub.d/40_distro_iso}

grub_cfg_file() {
  printf '%s' "${GRUB_CFG:-$BOOT/grub/grub.cfg}"
}

_grub_entry() {
  local kernel=$1 label=$2 options=$3
  printf 'menuentry "%s" --class %s --class linux {\n' "$(menu_title "$label")" "${DISTRO_CLASS:-linux}"
  printf '    insmod part_gpt\n'
  printf '    insmod part_msdos\n'
  printf '    insmod fat\n'
  printf '    insmod loopback\n'
  printf '    insmod search_fs_uuid\n'
  printf '    search --no-floppy --set=root --fs-uuid %s\n' "$STORE_UUID"
  printf '    set isofile="/%s"\n' "$ISO_REL"
  # shellcheck disable=SC2016 # $isofile is expanded by GRUB at boot time
  printf '    loopback loop $isofile\n'
  printf '    linux (loop)/%s %s --\n' "${ISO_KERNEL_MEMBER[$kernel]}" "$options"
  printf '    initrd (loop)/%s\n' "${ISO_INITRAMFS[$kernel]}"
  printf '}\n'
}

loader_grub_add() {
  local kernel content=""
  for kernel in "${ISO_KERNELS[@]}"; do
    content+=$(_grub_entry "$kernel" "${DISTRO_EDITION:-$kernel}" "$CMDLINE")$'\n'
  done
  if ((LEGACY)); then
    content+=$(_grub_entry "${ISO_KERNELS[0]}" "compatibility mode" "$CMDLINE_LEGACY")$'\n'
  fi

  if [[ ! -f $GRUB_CUSTOM_FILE ]]; then
    # shellcheck disable=SC2016 # $0 is expanded when grub-mkconfig runs the fragment
    printf '#!/bin/sh\nexec tail -n +3 "$0"\n' | write_file "$GRUB_CUSTOM_FILE"
    if ((!DRY_RUN)); then
      chmod +x "$GRUB_CUSTOM_FILE"
    fi
  fi

  write_block "$GRUB_CUSTOM_FILE" "$TAG" "$content"

  if ((GRUB_REGENERATE)) && command -v grub-mkconfig >/dev/null 2>&1; then
    run install -d "$(dirname "$(grub_cfg_file)")"
    run grub-mkconfig -o "$(grub_cfg_file)"
  elif ((!GRUB_REGENERATE)); then
    debug "skipping grub-mkconfig (--no-grub-update)"
  else
    warn "grub-mkconfig not found; run it manually to activate the entries"
  fi
}

loader_grub_remove() {
  remove_block "$GRUB_CUSTOM_FILE" "$TAG"
  if ((GRUB_REGENERATE)) && command -v grub-mkconfig >/dev/null 2>&1; then
    run grub-mkconfig -o "$(grub_cfg_file)"
  fi
}

loader_grub_install() {
  local firmware=${FIRMWARE:-auto}
  need_cmd grub-install grub
  if [[ $firmware == auto ]]; then
    if ((${UEFI:-0})); then firmware=uefi; else firmware=bios; fi
  fi
  if [[ $firmware == uefi ]]; then
    ((${UEFI:-0})) || die "UEFI GRUB was requested but this system booted in BIOS mode"
    [[ -n ${ESP:-} ]] || die "GRUB UEFI needs a mounted ESP"
    need_cmd efibootmgr efibootmgr
    run grub-install --target=x86_64-efi --efi-directory="$ESP" \
      --boot-directory="$BOOT" --bootloader-id="${LOADER_ID:-Distro}" --recheck
  else
    [[ -n ${DISK:-} ]] || die "cannot determine the disk for a BIOS GRUB install (use --disk)"
    run grub-install --target=i386-pc --boot-directory="$BOOT" --recheck "$DISK"
  fi
}

# ===== lib/loaders/limine.sh =====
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
  local base
  base=$(limine_base)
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
  if ((!DRY_RUN)); then limine_enroll_config "$conf"; fi
}

limine_enroll_config() {
  local conf=${1:-} efi="" cand
  for cand in \
    "${ESP:-/boot}/EFI/limine/limine_x64.efi" \
    "${ESP:-/boot}/EFI/limine/BOOTX64.EFI" \
    "${ESP:-/boot}/EFI/BOOT/BOOTX64.EFI" \
    "$ESP/efi/limine/limine_x64.efi"; do
    [[ -f $cand ]] && { efi=$cand; break; }
  done
  if [[ -z $efi ]]; then
    warn "no Limine EFI executable found; cannot reset config checksum"
    return 0
  fi
  if command -v limine >/dev/null 2>&1; then
    run limine enroll-config "$efi" --reset ||
      warn "limine enroll-config --reset failed; run it manually on $efi"
    if ((!DRY_RUN)); then
      info "Limine config checksum reset in $efi (needed after editing limine.conf)"
    fi
  else
    warn "limine command not found; run: limine enroll-config $efi --reset"
  fi
}

cmd_fix_limine() {
  if ((!DRY_RUN)); then require_root; fi
  detect_firmware
  detect_boot
  detect_esp
  local conf
  conf=$(limine_conf_file)
  if [[ -f $conf ]] && grep -qE 'uuid\([0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}\):' "$conf"; then
    run sed -i -E 's|uuid\([0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}\):|boot():|g' "$conf"
    info "rutas uuid(FAT) convertidas a boot() en $conf"
  fi
  limine_enroll_config "$conf"
  success "Limine listo: rutas y checksum corregidos."
}
limine_base() {
  local source lbl
  if [[ ${ESP:-} == "${STORE:-}" && -n ${ESP:-} ]]; then
    printf 'boot():/distro/%s' "$TAG"
    return 0
  fi
  if [[ ${STORE_UUID:-} =~ ^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$ ]]; then
    printf 'uuid(%s):/distro/%s' "$STORE_UUID" "$TAG"
    return 0
  fi
  source=$(findmnt -no SOURCE --target "${STORE:-}" 2>/dev/null || true)
  lbl=$(blkid -s LABEL -o value "$source" 2>/dev/null || true)
  if [[ -n $lbl ]]; then
    printf 'fslabel(%s):/distro/%s' "$lbl" "$TAG"
  else
    printf 'boot():/distro/%s' "$TAG"
  fi
}
loader_limine_remove() {
  local conf
  conf=$(limine_conf_file)
  remove_block "$conf" "$TAG"
  if ((!DRY_RUN)); then limine_enroll_config "$conf"; fi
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

# ===== single-file CLI =====
# ===========================================================================
# Automatic FAT32 store creation (never resizes or deletes existing partitions)
# ===========================================================================

auto_fat_store() {
  local mount_target="/mnt/distroiso" part dev disk size_bytes free_bytes part_end
  local ptype pstart psize cand_disk="" cand_free=0 disk_size disk_name

  if [[ -n ${STORE:-} ]]; then
    STORE=$(realpath -m "$STORE")
    path_is_mountpoint "$STORE" || die "store is not a mountpoint: $STORE (mount the FAT32 partition first)"
    [[ $(findmnt -no FSTYPE --target "$STORE") == vfat ]] || die "store at $STORE is not FAT32/vfat"
    STORE_UUID=$(findmnt -no UUID --target "$STORE")
    STORE_AVAIL=$(df -B1 --output=avail "$STORE" | tail -n1 | tr -d '[:space:]')
    return 0
  fi

  while IFS= read -r line; do
    dev=${line%% *}; local mnt=${line#* }
    local avail
    avail=$(df -B1 --output=avail "$mnt" 2>/dev/null | tail -n1 | tr -d '[:space:]')
    if [[ ${avail:-0} -ge 3435973836 ]]; then # >= 3.2 GiB (Mint 27 ISO is ~3.1 GiB)
      STORE=$mnt
      STORE_UUID=$(findmnt -no UUID --target "$mnt")
      STORE_AVAIL=$avail
      info "reusing FAT32 store at $STORE ($(human_size "$avail") free)"
      return 0
    fi
  done < <(findmnt -rno SOURCE,TARGET,FSTYPE 2>/dev/null | awk '$3 == "vfat" {print $1 " " $2}')

  ((EUID == 0)) || die "creating a FAT32 partition needs root: re-run with sudo $PROJECT_NAME"
  need_cmd lsblk partprobe mkfs.vfat mount findmnt df

  for dev in $(lsblk -p -n -o NAME,TYPE | awk '$2 == "disk" {print $1}'); do
    disk_name=${dev##*/}
    [[ -r /sys/block/$disk_name/size ]] || continue
    disk_size=$(( $(cat "/sys/block/$disk_name/size") * 512 ))
    part_end=0
    for p in /sys/block/"$disk_name"/"$disk_name"p* /sys/block/"$disk_name"/"$disk_name"[0-9]*; do
      [[ -r $p/start && -r $p/size ]] || continue
      pstart=$(( $(cat "$p/start") * 512 ))
      psize=$(( $(cat "$p/size") * 512 ))
      (( pstart + psize > part_end )) && part_end=$((pstart + psize))
    done
    free_bytes=$((disk_size - part_end))
    if ((free_bytes > cand_free)); then
      cand_free=$free_bytes
      cand_disk=$dev
    fi
  done

  ((cand_free >= 5368709120)) ||
    die "no disk has at least 5 GiB of unpartitioned free space; free up space or add a disk"

  printf '\nSe creará automáticamente una partición FAT32 de 5 GiB en %s\n' "$cand_disk" >&2
  printf '  Espacio libre sin particionar: %s\n' "$(human_size "$cand_free")" >&2
  printf '  No se redimensiona ni borra ninguna partición existente.\n' >&2
  confirm "Crear y formatear la nueva partición en $cand_disk?" || die "aborted by user"

  ptype=$(blkid -p -s PTTYPE -o value "$cand_disk" 2>/dev/null || printf 'gpt')
  if [[ $ptype == dos || $ptype == mbr ]]; then
    need_cmd sfdisk util-linux
    if ((DRY_RUN)); then
      run sfdisk --append "$cand_disk"
    else
      printf ',5G,0x0b\n' | sfdisk --append "$cand_disk" ||
        die "failed to create the partition on $cand_disk"
    fi
  else
    need_cmd sgdisk gdisk
    run sgdisk --new=0:0:+5G --typecode=0:0700 --change-name=0:DISTROISO "$cand_disk"
  fi
  run partprobe "$cand_disk"

  local i
  for i in 1 2 3 4 5 6 7 8 9 10; do
    for p in "${cand_disk}p"* "${cand_disk}"[0-9]*; do
      [[ -b $p ]] || continue
      if blkid -p -s TYPE -o value "$p" 2>/dev/null | grep -qx vfat; then
        local lbl
        lbl=$(blkid -s LABEL -o value "$p" 2>/dev/null || true)
        [[ $lbl == DISTROISO || -z $lbl ]] || continue
        part=$p
        break 2
      fi
    done
    sleep 1
  done
  [[ -n ${part:-} ]] || die "could not find the new partition on $cand_disk; run partprobe manually"

  run mkfs.vfat -F 32 -n DISTROISO "$part"
  run install -d "$mount_target"
  run mount "$part" "$mount_target"
  STORE=$mount_target
  STORE_UUID=$(blkid -s UUID -o value "$part")
  STORE_AVAIL=$(df -B1 --output=avail "$STORE" | tail -n1 | tr -d '[:space:]')
  [[ -n $STORE_UUID ]] || die "cannot determine the UUID of $part"
  success "FAT32 store ready at $STORE (UUID $STORE_UUID, $(human_size "$STORE_AVAIL"))"
}

# ===========================================================================
# Automatic GRUB + Limine configuration (only these two backends for now)
# ===========================================================================

auto_detect_loaders() {
  LOADERS=()
  if command -v grub-mkconfig >/dev/null 2>&1 || [[ -f /boot/grub/grub.cfg ]]; then
    LOADERS+=(grub)
  fi
  if command -v limine >/dev/null 2>&1 ||
     [[ -f /boot/limine.conf || -f /boot/efi/limine.conf || -f /boot/efi/EFI/limine/BOOTX64.EFI ]]; then
    LOADERS+=(limine)
  fi
  ((${#LOADERS[@]} > 0)) || {
    warn "no GRUB or Limine installation detected; install one with: $(host_install_command grub libarchive-tools curl)"
    die "GRUB or Limine is required to create the boot option"
  }
  info "configuring boot loaders: ${LOADERS[*]}"
}

installer_title() {
  local suffix=${1:-}
  printf 'Instalar %s %s %s (%s' "${DISTRO_TITLE:-Linux}" "${DISTRO_EDITION:-$EDITION}" "$RELEASE" "$TAG"
  [[ -n $suffix ]] && printf ', %s' "$suffix"
  printf ')'
}

menu_title() {
  installer_title "${1:-}"
}

# ===========================================================================
# Main `add` workflow (single command, no optional questions)
# ===========================================================================

loader_key() {
  case $1 in
    systemd-boot) printf 'systemd_boot' ;;
    *) printf '%s' "$1" ;;
  esac
}

print_plan() {
  local firmware="BIOS"
  ((${UEFI:-0})) && firmware="UEFI"
  info "dry-run plan (nothing will be changed):"
  info "  Firmware   : $firmware"
  info "  ESP        : ${ESP:-none}"
  info "  ISO store  : $STORE (UUID $STORE_UUID)"
  info "  ISO file   : $ISO_FILE"
  info "  Download   : ${ISO_URL:-none}"
  info "  Checksum   : ${CHECKSUM_URL:-none}"
  info "  Tag        : $TAG"
  info ""
  info "Preview the real entries once downloaded with:"
  info "  $PROJECT_NAME --iso $ISO_FILE --store $STORE --dry-run"
}

print_summary() {
  local firmware="BIOS"
  ((${UEFI:-0})) && firmware="UEFI"
  info "ISO          : $ISO_FILE ($(human_size "$(iso_size "${ISO_INSPECT_FILE:-$ISO_FILE}")"))"
  info "Tag          : $TAG"
  info "Distro       : $DISTRO_TITLE ($DISTRO, layout $LAYOUT${INSTALLER:+, installer})"
  info "ISO volume   : ${ISO_VOLID:-unknown}"
  info "Kernel       : ${ISO_KERNEL_MEMBER[${ISO_KERNELS[0]}]}"
  info "Initrd       : ${ISO_INITRAMFS[${ISO_KERNELS[0]}]}"
  info "Firmware     : $firmware"
  info "ESP          : ${ESP:-none}"
  info "ISO store    : $STORE (UUID $STORE_UUID, $(human_size "$STORE_AVAIL") free)"
  info "Loaders      : ${LOADERS[*]}"
  info "Cmdline      : $CMDLINE"
  if ((DRY_RUN)); then warn "dry-run mode: no changes will be made"; fi
}
cmd_add() {
  if ((!DRY_RUN)); then require_root; fi
  validate_timeout
  profile_validate_release
  require_archive_tool
  need_cmd curl curl
  need_cmd sha256sum coreutils

  detect_firmware
  detect_boot
  detect_esp
  detect_esp_layout
  detect_disk
  auto_fat_store
  resolve_iso
  if ((ISO_PLAN_ONLY)); then
    print_plan
    return 0
  fi
  DISTRO_EDITION=${EDITION:-${DISTRO_EDITION:-auto}}
  if [[ ${LAYOUT:-} != archiso ]]; then
    WITH_UCODE=0
  fi
  build_iso_cmdline
  auto_detect_loaders

  if [[ ${ESP:-} != "$STORE" ]]; then
    local need
    need=$(estimate_esp_staging)
    if [[ ${ESP_AVAIL:-0} -gt 0 ]] && ((need + 32 * 1024 * 1024 > ESP_AVAIL)); then
      die "not enough space on the ESP ($ESP): need about $(human_size "$need"), available $(human_size "$ESP_AVAIL")"
    fi
  fi

  print_summary
  confirm "Crear la opción '$(menu_title)' y configurar ${LOADERS[*]}?" || die "aborted by user"

  local loader key
  for loader in "${LOADERS[@]}"; do
    key=$(loader_key "$loader")
    info "configuring $loader"
    "loader_${key}_add"
  done

  if ((DRY_RUN)); then
    success "Dry-run complete: no changes were made."
    return 0
  fi
  success "Opción de arranque creada: $(menu_title)"
  info "Reinicia y elige esa opción para arrancar el instalador de ${DISTRO_TITLE}."
}

# ===========================================================================
# Single interactive wizard: distro -> version -> edition -> ISO -> auto
# ===========================================================================

wizard_releases() {
  case $DISTRO in
    linuxmint) printf 'latest 27 22.3 22.2 21.3\n' ;;
    ubuntu) printf 'latest 26.10 24.04 22.04\n' ;;
    fedora) printf 'latest 45 44 43\n' ;;
    *) printf 'latest\n' ;;
  esac
}

wizard_choose() {
  local title=$1 prompt=$2; shift 2
  local -a options=("$@")
  local i choice
  printf '\n%s\n' "$title" >&2
  for ((i = 0; i < ${#options[@]}; i++)); do
    printf '  %d) %s\n' "$((i + 1))" "${options[i]}" >&2
  done
  read -r -p "$prompt [1]: " choice || die "no selection made"
  choice=${choice:-1}
  if [[ $choice =~ ^[0-9]+$ ]] && ((choice >= 1 && choice <= ${#options[@]})); then
    printf '%s' "${options[choice - 1]}"
  else
    printf '%s' "$choice"
  fi
}

distro_wizard() {
  local -a releases editions
  read -r -a releases <<<"$(wizard_releases)"
  read -r -a editions <<<"$(profile_editions)"

  printf '=== %s: arrancar el instalador desde el disco ===\n' "$DISTRO_TITLE" >&2

  if ((DISTRO_AUTO)); then
    local -a distros=(linuxmint ubuntu fedora cachyos arch)
    DISTRO=$(wizard_choose "Elige la distro:" "Distro" "${distros[@]}")
    DISTRO_AUTO=0
    profile_set_titles
    read -r -a releases <<<"$(wizard_releases)"
    read -r -a editions <<<"$(profile_editions)"
  fi

  if ((${#releases[@]} > 1)); then
    local -a rel_opts=("${releases[@]}" "otra (escribir versión)")
    RELEASE=$(wizard_choose "Elige la versión:" "Versión" "${rel_opts[@]}")
    if [[ $RELEASE == "otra (escribir versión)" ]]; then
      read -r -p "Versión: " RELEASE || die "no version given"
    fi
    profile_validate_release
  else
    RELEASE=latest
  fi

  local -a ed_opts=("${editions[@]}" "otra (escribir edición)")
  EDITION=$(wizard_choose "Elige la edición / sabor / spin:" "Edición" "${ed_opts[@]}")
  if [[ $EDITION == "otra (escribir edición)" ]]; then
    read -r -p "Edición: " EDITION || die "no edition given"
  fi
  profile_validate_edition
  DISTRO_EDITION=$EDITION

  local source_choice
  source_choice=$(wizard_choose "¿De dónde sale el ISO?" "ISO" \
    "Descargar el ISO de $DISTRO_TITLE $EDITION" \
    "Usar un archivo .iso ya descargado")
  if [[ $source_choice == Descargar* ]]; then
    DOWNLOAD=1
    ISO_SOURCE=""
  else
    DOWNLOAD=0
    read -r -p "Ruta del archivo .iso: " ISO_SOURCE || die "no ISO path given"
    [[ -f $ISO_SOURCE ]] || die "ISO not found: $ISO_SOURCE"
  fi

  ASSUME_YES=1
  COMMAND=add
  info "El resto se hace automáticamente: FAT32, GRUB/Limine y opción del instalador."
}

# ===========================================================================
# Single-file installation (one .sh + symlinks for per-distro access)
# ===========================================================================

LAUNCHER_NAMES=(mint-diskboot ubuntu-diskboot fedora-diskboot cachyos-diskboot arch-diskboot)

cmd_install_self() {
  local target="${INSTALL_DIR:-/usr/local/bin}"
  local bin="$target/$PROJECT_NAME"
  local link

  if [[ ${INSTALL_USER:-0} == 1 ]]; then
    target="${INSTALL_DIR:-$HOME/.local/bin}"
    bin="$target/$PROJECT_NAME"
  fi

  if [[ $INSTALL_USER != 1 && ! $bin == "$HOME"/* ]]; then
    ((EUID == 0)) || die "installing to $target needs root: sudo $PROJECT_NAME install"
  fi

  info "instalando $PROJECT_NAME en $bin"
  run install -d "$target"
  run install -m 755 "$SELF" "$bin"
  for link in "${LAUNCHER_NAMES[@]}"; do
    run ln -sf "$PROJECT_NAME" "$target/$link"
  done
  if ((DRY_RUN)); then
    success "Dry-run complete: nothing was installed."
    return 0
  fi
  success "Instalado. Comandos disponibles en la terminal:"
  printf '  %s\n  %s\n' "$bin" "${LAUNCHER_NAMES[*]}" >&2
  info "Prueba: mint-diskboot  (o: $PROJECT_NAME)"
}

# ===========================================================================
# CLI
# ===========================================================================

usage() {
  cat <<EOF
$PROJECT_NAME $PROJECT_VERSION - arranca el instalador de cualquier distro desde el disco

Un solo script .sh: crea la partición FAT32, configura GRUB/Limine y añade la
opción "Instalar <Distro> <Edición> <Versión>" al menú de arranque.

Uso:
  $PROJECT_NAME                 asistente único (pregunta distro, versión y edición)
  mint-diskboot                 mismo asistente con Linux Mint preseleccionada
  ubuntu-diskboot              ... con Ubuntu preseleccionada
  fedora-diskboot              ... con Fedora preseleccionada
  cachyos-diskboot             ... con CachyOS preseleccionada
  arch-diskboot                ... con Arch Linux preseleccionada
  $PROJECT_NAME install        instala este .sh y los accesos por distro
  $PROJECT_NAME deps           muestra dependencias del sistema anfitrión
  $PROJECT_NAME install-deps   instala dependencias con apt/pacman/dnf/...
  $PROJECT_NAME remove         quita la opción de arranque y el ISO
  $PROJECT_NAME fix-limine     resetea el checksum del config de Limine
  $PROJECT_NAME help | version

Opciones:
  --distro NAME       linuxmint, ubuntu, fedora, cachyos, arch (o auto)
  --edition NAME      cinnamon, mate, xfce, desktop, kde, ...
  --release VERSION   latest, 27, 22.3, 24.04, 43, ...
  --iso PATH          usar un ISO local en vez de descargar
  --download          descargar el ISO (equivalente a elegir descarga en el asistente)
  --store PATH        reutilizar una partición FAT32 montada (por defecto se crea sola)
  --user              con install: instalar en ~/.local/bin sin sudo
  --dir PATH          con install: directorio destino
  --delete-iso        con remove: borrar también el ISO
  --dry-run           mostrar el plan sin cambiar nada
  -y, --yes           no pedir confirmación
  -h, --help          esta ayuda
  -V, --version       versión

Ediciones por distro:
  linuxmint : cinnamon (default), mate, xfce
  ubuntu    : desktop (default), live-server, kubuntu, xubuntu, lubuntu,
              ubuntu-mate, ubuntu-budgie
  fedora    : workstation (default), server, xfce, lxqt, budgie, cinnamon,
              mate-compiz, sway, cosmic, soas, lxde, miraclewm, i3, kde-mobile
  cachyos   : desktop (default), handheld
  arch      : latest
EOF
}

parse_args() {
  while (($#)); do
    case $1 in
      install | deps | install-deps | remove | fix-limine | help | version)
        COMMAND=$1; shift
        ;;
      --distro) DISTRO=${2:?--distro requires a value}; DISTRO_AUTO=0; shift 2 ;;
      --distro=*) DISTRO=${1#*=}; DISTRO_AUTO=0; shift ;;
      --edition) EDITION=${2:?--edition requires a value}; shift 2 ;;
      --edition=*) EDITION=${1#*=}; shift ;;
      --release) RELEASE=${2:?--release requires a value}; shift 2 ;;
      --release=*) RELEASE=${1#*=}; shift ;;
      --iso) ISO_SOURCE=${2:?--iso requires a value}; shift 2 ;;
      --iso=*) ISO_SOURCE=${1#*=}; shift ;;
      --download) DOWNLOAD=1; shift ;;
      --store) STORE=${2:?--store requires a value}; shift 2 ;;
      --store=*) STORE=${1#*=}; shift ;;
      --user) INSTALL_USER=1; shift ;;
      --dir) INSTALL_DIR=${2:?--dir requires a value}; shift 2 ;;
      --dir=*) INSTALL_DIR=${1#*=}; shift ;;
      --delete-iso) DELETE_ISO=1; shift ;;
      --dry-run) DRY_RUN=1; shift ;;
      -y | --yes) ASSUME_YES=1; shift ;;
      -h | --help) COMMAND=help; shift ;;
      -V | --version) COMMAND=version; shift ;;
      *) die "unknown option or command: $1 (try: $PROJECT_NAME --help)" ;;
    esac
  done
}

resolve_remove_target() {
  if [[ -z ${TAG:-} ]]; then
    local -a isos=()
    shopt -s nullglob
    isos=("${STORE:-/nonexistent}"/distro/*.iso)
    shopt -u nullglob
    ((${#isos[@]} == 1)) || die "specify --tag or keep exactly one ISO in $STORE/distro"
    ISO_BASENAME=${isos[0]##*/}
    TAG=$(sanitize_name "${ISO_BASENAME%.iso}")
  fi
  validate_tag
}

cmd_remove() {
  if ((!DRY_RUN)); then require_root; fi
  detect_firmware; detect_boot; detect_esp; detect_esp_layout
  resolve_remove_target
  local loader
  for loader in grub limine; do
    "loader_$(loader_key "$loader")_remove"
  done
  if [[ -n ${ESP:-} ]]; then run rm -rf "${ESP:?}/distro/$TAG"; fi
  if [[ -n ${STORE:-} && $STORE != "$ESP" ]]; then run rm -rf "${STORE:?}/distro/$TAG"; fi
  if ((DELETE_ISO)) && [[ -n ${ISO_BASENAME:-} ]]; then
    run rm -f "$STORE/distro/$ISO_BASENAME"
  fi
  success "opción de instalador eliminada."
}

cmd_deps() {
  local -a pkgs=()
  read -r -a pkgs <<<"$(host_required_packages)"
  printf 'Host distro    : %s\n' "$HOST_DISTRO"
  printf 'Package manager: %s\n' "$HOST_PM"
  printf 'Install with   : %s\n' "$(host_install_command "${pkgs[@]}")"
}

cmd_install_deps() {
  local -a pkgs=()
  read -r -a pkgs <<<"$(host_required_packages)"
  if ((!DRY_RUN)); then require_root; fi
  case $HOST_PM in
    apt) run apt-get install --no-install-recommends -y "${pkgs[@]}" ;;
    pacman) run pacman -S --needed --noconfirm "${pkgs[@]}" ;;
    dnf) run dnf install -y "${pkgs[@]}" ;;
    zypper) run zypper --non-interactive install "${pkgs[@]}" ;;
    apk) run apk add "${pkgs[@]}" ;;
    *) die "package manager '$HOST_PM' not supported automatically; install: ${pkgs[*]}" ;;
  esac
}

validate_distro() {
  case ${DISTRO:-auto} in
    auto) DISTRO_AUTO=1 ;;
    linuxmint | ubuntu | fedora | cachyos | arch)
      DISTRO_AUTO=0
      profile_set_titles
      ;;
    *) die "unknown distro '$DISTRO' (choose from: auto, linuxmint, ubuntu, fedora, cachyos, arch)" ;;
  esac
}

main() {
  parse_args "$@"
  setup_colors
  detect_host
  validate_distro
  : "${BOOT:=/boot}"
  case ${COMMAND:-} in
    help) usage; return 0 ;;
    version) print_version; return 0 ;;
    install) cmd_install_self; return 0 ;;
    deps) cmd_deps; return 0 ;;
    install-deps) cmd_install_deps; return 0 ;;
    remove) DELETE_ISO=0; cmd_remove; return 0 ;;
    fix-limine) cmd_fix_limine; return 0 ;;
  esac

  if [[ -z ${EDITION:-} && -z ${ISO_SOURCE:-} && -z ${STORE:-} ]] && ((DOWNLOAD == 0)); then
    distro_wizard
  fi
  cmd_add
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main "$@"
fi