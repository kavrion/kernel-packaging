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

`tests/run.sh` valida sintaxis (incluidos `scripts/`, `installer/`,
`installer/xpm_conf.sh`, `installer/desktop.sh`, `installer/validate.sh`,
`tools/` e `iso/`), compila el initramfs oficial, ejecuta
`tests/kernel-sync-test.sh` (KBI verificado, staging offline, fallback,
`current`, fallo sin cambiar default y rollback),
`tests/installer-test.sh` (plan `X_DRY=1`, NetworkManager por defecto/opt-out/
JSON, `jq`, listas oficiales vs `.aur`, configuración xpm firmada generada,
helpers SDDM/sesiones/XKB, provisioning de usuario, guardas de kernel/ISO
legado), valida el esquema TOML, el sha256 de la política fijado en su
`PKGBUILD`, `makepkg --printsrcinfo`, que el paquete del kernel no instala en
`/usr/lib/modules` ni llama a `mkinitcpio`/`depmod`, ejecuta
`tests/sb-sign-test.sh` (omite las pruebas de firma con aviso si faltan
`sbsign`/`sbverify`/`openssl`) y pasa `shellcheck -S warning` si está
disponible.

Validación local del workspace y del empaquetado: `cargo test --workspace`,
`cargo fmt --check` y `cargo clippy` (host y UEFI) OK; `tests/run.sh` OK.

## Empaquetado con xpkg y repositorio local

```bash
# Desde la raíz del workspace (repos/xpm y repos/xpkg disponibles):
KAVRION_REPO_SIGN_KEY=/ruta/clave-secreta.asc \
  bash repos/kernel-packaging/tools/build-packages.sh
# Salida por defecto: cache/kavrion-repo/
#   packages/*.xp          kavrion-kernel, policy, scripts, xpm, xpkg, xpm-aur
#                          + extras AUR de escritorio si hay paquetes prebuilt
#   packages/*.xp.sig      firmas cuando KAVRION_REPO_SIGN_KEY está definida
#   repo/kavrion.db        base de sincronización de xpm (+ .sig)
#   repo/kavrion.files     (+ .sig)
#   repo/*.xp (+ .xp.sig)
#   repo/kavrion.pub       certificado público para el keyring del target
#
# CARGO_TARGET_DIR cambia el directorio de artefactos (por defecto
# <workspace>/target); también se buscan xpm/xpkg/xpm-aur compilados allí.
# Sin KAVRION_REPO_SIGN_KEY el repo sale sin firmar y el instalador lo rechaza;
# KAVRION_REQUIRE_SIGNED_REPO=1 hace fatal la falta de clave.
```

El script construye primero el PE UEFI release y el initramfs oficial si hace
falta (usar `KAVRION_SKIP_BUILD=1` para reutilizarlos), y empaqueta con
`xpkg`:

- `xpkg kavrion kernel --artifacts ... --outdir ... --release <pkgrel>`;
- `xpkg build -f policy/XBUILD`;
- `xpkg build -f scripts/XBUILD`;
- `xpkg build` de recetas temporales para los binarios `xpm`, `xpkg` y
  `xpm-aur` (con `xpm>=0.1.0-30`, `git`, `xz`, `gcc-libs`,
  `arch-install-scripts` y `base-devel`/`pacman` opcionales);
- importación como `.xp` de los extras AUR del escritorio
  (`quickshell-git`, `swayosd-git`, `bibata-cursor-theme`, `mpvpaper`,
  `networkmanager-dmenu-git`) desde paquetes Arch prebuilt
  (`<name>-*.pkg.tar.*`): busca en `KAVRION_AUR_PREBUILT_DIR`,
  `cache/aur-packages`, `~/.cache/xpm-aur/packages` y `/var/cache/pacman/pkg`.
  Genera una receta `XBUILD` temporal que conserva `.PKGINFO` (dependencias,
  `provides`, `conflicts`) y extrae el árbol con `bsdtar` en `$pkgdir`.
  Si falta alguno avisa; `KAVRION_REQUIRE_AUR_EXTRAS=1` lo hace fatal;
