# kernel-packaging

Empaquetado Arch del kernel: receta `PKGBUILD`, preset de mkinitcpio, UKI,
firma Secure Boot y publicación futura en `[x]`. Este repo **no es un crate**:
no tiene `Cargo.toml` y no se compila con `cargo`.

## Estado actual

El artefacto de arranque de F0.1 se construye fuera de este repo, con `xtask`
desde la raíz del workspace. El paquete Arch **todavía no** se construye:

- `cargo xtask uefi [--release]` compila el stub y deja el PE en
  `target/x86_64-unknown-uefi/{debug,release}/kernel-uefi.efi`.
- `cargo xtask image [--release]` copia ese PE a
  `esp/EFI/BOOT/BOOTX64.EFI`.
- `PKGBUILD` es un esqueleto: `source=()` y `sha256sums=()` están vacíos,
  `build()` solo imprime un aviso y `_package` no instala `vmlinuz` ni módulos.
  **No ejecutar `makepkg` esperando un paquete funcional.**
- `kernel.preset` apunta a `/usr/lib/modules/0.1.0-kernel/vmlinuz`, que el
  paquete aún no instala.
- `uki.conf` es una plantilla y no está referenciada por el preset ni instalada
  por el `PKGBUILD`.
- `sb-sign.sh` firma una imagen de forma manual; no hay post-hook de mkinitcpio
  instalado que lo invoque.
- Los nombres de paquete del esqueleto siguen siendo `kernel` y
  `kernel-headers`; el objetivo es `kavrion-kernel` (ver arriba).

## Reorientación 2026-12-11: kernel provider y xpm

La dirección aprobada cambia el objetivo de empaquetado:

- xpm es el gestor oficial de Kavrion y consumirá repos Arch/pacman (ALPM),
  además del repo propio `[x]`.
- El paquete objetivo pasa a ser **`kavrion-kernel`**: provee `linux` mediante
  `provides=('linux')` y declara `conflicts`/`replaces` contra `linux`,
  `linux-lts`, `linux-zen`, `linux-hardened` y variantes.
- **`kavrion-kernel-policy`** contiene las reglas desacopladas de bloqueo,
  paquetes protegidos y hooks; se instala con xpm.
- xpm bloquea kernels Arch salvo `--force`.
- Perfil por defecto `kavrion`; perfil opcional `arch-compat`.
- “Sin Linux” significa sin el kernel Linux: el userland Arch y piezas como
  `linux-api-headers`, `linux-firmware` o `linux-headers`/DKMS son modulares y
  opcionales.
- La modularización incluye piezas compiladas opcionales y una ABI propia de
  módulos cargables en caliente.

El `PKGBUILD` actual sigue siendo un esqueleto con los nombres antiguos
`kernel`/`kernel-headers`; el renombrado y la política se implementarán en el
workstream de integración Arch. Detalle en `docs/tecnica.md`.

## Build F0.1 (funciona, fuera de este repo)

Desde la raíz del workspace:

```bash
# PE UEFI suelto
cargo xtask uefi
cargo xtask uefi --release

# Staging en la ESP para QEMU/OVMF
cargo xtask image
cargo xtask image --release
```

Rutas resultantes:

```text
target/x86_64-unknown-uefi/debug/kernel-uefi.efi
target/x86_64-unknown-uefi/release/kernel-uefi.efi
esp/EFI/BOOT/BOOTX64.EFI
```

`esp/` es un artefacto local ignorado por git; `cargo xtask image` lo crea y
`run`/`screenshot` también lo preparan. Este PE es el arranque de F0.1, no un
`vmlinuz` Linux ni un módulo `.ko`.

## Contrato con Arch

Objetivo de F3:

- `/usr/lib/modules/$(uname -r)/vmlinuz` + fichero `pkgbase`.
- Headers en `build/` y `/usr/src/kernel`.
- Módulos zstd y `depmod` mediante hook de pacman.
- Preset `/etc/mkinitcpio.d/kernel.preset`.
- Dependencias: `coreutils`, `initramfs` (mkinitcpio), `kmod`.
- Convivencia con `linux`: no lo reemplaza; entrada de boot separada.

## Empaquetado objetivo (F3, no disponible)

Cuando `build()` y `_package` estén cableados, el flujo será:

```bash
makepkg -s
sudo pacman -U kernel-*.pkg.tar.zst kernel-headers-*.pkg.tar.zst
sudo mkinitcpio -P
sudo bootctl list
```

Hoy esos comandos no producen un kernel instalable: faltan la fuente, la
instalación de `vmlinuz`, los módulos y los headers.

## Ficheros

| Fichero | Uso |
|---|---|
| `PKGBUILD` | receta del paquete (esqueleto) |
| `kernel.preset` | preset de mkinitcpio (plantilla) |
| `uki.conf` | configuración de UKI (plantilla, sin cablear) |
| `sb-sign.sh` | firma Secure Boot manual; no es un hook |
| `rust-toolchain.toml` | pin de toolchain del workspace; no lo usa `makepkg` |
| `docs/README.md` | índice y estado |
| `docs/tecnica.md` | diseño detallado |
| `docs/estructura.md` | árbol y dónde añadir piezas |

## Firma manual (opcional)

`sb-sign.sh` comprueba que la imagen existe, que hay clave y certificado, y
evita firmar dos veces:

```bash
./sb-sign.sh imagen.efi
KERNEL_SB_KEY=/etc/kernel/secure-boot/db.key \
KERNEL_SB_CERT=/etc/kernel/secure-boot/db.crt \
  ./sb-sign.sh imagen.efi
```

Las claves no se guardan en este repo. El script no instala nada ni se integra
todavía en mkinitcpio.

## Próximos pasos

1. Cablear `source=()` con el tarball/tag real del kernel.
2. Implementar `build()`/`_package` usando el PE de `cargo xtask uefi`.
3. Instalar `vmlinuz`, módulos y headers; validar el preset de mkinitcpio.
4. Añadir hook de pacman y post-hook de firma; cablear `uki.conf`.
5. Firmas de release, SBOM y publicación en `[x]`.
6. Prueba de instalación en QEMU y rollback a Linux.

## Documentación

- [`docs/README.md`](docs/README.md): índice y estado.
- [`docs/tecnica.md`](docs/tecnica.md): paquete, mkinitcpio, UKI, Secure Boot,
  versionado y testing.
- [`docs/estructura.md`](docs/estructura.md): árbol, responsabilidades y dónde
  añadir presets/hooks.
## Licencia

Doble licencia: GPL-3.0-or-later o comercial Kavrion - X - Xscriptor. Copyright (C) 2026 Kavrion - X - Xscriptor <x@xscriptor.com>. Ver `LICENSE`, `LICENSE-GPL-3.0` y `COMMERCIAL.md`.

## Workspace

Este repositorio forma parte del workspace de kernel, pero está excluido del
workspace de Cargo porque no contiene un crate. Los artefactos que empaqueta
los produce `kernel`/`xtask` desde la raíz.
