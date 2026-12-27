#!/usr/bin/env bash
# shellcheck disable=SC2034 # fixtures set globals read by the sourced libraries
#
# Hermetic test suite. Builds fake archiso / casper / dracut ISOs (tars with the
# same internal layout), fakes web index/checksum responses and boot loader
# tools, and writes only to temporary directories.
#
set -Eeuo pipefail

ROOT_DIR=$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd)
NO_COLOR=1
export NO_COLOR

# shellcheck source=lib/common.sh
source "$ROOT_DIR/lib/common.sh"
# shellcheck source=lib/host.sh
source "$ROOT_DIR/lib/host.sh"
# shellcheck source=lib/detect.sh
source "$ROOT_DIR/lib/detect.sh"
# shellcheck source=lib/profiles.sh
source "$ROOT_DIR/lib/profiles.sh"
# shellcheck source=lib/iso.sh
source "$ROOT_DIR/lib/iso.sh"
# shellcheck source=lib/cmdline.sh
source "$ROOT_DIR/lib/cmdline.sh"
# shellcheck source=lib/entries.sh
source "$ROOT_DIR/lib/entries.sh"
# shellcheck source=lib/state.sh
source "$ROOT_DIR/lib/state.sh"
# shellcheck source=lib/loaders/systemd-boot.sh
source "$ROOT_DIR/lib/loaders/systemd-boot.sh"
# shellcheck source=lib/loaders/grub.sh
source "$ROOT_DIR/lib/loaders/grub.sh"
# shellcheck source=lib/loaders/limine.sh
source "$ROOT_DIR/lib/loaders/limine.sh"
# shellcheck source=lib/loaders/refind.sh
source "$ROOT_DIR/lib/loaders/refind.sh"
# shellcheck source=lib/loaders/efistub.sh
source "$ROOT_DIR/lib/loaders/efistub.sh"

TMP=$(mktemp -d)
trap 'rm -rf "${TMP:?}"' EXIT

FAKEBIN="$TMP/bin"
mkdir -p "$FAKEBIN" "$TMP/web"
for cmd in bootctl grub-install grub-mkconfig refind-install limine; do
  printf '#!/usr/bin/env bash\nexit 0\n' >"$FAKEBIN/$cmd"
  chmod +x "$FAKEBIN/$cmd"
done

EFI_LOG="$TMP/efibootmgr.log"
export EFI_LOG
cat >"$FAKEBIN/efibootmgr" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${EFI_LOG:?}"
exit 0
EOF
chmod +x "$FAKEBIN/efibootmgr"
PATH="$FAKEBIN:$PATH"
export PATH

PASS=0
FAIL=0

ok() { PASS=$((PASS + 1)); printf 'ok   - %s\n' "$1"; }
not_ok() { FAIL=$((FAIL + 1)); printf 'FAIL - %s\n' "$1"; }

assert_eq() {
  local name=$1 expected=$2 actual=$3
  if [[ $actual == "$expected" ]]; then ok "$name"
  else not_ok "$name (expected '$expected', got '$actual')"; fi
}
assert_contains() {
  local name=$1 needle=$2 file=$3
  if grep -qF -- "$needle" "$file"; then ok "$name"
  else not_ok "$name (missing '$needle' in $file)"; fi
}
assert_not_contains() {
  local name=$1 needle=$2 file=$3
  if grep -qF -- "$needle" "$file" 2>/dev/null; then not_ok "$name (unexpected '$needle' in $file)"
  else ok "$name"; fi
}
assert_string_contains() {
  local name=$1 needle=$2 haystack=$3
  if [[ $haystack == *"$needle"* ]]; then ok "$name"
  else not_ok "$name (missing '$needle' in '$haystack')"; fi
}
assert_file() {
  local name=$1 file=$2
  if [[ -f $file ]]; then ok "$name"; else not_ok "$name (missing $file)"; fi
}
assert_no_file() {
  local name=$1 file=$2
  if [[ ! -e $file ]]; then ok "$name"; else not_ok "$name (unexpected $file)"; fi
}

# Fake web responses keyed by URL hash (overrides profile_fetch).
put_web() {
  local url=$1 body=$2 key
  key=$(printf '%s' "$url" | md5sum | awk '{print $1}')
  printf '%s' "$body" >"$TMP/web/$key"
}
profile_fetch() {
  local key
  key=$(printf '%s' "$1" | md5sum | awk '{print $1}')
  [[ -f $TMP/web/$key ]] || return 1
  cat "$TMP/web/$key"
}

# --- fake ISOs --------------------------------------------------------------