- `xpkg repo-add [--sign] repo/kavrion.db <pkg>` por cada `.xp` (6 base +
  extras AUR importados; 11 con los cinco extras de Hyprland). Con firma se
  publican `kavrion.db.sig`, `kavrion.files.sig`, `history.json.sig`,
  `*.xp.sig` y `kavrion.pub`; el script verifica que no falte ninguna firma
  antes de terminar. Las claves de release las custodia el propietario fuera
  del repositorio.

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
`kavrion.auto=1` (`xauto=1`) o `KAVRION_AUTO=1` y un disco `cidata` con
`x-install.json` (o `kavrion-install.json`, con `x-install.env` opcional). La
autoinstalación falla con código distinto de cero si se pidió pero faltan
`cidata` o el JSON. El instalador:

- exige UEFI y crea GPT (ESP FAT32 + raíz ext4) o reutiliza el ESP en
  dualboot;
- sincroniza Arch `core`/`extra` y el repositorio local `kavrion` con xpm;
- instala `base`, la política, `kavrion-kernel`, `kavrion-scripts`, `xpm`,
  `xpkg`, `xpm-aur` y las listas del perfil (`core`/`full`) y
  escritorio/virtualización elegidos;
- prepara los keyrings `/etc/xpm/gnupg` y `/etc/pacman.d/gnupg` (incluye
  `pubring.kbx`) e importa la clave pública del repo Kavrion;
- escribe `/etc/xpm.conf` con mirrors oficiales de Arch, repo Kavrion firmado
  (`sig_level="required"`, `database_sig_level="required"`), Arch con
  paquetes `required`/base `optional`, `alpm_hooks=false`,
  `scriptlet_allowlist`, `arch_repositories=true` y `arch_keyring_dir`;
- instala los paquetes oficiales con xpm y los `desktop-*.aur` con `xpm-aur`
  como usuario normal (drop-in sudoers temporal validado y eliminado, lock
  limpiado; fallback offline a `.xp` prebuilt firmados del repo Kavrion).
  Después intenta instalar `xfetch-core-bin` y `xtop-bin` vía `xpm-aur` como
  usuario normal cuando la red/AUR está disponible (avisos claros y no fatal
  por defecto; `X_AUR_TOOLS=0` lo omite, `X_AUR_XFETCH`/`X_AUR_XTOP` cambian
  los paquetes y `KAVRION_AUR_TOOLS_STRICT=1` hace fatal el fallo);
- aplica branding Kavrion (`/etc/os-release`, `/usr/lib/os-release`,
  `/etc/issue`), elimina el generador `10-arch`, enmascara
  `archlinux-keyring-wkd-sync.timer`, marca systemd `<version>-kavr` y
  `Detected machine type` sin depender de una versión literal, pre-genera/copia
  `hwdb.bin` y enmascara `systemd-hwdb-update.service`, habilita
  `getty@tty1`, deshabilita `serial-getty@ttyS0`, escribe
  `/etc/NetworkManager/conf.d/10-kavrion-dns.conf` (`dns=default`,
  `rc-manager=file`), configura SDDM Wayland/sesiones/XKB y entradas Wayland
  para Hyprland/Sway/Niri/KDE/GNOME; NetworkManager queda habilitado por
  defecto y se desactiva con `"networkmanager":"no"` en el JSON o
  `KAVRION_ENABLE_NETWORKMANAGER=0`; no hay instrumentación de debug;
- configura el resto del sistema, ejecuta `x setup` y `x setup --user` con
  `KAVRION_DESKTOP`/`KAVRION_KEYMAP`/`KAVRION_LOCALE` (los fallos de
  aprovisionamiento son fatales), instala `systemd-boot`, escribe
  `/etc/kernel/cmdline`, ejecuta `x kernel sync` y valida el target con
  `installer/validate.sh` antes de `KAVRION_INSTALL_DONE`.

Solo modo UEFI y raíz ext4; LUKS y btrfs no están soportados por el kernel
Kavrion actual. Detalle en [instalador-y-iso.md](instalador-y-iso.md).

