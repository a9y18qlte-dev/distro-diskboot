# distro-diskboot

[![CI](https://github.com/a9y18qlte-dev/distro-diskboot/actions/workflows/ci.yml/badge.svg)](https://github.com/a9y18qlte-dev/distro-diskboot/actions/workflows/ci.yml)
[![Licencia: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**Un solo archivo `.sh`** para arrancar el **instalador de cualquier distro Linux**
desde el disco interno, sin USB. Crea automáticamente la partición FAT32,
descarga/verifica el ISO y configura **GRUB y Limine** con la opción
`Instalar <Distro> <Edición> <Versión>` en el menú de arranque.

Leer en: [Español](README.es.md)

---

## Instalación (una sola línea)

```bash
jj git clone https://github.com/a9y18qlte-dev/distro-diskboot.git
cd distro-diskboot

# Sin sudo, para tu usuario:
./distro-diskboot.sh install --user

# O para todo el sistema:
sudo ./distro-diskboot.sh install
```

Eso copia **un único archivo** (`distro-diskboot.sh` → `distro-diskboot`) y crea
enlaces simbólicos a ese mismo archivo para cada distro:

```text
distro-diskboot     asistente: pregunta distro, versión, edición y ISO
mint-diskboot       abre el mismo asistente con Linux Mint preseleccionada
ubuntu-diskboot     ... con Ubuntu preseleccionada
fedora-diskboot     ... con Fedora preseleccionada
cachyos-diskboot    ... con CachyOS preseleccionada
arch-diskboot       ... con Arch Linux preseleccionada
```

No hay un script ni una edición por distro: **todo vive en `distro-diskboot.sh`**.

## Uso

Ejecuta `distro-diskboot` (o `mint-diskboot`, `ubuntu-diskboot`, ...) en la
terminal y responde el asistente:

1. **Distro**: Linux Mint, Ubuntu, Fedora, CachyOS o Arch Linux (si no venías de
   un acceso por distro).
2. **Versión**: lista numerada de releases reales + `otra (escribir versión)`.
3. **Edición / sabor / spin**: lista según la distro elegida
   (Mint: `cinnamon`, `mate`, `xfce`; Ubuntu: `desktop`, `live-server`,
   `kubuntu`, `xubuntu`, `lubuntu`, `ubuntu-mate`, `ubuntu-budgie`; Fedora:
   `workstation`, `server` y todos los Spins; CachyOS: `desktop`, `handheld`;
   Arch: `latest`) + `otra`.
4. **ISO**: descargar el oficial (con verificación SHA256) o usar un `.iso` local.

A partir de ahí **no hay más preguntas opcionales**: el script:

- Reutiliza una partición FAT32 montada con >= 4 GiB libres, o **crea una nueva
  partición FAT32 de 5 GiB** en el espacio libre sin particionar del disco
  (nunca redimensiona ni borra particiones existentes; pide confirmación antes).
- Copia el ISO a `<store>/distro/`, verifica el SHA256 y extrae kernel + initrd.
- Detecta **GRUB** y **Limine** instalados y escribe las entradas
  correspondientes (`/etc/grub.d/40_distro_iso` + `grub-mkconfig`, y
  `limine.conf` con `uuid(...)`).
- Crea la opción **`Instalar <Distro> <Edición> <Versión> (<tag>)`** en el menú.

Reinicia, elige esa opción y arranca el instalador de la distro.

> [!NOTE]
> Por ahora solo se configuran **GRUB y Limine**; más gestores se añadirán
> después. La creación de partición necesita `sudo` (el script te lo indica).

## Comandos

```bash
distro-diskboot                 # asistente único
mint-diskboot                   # asistente con Mint marcada
distro-diskboot install         # instalar el .sh y los enlaces
distro-diskboot install --user  # instalar en ~/.local/bin sin sudo
distro-diskboot deps            # ver dependencias de tu distro anfitriona
distro-diskboot install-deps    # instalarlas con apt/pacman/dnf/zypper/apk
distro-diskboot remove          # quitar la opción del instalador
distro-diskboot --dry-run ...   # ver el plan sin modificar nada
```

Dependencias: `bash >= 5.1`, `coreutils`, `util-linux`, `curl`, `libarchive-tools`
(`bsdtar`), más `sgdisk`/`sfdisk` si hay que crear la partición.

## Tests

```bash
bash tests/run.sh               # 52 pruebas herméticas, sin root ni ISO real
```