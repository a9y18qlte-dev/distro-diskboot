#!/usr/bin/env bash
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