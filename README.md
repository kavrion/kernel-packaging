# kernel-packaging

Empaquetado Arch del kernel: `kernel`, `kernel-headers`, preset de mkinitcpio,
UKI, firma Secure Boot y publicación en `[x]`.

## Estado (F0.1)

El artefacto de arranque de F0.1 ya se construye, pero el paquete Arch **todavía
no**:

- `cargo xtask uefi [--release]` compila el stub y deja el PE en
  `../../target/x86_64-unknown-uefi/{debug,release}/kernel-uefi.efi`.
- `cargo xtask image [--release]` copia ese PE a
  `esp/EFI/BOOT/BOOTX64.EFI`.
- `PKGBUILD` es un esqueleto: `source=()` y `sha256sums=()` están vacíos,
  `build()` solo imprime un aviso y `_package` no instala `vmlinuz`. **No
  ejecutar `makepkg`** esperando un paquete funcional.
- Los nombres de paquete siguen siendo `kernel` y `kernel-headers`.

## Build F0.1 (funciona)

```bash
# PE UEFI suelto
cargo xtask uefi
cargo xtask uefi --release

# Staging en la ESP para QEMU/OVMF
cargo xtask image
cargo xtask image --release
```

Rutas:

```text
../../target/x86_64-unknown-uefi/debug/kernel-uefi.efi
../../target/x86_64-unknown-uefi/release/kernel-uefi.efi
esp/EFI/BOOT/BOOTX64.EFI
```

`esp/` es un artefacto local ignorado por git; `cargo xtask image` lo crea y
`run`/`screenshot` también lo preparan. Este PE es el arranque de F0.1, no un
`vmlinuz` Linux ni un módulo `.ko`.

## Contrato con Arch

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
instalación de `vmlinuz` y los headers.

## Ficheros

| Fichero | Uso |
|---|---|
| `PKGBUILD` | receta del paquete (esqueleto) |
| `kernel.preset` | preset de mkinitcpio |
| `uki.conf` | configuración de UKI |
| `sb-sign.sh` | firma Secure Boot (post-hook) |
| `docs/tecnica.md` | diseño detallado |

## Próximos pasos

1. Cablear `source=()` con el tarball/tag real del kernel.
2. Implementar `build()`/`_package` usando el PE de `cargo xtask uefi`.
3. Instalar `vmlinuz` y headers; validar el preset de mkinitcpio.
4. Firmas de release y publicación en `[x]`.
5. Prueba de instalación en QEMU y rollback a Linux.

## License

GPL-3.0-or-later. Copyright (C) 2026 xscriptor <x@xscriptor.com>. See `LICENSE`.

## Workspace

This repository is part of the Kavrion kernel workspace. Cross-repo crates use
sibling path dependencies (`../kernel-*`); check out the full workspace to build.
