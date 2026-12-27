# Troubleshooting

## Start here

```bash
sudo distro-diskboot detect
sudo distro-diskboot list
distro-diskboot deps
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS
```

Preview the exact changes before writing:

```bash
sudo distro-diskboot add --iso /path/to/your.iso --store /mnt/isostore --dry-run
```

## "missing command 'bsdtar'" / dependencies

Run `distro-diskboot deps` to see your host package manager and the exact
install command, then run `sudo distro-diskboot install-deps` (or execute the
printed command yourself).

## "store is not a mountpoint" / "store is not FAT32/vfat"

Mount the FAT32 partition first and pass `--store`:

```bash
sudo mount /dev/nvme0n1pN /mnt/isostore
sudo distro-diskboot add --distro linuxmint --download --store /mnt/isostore
```

## "not enough space on the ESP"

Mint 27's `casper/initrd.lz` is ~95 MiB and Ubuntu's `casper/initrd` ~85 MiB.
If systemd-boot, rEFInd or the EFI stub is selected and the ESP is separate from
`--store`, that much free space is needed on the ESP. Use a large FAT32 store as
the ESP, or choose GRUB/Limine which do not stage onto the ESP.

## "the ISO is 4 GiB or larger"

FAT32 cannot store files >= 4 GiB. Some modern ISOs (e.g. Ubuntu Studio 26.10)
exceed this limit; the tool refuses them. Use a smaller official ISO.

## "does not look like a supported live ISO" / "no matching initrd"

Check the layout with `bsdtar -tf /path/to/iso.iso | grep -iE 'vmlinuz|initrd|linux'`:

- archiso: `arch/boot/x86_64/vmlinuz-*` + `initramfs-*.img`
- casper: `casper/vmlinuz` + `casper/initrd[.lz|.gz]`
- Fedora: `boot/x86_64/loader/linux` + `initrd`, or `images/pxeboot/vmlinuz` + `initrd.img`

If your ISO is a different layout, it is not supported.

## "cannot find a <distro> '<edition>' ISO"

The release/edition may not be published upstream (e.g. CachyOS `cli`/`kde` or
Fedora's discontinued plain KDE spin). Check `distro-diskboot --help` for the
current edition list, pin `--release`, or download the ISO manually and use
`--iso PATH` (auto-detection supports older/custom archiso images).

## "checksum mismatch"

The download is deleted on mismatch. Retry, use another `--mirror`, or verify
manually against the distro's checksum file and pass `--iso`.

## Boot menu entry appears, but live initramfs drops to a prompt

1. Verify `iso-scan/filename` (or `img_loop`) matches the ISO's actual path on
   the FAT store: `/distro/<iso-name>.iso` from the partition root.
2. For Fedora, confirm `root=live:CDLABEL=<ISO-VOLID>` matches the ISO's volume
   label (`bsdtar` volume ID printed by `add`).
3. Try `--legacy` for a compatibility-mode entry (`nomodeset`, `noapic`, ...).
4. Avoid `--toram` on machines with little RAM.

## Secure Boot blocks the entry

The staged kernel and initrd are not signed. Disable Secure Boot or enroll your
own signing key.

## Nothing appears in the boot menu after `add`

- systemd-boot: `bootctl list`, then check default entry and timeout.
- GRUB: `add` runs `grub-mkconfig` unless `--no-grub-update` was passed.
- Limine: check `limine.conf` (ESP or store) and `loader install limine`.
- rEFInd: check `$ESP/EFI/refind/refind.conf`.
- EFI stub: `efibootmgr -v`; `remove` deletes entries containing
  `Live ISO (<tag>`.

## Removing everything

```bash
sudo distro-diskboot remove --tag <tag> --delete-iso
```