Validación local en QEMU/OVMF (2026-12-17): E2E offline del perfil `core` con
validación (210 paquetes consultables, 36 obligatorios), NetworkManager
habilitado y conectado, `KAVRION_INSTALL_DONE`; autoinstalación con `cidata`
ext4 (`/dev/vdc`, `x-install.env`) en 58 s. El disco instalado arranca en ~28 s
de pared desde el lanzamiento de QEMU (`Startup finished in 250ms (kernel) +
24.897s (userspace) = 25.148s`, antes ~41 s) con identidad
`Linux kavrion 0.1.0-kavrion #1 Kavrion 0.1.0 x86_64 GNU/Linux`
(`hostnamectl`: `Operating System: Kavrion`, `Kernel: Linux 0.1.0-kavrion`;
sysname Linux). En la VM, `nmcli` muestra `lo`/`eth0` connected (externally),
`eth0` `10.0.2.15/24`, ruta por defecto `10.0.2.2` y el usuario `x` uid 1000
en `wheel/video/render/input/audio`; `polkit.service` falla en el perfil `core`
mínimo (falta `polkitd`) y journal tiene limitaciones de ACL conocidas.
Evidencia local (fuera de git, ignorada): `cache/live-test/install-test-serial.log`,
`install-e2e.log`, `auto-e2e.log`, `install-target.qcow2`,
`auto-target.qcow2` y `final4-serial.log`. Limitaciones: `ping` falla por falta
de sockets ICMP, DNS externo no verificable, LUKS/btrfs fuera del MVP y aviso
`old-kernel` de systemd porque el número `0.1.0` es menor que el umbral base
5.14 (benigno).

Pendientes obligatorios del propietario (cerrados el 2026-12-17):

1. Identidad del kernel corregida (`uname`/`hostnamectl` muestran Kavrion;
   sysname `Linux` se mantiene).
2. Tiempo de arranque reducido a ~28 s de pared (25.148 s de startup de
   systemd).
3. `xinstall` completado con validación (`validate.sh`), aprovisionamiento
   fatal y E2E de `core` y autoinstalación con `cidata`.

### Con xpm sobre un sistema existente

```bash
xpm -S kavrion-kernel kavrion-kernel-policy kavrion-scripts
```

- `xpm` aplica `kavrion-kernel-policy` antes de resolver y después del plan:
  `linux` se bloquea salvo `--force`; los paquetes que dependen de `linux` se
  resuelven con `kavrion-kernel` por `provides`. Ambos perfiles
  (`kavrion`/`arch-compat`) declaran `arch_repositories=true` para el userland
  Arch; la política deniega hooks de `pacman`/`depmod`/`mkinitcpio`/
  `systemd-hook`/`dkms`/`dracut` y omite scriptlets de kernels/mkinitcpio/dkms/
  nvidia.
- Los scriptlets de `kavrion-kernel` no se ejecutan; xpm ejecuta la acción
  `kernel-sync` en install/upgrade (no en remove), que invoca `x kernel sync`;
  xpm reporta fallos de acción como warning, por lo que `x update` hace el
  preflight y el sync estricto.
- El `.INSTALL` incluido es un fallback para `pacman`/`makepkg`; llama a
  `kavrion-kernel-sync`, que intenta `x kernel sync` y si la ESP no está
  montada hace `--stage` offline; no usa `mkinitcpio`/`depmod` y propaga el
  fallo si ambos fallan.
- `x update` verifica antes de actualizar que hay `objcopy`/`objdump` y que la
  ESP o el stage `/var/lib/kavrion/boot-stage` son escribibles; tras
  `xpm upgrade` refresca `current` y sincroniza el KBI (o lo deja staged con
  `PENDING`). `x kernel rollback [--to VERSION]` verifica el KBI destino antes
  de cambiar `current`, la entrada por defecto y conserva fallback/backup.

## Build de ISO

El generador oficial es **`mkxiso`** (`<workspace>/mkxiso/mkxiso`; ver
`mkxiso/README.md`), que usa xpm/xpkg y no llama a `pacman`/`mkarchiso`. El
perfil `repos/kernel-packaging/iso/` basado en `mkarchiso` queda **legado** y
se conserva solo como referencia/laboratorio:

```bash
bash repos/kernel-packaging/iso/build-iso.sh   # LEGADO (mkarchiso)
```

Requiere `mkarchiso` (archiso), root/CAP_SYS_ADMIN, `xorriso`,
`squashfs-tools`, `dosfstools` y `mtools`. El script avisa de que es legado,
construye el repositorio local, verifica `kavrion.db`/`kavrion.files` y al
menos 6 `.xp` en el repo preparado, superpone herramientas/scripts/instalador
en `airootfs` y ejecuta `mkarchiso`; su `/etc/xpm.conf` live usa firmas
requeridas y ya no contiene niveles de firma deshabilitados ni mirrors de prueba. El live
usa el kernel Arch `linux`; el sistema instalado arranca con Kavrion. La ISO
real de release con `mkxiso` sigue pendiente de validación QEMU/BIOS/UEFI.
