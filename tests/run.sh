#!/usr/bin/env bash
# Hermetic test suite for the single-file distro-diskboot.sh CLI.
set -Eeuo pipefail

ROOT_DIR=$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd)
NO_COLOR=1
export NO_COLOR

# shellcheck source=distro-diskboot.sh
source "$ROOT_DIR/distro-diskboot.sh"

TMP=$(mktemp -d)
trap 'rm -rf "${TMP:?}"' EXIT
FAKEBIN="$TMP/bin"
mkdir -p "$FAKEBIN" "$TMP/web"
cat >"$FAKEBIN/limine" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${LIMINE_LOG:?}"
exit 0
EOF
chmod +x "$FAKEBIN/limine"
export LIMINE_LOG="$TMP/limine.log"
for cmd in grub-mkconfig grub-install; do
  printf '#!/usr/bin/env bash\nexit 0\n' >"$FAKEBIN/$cmd"
  chmod +x "$FAKEBIN/$cmd"
done
export PATH="$FAKEBIN:$PATH"

PASS=0; FAIL=0
ok() { PASS=$((PASS + 1)); printf 'ok   - %s\n' "$1"; }
not_ok() { FAIL=$((FAIL + 1)); printf 'FAIL - %s\n' "$1"; }
assert_eq() {
  if [[ $3 == "$2" ]]; then ok "$1"; else not_ok "$1 (expected '$2', got '$3')"; fi
}
assert_contains() {
  if grep -qF -- "$2" "$3"; then ok "$1"; else not_ok "$1 (missing '$2' in $3)"; fi
}
assert_not_contains() {
  if grep -qF -- "$2" "$3" 2>/dev/null; then not_ok "$1 (unexpected '$2' in $3)"; else ok "$1"; fi
}
assert_string_contains() {
  if [[ $3 == *"$2"* ]]; then ok "$1"; else not_ok "$1 (missing '$2' in '$3')"; fi
}
assert_file() { if [[ -f $2 ]]; then ok "$1"; else not_ok "$1 (missing $2)"; fi; }
assert_no_file() { if [[ ! -e $2 ]]; then ok "$1"; else not_ok "$1 (unexpected $2)"; fi; }

put_web() {
  local key
  key=$(printf '%s' "$1" | md5sum | awk '{print $1}')
  printf '%s' "$2" >"$TMP/web/$key"
}
profile_fetch() {
  local key
  key=$(printf '%s' "$1" | md5sum | awk '{print $1}')
  [[ -f $TMP/web/$key ]] || return 1
  cat "$TMP/web/$key"
}

# --- fake ISOs for the three layouts ----------------------------------------

mkdir -p "$TMP/archiso/arch/boot/x86_64"
printf 'KERNEL-ARCH' >"$TMP/archiso/arch/boot/x86_64/vmlinuz-linux"
printf 'INITRD-ARCH' >"$TMP/archiso/arch/boot/x86_64/initramfs-linux.img"
( cd "$TMP/archiso" && bsdtar -cf "$TMP/fake-arch.iso" arch )

mkdir -p "$TMP/casper/casper"
printf 'KERNEL-MINT' >"$TMP/casper/casper/vmlinuz"
printf 'INITRD-MINT' >"$TMP/casper/casper/initrd.lz"
( cd "$TMP/casper" && bsdtar -cf "$TMP/fake-casper.iso" casper )

mkdir -p "$TMP/dracut/boot/x86_64/loader"
printf 'KERNEL-FEDORA' >"$TMP/dracut/boot/x86_64/loader/linux"
printf 'INITRD-FEDORA' >"$TMP/dracut/boot/x86_64/loader/initrd"
( cd "$TMP/dracut" && bsdtar -cf "$TMP/fake-dracut.iso" boot )

# --- system detection functions must exist in the single file -------------
detect_firmware
assert_eq "detect_firmware sets UEFI" "0 or 1" "$([[ $UEFI == 0 || $UEFI == 1 ]] && echo '0 or 1')"
detect_loaders
ok "detect_loaders runs"

# --- host package manager ---------------------------------------------------
HOST_PM=apt
assert_eq "apt hint maps bsdtar to libarchive-tools" \
  "sudo apt install --no-install-recommends libarchive-tools" \
  "$(host_install_command "$(host_package_name bsdtar libarchive)")"
HOST_PM=pacman
assert_eq "pacman hint maps bsdtar to libarchive" \
  "sudo pacman -S --needed libarchive" \
  "$(host_install_command "$(host_package_name bsdtar libarchive)")"
HOST_PM=dnf
assert_string_contains "dnf hint" "sudo dnf install -y" "$(host_install_command libarchive)"
HOST_PM=apt

