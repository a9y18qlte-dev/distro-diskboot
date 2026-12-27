# How it works

## Three live ISO layouts

| Layout | Distros | ISO contents | Boot mechanism |
| --- | --- | --- | --- |
| archiso | Arch, CachyOS | `<basedir>/boot/<arch>/vmlinuz-*`, `initramfs-*.img` | `img_dev` + `img_loop` hook mounts the ISO |
| casper | Mint, Ubuntu + flavors | `casper/vmlinuz`, `casper/initrd[.lz]` | `iso-scan/filename` finds the ISO |
| dracut | Fedora | `boot/x86_64/loader/linux`, `initrd`; installer media: `images/pxeboot/vmlinuz`, `initrd.img` | `root=live:CDLABEL=<volid> rd.live.image` (or `inst.stage2=hd:LABEL=<volid>`) |

`--iso` auto-detects the layout from the ISO file listing and guesses the distro
from the ISO9660 volume ID and file name. `--distro` overrides the guess.

The ISO9660 volume ID is read directly from the primary volume descriptor
(offset 32808, 32 bytes) and exposed as `ISO_VOLID` — Fedora uses it for
`CDLABEL=` / `LABEL=`.

## Mirror and checksum discovery

Each distro profile knows its mirror layout and checksum file format:

| Distro | Checksum file | Format |
| --- | --- | --- |
| CachyOS | `<iso>.sha256` | `<hash>  <name>` |
| Arch | `sha256sums.txt` | `<hash>  <name>` |
| Linux Mint | `sha256sum.txt` | `<hash> *<name>` |
| Ubuntu | `SHA256SUMS` | `<hash> *<name>` |
| Fedora | `*-CHECKSUM` | `SHA256 (<name>) = <hash>` |

Mirrors that use `href="./file"` are normalized before parsing. `--release`
defaults to `latest`; pin a version (e.g. `22.3`, `24.04`, `43`) for reproducible
installs. Checksum mismatches delete the download before any boot config changes.

## Staging

GRUB reads the ISO directly via `loopback`. systemd-boot, Limine, rEFInd and the
EFI stub need the kernel and initrd on FAT, so they are extracted from the ISO
into `<esp|store>/distro/<tag>/`.

## Idempotency and removal

Every generated config block is wrapped in:

```text
# BEGIN distro-diskboot: <tag>
...
# END distro-diskboot: <tag>
```

Re-running `add` replaces only that tag's block. `remove` deletes the blocks,
staged files and (with `--delete-iso`) the ISO, without touching anything else.

## Host utility

`detect_host` inspects `/etc/os-release` and available package managers
(`apt`, `pacman`, `dnf`, `zypper`, `apk`, `emerge`, `xbps`) so that error hints,
`deps` and `install-deps` always match the machine running the tool. The tool
itself has no distro-specific runtime dependency beyond bash, coreutils,
util-linux, curl and libarchive's `bsdtar`.