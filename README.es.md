# distro-diskboot

[![CI](https://github.com/a9y18qlte-dev/distro-diskboot/actions/workflows/ci.yml/badge.svg)](https://github.com/a9y18qlte-dev/distro-diskboot/actions/workflows/ci.yml)
[![Licencia: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Arranca **el ISO live de cualquier distro Linux desde un disco interno**, sin
USB, desde **cualquier** gestor de arranque: systemd-boot, GRUB, Limine, rEFInd
o EFI stub.

Read this in: [English](README.md)

---

## Distros soportadas

| Distro | Layout | Ediciones / sabores / spins |
| --- | --- | --- |
| **Linux Mint** | casper | `cinnamon`, `mate`, `xfce` (cualquier versión: `latest`, `27`, `22.3`, ...) |
| **Ubuntu** | casper | `desktop`, `live-server`, `kubuntu`, `xubuntu`, `lubuntu`, `ubuntu-mate`, `ubuntu-budgie` |
| **Fedora** | dracut live | `workstation`, `server`, `xfce`, `lxqt`, `budgie`, `cinnamon`, `mate-compiz`, `sway`, `cosmic`, `soas`, `lxde`, `miraclewm`, `i3`, `kde-mobile` |
| **CachyOS** | archiso | `desktop`, `handheld` (+ cualquier ISO local) |
| **Arch Linux** | archiso | `latest` (+ cualquier ISO archiso local) |

Con `--iso RUTA` la distro y el layout se **detectan automáticamente** por el
contenido del ISO, así que sirve para cualquier ISO archiso / casper / dracut
(aunque no esté en la tabla).

## Qué hace

1. Descarga (o copia) un ISO live a una partición FAT32 del disco interno.
2. Verifica el SHA256 publicado por la distro.
3. Extrae el kernel y el initrd que necesita el ISO.
4. Escribe entradas para los gestores de arranque que ya tengas.
5. Al reiniciar eliges p. ej. **Linux Mint Live ISO** y arranca el entorno live
   con el instalador, igual que con un USB.

> [!WARNING]
> Esta herramienta **no** crea ni redimensiona particiones. Necesitas una
> partición FAT32 montada con espacio suficiente (4 GiB sobran en la mayoría de
> casos). Haz copia de seguridad antes de tocar particiones. Los ISO >= 4 GiB se
> rechazan por el límite de FAT32.

## Instalación (apt / pacman / dnf / ...)

### Debian / Ubuntu / Linux Mint (`.deb` instalable con apt)

```bash
jj git clone https://github.com/a9y18qlte-dev/distro-diskboot.git
cd distro-diskboot
make deb
sudo apt install ./dist/distro-diskboot_0.1.0_all.deb
```

El `.deb` solo depende de `bash`, `coreutils`, `util-linux`, `curl` y
`libarchive-tools`.

### Cualquier otra distro

```bash
distro-diskboot deps          # muestra tu gestor y paquetes necesarios
sudo distro-diskboot install-deps   # instala con apt, pacman, dnf, zypper, apk...
sudo ./install.sh             # o: sudo make install
```

## Inicio rápido

### 1. Prepara una partición FAT32

```bash
lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINTS
sudo sgdisk --new=0:0:+4G --typecode=0:0700 --change-name=0:ISOSTORE /dev/nvme0n1
sudo partprobe /dev/nvme0n1
sudo mkfs.vfat -F 32 -n ISOSTORE /dev/nvme0n1pN
sudo mkdir -p /mnt/isostore
sudo mount /dev/nvme0n1pN /mnt/isostore
```

### 2. Añade el ISO al menú de arranque

```bash
# Linux Mint 22.3 Xfce
sudo distro-diskboot add --distro linuxmint --edition xfce --release 22.3 --download --store /mnt/isostore

# Ubuntu 24.04 Server
sudo distro-diskboot add --distro ubuntu --edition live-server --release 24.04 --download --store /mnt/isostore

# Fedora i3 Spin
sudo distro-diskboot add --distro fedora --edition i3 --download --store /mnt/isostore

# ISO local (detección automática)
sudo distro-diskboot add --iso ~/Descargas/linuxmint-27-cinnamon-64bit.iso --store /mnt/isostore
```

Opciones principales: `--distro`, `--edition`, `--release`, `--mirror`, `--iso`,
`--download`, `--store`, `--esp`, `--tag`, `--legacy`, `--toram`, `--splash`,
`--with-ucode`, `--cow-size`, `--kernel-params`, `--dry-run`, `--yes`. Ver
`distro-diskboot --help` para todas las ediciones.

### 3. Arranca y limpia

Reinicia y elige **\<Distro\> Live ISO (\<tag\>)**. Tras instalar:

```bash
sudo distro-diskboot remove --tag linuxmint-22.3-xfce-64bit --delete-iso
```

## Comandos

`add`, `remove`, `list`, `detect`, `download`, `deps`, `install-deps`,
`loader install NAME`, `help`, `version`.

Más detalles: [docs/BOOTLOADERS.md](docs/BOOTLOADERS.md),
[docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md) y
[docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).

## Desarrollo

```bash
make check          # ShellCheck + 148 tests herméticos
make deb            # paquete .deb instalable con apt
bash tests/run.sh
```

Licencia MIT. Proyecto no afiliado a las distribuciones que arranca.