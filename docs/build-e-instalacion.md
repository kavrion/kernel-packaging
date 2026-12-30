# Build e instalación


> **Estado 2026-12-30 (cierre A–E y extracción Linux completada):** cambios
> commiteados, pusheados a `dev` y mergeados a `main` mediante PR en `abi-linux`, `core`, `drivers`, `fs`, `gfx`, `net`,
> `services` y `tests`, además de la documentación actualizada. Validación
> vigente: workspace con 3251 tests (0 failed, 7 ignored), `fmt`/`clippy`
> (workspace all-targets, bare-metal default/`abi-linux` y UEFI
> `--features uefi,abi-linux`) OK, builds native-only y UEFI release OK,
> `cargo tree -p kernel` default sin `abi-linux`, `repos/packaging/tests/run.sh`
> OK y `repos/tests/userland/build.sh` gateado (default rc=2; explícito
> `KAVRION_ABI=linux` OK). En el cierre 2026-12-30 se ejecutaron QEMU/libvirt/E2E, builds de ISO `final5`/`final6` reproducibles, `xtask image`, `mkxiso` vía `build-iso-online.sh` y `xpm`/`xpkg`/`xpm-aur`; `mkxiso/tests/test.sh` mantiene su última pasada histórica 785/786 (caso 629 preexistente).

> **Actualización 2026-12-30 (última ISO construida):** están integradas las
> correcciones de teclado PS/2/VGA, SMP con 10-16 vCPU, `O_NONBLOCK` de consola
> (systemd 263), branding de systemd sin punto de versión y la consola GOP
> monocroma a pantalla completa (sin franjas de color, con ANSI/cursor/UTF-8
> para el TUI). La última ISO construida es
> `out/kavrion-online-final5/kavrion-2026.12.20-x86_64.iso` (821.641.216 bytes,
> SHA-256
> `d25cac3d31d7b29eb6ba766e00b23d1861d13e0cab42234bc4e821c9ecd56fd5`,
> `SOURCE_DATE_EPOCH=1797724800`, systemd 263-1), reproducible bit a bit en
> `out/kavrion-online-final6/`; `libvirt-live-smoke.py --phase all` pasa
> `live`, `auto` core e `installed`, y `ps2-tui-smoke.py` recorre el
> configurador completo con teclado PS/2/VGA. Evidencia en
> `.local/tmp/final5-live/`. La validación interactiva full/Hyprland con
> `final65` queda como histórica.

> **Histórico 2026-12-22:** la ISO final
> `out/kavrion-live-final65/kavrion-2026.12.20-x86_64.iso` (870.498.304 bytes,
> SHA-256
> `616997ff3358909a37fbee90251b6f1ecc8ce667f5e96a9510e171d2924cb665`,
> `SOURCE_DATE_EPOCH=1797724800`) arranca con KBI/initramfs live Kavrion
> (ISO9660 + SquashFS + loop + overlay, systemd-boot UEFI), sin kernel Arch ni
> `quiet`, es reproducible bit a bit en `out/kavrion-live-final66/` y está
> validada en libvirt `--phase all` (`live`, `auto` core con `X_AUR_TOOLS=0` e
> `installed`) en 13 min 25 s; la autoinstalación core bajó a ~12 min 20 s (~24 min
> antes) con extracción regular `BufWriter` de 1 MiB en `xpm` y
> `parallel_downloads = 32`.


Detalle canónico: [tecnica.md](tecnica.md) §2.2 y §5. Instalador y medio live:
[instalador-y-iso.md](instalador-y-iso.md).

## Build local

El `PKGBUILD` de `kavrion-kernel` acepta dos fuentes:

1. `kernel.efi` e `initramfs.cpio` en el directorio del `PKGBUILD` (artefactos
   prebuilt).