# --- distro profiles -------------------------------------------------------
DISTRO=cachyos; EDITION=kde; RELEASE=latest; MIRROR=""
put_web "https://mirror.cachyos.org/ISO/desktop/" '<a href="261123/">261123/</a>'
put_web "https://mirror.cachyos.org/ISO/desktop/261123/" '<a href="cachyos-desktop-linux-261123.iso">iso</a>'
EDITION=desktop
assert_eq "cachyos latest ISO" \
  "https://mirror.cachyos.org/ISO/desktop/261123/cachyos-desktop-linux-261123.iso" "$(profile_latest_iso)"
assert_eq "cachyos checksum" \
  "https://mirror.cachyos.org/ISO/desktop/261123/cachyos-desktop-linux-261123.iso.sha256" \
  "$(profile_checksum_url "$(profile_latest_iso)")"
assert_eq "cachyos checksum parse" "deadbeef" \
  "$(profile_checksum_expected 'deadbeef *cachyos-desktop-linux-261123.iso' cachyos-desktop-linux-261123.iso)"

DISTRO=arch; EDITION=latest; RELEASE=latest
put_web "https://geo.mirror.pkgbuild.com/iso/latest/" '<a href="archlinux-2026.12.01-x86_64.iso">iso</a>'
assert_eq "arch latest ISO" \
  "https://geo.mirror.pkgbuild.com/iso/latest/archlinux-2026.12.01-x86_64.iso" "$(profile_latest_iso)"

put_web "https://mirrors.edge.kernel.org/linuxmint/stable/22.3/" '<a href="linuxmint-22.3-xfce-64bit.iso">iso</a>'
DISTRO=linuxmint; EDITION=xfce; RELEASE=22.3
assert_eq "mint 22.3 xfce ISO" \
  "https://mirrors.edge.kernel.org/linuxmint/stable/22.3/linuxmint-22.3-xfce-64bit.iso" "$(profile_latest_iso)"
assert_eq "mint checksum URL" \
  "https://mirrors.edge.kernel.org/linuxmint/stable/22.3/sha256sum.txt" \
  "$(profile_checksum_url "$(profile_latest_iso)")"

DISTRO=ubuntu; EDITION=live-server; RELEASE=24.04
put_web "https://releases.ubuntu.com/24.04/" '<a href="ubuntu-24.04.4-live-server-amd64.iso">iso</a>'
assert_eq "ubuntu live-server ISO" \
  "https://releases.ubuntu.com/24.04/ubuntu-24.04.4-live-server-amd64.iso" "$(profile_latest_iso)"
DISTRO=ubuntu; EDITION=kubuntu; RELEASE=24.04
put_web "https://cdimage.ubuntu.com/kubuntu/releases/24.04/release/" '<a href="kubuntu-24.04.5-desktop-amd64.iso">iso</a>'
assert_eq "ubuntu flavor kubuntu ISO" \
  "https://cdimage.ubuntu.com/kubuntu/releases/24.04/release/kubuntu-24.04.5-desktop-amd64.iso" \
  "$(profile_latest_iso)"

DISTRO=fedora; EDITION=i3; RELEASE=43
put_web "https://download.fedoraproject.org/pub/fedora/linux/releases/43/Spins/x86_64/iso/" \
  '<a href="./Fedora-i3-Live-43-1.6.x86_64.iso">iso</a><a href="./Fedora-Spins-43-1.6-x86_64-CHECKSUM">chk</a>'
assert_eq "fedora i3 spin with ./ hrefs" \
  "https://download.fedoraproject.org/pub/fedora/linux/releases/43/Spins/x86_64/iso/Fedora-i3-Live-43-1.6.x86_64.iso" \
  "$(profile_latest_iso)"
assert_eq "fedora CHECKSUM parse" "1234abcd" \
  "$(profile_checksum_expected 'SHA256 (Fedora-i3-Live-43-1.6.x86_64.iso) = 1234abcd' Fedora-i3-Live-43-1.6.x86_64.iso)"

# --- ISO auto-detection + cmdlines ------------------------------------------
DISTRO=auto; DISTRO_AUTO=1; EDITION=""; RELEASE=latest
ISO_BASENAME="linuxmint-27-cinnamon-64bit.iso"
ISO_LISTING=$(bsdtar -tf "$TMP/fake-casper.iso")
ISO_VOLID="Linux Mint 27"
ISO_FILE="$TMP/fake-casper.iso"
profile_detect_from_iso
assert_eq "auto-detect casper" "casper" "$LAYOUT"
assert_eq "auto-detect mint" "linuxmint" "$DISTRO"
profile_inspect_iso
assert_eq "casper kernel" "casper/vmlinuz" "${ISO_KERNEL_MEMBER[linux]}"
assert_eq "casper initrd" "casper/initrd.lz" "${ISO_INITRAMFS[linux]}"