mkdir -p "$TMP/archiso/arch/boot/x86_64"
printf 'KERNEL-ARCH' >"$TMP/archiso/arch/boot/x86_64/vmlinuz-linux"
printf 'INITRD-ARCH' >"$TMP/archiso/arch/boot/x86_64/initramfs-linux.img"
printf 'KERNEL-ARCH-LTS' >"$TMP/archiso/arch/boot/x86_64/vmlinuz-linux-lts"
printf 'INITRD-ARCH-LTS' >"$TMP/archiso/arch/boot/x86_64/initramfs-linux-lts.img"
printf 'AMD-UCODE' >"$TMP/archiso/arch/boot/amd-ucode.img"
( cd "$TMP/archiso" && bsdtar -cf "$TMP/fake-arch.iso" arch )

mkdir -p "$TMP/casper/casper"
printf 'KERNEL-MINT' >"$TMP/casper/casper/vmlinuz"
printf 'INITRD-MINT' >"$TMP/casper/casper/initrd.lz"
( cd "$TMP/casper" && bsdtar -cf "$TMP/fake-casper.iso" casper )

mkdir -p "$TMP/dracut/boot/x86_64/loader"
printf 'KERNEL-FEDORA' >"$TMP/dracut/boot/x86_64/loader/linux"
printf 'INITRD-FEDORA' >"$TMP/dracut/boot/x86_64/loader/initrd"
( cd "$TMP/dracut" && bsdtar -cf "$TMP/fake-dracut.iso" boot )

# --- helpers ----------------------------------------------------------------

assert_eq "sanitize_name builds a safe tag" "linux-mint-27-cinnamon-64bit" \
  "$(sanitize_name 'Linux Mint 27 Cinnamon 64bit')"
if (validate_iso_name "linuxmint-27-cinnamon-64bit.iso") 2>/dev/null; then
  ok "validate_iso_name accepts a release name"
else not_ok "validate_iso_name accepts a release name"; fi
if (validate_iso_name "bad name.iso") 2>/dev/null; then
  not_ok "validate_iso_name rejects spaces"
else ok "validate_iso_name rejects spaces"; fi

# --- host package manager ---------------------------------------------------

HOST_PM=apt
assert_eq "apt install hint" "sudo apt install --no-install-recommends libarchive-tools" \
  "$(host_install_command "$(host_package_name bsdtar libarchive)")"
assert_string_contains "apt deps include libarchive-tools" "libarchive-tools" "$(host_required_packages)"
HOST_PM=pacman
assert_eq "pacman install hint" "sudo pacman -S --needed libarchive" \
  "$(host_install_command "$(host_package_name bsdtar libarchive)")"
HOST_PM=dnf
assert_eq "dnf install hint" "sudo dnf install -y libarchive" \
  "$(host_install_command "$(host_package_name bsdtar libarchive)")"
HOST_PM=zypper
assert_string_contains "zypper install hint" "sudo zypper" "$(host_install_command libarchive)"
HOST_PM=apk
assert_string_contains "apk install hint" "sudo apk add" "$(host_install_command libarchive)"
HOST_PM=apt

# --- distro profiles: edition/url/checksum discovery ------------------------

DISTRO=cachyos; RELEASE=latest; EDITION=kde; MIRROR=""
assert_eq "cachyos default mirror" "https://mirror.cachyos.org/ISO" "$(profile_default_mirror)"
put_web "https://mirror.cachyos.org/ISO/kde/" '<a href="261201/">261201/</a>'
put_web "https://mirror.cachyos.org/ISO/kde/261201/" '<a href="cachyos-kde-linux-261201.iso">iso</a>'
assert_eq "cachyos latest ISO" \
  "https://mirror.cachyos.org/ISO/kde/261201/cachyos-kde-linux-261201.iso" "$(profile_latest_iso)"
assert_eq "cachyos checksum URL" \
  "https://mirror.cachyos.org/ISO/kde/261201/cachyos-kde-linux-261201.iso.sha256" \
  "$(profile_checksum_url "$(profile_latest_iso)")"
assert_eq "cachyos checksum parse" "deadbeef" \
  "$(profile_checksum_expected 'deadbeef *cachyos-kde-linux-261201.iso' 'cachyos-kde-linux-261201.iso')"

put_web "https://geo.mirror.pkgbuild.com/iso/latest/" '<a href="archlinux-2026.12.01-x86_64.iso">iso</a>'
DISTRO=arch; EDITION=latest; RELEASE=latest
assert_eq "arch latest ISO" \
  "https://geo.mirror.pkgbuild.com/iso/latest/archlinux-2026.12.01-x86_64.iso" \
  "$(profile_latest_iso)"
