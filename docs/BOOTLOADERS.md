# Boot loader backends

Every backend receives the same ISO and the same kernel command line, but each
loader starts the kernel in its own way. Examples below use:

```text
tag        = linuxmint-27-cinnamon-64bit
DISTRO     = linuxmint (casper)
store      = /mnt/isostore (FAT32, UUID 7C24-A32D)
ESP        = /boot/efi
ISO file   = /mnt/isostore/distro/linuxmint-27-cinnamon-64bit.iso
kernel     = casper/vmlinuz
initrd     = casper/initrd.lz
cmdline    = boot=casper iso-scan/filename=/distro/linuxmint-27-cinnamon-64bit.iso username=mint hostname=mint noquiet nosplash
```

For Arch/CachyOS the staged files are named `vmlinuz-<kernel>` and
`initramfs-<kernel>.img` (one entry per kernel in the ISO); for Fedora dracut
they are `linux` (or `vmlinuz` for installer media) and `initrd` (or
`initrd.img`).

## systemd-boot (UEFI)

Kernel and initrd are extracted to `ESP/distro/<tag>/`:

```text
/boot/efi/distro/<tag>/vmlinuz
/boot/efi/distro/<tag>/initrd.lz
/boot/efi/loader/entries/distro-<tag>-linux.conf
/boot/efi/loader/entries/distro-<tag>-legacy.conf   (only with --legacy)
```

Generated entry:

```text
title   Linux Mint Live ISO (linuxmint-27-cinnamon-64bit)
linux   /distro/linuxmint-27-cinnamon-64bit/vmlinuz
initrd  /distro/linuxmint-27-cinnamon-64bit/initrd.lz
options boot=casper iso-scan/filename=/distro/linuxmint-27-cinnamon-64bit.iso username=mint hostname=mint noquiet nosplash
```

Check with `bootctl list`. The tool estimates the ESP space needed before
staging and aborts if it is too small (~110 MiB for Mint 27's initrd.lz).

## GRUB (UEFI and BIOS)

GRUB reads the ISO directly through `loopback`; nothing is extracted. The
executable fragment `/etc/grub.d/40_distro_iso` is regenerated via
`grub-mkconfig`:

```sh
#!/bin/sh
exec tail -n +3 "$0"
# BEGIN distro-diskboot: linuxmint-27-cinnamon-64bit
menuentry "Linux Mint Live ISO (linuxmint-27-cinnamon-64bit, cinnamon)" --class linuxmint --class linux {
    insmod part_gpt
    insmod part_msdos
    insmod fat
    insmod loopback
    insmod search_fs_uuid
    search --no-floppy --set=root --fs-uuid 7C24-A32D
    set isofile="/distro/linuxmint-27-cinnamon-64bit.iso"
    loopback loop $isofile
    linux (loop)/casper/vmlinuz boot=casper iso-scan/filename=/distro/linuxmint-27-cinnamon-64bit.iso username=mint hostname=mint noquiet nosplash --
    initrd (loop)/casper/initrd.lz
}
# END distro-diskboot: linuxmint-27-cinnamon-64bit
```

Set `GRUB_CFG` in `/etc/distro-diskboot.conf` if your distribution uses another
config path, or `--no-grub-update` to run `grub-mkconfig` yourself.

## Limine (UEFI and BIOS)

Kernel and initrd are staged on the FAT store and addressed with `uuid()`:

```text
/Linux Mint Live ISO (linuxmint-27-cinnamon-64bit, cinnamon)
    protocol: linux
    path: uuid(7C24-A32D):/distro/linuxmint-27-cinnamon-64bit/vmlinuz
    cmdline: boot=casper iso-scan/filename=/distro/linuxmint-27-cinnamon-64bit.iso username=mint hostname=mint noquiet nosplash
    module_path: uuid(7C24-A32D):/distro/linuxmint-27-cinnamon-64bit/initrd.lz
```

Config lives at `ESP/limine.conf` on UEFI, `$STORE/limine.conf` on BIOS.

## rEFInd (UEFI)

Kernel and initrd staged on the ESP, referenced from `refind.conf`:

```text
menuentry "Linux Mint Live ISO (linuxmint-27-cinnamon-64bit, cinnamon)" {
    icon /EFI/refind/icons/os_linux.png
    loader /distro/linuxmint-27-cinnamon-64bit/vmlinuz
    initrd /distro/linuxmint-27-cinnamon-64bit/initrd.lz
    options "boot=casper iso-scan/filename=/distro/linuxmint-27-cinnamon-64bit.iso username=mint hostname=mint noquiet nosplash"
    graphics on
}
```

## EFI stub (UEFI, opt-in)

Kernel copied as `ESP/EFI/distro/<tag>/<kernel>.efi`, initrd in the same
directory, NVRAM entry registered with `efibootmgr`. It has no menu, so pass
`add efistub` explicitly.