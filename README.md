# distro-diskboot

[![CI](https://github.com/a9y18qlte-dev/distro-diskboot/actions/workflows/ci.yml/badge.svg)](https://github.com/a9y18qlte-dev/distro-diskboot/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Boot **any Linux distro live ISO from an internal disk**, without a USB stick,
from **any** boot loader: systemd-boot, GRUB, Limine, rEFInd or the EFI stub.

Read this in: [Español](README.es.md)

---

## Supported distributions

| Distro | Layout | Editions / flavors / spins |
| --- | --- | --- |
| **Linux Mint** | casper | `cinnamon`, `mate`, `xfce` (any release: `latest`, `27`, `22.3`, ...) |
| **Ubuntu** | casper | `desktop`, `live-server`, `kubuntu`, `xubuntu`, `lubuntu`, `ubuntu-mate`, `ubuntu-budgie` |
| **Fedora** | dracut live | `workstation`, `server`, `xfce`, `lxqt`, `budgie`, `cinnamon`, `mate-compiz`, `sway`, `cosmic`, `soas`, `lxde`, `miraclewm`, `i3`, `kde-mobile` |
| **CachyOS** | archiso | `desktop`, `handheld` (+ any local ISO) |
| **Arch Linux** | archiso | `latest` (rolling) (+ any local archiso ISO) |

With `--iso PATH` the ISO layout and distro are **auto-detected from its
contents**, so any archiso / casper / Fedora dracut live ISO works even if it is
not in the list above (e.g. a custom or older CachyOS `cli`/`kde` ISO).

## What it does

1. Downloads (or copies) a live ISO to a FAT32 partition on your internal disk.
2. Verifies the SHA256 published in the distro's checksum file.
3. Extracts the kernel and initrd the ISO needs to start.
4. Writes boot entries for the boot loaders you already use.
5. On the next reboot you pick e.g. **Linux Mint Live ISO** and the live system
   starts exactly as if you had used a USB stick — installer, desktop and all.

The ISO stays on disk, so the live initramfs finds it by path (`img_loop`,
`iso-scan/filename`) and mounts its squashfs as the live root. Nothing is written
to the ISO itself, and your existing system keeps booting normally.

> [!WARNING]
> This tool does **not** create or resize partitions. You need a mounted FAT32
> partition with enough free space (4 GiB is plenty for most ISOs). Back up your
> data before touching partitions, and let the distro's installer do the real
> installation. ISOs >= 4 GiB are rejected (FAT32 file size limit).

## Install (apt / pacman / dnf / ...)

### Debian / Ubuntu / Linux Mint (apt-installable `.deb`)

```bash
jj git clone https://github.com/a9y18qlte-dev/distro-diskboot.git
cd distro-diskboot
make deb
sudo apt install ./dist/distro-diskboot_0.1.0_all.deb
```

The `.deb` depends only on `bash`, `coreutils`, `util-linux`, `curl` and
`libarchive-tools`, all available in apt.

### Any other distro

```bash
sudo distro-diskboot install-deps   # uses apt, pacman, dnf, zypper, apk, ...
sudo ./install.sh                   # or: sudo make install
```

`distro-diskboot deps` shows your detected host distro, package manager,
missing packages and the exact install command before you run anything.

## Quick start

### 1. Prepare a FAT32 partition

If you already have a mounted FAT32 partition with 4 GiB free, skip this step
and use its mountpoint as `--store`.

```bash
lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINTS
sudo sgdisk --new=0:0:+4G --typecode=0:0700 --change-name=0:ISOSTORE /dev/nvme0n1
sudo partprobe /dev/nvme0n1
sudo mkfs.vfat -F 32 -n ISOSTORE /dev/nvme0n1pN   # N is the new partition
sudo mkdir -p /mnt/isostore
sudo mount /dev/nvme0n1pN /mnt/isostore
```

### 2. Add the live ISO to the boot menu

```bash
# Linux Mint 22.3 Xfce
sudo distro-diskboot add --distro linuxmint --edition xfce --release 22.3 --download --store /mnt/isostore

# Ubuntu 24.04 Server
sudo distro-diskboot add --distro ubuntu --edition live-server --release 24.04 --download --store /mnt/isostore

# Fedora i3 Spin (última release)
sudo distro-diskboot add --distro fedora --edition i3 --download --store /mnt/isostore

# CachyOS desktop
sudo distro-diskboot add --distro cachyos --edition desktop --download --store /mnt/isostore

# Any local ISO (auto-detected)
sudo distro-diskboot add --iso ~/Downloads/linuxmint-27-cinnamon-64bit.iso --store /mnt/isostore
```

`add` without a loader name configures **every boot loader detected** on the
system. The EFI stub is never auto-detected because it has no menu: it is only
configured when you name it explicitly. To target one loader:

```bash
sudo distro-diskboot add systemd-boot --distro linuxmint --edition cinnamon --download --store /mnt/isostore
sudo distro-diskboot add grub --distro ubuntu --edition kubuntu --download --store /mnt/isostore
sudo distro-diskboot add limine --distro fedora --edition workstation --download --store /mnt/isostore
```

### 3. Boot it

Reboot and choose **\<Distro\> Live ISO (\<tag\>)** in your boot menu. The entry
starts the normal live environment; run the installer from there.

### 4. Clean up after installing

```bash
sudo distro-diskboot remove --tag linuxmint-22.3-xfce-64bit --delete-iso
```

## How each layout boots

| Layout | Distros | Kernel parameters |
| --- | --- | --- |
| archiso | Arch, CachyOS | `archisobasedir=arch img_dev=UUID=... img_loop=/distro/<iso> cow_spacesize=10G copytoram=auto` |
| casper | Mint, Ubuntu + flavors | `boot=casper iso-scan/filename=/distro/<iso> ...` (Mint adds `username=mint hostname=mint`) |
| dracut live | Fedora Workstation/Spins | `root=live:CDLABEL=<ISO-VOLID> rd.live.image iso-scan/filename=/distro/<iso> quiet rhgb` |
| dracut installer | Fedora Server DVD | `inst.stage2=hd:LABEL=<ISO-VOLID> iso-scan/filename=/distro/<iso>` |

| Boot loader | Firmware | Mechanism |
| --- | --- | --- |
| systemd-boot | UEFI | Kernel + initrd staged in `ESP/distro/<tag>/`, entries in `ESP/loader/entries/` |
| GRUB | UEFI, BIOS | `loopback loop` into the ISO from `/etc/grub.d/40_distro_iso` |
| Limine | UEFI, BIOS | Kernel + initrd staged on the FAT store, `uuid(<fs-uuid>):/...` paths |
| rEFInd | UEFI | Kernel + initrd staged in `ESP/distro/<tag>/`, `menuentry` in `refind.conf` |
| EFI stub | UEFI | Kernel copied as `.efi`, NVRAM entry via `efibootmgr` (opt-in) |

Details and generated examples: [docs/BOOTLOADERS.md](docs/BOOTLOADERS.md).
Internals: [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md).

## Commands

| Command | What it does |
| --- | --- |
| `add [loader]` | Copy/download the ISO and create entries (default: all detected) |
| `remove [loader]` | Remove entries and staged files |
| `list` | Show ISO files and installed live entries |
| `detect` | Show firmware, ESP, FAT partitions and detected loaders |
| `download` | Download the selected distro ISO into the store |
| `deps` | Show host package manager, required packages and install command |
| `install-deps` | Install required packages using the host package manager |
| `loader install NAME` | Install a boot loader |
| `help`, `version` | Help and version |

Useful options: `--distro`, `--edition`, `--release`, `--mirror`, `--iso`,
`--download`, `--store`, `--esp`, `--tag`, `--legacy`, `--toram`, `--splash`,
`--with-ucode`, `--cow-size`, `--kernel-params`, `--dry-run`, `--yes`.
Run `distro-diskboot --help` for the full list and editions per distro.

## Development

```bash
make check          # ShellCheck + 148 hermetic tests
make deb            # build the apt-installable .deb
bash tests/run.sh   # tests only
```

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT. See [LICENSE](LICENSE). This project is not affiliated with any of the
distributions it boots.