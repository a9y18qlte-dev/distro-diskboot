# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and this project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.1.0] - 2026-12-26

First unified release, merging `cachyos-diskboot` and `linuxmint-diskboot` into
one multi-distribution utility.

### Added

- Distro profiles with official mirror and checksum discovery for:
  - **Linux Mint** (cinnamon, mate, xfce; `--release latest|27|22.3|...`)
  - **Ubuntu** and flavors (desktop, live-server, kubuntu, xubuntu, lubuntu,
    ubuntu-mate, ubuntu-budgie)
  - **Fedora** (Workstation, Server and all published Spins)
  - **CachyOS** and **Arch Linux** (archiso)
- Automatic ISO layout and distro detection (`--distro auto`, default) from
  archiso, casper and Fedora dracut images through `--iso`.
- Kernel command line builders for all three layouts (`img_dev`/`img_loop`,
  `boot=casper`/`iso-scan`, `root=live:CDLABEL=...`/`rd.live.image` and
  `inst.stage2=hd:LABEL=...`), with `--legacy`, `--toram`, `--splash`,
  `--with-ucode`, `--cow-size` and extra kernel parameters.
- Host distro / package manager detection and `deps` / `install-deps` commands
  for `apt`, `pacman`, `dnf`, `zypper`, `apk`, `emerge` and `xbps`.
- Apt-installable `.deb` package (`make deb` / `scripts/build-deb.sh`), plus
  `install.sh` and `make install` for any Linux distribution.
- Boot loader backends: systemd-boot, GRUB, Limine, rEFInd and EFI stub.
- Interactive menu with distro, release and edition selection.
- bash, zsh and fish completions, configuration file, docs, CI and 148 hermetic
  tests covering every profile, layout, checksum format and loader backend.