assert_eq "arch sha256sums.txt" \
  "https://geo.mirror.pkgbuild.com/iso/latest/sha256sums.txt" \
  "$(profile_checksum_url "$(profile_latest_iso)")"

put_web "https://mirrors.edge.kernel.org/linuxmint/stable/22.3/" '<a href="linuxmint-22.3-xfce-64bit.iso">iso</a>'
DISTRO=linuxmint; EDITION=xfce; RELEASE=22.3
assert_eq "mint pinned release/edition ISO" \
  "https://mirrors.edge.kernel.org/linuxmint/stable/22.3/linuxmint-22.3-xfce-64bit.iso" \
  "$(profile_latest_iso)"
assert_eq "mint checksum URL" \
  "https://mirrors.edge.kernel.org/linuxmint/stable/22.3/sha256sum.txt" \
  "$(profile_checksum_url "$(profile_latest_iso)")"
assert_eq "mint sha256sum.txt parse" "cafebabe" \
  "$(profile_checksum_expected 'cafebabe *linuxmint-22.3-xfce-64bit.iso' linuxmint-22.3-xfce-64bit.iso)"

DISTRO=ubuntu; EDITION=live-server; RELEASE=24.04
put_web "https://releases.ubuntu.com/24.04/" \
  '<a href="ubuntu-24.04.3-live-server-amd64.iso">a</a><a href="ubuntu-24.04.4-live-server-amd64.iso">b</a>'
assert_eq "ubuntu live-server picks highest point release" \
  "https://releases.ubuntu.com/24.04/ubuntu-24.04.4-live-server-amd64.iso" \
  "$(profile_latest_iso)"
assert_eq "ubuntu SHA256SUMS URL" \
  "https://releases.ubuntu.com/24.04/SHA256SUMS" "$(profile_checksum_url "$(profile_latest_iso)")"
DISTRO=ubuntu; EDITION=kubuntu; RELEASE=24.04
put_web "https://cdimage.ubuntu.com/kubuntu/releases/24.04/release/" \
  '<a href="kubuntu-24.04.4-desktop-amd64.iso">a</a><a href="kubuntu-24.04.5-desktop-amd64.iso">b</a>'
assert_eq "ubuntu flavor (kubuntu) ISO" \
  "https://cdimage.ubuntu.com/kubuntu/releases/24.04/release/kubuntu-24.04.5-desktop-amd64.iso" \
  "$(profile_latest_iso)"
for flavor in xubuntu lubuntu ubuntu-mate ubuntu-budgie; do
  put_web "https://cdimage.ubuntu.com/$flavor/releases/24.04/release/" \
    "<a href=\"${flavor}-24.04.4-desktop-amd64.iso\">iso</a>"
  DISTRO=ubuntu; EDITION=$flavor; RELEASE=24.04
  assert_string_contains "ubuntu flavor $flavor resolves" "$flavor-24.04.4-desktop-amd64.iso" \
    "$(profile_latest_iso)"
done

DISTRO=fedora; EDITION=i3; RELEASE=43
put_web "https://download.fedoraproject.org/pub/fedora/linux/releases/43/Workstation/x86_64/iso/" \
  '<a href="./Fedora-Workstation-Live-43-1.6.x86_64.iso">iso</a><a href="./Fedora-Workstation-43-1.6-x86_64-CHECKSUM">chk</a>'
DISTRO=fedora; EDITION=workstation; RELEASE=43
assert_eq "fedora mirrors with ./ hrefs resolve" \
  "https://download.fedoraproject.org/pub/fedora/linux/releases/43/Workstation/x86_64/iso/Fedora-Workstation-Live-43-1.6.x86_64.iso" \
  "$(profile_latest_iso)"
assert_eq "fedora checksum URL strips ./" \
  "https://download.fedoraproject.org/pub/fedora/linux/releases/43/Workstation/x86_64/iso/Fedora-Workstation-43-1.6-x86_64-CHECKSUM" \
  "$(profile_checksum_url "$(profile_latest_iso)")"
put_web "https://download.fedoraproject.org/pub/fedora/linux/releases/43/Spins/x86_64/iso/" \
  '<a href="Fedora-i3-Live-43-1.6.x86_64.iso">iso</a><a href="Fedora-Spins-43-1.6-x86_64-CHECKSUM">chk</a>'