2. El workspace local: ejecuta `cargo xtask uefi --release --offline` (perfil
   Arch-compat: `--features uefi,abi-linux`, compila `kernel-services` +
   `abi-linux` + `kernel`), copia
   `target/x86_64-unknown-uefi/release/kernel-uefi.efi` y compila el initramfs
   oficial con `initramfs/build.sh`. Se puede forzar el workspace con
   `KAVRION_WORKSPACE=ruta/al/workspace`. El paquete opcional
   `kavrion-abi-linux` (manifiesto `abi-linux.toml` y `PKGBUILD`) vive en
   `repos/abi-linux`.

```bash
# Desde la raíz del workspace:
source scripts/env.sh
cargo xtask uefi --release
bash repos/packaging/initramfs/build.sh

# Kernel (Arch package):
cd repos/packaging
makepkg -f --nodeps --noconfirm

# Política:
cd policy
makepkg -f --nodeps --noconfirm

# Comprobaciones locales (sin root, sin red, sin QEMU):
bash tests/run.sh
```

`tests/run.sh` valida sintaxis (incluidos `scripts/`, `installer/`, helpers,
`installer/xpm_conf.sh`, `installer/desktop.sh`, `installer/validate.sh`,
`installer/guard.sh`, `tools/` e `iso/`), compila el initramfs oficial y hace
un **doble build reproducible** (`init` e `initramfs.cpio` idénticos, cpio
newc con uid/gid/mtime 0, sin ruta fuente embebida, ELF estático, datos de
montaje `/run` 0755 y `/dev/shm` 1777, sin `SYSTEMD_LOG_TARGET=console` y con
`--show-status=yes`), ejecuta las guardas upstream-only de Hyprland (sin
snapshot vendorizado en `scripts/config` y con `equisdots/dots` upstream),
`tests/kernel-sync-test.sh` (KBI verificado, staging offline,
fallback, `current`, fallo sin cambiar default y rollback),
`tests/installer-test.sh` (plan `X_DRY=1`, NetworkManager por defecto/opt-out/
JSON, `jq`, listas oficiales vs `.aur`, configuración xpm firmada generada,
helpers SDDM/sesiones/XKB, provisioning de usuario, configurador interactivo en
texto con opciones/EOF/cancelación/wipe/dualboot/espacio libre/extras
inválidos, ESP manual, brand X, systemd branding, ext4 sin journal, desmontaje
limpio, título de arranque sin Linux/Arch, keyrings, AUR/online y guardas de
kernel/ISO legado), valida el esquema TOML, el sha256 de la política fijado en
su `PKGBUILD`, `makepkg --printsrcinfo`, que el paquete del kernel no instala
en `/usr/lib/modules` ni llama a `mkinitcpio`/`depmod`, ejecuta
`tests/sb-sign-test.sh` (omite las pruebas de firma con aviso si faltan
`sbsign`/`sbverify`/`openssl`) y pasa `shellcheck -S warning -x` si está
disponible.

Validación vigente (2026-12-30): `repos/packaging/tests/run.sh` OK; en el
workspace pasan los 3251 tests (0 failed, 7 ignored), `fmt`/`clippy` (workspace
all-targets, bare-metal default/`abi-linux` y UEFI `--features uefi,abi-linux`)
y builds native-only/UEFI release OK, `cargo tree -p kernel` default sin
`abi-linux`, y `repos/tests/userland/build.sh` está gateado (default rc=2;
explícito `KAVRION_ABI=linux` OK). En el cierre 2026-12-30 se ejecutaron QEMU/libvirt/E2E y el doble build ISO `final5`/`final6` reproducible (ver HANDOFF).

