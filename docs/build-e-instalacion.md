# Build e instalación

Detalle canónico: [tecnica.md](tecnica.md) §2.2 y §5.

## Build local

El `PKGBUILD` de `kavrion-kernel` acepta dos fuentes:

1. `kernel.efi` en el directorio del `PKGBUILD` (build con artefacto externo).
2. El workspace local: detecta `../../Cargo.toml` y ejecuta
   `cargo xtask uefi --release --offline`. Se puede forzar con
   `KAVRION_WORKSPACE=/ruta/al/workspace`.

```bash
# Desde la raíz del workspace:
cargo xtask uefi --release

# Kernel:
cd repos/kernel-packaging
makepkg -f --nodeps --noconfirm

# Política:
cd policy
makepkg -f --nodeps --noconfirm

# Comprobaciones locales (sin root, sin red, sin QEMU):
bash tests/run.sh
```

`tests/run.sh` valida sintaxis Bash, el esquema TOML, el sha256 de la política
fijado en su `PKGBUILD`, `makepkg --printsrcinfo`, que el paquete del kernel
no instala en `/usr/lib/modules` ni llama a `mkinitcpio`/`depmod`, y ejecuta
`tests/sb-sign-test.sh` (que omite las pruebas de firma con aviso si faltan
`sbsign`/`sbverify`/`openssl`).

## Tarball de release

`cargo xtask dist` (en `kernel-tools`) empaqueta el árbol fuente reproducible:

```bash
# Desde la raíz del workspace:
cargo xtask dist                 # dist/kavrion-kernel-src-<pkgver>.tar.zst
cargo xtask dist --with-kbi      # añade kbi/kernel.efi + kbi/initramfs.cpio
cd dist && sha256sum -c SHA256SUMS
```

El archivo incluye `Cargo.toml`, `Cargo.lock`, `.cargo/config.toml`, `vendor/`,
`libs/`, `scripts/env.sh` y todos los `repos/kernel*`; excluye `target/`,
`esp/`, `.git`, logs, paquetes y `repos/kernel-tests/userland/build/`. El tar
usa entradas ordenadas, mtime fijo y owner/group 0 para que dos ejecuciones den
el mismo SHA-256.

Build desde un checkout limpio extraído del tarball:

```bash
source scripts/env.sh
cargo xtask image --release --offline
cd repos/kernel-packaging
makepkg -f --nodeps --noconfirm
```

El `PKGBUILD` actual sigue detectando el workspace en `../..` o usando
`kernel.efi`/`initramfs.cpio` locales; todavía no declara el tarball en
`source=()`.

## Instalación con xpm

```bash
xpm -S kavrion-kernel kavrion-kernel-policy
```

- `xpm` aplica `kavrion-kernel-policy` antes de resolver y después del plan:
  `linux` se bloquea salvo `--force`; los paquetes que dependen de `linux` se
  resuelven con `kavrion-kernel` por `provides`.
- Los scriptlets de `kavrion-kernel` no se ejecutan; xpm ejecuta la acción
  `kernel-sync` (KBI/generaciones) según la política.
- El `.INSTALL` incluido es un fallback para `pacman`/`makepkg` y también evita
  `mkinitcpio`/`depmod`.
