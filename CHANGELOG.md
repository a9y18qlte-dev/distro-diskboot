# Changelog

## [0.2.0] - 2026-12-26

Rewrite into a **single self-contained `.sh`** (`distro-diskboot.sh`) with one
interactive wizard and automatic disk/boot setup.

### Changed

- One file instead of a multi-file project; `install` copies that single file
  and creates symlinks (`mint-diskboot`, `ubuntu-diskboot`, `fedora-diskboot`,
  `cachyos-diskboot`, `arch-diskboot`) pointing to it — no per-distro scripts.
- Single wizard order: distro → version (numbered + custom) → edition (numbered
  per distro) → ISO (download or local). Store, loader and installer entry are
  configured automatically with no optional prompts.
- `auto_fat_store` reuses a mounted FAT32 partition with >= 4 GiB free or
  creates a new 5 GiB FAT32 partition in unpartitioned free space (never
  resizes/deletes existing partitions, asks confirmation first).
- Only GRUB and Limine are supported for now; entries are titled
  `Instalar <Distro> <Edición> <Versión> (<tag>)` so the boot option launches
  the distro installer.
- Removed AUR/.deb packaging and systemd-boot/rEFInd/EFI stub backends.

## [0.1.0] - 2026-12-26

Initial multi-profile release (merged from `cachyos-diskboot` and
`linuxmint-diskboot`).