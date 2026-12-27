#!/usr/bin/env bash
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