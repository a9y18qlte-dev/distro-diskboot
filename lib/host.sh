#!/usr/bin/env bash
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