ISO_BASENAME="Fedora-Workstation-Live-43.iso"
ISO_LISTING=$(bsdtar -tf "$TMP/fake-dracut.iso")
ISO_VOLID="Fedora-WS-Live-43"
ISO_FILE="$TMP/fake-dracut.iso"
profile_detect_from_iso
assert_eq "auto-detect dracut" "dracut" "$LAYOUT"
assert_eq "auto-detect fedora" "fedora" "$DISTRO"
profile_inspect_iso
assert_eq "dracut kernel" "boot/x86_64/loader/linux" "${ISO_KERNEL_MEMBER[linux]}"

STORE_UUID="AAAA-BBBB"; ISO_REL="distro/test.iso"
LAYOUT=casper; DISTRO=linuxmint
build_iso_cmdline
assert_string_contains "casper cmdline" "boot=casper iso-scan/filename=/distro/test.iso" "$CMDLINE"
assert_string_contains "mint credentials" "username=mint" "$CMDLINE"
LAYOUT=dracut; DISTRO=fedora; INSTALLER=0
build_iso_cmdline
assert_string_contains "fedora CDLABEL" "root=live:CDLABEL=Fedora-WS-Live-43" "$CMDLINE"
assert_string_contains "fedora rd.live.image" "rd.live.image" "$CMDLINE"

# --- installer menu title + GRUB/Limine backends ---------------------------
ESP="$TMP/esp"; STORE="$TMP/store"; BOOT="$TMP/boot"
mkdir -p "$ESP" "$STORE" "$BOOT"
STORE_UUID="AAAA-BBBB"; TAG="mint-xfce"; EDITION=xfce; RELEASE=22.3
DISTRO=linuxmint; DISTRO_TITLE="Linux Mint"; DISTRO_CLASS=linuxmint; DISTRO_EDITION=xfce
ISO_KERNELS=(linux)
declare -gA ISO_KERNEL_MEMBER=([linux]="casper/vmlinuz")
declare -gA ISO_INITRAMFS=([linux]="casper/initrd.lz")
ISO_STAGE_KERNEL=vmlinuz; ISO_STAGE_INITRD=initrd.lz
ISO_FILE="$TMP/fake-casper.iso"; ISO_LISTING=$(bsdtar -tf "$TMP/fake-casper.iso")
CMDLINE="boot=casper iso-scan/filename=/distro/linuxmint-22.3-xfce-64bit.iso username=mint hostname=mint noquiet nosplash"
CMDLINE_LEGACY="$CMDLINE noapic noacpi irqpoll nomodeset"
TIMEOUT=5; LEGACY=0; DRY_RUN=0; GRUB_REGENERATE=0; UEFI=1
assert_eq "installer menu title" "Instalar Linux Mint xfce 22.3 (mint-xfce)" "$(menu_title)"

GRUB_CUSTOM_FILE="$TMP/grub.d/40_distro_iso"
loader_grub_add
# shellcheck disable=SC2016
assert_contains "GRUB loopback" 'loopback loop $isofile' "$GRUB_CUSTOM_FILE"
printf 'path: uuid(F6E9-D555):/distro/test-iso/vmlinuz\n' >"$ESP/limine.conf"
DRY_RUN=0; ESP="$TMP/esp"
path_is_mountpoint() { true; }
is_vfat() { true; }
require_root() { :; }
cmd_fix_limine >/dev/null 2>&1
assert_contains "fix-limine converts short FAT uuid() to boot()" \
  "path: boot():/distro/test-iso/vmlinuz" "$ESP/limine.conf"
assert_contains "GRUB installer entry" 'menuentry "Instalar Linux Mint xfce 22.3 (mint-xfce, xfce)" --class linuxmint --class linux' "$GRUB_CUSTOM_FILE"
assert_contains "GRUB kernel" "linux (loop)/casper/vmlinuz $CMDLINE --" "$GRUB_CUSTOM_FILE"
loader_grub_add
assert_eq "GRUB idempotent" "1" "$(grep -c 'BEGIN distro-diskboot: mint-xfce' "$GRUB_CUSTOM_FILE")"
loader_grub_remove
assert_not_contains "GRUB removes block" "BEGIN distro-diskboot: mint-xfce" "$GRUB_CUSTOM_FILE"

