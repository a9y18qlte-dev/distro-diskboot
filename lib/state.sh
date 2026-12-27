#!/usr/bin/env bash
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