Histórico 2026-12-25: `bash tests/run.sh` OK (252 comprobaciones `ok -`,
shellcheck y guards), `mkxiso/tests/test.sh` 786/786 (pasada histórica previa a
la del caso 629), `xpm` 564, `xpkg` 335 y `xpm-aur` 83. Última ISO construida
`out/kavrion-online-final5/kavrion-2026.12.20-x86_64.iso` (821.641.216 bytes,
SHA-256
`d25cac3d31d7b29eb6ba766e00b23d1861d13e0cab42234bc4e821c9ecd56fd5`,
reproducible bit a bit con `SOURCE_DATE_EPOCH=1797724800` en
`out/kavrion-online-final6/`). Libvirt real `--phase all`: live Kavrion
(ISO9660 + SquashFS + loop + overlay, `Startup finished` ~2,3-3,6 s),
autoinstalación `core` (`X_AUR_TOOLS=0`) hasta `KAVRION_INSTALL_DONE` con
`post-install validation passed` y sin `target is busy`, y arranque del qcow2
instalado con Kavrion, login `x`/`kavrion`, `/proc/version` Kavrion y
`os-release` X. Histórico 2026-12-22: ISO `final65` reproducible en
`out/kavrion-live-final66/`; ciclo libvirt completo 13 min 25 s. Histórico
2026-12-17: E2E offline `core` con validación y autoinstalación `cidata` en
58 s, arranque ~28 s. Logs y artefactos locales de laboratorio (no
versionados).

## Empaquetado con xpkg y repositorio local