DISTRO=fedora; EDITION=i3; RELEASE=43
assert_eq "fedora i3 spin ISO" \
  "https://download.fedoraproject.org/pub/fedora/linux/releases/43/Spins/x86_64/iso/Fedora-i3-Live-43-1.6.x86_64.iso" \
  "$(profile_latest_iso)"
assert_eq "fedora CHECKSUM URL" \
  "https://download.fedoraproject.org/pub/fedora/linux/releases/43/Spins/x86_64/iso/Fedora-Spins-43-1.6-x86_64-CHECKSUM" \
  "$(profile_checksum_url "$(profile_latest_iso)")"
assert_eq "fedora CHECKSUM parse" "1234abcd" \
  "$(profile_checksum_expected 'SHA256 (Fedora-i3-Live-43-1.6.x86_64.iso) = 1234abcd' Fedora-i3-Live-43-1.6.x86_64.iso)"
for spin in workstation server xfce lxqt budgie cinnamon mate-compiz sway cosmic soas lxde miraclewm i3 kde-mobile; do
  if (EDITION=$spin profile_validate_edition) 2>/dev/null; then
    ok "fedora edition $spin is valid"
  else not_ok "fedora edition $spin is valid"; fi
done

# --- ISO inspection and layout auto-detection -------------------------------

DISTRO=auto; DISTRO_AUTO=1; EDITION=""; RELEASE=latest
ISO_BASENAME="archlinux-2026.12.01-x86_64.iso"
ISO_LISTING=$(bsdtar -tf "$TMP/fake-arch.iso")
ISO_VOLID="ARCH_202612"
ISO_FILE="$TMP/fake-arch.iso"
profile_detect_from_iso
assert_eq "auto-detect archiso layout" "archiso" "$LAYOUT"
assert_eq "auto-detect arch distro" "arch" "$DISTRO"
profile_inspect_iso
assert_eq "archiso finds kernels" "linux linux-lts" "${ISO_KERNELS[*]}"
assert_eq "archiso kernel member" "arch/boot/x86_64/vmlinuz-linux" "${ISO_KERNEL_MEMBER[linux]}"
assert_eq "archiso initramfs member" "arch/boot/x86_64/initramfs-linux.img" "${ISO_INITRAMFS[linux]}"
assert_eq "archiso finds microcode" "arch/boot/amd-ucode.img" "${ISO_UCODES[*]}"

ISO_BASENAME="linuxmint-27-cinnamon-64bit.iso"
ISO_LISTING=$(bsdtar -tf "$TMP/fake-casper.iso")
ISO_VOLID="Linux Mint 27"
ISO_FILE="$TMP/fake-casper.iso"
profile_detect_from_iso
assert_eq "auto-detect casper layout" "casper" "$LAYOUT"
assert_eq "auto-detect mint distro" "linuxmint" "$DISTRO"
profile_inspect_iso
assert_eq "casper kernel member" "casper/vmlinuz" "${ISO_KERNEL_MEMBER[linux]}"
assert_eq "casper initrd member" "casper/initrd.lz" "${ISO_INITRAMFS[linux]}"
assert_eq "casper staged kernel name" "vmlinuz" "$ISO_STAGE_KERNEL"
assert_eq "casper staged initrd name" "initrd.lz" "$ISO_STAGE_INITRD"

ISO_BASENAME="Fedora-Workstation-Live-43-1.6.x86_64.iso"
ISO_LISTING=$(bsdtar -tf "$TMP/fake-dracut.iso")
ISO_VOLID="Fedora-WS-Live-43"
ISO_FILE="$TMP/fake-dracut.iso"
profile_detect_from_iso
assert_eq "auto-detect dracut layout" "dracut" "$LAYOUT"
assert_eq "auto-detect fedora distro" "fedora" "$DISTRO"
profile_inspect_iso
assert_eq "dracut kernel member" "boot/x86_64/loader/linux" "${ISO_KERNEL_MEMBER[linux]}"
assert_eq "dracut initrd member" "boot/x86_64/loader/initrd" "${ISO_INITRAMFS[linux]}"
assert_eq "dracut staged kernel name" "linux" "$ISO_STAGE_KERNEL"
assert_eq "dracut staged initrd name" "initrd" "$ISO_STAGE_INITRD"

ISO_BASENAME="ubuntu-24.04.4-live-server-amd64.iso"
ISO_VOLID="Ubuntu-Server 24.04.4 LTS amd64"
profile_detect_from_iso
assert_eq "auto-detect ubuntu distro" "ubuntu" "$DISTRO"

# --- command lines for all layouts ------------------------------------------

