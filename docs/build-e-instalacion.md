# Build e instalación

Detalle canónico: [tecnica.md](tecnica.md) §2.2 y §5. Instalador y medio live:
[instalador-y-iso.md](instalador-y-iso.md).

## Build local

El `PKGBUILD` de `kavrion-kernel` acepta dos fuentes:

1. `kernel.efi` e `initramfs.cpio` en el directorio del `PKGBUILD` (artefactos
   prebuilt).
2. El workspace local: ejecuta `cargo xtask uefi --release --offline`, copia
   `target/x86_64-unknown-uefi/release/kernel-uefi.efi` y compila el initramfs
   oficial con `initramfs/build.sh`. Se puede forzar el workspace con
   `KAVRION_WORKSPACE=/ruta/al/workspace`.

```bash
# Desde la raíz del workspace:
source scripts/env.sh
cargo xtask uefi --release
bash repos/kernel-packaging/initramfs/build.sh

# Kernel (Arch package):
cd repos/kernel-packaging
makepkg -f --nodeps --noconfirm

# Política:
cd policy
makepkg -f --nodeps --noconfirm

# Comprobaciones locales (sin root, sin red, sin QEMU):
bash tests/run.sh
```

`tests/run.sh` valida sintaxis (incluidos `scripts/`, `installer/`, `tools/` e
`iso/`), compila el initramfs oficial, ejecuta `tests/kernel-sync-test.sh` y
`tests/installer-test.sh`, valida el esquema TOML, el sha256 de la política
fijado en su `PKGBUILD`, `makepkg --printsrcinfo`, que el paquete del kernel no
instala en `/usr/lib/modules` ni llama a `mkinitcpio`/`depmod`, y ejecuta
`tests/sb-sign-test.sh` (que omite las pruebas de firma con aviso si faltan
`sbsign`/`sbverify`/`openssl`).

## Empaquetado con xpkg y repositorio local

```bash
# Desde la raíz del workspace (repos/xpm y repos/xpkg disponibles):
bash repos/kernel-packaging/tools/build-packages.sh
# Salida por defecto: cache/kavrion-repo/
#   packages/*.xp          kavrion-kernel, policy, scripts, xpm, xpkg
#   repo/kavrion.db        base de sincronización de xpm
#   repo/kavrion.files
#   repo/*.xp
```

El script construye primero el PE UEFI release y el initramfs oficial si hace
falta (usar `KAVRION_SKIP_BUILD=1` para reutilizarlos), y empaqueta con
`xpkg`:

- `xpkg kavrion kernel --artifacts ... --outdir ... --release <pkgrel>`;
- `xpkg build -f policy/XBUILD`;
- `xpkg build -f scripts/XBUILD`;
- `xpkg build` de recetas temporales para los binarios `xpm`/`xpkg`;
- `xpkg repo-add repo/kavrion.db <pkg>` por cada `.xp`.

`xpm sync` exige `<repo>.db` y `<repo>.files`; por eso el nombre es
`kavrion.db` (no `kavrion.db.tar.zst`) y los `.xp` deben copiarse junto a la
base antes de `repo-add`.

## Tarball de release

`cargo xtask dist` (en `kernel-tools`) empaqueta el árbol fuente reproducible:

```bash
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
cargo xtask uefi --release --offline
bash repos/kernel-packaging/initramfs/build.sh
cd repos/kernel-packaging
makepkg -f --nodeps --noconfirm
```

El `PKGBUILD` actual sigue detectando el workspace en `../..` o usando
`kernel.efi`/`initramfs.cpio` locales; todavía no declara el tarball en
`source=()`.

## Instalación

### Con el instalador (`xinstall`)

En el medio live (perfil `iso/`), ejecutar `xinstall` o arrancar con
`kavrion.auto=1` y un disco `cidata` con `x-install.json`. El instalador:

- exige UEFI y crea GPT (ESP FAT32 + raíz ext4) o reutiliza el ESP en
  dualboot;
- sincroniza Arch `core`/`extra` y el repositorio local `kavrion` con xpm;
- instala `base`, la política, `kavrion-kernel`, `kavrion-scripts`, `xpm`,
  `xpkg` y el perfil de paquetes elegido;
- configura el sistema, ejecuta `x setup` y `x setup --user`, instala
  `systemd-boot`, escribe `/etc/kernel/cmdline` y ejecuta `x kernel sync`.

Solo modo UEFI y raíz ext4; LUKS y btrfs no están soportados por el kernel
Kavrion actual. Detalle en [instalador-y-iso.md](instalador-y-iso.md).

### Con xpm sobre un sistema existente

```bash
xpm -S kavrion-kernel kavrion-kernel-policy kavrion-scripts
```

- `xpm` aplica `kavrion-kernel-policy` antes de resolver y después del plan:
  `linux` se bloquea salvo `--force`; los paquetes que dependen de `linux` se
  resuelven con `kavrion-kernel` por `provides`.
- Los scriptlets de `kavrion-kernel` no se ejecutan; xpm ejecuta la acción
  `kernel-sync` (KBI) según la política, que invoca `x kernel sync`.
- El `.INSTALL` incluido es un fallback para `pacman`/`makepkg` y también evita
  `mkinitcpio`/`depmod`.

## Build de ISO

```bash
bash repos/kernel-packaging/iso/build-iso.sh
```

Requiere `mkarchiso` (archiso), root/CAP_SYS_ADMIN, `xorriso`,
`squashfs-tools`, `dosfstools` y `mtools`. El script construye el repositorio
local, superpone herramientas/scripts/instalador en `airootfs` y ejecuta
`mkarchiso`; salida por defecto en `out/kavrion-iso/`. El live usa el kernel
Arch `linux`; el sistema instalado arranca con Kavrion.