loader_limine_add
assert_file "Limine writes limine.conf" "$ESP/limine.conf"
assert_contains "Limine boot() path" "path: boot():/distro/mint-xfce/vmlinuz" "$ESP/limine.conf"
assert_contains "Limine installer entry" "/Instalar Linux Mint xfce 22.3 (mint-xfce, xfce)" "$ESP/limine.conf"
assert_file "Limine stages kernel" "$STORE/distro/mint-xfce/vmlinuz"
loader_limine_remove
assert_not_contains "Limine removes block" "BEGIN distro-diskboot: mint-xfce" "$ESP/limine.conf"

auto_detect_loaders
assert_eq "auto-detect only grub and limine" "grub limine" "${LOADERS[*]}"

mkdir -p "$ESP/EFI/limine"
: >"$TMP/limine.conf"
printf 'EFI-BINARY' >"$ESP/EFI/limine/limine_x64.efi"
: >"$LIMINE_LOG"
limine_enroll_config "$TMP/limine.conf"
assert_contains "limine_enroll_config resets the config checksum" \
  "enroll-config $ESP/EFI/limine/limine_x64.efi --reset" "$LIMINE_LOG"

# --- single wizard ---------------------------------------------------------
DISTRO=auto; DISTRO_AUTO=1; DISTRO_TITLE="Linux"; RELEASE=latest; EDITION=""
DOWNLOAD=0; ISO_SOURCE=""; ASSUME_YES=0; COMMAND=""
printf '1\n3\n3\n1\n' >"$TMP/answers"
distro_wizard <"$TMP/answers"
assert_eq "wizard selects mint" "linuxmint" "$DISTRO"
assert_eq "wizard selects 22.3" "22.3" "$RELEASE"
assert_eq "wizard selects xfce" "xfce" "$EDITION"
assert_eq "wizard selects download" "1" "$DOWNLOAD"
assert_eq "wizard sets add command" "add" "$COMMAND"

# --- self-install creates one .sh plus symlinks ----------------------------
INSTALL_USER=1; INSTALL_DIR="$TMP/installed"; DRY_RUN=0
cmd_install_self
assert_file "install copies the single .sh" "$TMP/installed/distro-diskboot"
for link in "${LAUNCHER_NAMES[@]}"; do
  assert_file "install creates symlink $link" "$TMP/installed/$link"
done
assert_eq "symlinks point to the same file" "distro-diskboot" "$(readlink "$TMP/installed/mint-diskboot")"

# --- full cmd_add dry-run (catches missing helper functions) --------------
DISTRO=linuxmint; DISTRO_AUTO=0; DISTRO_TITLE="Linux Mint"; DISTRO_CLASS=linuxmint
DISTRO_EDITION=xfce; EDITION=xfce; RELEASE=22.3; DOWNLOAD=0
ISO_SOURCE="$TMP/fake-casper.iso"; STORE="$TMP/store"; TAG="dry-tag"
ESP=""; is_vfat() { false; }
auto_fat_store() { STORE="$TMP/store"; STORE_UUID="AAAA-BBBB"; STORE_AVAIL=10000000000; }
DRY_RUN=1; ASSUME_YES=1; GRUB_REGENERATE=0
if ( cmd_add ) >"$TMP/cmd_add.out" 2>&1; then
  ok "cmd_add --dry-run completes"
else
  not_ok "cmd_add --dry-run completes"
  tail -5 "$TMP/cmd_add.out" >&2
fi
assert_string_contains "cmd_add dry-run prints the installer entry" \
  "Instalar Linux Mint xfce 22.3 (dry-tag" "$(cat "$TMP/cmd_add.out")"
assert_no_file "cmd_add dry-run writes no staged kernel" "$STORE/distro/dry-tag/vmlinuz"
DRY_RUN=0

# --- CLI smoke -------------------------------------------------------------
if "$ROOT_DIR/distro-diskboot.sh" version 2>/dev/null | grep -q '^distro-diskboot 0\.2\.0$'; then
  ok "CLI version prints 0.2.0"
else not_ok "CLI version prints 0.2.0"; fi
if "$ROOT_DIR/distro-diskboot.sh" --help 2>/dev/null | grep -q 'mint-diskboot'; then
  ok "CLI help documents per-distro symlinks"
else not_ok "CLI help documents per-distro symlinks"; fi
if "$ROOT_DIR/distro-diskboot.sh" --unknown >/dev/null 2>&1; then
  not_ok "CLI rejects unknown options"
else ok "CLI rejects unknown options"; fi
deps_out=$("$ROOT_DIR/distro-diskboot.sh" deps 2>/dev/null)
if [[ $deps_out == *"Package manager"* ]]; then
  ok "CLI deps prints host package info"
else not_ok "CLI deps prints host package info"; fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
if ((FAIL > 0)); then exit 1; fi