STORE_UUID="AAAA-BBBB"
ISO_REL="distro/test.iso"
TORAM=0; SPLASH=0; COPYTORAM=1; COW_SIZE=10G; EXTRA_KERNEL_PARAMS=""
ISO_BASEDIR=arch; ISO_VOLID="ARCH_202612"
LAYOUT=archiso; DISTRO=arch; DISTRO_TITLE="Arch Linux"
build_iso_cmdline
assert_string_contains "archiso cmdline sets archisobasedir" "archisobasedir=arch" "$CMDLINE"
assert_string_contains "archiso cmdline sets img_dev" "img_dev=UUID=AAAA-BBBB" "$CMDLINE"
assert_string_contains "archiso cmdline sets img_loop" "img_loop=/distro/test.iso" "$CMDLINE"
assert_string_contains "archiso cmdline sets cow_spacesize" "cow_spacesize=10G" "$CMDLINE"
assert_string_contains "archiso legacy adds nomodeset" "nomodeset" "$CMDLINE_LEGACY"

LAYOUT=casper; DISTRO=linuxmint
build_iso_cmdline
assert_string_contains "casper cmdline boots casper" "boot=casper" "$CMDLINE"
assert_string_contains "casper cmdline points at ISO" "iso-scan/filename=/distro/test.iso" "$CMDLINE"
assert_string_contains "mint cmdline sets user" "username=mint" "$CMDLINE"
assert_string_contains "casper default is verbose" "noquiet nosplash" "$CMDLINE"
assert_string_contains "casper legacy adds compatibility flags" "noapic noacpi irqpoll nomodeset" "$CMDLINE_LEGACY"
SPLASH=1; TORAM=1
build_iso_cmdline
assert_string_contains "--splash uses quiet splash" "quiet splash" "$CMDLINE"
assert_string_contains "--toram passes toram" "toram" "$CMDLINE"
SPLASH=0; TORAM=0
DISTRO=ubuntu
build_iso_cmdline
if [[ $CMDLINE == *username=mint* ]]; then
  not_ok "ubuntu casper omits mint credentials"
else ok "ubuntu casper omits mint credentials"; fi

ISO_VOLID="Fedora-WS-Live-43"
LAYOUT=dracut; DISTRO=fedora; INSTALLER=0
build_iso_cmdline
assert_string_contains "fedora live cmdline sets CDLABEL" "root=live:CDLABEL=Fedora-WS-Live-43" "$CMDLINE"
assert_string_contains "fedora live cmdline sets rd.live.image" "rd.live.image" "$CMDLINE"
assert_string_contains "fedora live cmdline sets iso-scan" "iso-scan/filename=/distro/test.iso" "$CMDLINE"
assert_string_contains "fedora legacy adds nomodeset" "nomodeset" "$CMDLINE_LEGACY"
INSTALLER=1
build_iso_cmdline
assert_string_contains "fedora installer uses inst.stage2" "inst.stage2=hd:LABEL=Fedora-WS-Live-43" "$CMDLINE"
INSTALLER=0

# --- shared state for loader tests ------------------------------------------

prepare_state() {
  local layout=${1:-casper}
  rm -rf "${TMP:?}/esp" "${TMP:?}/store" "${TMP:?}/boot"
  mkdir -p "$TMP/esp" "$TMP/store" "$TMP/boot"
  ESP="$TMP/esp"; STORE="$TMP/store"; BOOT="$TMP/boot"
  STORE_UUID="AAAA-BBBB"; TAG="test-iso"; EDITION=cinnamon
  DISTRO=linuxmint; DISTRO_TITLE="Linux Mint"; DISTRO_CLASS=linuxmint; DISTRO_EDITION=cinnamon
  LAYOUT=$layout; INSTALLER=0; ISO_VOLID="Linux Mint 27"
  ISO_REL="distro/test.iso"
  CMDLINE="boot=casper iso-scan/filename=/distro/test.iso username=mint hostname=mint noquiet nosplash"
  CMDLINE_LEGACY="$CMDLINE noapic noacpi irqpoll nomodeset"
  TIMEOUT=5; WITH_UCODE=0; LEGACY=0; GRUB_REGENERATE=0
  UEFI=1; ESP_DISK=/dev/fake; ESP_PARTNUM=1; DRY_RUN=0
  STAGE_ESP=""; STAGE_STORE=""
  if [[ $layout == casper ]]; then
    ISO_KERNELS=(linux)
    declare -gA ISO_KERNEL_MEMBER=([linux]="casper/vmlinuz")
    declare -gA ISO_INITRAMFS=([linux]="casper/initrd.lz")
    declare -gA ISO_FALLBACK=()
    ISO_UCODES=()
    ISO_STAGE_KERNEL=vmlinuz; ISO_STAGE_INITRD=initrd.lz
    ISO_FILE="$TMP/fake-casper.iso"
  elif [[ $layout == archiso ]]; then
    ISO_KERNELS=(linux)
    declare -gA ISO_KERNEL_MEMBER=([linux]="arch/boot/x86_64/vmlinuz-linux")
    declare -gA ISO_INITRAMFS=([linux]="arch/boot/x86_64/initramfs-linux.img")
    declare -gA ISO_FALLBACK=()
    ISO_UCODES=(arch/boot/amd-ucode.img)
    ISO_STAGE_KERNEL=""; ISO_STAGE_INITRD=""
    ISO_FILE="$TMP/fake-arch.iso"
  else
    ISO_KERNELS=(linux)
    declare -gA ISO_KERNEL_MEMBER=([linux]="boot/x86_64/loader/linux")
    declare -gA ISO_INITRAMFS=([linux]="boot/x86_64/loader/initrd")
    declare -gA ISO_FALLBACK=()
    ISO_UCODES=()
    ISO_STAGE_KERNEL=linux; ISO_STAGE_INITRD=initrd
    ISO_FILE="$TMP/fake-dracut.iso"
  fi
}