Este flujo es el **modo legado offline** (`KAVRION_ONLINE=0`) usado por el
perfil `iso/` basado en `mkarchiso` y por pruebas con repositorio local. El ISO
online de producción no incluye `.xp` ni repo Kavrion: `scripts/build-iso-online.sh`
compila `xpm`/`xpkg`/`xpm-aur` y el kernel, y copia kernel, scripts, instalador
y binarios directamente al medio (ver [Build de ISO](#build-de-iso)).

```bash
# Desde la raíz del workspace (repos/xpm y repos/xpkg disponibles):
KAVRION_REPO_SIGN_KEY=ruta/clave-secreta.asc \
  bash repos/packaging/tools/build-packages.sh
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

`cargo xtask dist` (en `repos/tools`, package `kernel-tools`) empaqueta el
árbol fuente reproducible:

```bash
cargo xtask dist                 # dist/kavrion-kernel-src-<pkgver>.tar.zst
cargo xtask dist --with-kbi      # añade kbi/kernel.efi + kbi/initramfs.cpio
cd dist && sha256sum -c SHA256SUMS
```

El archivo incluye `Cargo.toml`, `Cargo.lock`, `.cargo/config.toml`, `vendor/`,
`libs/`, `scripts/env.sh` y los 16 repos de componentes bajo `repos/`
(incluido `repos/services`); excluye `target/`, `esp/`, `.git`, logs, paquetes
y `repos/tests/userland/build/`. El tar
usa entradas ordenadas, mtime fijo y owner/group 0 para que dos ejecuciones den
el mismo SHA-256.

Build desde un checkout limpio extraído del tarball:

```bash
source scripts/env.sh
cargo xtask uefi --release --offline
bash repos/packaging/initramfs/build.sh
cd repos/packaging
makepkg -f --nodeps --noconfirm
```

El `PKGBUILD` actual sigue detectando el workspace en `../..` o usando
`kernel.efi`/`initramfs.cpio` locales; todavía no declara el tarball en
`source=()`.

## Instalación

### Con el instalador (`xinstall`)

En el medio live (ISO online o perfil `iso/` legado), ejecutar `xinstall` o
arrancar con `kavrion.auto=1` (`xauto=1`) o `KAVRION_AUTO=1` y un disco `cidata`
con `x-install.json` (o `kavrion-install.json`, con `x-install.env` opcional).
La autoinstalación falla con código distinto de cero si se pidió pero faltan
`cidata` o el JSON, lee WiFi del JSON, carga `ui.sh`, exporta `X_AUTO=1` antes
de la red y sanea la cmdline en debug. El configurador excluye el medio live y
ofrece disco, wipe/dualboot con validación de hueco libre, ESP auto 2 GiB o
manual 4/6/8/10 GiB, idioma/locale, teclado, timezone, hostname por defecto `x`,
usuario/contraseña, perfil `full`/`core`, escritorio
`none`/`sway`/`hyprland`/`niri`/`kde`/`gnome`, paquetes extra, virtualización y
NetworkManager (por defecto `yes`); cancelar/EOF aborta sin JSON, exige raíz
mínima de 10 GiB base (+5 `full`, +15 escritorio, +6 virtualización) y deja el
log en `/tmp/kavrion-install.log`. El instalador:

- exige UEFI y crea GPT (ESP FAT32 2 GiB automática o manual 4/6/8/10 + raíz
  ext4 **sin journal**, `mkfs.ext4 -F -L kavrion-root -O ^has_journal`,
  verificado con `dumpe2fs`) o, en dualboot, valida el hueco libre, reutiliza el
  ESP existente y conserva `BOOTX64.EFI`;
- en modo **online por defecto** (`KAVRION_ONLINE=auto` detecta activos
  directos) usa xpm solo con repos oficiales Arch `core`/`extra`/`multilib`
  (sin repo Kavrion local ni `[[repo]] kavrion`), copia directamente
  `kernel.efi`/`initramfs.cpio`, política, scripts, instalador y binarios
  `xpm`/`xpkg`/`xpm-aur`, y deja `/etc/xpm.conf` del target solo con repos
  oficiales. El modo legado offline (`KAVRION_ONLINE=0`) usa el repositorio
  local firmado (`file://$KAVRION_REPO_DIR`) y copia `/var/lib/kavrion/repo` si
  ocupa <=512 MiB (`KAVRION_COPY_REPO=0` lo omite);
- instala `base`, listas `core`/`full`, escritorio elegido (incluido
  `desktop-gnome.x86_64` con GDM), `virtualization.x86_64` (qemu-desktop,
  qemu-system-aarch64, edk2-ovmf, edk2-aarch64, virt-manager, swtpm, dmidecode,
  etc.), paquetes extra y AUR con `xpm-aur`; en legado instala además política,
  kernel, scripts y `xpm`/`xpkg`/`xpm-aur` desde el repo local;
- prepara los keyrings `/etc/xpm/gnupg` y `/etc/pacman.d/gnupg` (incluye
  `pubring.kbx`) y ejecuta `gpgconf --kill all` para ambos al terminar;
  escribe `/etc/xpm.conf` con `sig_level="required"`, Arch con paquetes
  `required`/base `optional`, `alpm_hooks=false`, `scriptlet_allowlist`,
  `arch_repositories=true` y `arch_keyring_dir`; en legado añade el repo
  Kavrion firmado con `sig_level`/`database_sig_level` `required`;
- instala los `desktop-*.aur` con `xpm-aur` como usuario normal (drop-in
  sudoers temporal validado y eliminado, lock limpiado; fallback offline/legado
  a `.xp` prebuilt firmados del repo Kavrion). Bajo 12 GiB de RAM usa
  `xpm-aur --jobs 1`; `xpm-makepkg` elige jobs de build según memoria
  (`XPM_BUILD_JOBS` override; 1 bajo 10 GiB, `min(CPU,4)` bajo 16 GiB,
  `min(CPU,8)` resto; exporta `MAKEFLAGS`, `CARGO_BUILD_JOBS` y
  `CMAKE_BUILD_PARALLEL_LEVEL`). Exige 8 GiB libres antes de AUR de escritorio
  y 4 GiB antes de AUR tools. Después intenta instalar `xfetch-core-bin` y
  `xtop-bin` vía `xpm-aur` como usuario normal en modo `auto` (rutas
  prebuilt/offline y online; `X_AUR_TOOLS=0` lo omite, `X_AUR_XFETCH`/
  `X_AUR_XTOP` cambian paquetes y `KAVRION_AUR_TOOLS_STRICT=1` hace fatal el
  fallo);
- aplica marca visible X + Kavrion: `NAME="X"`, `PRETTY_NAME="X"`, `ID=x`,
  `ID_LIKE=arch` en `/etc/os-release` y `/usr/lib/os-release`; `/etc/issue`
  `X (Kavrion) (\l)`; títulos de arranque `X (Kavrion <version>)` y
  `X (Kavrion previous <version>)`; `bootctl` con descripción `X`; elimina el
  generador `10-arch`, enmascara `archlinux-keyring-wkd-sync.timer`, marca
  `systemd`, `systemd-udevd`, `libsystemd-shared-*` y `libsystemd-core-*`
  (`-arch` -> `-kavr`) y `Detected machine type` sin versión literal,
  pre-genera/copia `hwdb.bin`, enmascara `systemd-hwdb-update.service`,
  habilita `getty@tty1`, deshabilita `serial-getty@ttyS0`, escribe
  `/etc/NetworkManager/conf.d/10-kavrion-dns.conf` (`dns=default`,
  `rc-manager=file`), configura SDDM Wayland/sesiones/XKB y GNOME/GDM, y con
  virtualización habilita `libvirtd.socket`/`virtlogd.socket` y la red `default`
  de libvirt en autostart; NetworkManager queda habilitado por defecto y se
  desactiva con `"networkmanager":"no"` en el JSON o
  `KAVRION_ENABLE_NETWORKMANAGER=0`;
- configura el resto del sistema, ejecuta `x setup` y `x setup --user` con
  `KAVRION_DESKTOP`/`KAVRION_KEYMAP`/`KAVRION_LOCALE` (los fallos de
  aprovisionamiento son fatales), instala `systemd-boot`, escribe
  `/etc/kernel/cmdline`, ejecuta `x kernel sync` (entrada `X (Kavrion ...)`) y
  valida el target con `installer/validate.sh` antes de
  `KAVRION_INSTALL_DONE`. El desmontaje hace `/` privado
  (`mount --make-rprivate /`), usa pseudo-montajes frescos sin `rbind` de
  `/sys`/`/dev`/`/proc`, ejecuta `gpgconf --kill all` en ambos keyrings,
  detiene procesos con root/cwd/exe/fd/maps/cmdline bajo `/mnt` y reintenta `umount` con
  diagnóstico de holders; `umount -Rl` es solo último recurso tras 10
  reintentos y no fue necesario en E2E.

Solo modo UEFI y raíz ext4 sin journal; LUKS y btrfs no están soportados por
el kernel Kavrion actual. Detalle en
[`instalador-y-iso/03-instalador.md`](instalador-y-iso/03-instalador.md).

Validación histórica en libvirt real (2026-12-25): última ISO construida
`out/kavrion-online-final5/kavrion-2026.12.20-x86_64.iso` (821.641.216 bytes,
SHA-256
`d25cac3d31d7b29eb6ba766e00b23d1861d13e0cab42234bc4e821c9ecd56fd5`,
reproducible bit a bit con `SOURCE_DATE_EPOCH=1797724800` en
`out/kavrion-online-final6/`); `libvirt-live-smoke.py --phase all` (`live`,
`auto` core con `X_AUR_TOOLS=0`, `installed`) verde y `ps2-tui-smoke.py`
completando el configurador con teclado PS/2/VGA; evidencia en
`.local/tmp/final5-live/`. Histórico 2026-12-22: ISO
`out/kavrion-live-final65/kavrion-2026.12.20-x86_64.iso` (870.498.304 bytes,
SHA-256
`616997ff3358909a37fbee90251b6f1ecc8ce667f5e96a9510e171d2924cb665`),
reproducible bit a bit en dos builds con workdirs limpios
(`out/kavrion-live-final66/`); `libvirt-live-smoke.py --phase all` verde en
13 min 25 s (autoinstalación core ~12 min 20 s): `KAVRION_INSTALL_DONE`,
`post-install validation passed`, sin `target is busy`; el qcow2 instalado
arranca con Kavrion (`kavrion-init: root mounted /dev/vda2
init=/usr/lib/systemd/systemd`), login `x`/`kavrion`, `/proc/version` Kavrion y
`os-release` X. `os-release` es X (`NAME/PRETTY_NAME="X"`, `ID=x`,
`ID_LIKE=arch`), `/etc/issue` `X (Kavrion) (\l)`, `uname -s` sigue siendo
`Linux` por ABI y el live Kavrion no usa `quiet`. El E2E interactivo
full/Hyprland con `final65` y el login gráfico SDDM quedan como históricos; el
ciclo anterior con live Arch (1257 s) también es histórico. Histórico
2026-12-17: E2E offline `core` (210 paquetes consultables, 36 obligatorios),
autoinstalación `cidata` en 58 s y arranque ~28 s. Logs y artefactos locales
de laboratorio (no versionados). En el cierre 2026-12-30 se ejecutaron QEMU/libvirt/E2E y el doble build ISO reproducible `final5`/`final6`.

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

El generador oficial es **`mkxiso`** (workspace) con los perfiles
`mkxiso/profile` (online) y `mkxiso/profile-full` (Hyprland); no llama a
`pacman`/`mkarchiso`. Desde la raíz del workspace:

```bash
bash scripts/build-iso-online.sh
# Perfil full/Hyprland:
KAVRION_ISO_PROFILE=mkxiso/profile-full bash scripts/build-iso-online.sh
```

El script compila `xpm`, `xpkg`, `xpm-aur` y el kernel UEFI, genera el
initramfs oficial, normaliza el timestamp PE y llama a `mkxiso` con el perfil
online. El ISO no contiene `.xp` ni repo Kavrion local: copia kernel, scripts y
herramientas directamente y el instalador descarga userland Arch/AUR online.
Última ISO construida (2026-12-25; re-ejecutada en el cierre 2026-12-30):
`out/kavrion-online-final5/kavrion-2026.12.20-x86_64.iso`, SHA-256
`d25cac3d31d7b29eb6ba766e00b23d1861d13e0cab42234bc4e821c9ecd56fd5`,
reproducible bit a bit con `SOURCE_DATE_EPOCH=1797724800` en
`out/kavrion-online-final6/` (`KAVRION_ALA_DATE=YYYY/MM/DD` congela paquetes
online si se necesita). Histórico 2026-12-22:
`out/kavrion-live-final65/kavrion-2026.12.20-x86_64.iso`, SHA-256
`616997ff3358909a37fbee90251b6f1ecc8ce667f5e96a9510e171d2924cb665`,
reproducible bit a bit en dos workdirs limpios (`out/kavrion-live-final65/` y
`out/kavrion-live-final66/`). El live arranca con KBI/initramfs live de Kavrion
(ISO9660 + SquashFS + loop + overlay, systemd-boot UEFI), sin kernel Arch ni
`quiet`, con trazas `X (Kavrion): ...` y `Startup finished` ~2,3-3,6 s; los
menús usan `X (Kavrion)` y la marca visible es X + Kavrion. El instalador fija
`parallel_downloads = 32` y `xpm` extrae ficheros regulares con `BufWriter` de
1 MiB (`XPM_EXTRACT_WORKERS=1`), con autoinstalación core ~12 min 20 s. El
sistema instalado arranca con el kernel Kavrion (`/proc/version` Kavrion,
`uname -s` Linux por ABI). El E2E interactivo full/Hyprland y el login gráfico
SDDM con `final65` quedan como históricos; quedan pendientes el release
firmado y el hardware físico.

El perfil `repos/packaging/iso/` basado en `mkarchiso` queda **legado**
y se conserva solo como referencia/laboratorio:

```bash
bash repos/packaging/iso/build-iso.sh   # LEGADO (mkarchiso)
```

Requiere `mkarchiso` (archiso), root/CAP_SYS_ADMIN, `xorriso`,
`squashfs-tools`, `dosfstools` y `mtools`. El script avisa de que es legado,
construye el repositorio local con `tools/build-packages.sh`, verifica
`kavrion.db`/`kavrion.files` y al menos 6 `.xp` en el repo preparado,
superpone herramientas/scripts/instalador y el repo local en `airootfs`, y
ejecuta `mkarchiso`; su `/etc/xpm.conf` live usa firmas requeridas y no
contiene niveles de firma deshabilitados ni mirrors de prueba. El live legado
también usa el kernel Arch `linux`; el sistema instalado arranca con Kavrion.
