# distro-diskboot

[![CI](https://github.com/a9y18qlte-dev/distro-diskboot/actions/workflows/ci.yml/badge.svg)](https://github.com/a9y18qlte-dev/distro-diskboot/actions/workflows/ci.yml)
[![Licencia: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**Un solo archivo `.sh`** para arrancar el **instalador de cualquier distro Linux**
desde el disco interno, sin USB. Crea sola la partición FAT32, baja y verifica el
ISO y configura **GRUB y Limine** con la opción
`Instalar <Distro> <Edición> <Versión>` en el menú de arranque.

Leer en: [English](README.md)

---

## Instalación

```bash
jj git clone https://github.com/a9y18qlte-dev/distro-diskboot.git
cd distro-diskboot

./distro-diskboot.sh install --user   # sin sudo, en ~/.local/bin
# o:
sudo ./distro-diskboot.sh install     # en /usr/local/bin
```

Copia **un único archivo** y crea enlaces a ese mismo archivo:

```text
distro-diskboot     asistente: pregunta distro, versión, edición y ISO
mint-diskboot       mismo asistente con Linux Mint marcada
ubuntu-diskboot     ... con Ubuntu marcada
fedora-diskboot     ... con Fedora marcada
cachyos-diskboot    ... con CachyOS marcada
arch-diskboot       ... con Arch marcada
```

No hay un script ni una edición por distro: **todo está en `distro-diskboot.sh`**.

## Uso

Ejecuta `distro-diskboot` o `mint-diskboot` en la terminal:

1. **Distro** (si no venías de un enlace por distro).
2. **Versión**: lista numerada + `otra`.
3. **Edición**: `cinnamon`/`mate`/`xfce` en Mint; `desktop`/`live-server`/
   sabores en Ubuntu; `workstation`/`server`/Spins en Fedora; etc.
4. **ISO**: descargar el oficial o usar un `.iso` local.

Luego **automáticamente** (sin preguntas opcionales):

- Reutiliza una FAT32 montada con >= 4 GiB libres o **crea una partición FAT32
  de 5 GiB** en espacio libre sin particionar (sin redimensionar ni borrar nada;
  pide confirmación).
- Copia el ISO, verifica SHA256, extrae kernel e initrd.
- Configura **GRUB** (`/etc/grub.d/40_distro_iso` + `grub-mkconfig`) y **Limine**
  (`limine.conf` con `uuid(...)`).
- Crea la opción **`Instalar <Distro> <Edición> <Versión> (<tag>)`**.

Reinicia y elige esa opción para arrancar el instalador.

> [!NOTE]
> Por ahora solo **GRUB y Limine**. Crear particiones requiere `sudo`.

## Comandos

`distro-diskboot`, `mint-diskboot`, `ubuntu-diskboot`, `fedora-diskboot`,
`cachyos-diskboot`, `arch-diskboot`, `install`, `deps`, `install-deps`,
`remove`, `--dry-run`, `help`, `version`.

```bash
bash tests/run.sh    # 52 pruebas herméticas, sin root
```