# --- systemd-boot (casper) --------------------------------------------------

prepare_state casper
loader_systemd_boot_add
assert_file "systemd-boot creates the main entry" "$ESP/loader/entries/distro-test-iso-linux.conf"
assert_contains "systemd-boot entry uses the ESP path" "linux   /distro/test-iso/vmlinuz" \
  "$ESP/loader/entries/distro-test-iso-linux.conf"
assert_contains "systemd-boot entry loads the initrd" "initrd  /distro/test-iso/initrd.lz" \
  "$ESP/loader/entries/distro-test-iso-linux.conf"
assert_contains "systemd-boot entry passes the cmdline" "options $CMDLINE" \
  "$ESP/loader/entries/distro-test-iso-linux.conf"
assert_file "systemd-boot stages the kernel" "$ESP/distro/test-iso/vmlinuz"
assert_eq "staged kernel content matches the ISO" "KERNEL-MINT" \
  "$(cat "$ESP/distro/test-iso/vmlinuz")"
loader_systemd_boot_add
assert_eq "systemd-boot entries are idempotent" "1" \
  "$(find "$ESP/loader/entries" -name 'distro-test-iso-*.conf' | wc -l)"
LEGACY=1
loader_systemd_boot_add
assert_file "systemd-boot creates a legacy entry" "$ESP/loader/entries/distro-test-iso-legacy.conf"
LEGACY=0
loader_systemd_boot_remove
assert_no_file "systemd-boot removes its entries" "$ESP/loader/entries/distro-test-iso-linux.conf"

# --- GRUB (all three layouts) -----------------------------------------------

for layout in casper archiso dracut; do
  prepare_state "$layout"
  GRUB_CUSTOM_FILE="$TMP/grub.d/40_distro_iso"
  loader_grub_add
  assert_file "GRUB creates the fragment ($layout)" "$GRUB_CUSTOM_FILE"
  # shellcheck disable=SC2016 # asserting literal GRUB syntax
  assert_contains "GRUB loop-mounts the ISO ($layout)" 'loopback loop $isofile' "$GRUB_CUSTOM_FILE"
  assert_contains "GRUB reads the kernel ($layout)" \
    "linux (loop)/${ISO_KERNEL_MEMBER[linux]} $CMDLINE --" "$GRUB_CUSTOM_FILE"
  assert_contains "GRUB reads the initrd ($layout)" \
    "initrd (loop)/${ISO_INITRAMFS[linux]}" "$GRUB_CUSTOM_FILE"
  loader_grub_add
  assert_eq "GRUB block is idempotent ($layout)" "1" \
    "$(grep -c 'BEGIN distro-diskboot: test-iso' "$GRUB_CUSTOM_FILE")"
  loader_grub_remove
  assert_not_contains "GRUB removes its block ($layout)" \
    "BEGIN distro-diskboot: test-iso" "$GRUB_CUSTOM_FILE"
done

# --- Limine / rEFInd / EFI stub (dracut) ------------------------------------

prepare_state dracut
loader_limine_add
assert_file "Limine writes limine.conf" "$ESP/limine.conf"
assert_contains "Limine uses uuid() volume" \
  "path: uuid(AAAA-BBBB):/distro/test-iso/linux" "$ESP/limine.conf"
assert_contains "Limine loads the initrd as a module" \
  "module_path: uuid(AAAA-BBBB):/distro/test-iso/initrd" "$ESP/limine.conf"
assert_contains "Limine passes the ISO cmdline" "cmdline: $CMDLINE" "$ESP/limine.conf"
assert_file "Limine stages the kernel" "$STORE/distro/test-iso/linux"
loader_limine_remove
assert_not_contains "Limine removes its block" "BEGIN distro-diskboot: test-iso" "$ESP/limine.conf"

prepare_state dracut
ESP=""
loader_limine_add
assert_file "Limine falls back to the store when there is no ESP" "$STORE/limine.conf"
loader_limine_remove

prepare_state dracut
mkdir -p "$ESP/EFI/refind"
loader_refind_add
assert_contains "rEFInd sets the loader" "loader /distro/test-iso/linux" "$ESP/EFI/refind/refind.conf"
assert_contains "rEFInd sets the initrd" "initrd /distro/test-iso/initrd" "$ESP/EFI/refind/refind.conf"
assert_contains "rEFInd quotes the cmdline" "options \"$CMDLINE\"" "$ESP/EFI/refind/refind.conf"
loader_refind_remove
assert_not_contains "rEFInd removes its block" "BEGIN distro-diskboot: test-iso" "$ESP/EFI/refind/refind.conf"

prepare_state dracut
: >"$EFI_LOG"
loader_efistub_add
assert_file "EFI stub copies the kernel as .efi" "$ESP/EFI/distro/test-iso/linux.efi"
assert_file "EFI stub stores the initrd" "$ESP/EFI/distro/test-iso/initrd"
assert_contains "EFI stub registers a NVRAM entry" \
  "--label Linux Mint Live ISO (test-iso, cinnamon)" "$EFI_LOG"
assert_contains "EFI stub passes the initrd path" \
  'initrd=\EFI\distro\test-iso\initrd' "$EFI_LOG"
loader_efistub_remove
assert_no_file "EFI stub removes its directory" "$ESP/EFI/distro/test-iso"

# --- archiso multi-kernel + microcode ---------------------------------------

prepare_state archiso
ISO_KERNELS=(linux linux-lts)
declare -gA ISO_KERNEL_MEMBER=([linux]="arch/boot/x86_64/vmlinuz-linux" [linux-lts]="arch/boot/x86_64/vmlinuz-linux-lts")
declare -gA ISO_INITRAMFS=([linux]="arch/boot/x86_64/initramfs-linux.img" [linux-lts]="arch/boot/x86_64/initramfs-linux-lts.img")
WITH_UCODE=1
loader_systemd_boot_add
assert_file "archiso creates an entry per kernel" "$ESP/loader/entries/distro-test-iso-linux-lts.conf"
assert_contains "archiso loads separate microcode" \
  "initrd  /distro/test-iso/amd-ucode.img" "$ESP/loader/entries/distro-test-iso-linux.conf"
assert_file "archiso stages the second kernel" "$ESP/distro/test-iso/vmlinuz-linux-lts"
WITH_UCODE=0

# --- ESP staging estimate & checksum verification ---------------------------

prepare_state casper
stage_expected=$(
  bsdtar -tvf "$ISO_FILE" 2>/dev/null |
    awk '$NF == "casper/vmlinuz" || $NF == "casper/initrd.lz" { sum += $5 } END { print sum + 0 }'
)
assert_eq "estimate_esp_staging sums kernel and initrd sizes" \
  "$stage_expected" "$(estimate_esp_staging)"

prepare_state casper
DISTRO=linuxmint
cp "$TMP/fake-casper.iso" "$TMP/linuxmint-27-cinnamon-64bit.iso"
cp "$TMP/fake-casper.iso" "$TMP/verify.iso"
SUM=$(iso_sha256 "$TMP/verify.iso")
put_web "https://example.invalid/27/sha256sum.txt" "$SUM *linuxmint-27-cinnamon-64bit.iso"
CHECKSUM_URL="https://example.invalid/27/sha256sum.txt"
if ( iso_verify "$TMP/verify.iso" \
  "https://example.invalid/27/linuxmint-27-cinnamon-64bit.iso" ) >/dev/null 2>&1; then
  ok "iso_verify accepts a matching sha256sum.txt"
else not_ok "iso_verify accepts a matching sha256sum.txt"; fi
put_web "https://example.invalid/27/sha256sum.txt" "$(printf '%064d' 0) *linuxmint-27-cinnamon-64bit.iso"
if ( iso_verify "$TMP/verify.iso" \
  "https://example.invalid/27/linuxmint-27-cinnamon-64bit.iso" ) >/dev/null 2>&1; then
  not_ok "iso_verify rejects a mismatched checksum"
else ok "iso_verify rejects a mismatched checksum"; fi
assert_no_file "iso_verify deletes the corrupted download" "$TMP/verify.iso"

# --- ISO resolution ---------------------------------------------------------

ISO_STORE="$TMP/store-iso"
mkdir -p "$ISO_STORE"
ISO_PLAN_ONLY=0; ISO_INSPECT_FILE=""; DRY_RUN=1; DOWNLOAD=0
STORE="$ISO_STORE"; ISO_SOURCE="$TMP/linuxmint-27-cinnamon-64bit.iso"; TAG=""
FORCE=0; STORE_AVAIL=10000000000; DISTRO=auto; DISTRO_AUTO=1

if resolve_iso >/dev/null 2>&1; then ok "dry-run resolves an ISO given with --iso"
else not_ok "dry-run resolves an ISO given with --iso"; fi
assert_eq "dry-run inspects the --iso source without copying it" "$TMP/linuxmint-27-cinnamon-64bit.iso" "$ISO_INSPECT_FILE"
assert_no_file "dry-run does not copy the ISO into the store" "$ISO_STORE/distro/linuxmint-27-cinnamon-64bit.iso"
assert_eq "the tag is derived from the ISO name" "linuxmint-27-cinnamon-64bit" "$TAG"
assert_eq "the distro is detected from an --iso" "linuxmint" "$DISTRO"

ISO_PLAN_ONLY=0; DOWNLOAD=1; ISO_SOURCE=""; TAG=""; STORE_UUID="AAAA-BBBB"
DISTRO=linuxmint; DISTRO_AUTO=0; EDITION=xfce; RELEASE=22.3
put_web "https://mirrors.edge.kernel.org/linuxmint/stable/22.3/" \
  '<a href="linuxmint-22.3-xfce-64bit.iso">iso</a>'
remote_size() { printf '1000'; }
if resolve_iso >/dev/null 2>&1; then ok "dry-run --download works without a local ISO"
else not_ok "dry-run --download works without a local ISO"; fi
assert_eq "dry-run --download switches to plan-only" "1" "$ISO_PLAN_ONLY"
assert_eq "plan-only derives the tag from the URL" "linuxmint-22.3-xfce-64bit" "$TAG"

ISO_PLAN_ONLY=0; DRY_RUN=0; DOWNLOAD=0; ISO_SOURCE="$TMP/linuxmint-27-cinnamon-64bit.iso"
TAG="copied"; FORCE=0; STORE="$ISO_STORE"
if resolve_iso >/dev/null 2>&1; then ok "a normal run copies the ISO into the store"
else not_ok "a normal run copies the ISO into the store"; fi
assert_file "the ISO is stored under <store>/distro" "$ISO_STORE/distro/linuxmint-27-cinnamon-64bit.iso"
assert_eq "an explicit tag is kept" "copied" "$TAG"

# --- dry-run ----------------------------------------------------------------

prepare_state casper
DRY_RUN=1
loader_systemd_boot_add >/dev/null 2>&1
assert_no_file "dry-run does not write entries" "$ESP/loader/entries/distro-test-iso-linux.conf"
DRY_RUN=0

# --- CLI smoke tests --------------------------------------------------------

if "$ROOT_DIR/bin/distro-diskboot" --help >/dev/null 2>&1; then
  ok "CLI --help exits successfully"
else not_ok "CLI --help exits successfully"; fi
if "$ROOT_DIR/bin/distro-diskboot" version 2>/dev/null | grep -q '^distro-diskboot 0\.1\.0$'; then
  ok "CLI version prints the tool name and version"
else not_ok "CLI version prints the tool name and version"; fi
if "$ROOT_DIR/bin/distro-diskboot" --definitely-not-an-option >/dev/null 2>&1; then
  not_ok "CLI rejects unknown options"
else ok "CLI rejects unknown options"; fi
deps_out=$("$ROOT_DIR/bin/distro-diskboot" deps 2>/dev/null)
if [[ $deps_out == *"Package manager"* ]]; then
  ok "CLI deps prints host package information"
else not_ok "CLI deps prints host package information"; fi
if "$ROOT_DIR/bin/distro-diskboot" list --store "$TMP/does-not-exist" >/dev/null 2>&1; then
  ok "CLI list does not fail when the store is missing"
else not_ok "CLI list does not fail when the store is missing"; fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
if ((FAIL > 0)); then exit 1; fi