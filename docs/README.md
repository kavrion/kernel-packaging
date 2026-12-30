# packaging — documentación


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

> **Histórico 2026-12-22:** el live Kavrion real está cerrado y validado:
> la ISO final es `out/kavrion-live-final65/kavrion-2026.12.20-x86_64.iso`
> (870.498.304 bytes, SHA-256
> `616997ff3358909a37fbee90251b6f1ecc8ce667f5e96a9510e171d2924cb665`,
> `SOURCE_DATE_EPOCH=1797724800`), reproducible bit a bit en
> `out/kavrion-live-final66/`, con KBI/initramfs live Kavrion (ISO9660 +
> SquashFS + loop + overlay, systemd-boot UEFI), sin kernel Arch ni `quiet`.
> Validación libvirt `--phase all` (`live`, `auto` core con `X_AUR_TOOLS=0` e
> `installed`) verde en 13 min 25 s (autoinstalación core ~12 min 20 s frente a
> ~24 min). La extracción regular de `xpm` usa `BufWriter` de 1 MiB y el
> instalador fija `parallel_downloads = 32` con `XPM_EXTRACT_WORKERS=1`.
>


Esta carpeta documenta el empaquetado del kernel Kavrion para X: recetas
`kavrion-kernel` y `kavrion-kernel-policy`, initramfs oficial, CLI de
aprovisionamiento `kavrion-scripts`, instalador `xinstall`, perfiles ISO y
firma Secure Boot. Este repositorio **no es un crate**: no tiene `Cargo.toml`,
no se compila con `cargo` y no contiene código de kernel.

## Estado actual

- [`../PKGBUILD`](../PKGBUILD) empaqueta `kavrion-kernel` desde `cargo xtask
  uefi --release` + `initramfs/build.sh` o desde `kernel.efi`/`initramfs.cpio`
  locales. El initramfs oficial es un `/init` freestanding que resuelve
  `root=`/UUID/LABEL o escanea ext4 y arranca systemd; copia
  `/etc/resolv.conf` desde el initramfs a `/mnt/etc/resolv.conf` antes del
  chroot (si no existe el archivo del initramfs no pisa el del sistema) y usa
  un `argv` de 3 entradas con `NULL` final (la falta de terminador causaba
  `execve rc=-14`). `initramfs/build.sh` fija `umask 0022`, `LC_ALL=C.UTF-8`,
  `TZ=UTC`, `-fno-ident`, `-ffile-prefix-map`, `cpio -R 0:0 --reproducible` y
  mtime 0; `tests/run.sh` hace doble build y compara `init` y
  `initramfs.cpio` bit a bit (uid/gid/mtime 0, sin ruta fuente embebida).
- El paquete provee `linux`, conflictúa/reemplaza kernels Arch y instala en
  `/usr/lib/kavrion/kernel/`; **no** instala un `vmlinuz` Linux, no usa
  `/usr/lib/modules/<uname -r>/` y no ejecuta `mkinitcpio`/`depmod`.
- [`../policy/XBUILD`](../policy/XBUILD) y [`../policy/PKGBUILD`](../policy/PKGBUILD)
  empaquetan `kavrion-kernel-policy` (datos TOML, sin código).
- [`../scripts/XBUILD`](../scripts/XBUILD) empaqueta `kavrion-scripts` (CLI
  `x` con `setup`, `kernel sync|list|rollback`, `info`, `update`; fases de
  aprovisionamiento, scripts de `xinstall` y `scripts/tools/hyprland-install.sh`;
  el escritorio Hyprland/equisdots se despliega desde las fuentes upstream
  `equisdots/dots` sin snapshot vendorizado en el repositorio).
- [`../tools/build-packages.sh`](../tools/build-packages.sh) construye el modo
  **legado offline** con `xpkg`: los 6 `.xp` base (kernel, política, scripts,
  `xpm`, `xpkg`, `xpm-aur`), importa los 5 extras AUR de Hyprland desde
  paquetes prebuilt si están en caché y crea el repositorio local
  `kavrion.db`/`kavrion.files` para xpm. Con `KAVRION_REPO_SIGN_KEY` firma
  paquetes, bases e historia (`repo-add --sign`), publica `kavrion.pub` y exige
  que no falte ninguna firma; `KAVRION_REQUIRE_SIGNED_REPO=1` hace fatal la
  falta de clave. Respeta `CARGO_TARGET_DIR`. `xpm-aur` declara
  `xpm>=0.1.0-30`, `git`, `xz`, `gcc-libs` y `arch-install-scripts`, con
  `base-devel`/`pacman` opcionales. El ISO online de producción no usa este
  repositorio local.
- [`../installer/`](../installer/) contiene `xinstall` adaptado a X + Kavrion.
  El modo online es el predeterminado (`KAVRION_ONLINE=auto` detecta activos
  directos): xpm usa solo repos oficiales Arch `core`/`extra`/`multilib`, sin
  repositorio local Kavrion ni `[[repo]] kavrion`; el instalador copia
  directamente `kernel.efi`/`initramfs.cpio`, política, scripts, instalador y
  binarios `xpm`/`xpkg`/`xpm-aur`, y deja `/etc/xpm.conf` del target solo con
  repos oficiales. El modo offline con repo local firmado (`KAVRION_ONLINE=0`)
  se conserva como compatibilidad histórica. Crea GPT con ESP FAT32 (2 GiB
  automática o 4/6/8/10 GiB manual) y raíz ext4 **sin journal**
  (`mkfs.ext4 -F -L kavrion-root -O ^has_journal`, verificado con `dumpe2fs`);
  wipe o dualboot con hueco libre validado, ESP existente reutilizada y
  `BOOTX64.EFI` preservado. Marca visible X + Kavrion: `NAME="X"`,
  `PRETTY_NAME="X"`, `ID=x`, `ID_LIKE=arch` en `/etc/os-release` y
  `/usr/lib/os-release`; `/etc/issue` `X (Kavrion) (\l)`; títulos de arranque
  `X (Kavrion <version>)` y `X (Kavrion previous <version>)`; `/proc/version`
  instalado `Kavrion version 0.1.0-kavrion (Kavrion) #1 Kavrion 0.1.0`;
  `uname -s` sigue siendo `Linux` por ABI; la validación rechaza títulos con
  `Linux`/`Arch`. `bootctl` usa descripción `X`; el live arranca el KBI/initramfs live de
  Kavrion con ISO9660 + SquashFS + loop + overlay (`X (Kavrion): ...`), sin
  `linux`, `mkinitcpio-archiso` ni `quiet`.
- Branding y sistema: elimina el generador `10-arch`; enmascara
  `archlinux-keyring-wkd-sync.timer`, genera/copia `hwdb.bin` y enmascara
  `systemd-hwdb-update.service`; marca `systemd`, `systemd-udevd`,
  `libsystemd-shared-*` y `libsystemd-core-*` (`<num>-arch` -> `<num>-kavr`) y
  aplica `Detected machine type`; escribe el drop-in DNS de NetworkManager
  (habilitado por defecto, opt-out por JSON o
  `KAVRION_ENABLE_NETWORKMANAGER=0`); habilita `getty@tty1`, deshabilita
  `serial-getty@ttyS0`, configura SDDM Wayland/sesiones/XKB y GNOME/GDM;
  virtualización opcional con lista corregida (`qemu-desktop`,
  `qemu-system-aarch64`, `edk2-ovmf`, `edk2-aarch64`, `virt-manager`, `swtpm`,
  `dmidecode`, etc.) y red `default` de libvirt en autostart. `xpm-aur` es
  obligatorio; los extras AUR de escritorio se instalan con `xpm-aur` como
  usuario normal (prebuilt firmados como fallback offline/legado), con
  `--jobs 1` bajo 12 GiB de RAM; `xpm-makepkg` elige jobs según memoria
  (`XPM_BUILD_JOBS` override; 1 bajo 10 GiB, `min(CPU,4)` bajo 16 GiB,
  `min(CPU,8)` resto; exporta `MAKEFLAGS`, `CARGO_BUILD_JOBS` y
  `CMAKE_BUILD_PARALLEL_LEVEL`). Los AUR tools opcionales son `auto` por
  defecto, con rutas prebuilt/offline y online; `validate.sh` valida el target
  antes de `KAVRION_INSTALL_DONE`.
- Configurador y autoinstalación: el configurador excluye el medio live, valida
  espacio libre y tamaño mínimo de raíz (10 GiB base, +5 `full`, +15 escritorio,
  +6 virtualización), ofrece ESP auto 2 GiB o manual 4/6/8/10, idioma/locale,
  teclado, timezone, hostname por defecto `x`, usuario/contraseña, perfil
  `full`/`core`, escritorio
  `none`/`sway`/`hyprland`/`niri`/`kde`/`gnome`, paquetes extra,
  virtualización y NetworkManager (por defecto `yes`); cancelar o EOF aborta
  sin escribir JSON y el log completo queda en `/tmp/kavrion-install.log`.
  Antes de AUR de escritorio exige 8 GiB libres y 4 GiB antes de AUR tools.
  `autoinstall.sh` acepta `cidata` con `x-install.env`/JSON, lee credenciales
  WiFi del JSON, carga `ui.sh`, exporta `X_AUTO=1` antes de la red y sanea la
  cmdline en debug. El desmontaje limpio usa `mount --make-rprivate /`,
  montajes frescos de proc/sysfs/devtmpfs/devpts/tmpfs (sin `rbind` de
  `/sys`/`/dev`/`/proc`), `gpgconf --kill all` para ambos keyrings,
  `stop_target_processes` sobre root/cwd/exe/fd/maps/cmdline bajo `/mnt` y
  `unmount_target` con reintentos y diagnóstico de holders; `umount -Rl` queda
  como último recurso tras 10 reintentos y no fue necesario en E2E.
- [`../iso/`](../iso/) es el perfil `mkarchiso` **legado** y `build-iso.sh`
  (avisa de que el generador oficial es `mkxiso`), con
  `.bash_profile`/`.zlogin`, autologin en `getty@tty1` y verificación del repo
  local (`kavrion.db`/`.files` y al menos 6 `.xp`). El generador oficial es
  `mkxiso` con `mkxiso/profile` (online) y `mkxiso/profile-full` (Hyprland);
  `scripts/build-iso-online.sh` construye el ISO online sin `.xp` ni repo
  local, con kernel, scripts y herramientas directos. Última ISO construida
  (2026-12-25; re-ejecutada en el cierre 2026-12-30):
  `out/kavrion-online-final5/kavrion-2026.12.20-x86_64.iso` (821.641.216 bytes),
  SHA-256
  `d25cac3d31d7b29eb6ba766e00b23d1861d13e0cab42234bc4e821c9ecd56fd5`,
  reproducible bit a bit con `SOURCE_DATE_EPOCH=1797724800` en
  `out/kavrion-online-final6/`; histórica 2026-12-22:
  `out/kavrion-live-final65/kavrion-2026.12.20-x86_64.iso` (SHA-256
  `616997ff3358909a37fbee90251b6f1ecc8ce667f5e96a9510e171d2924cb665`,
  reproducible en `out/kavrion-live-final66/`). El live arranca con
  KBI/initramfs live de Kavrion (ISO9660 + SquashFS + loop + overlay,
  systemd-boot UEFI), sin kernel Arch ni `quiet`.
- [`../tests/run.sh`](../tests/run.sh) valida sintaxis (incluidos `scripts/`,
  `installer/`, helpers y `iso/`), construye el initramfs y comprueba doble
  build reproducible (binarios y cpio idénticos, uid/gid/mtime 0, sin ruta
  fuente), ELF estático y datos de montaje; ejecuta las guardas de Hyprland
  upstream-only (sin snapshot `scripts/config/equisdots`, uso de
  `equisdots/dots`), `kernel-sync-test.sh` (KBI, staging, fallback/backup y
  rollback) e `installer-test.sh` (plan `X_DRY=1`, NetworkManager, listas
  oficiales vs `.aur`, xpm.conf firmado, helpers SDDM/sesiones/XKB, configurador
  interactivo/EOF/cancelación, ESP manual, dualboot, espacio libre, paquetes
  extra, brand X, systemd branding, ext4 sin journal, desmontaje limpio, título
  sin Linux/Arch, keyrings, AUR/online y guardas de kernel/ISO legado), valida
  el esquema TOML, sha256, metadatos, `sb-sign-test.sh`, `shellcheck` y guardas
  de layout. Validación vigente (2026-12-30): `repos/packaging/tests/run.sh`
  OK. En el workspace pasan los 3251 tests (0 failed, 7 ignored), `fmt`/`clippy`
  host, bare-metal default/`abi-linux` y UEFI OK, builds native-only/UEFI release
  OK, `cargo tree -p kernel` default sin `abi-linux` y
  `repos/tests/userland/build.sh` gateado (default rc=2; explícito
  `KAVRION_ABI=linux` OK). En el cierre 2026-12-30 se ejecutaron QEMU/libvirt/E2E y el doble build ISO `final5`/`final6` reproducible (ver HANDOFF).
- Validación histórica (2026-12-25): `tests/run.sh` OK (252 checks `ok -`,
  shellcheck y guards), `mkxiso/tests/test.sh` 786/786 (la última pasada
  histórica posterior dio 785/786 por el caso 629 preexistente), `xpm` 564,
  `xpkg` 335 y `xpm-aur` 83. Libvirt real con `libvirt-live-smoke.py --phase all`:
  `live`, `auto` core (`X_AUR_TOOLS=0`) e `installed` en 13 min 25 s
  (autoinstalación core ~12 min 20 s), `KAVRION_INSTALL_DONE`,
  `post-install validation passed`, sin `target is busy` ni `warning: target
  filesystems busy`; login `x`/`kavrion`, `/proc/version` Kavrion, `/etc/issue`
  `X (Kavrion)`, `os-release` X y `kavrion-init: root mounted /dev/vda2
  init=/usr/lib/systemd/systemd`. `Startup finished` del live quedó en
  ~2,3-3,6 s. Histórico 2026-12-20: el ciclo previo con kernel Arch de
  compatibilidad y el E2E interactivo full/Hyprland antiguo quedaron superados.
  El E2E interactivo full/Hyprland con `final65` instaló 623 paquetes
  oficiales, 6 bases AUR y `xfetch`/`xtop`; el wrapper de 3 h agotó el tiempo
  en el último paso de `x setup --user`, se completó la finalización manual y
  el disco instalado arranca con SDDM activo. El login gráfico Hyprland vía
  SDDM funciona con contraseña y con autologin (Hyprland 0.57.2 + Quickshell),
  tras corregir el bus de usuario `dbus-broker` y retirar
  `QT_WAYLAND_SHELL_INTEGRATION=layer-shell` de la configuración del greeter.
  Quedan pendientes el release firmado y el hardware físico.
- [`../kernel.preset`](../kernel.preset) y [`../uki.conf`](../uki.conf) quedan
  marcados como LEGADO/NO SOPORTADO (mkinitcpio/UKI); el flujo actual es
  `x kernel sync` (KBI).
- [`../sb-sign.sh`](../sb-sign.sh) tiene subcomandos `keygen`, `sign` y
  `verify`; firma con `sbsign`, verifica con `sbverify`, exige `--output` o
  `--in-place` explícito y no modifica la entrada sin permiso.
- Secure Boot en QEMU con claves propias verificado el 2026-12-15 mediante
  `repos/tests/qemu/secureboot-smoke.py`: rechazo de la imagen sin
  firmar y arranque del PE firmado y del KBI firmado (initramfs embebido).
- TPM2: el kernel implementa ACPI `TPM2`, CRB por polling, PCR 16 SHA-256,
  `/dev/tpm0` y `/sys/class/tpm/tpm0`; `tpm-smoke.py` verifica firmware con
  `swtpm` + TPM del kernel. Hardware físico y TPM 1.2/TIS real quedan
  pendientes; detalle en [`tpm2-diseno.md`](tpm2-diseno.md).
- El stub UEFI captura `LoadOptions` (cmdline de `systemd-boot`/UEFI) y el
  kernel la publica en `/proc/cmdline`. Validado en QEMU/OVMF: `systemd-boot`
  -> KBI -> init oficial -> raíz ext4 por UUID -> systemd hasta el login
  prompt.
- `cargo xtask dist` genera el tarball fuente reproducible
  (`kavrion-kernel-src-<pkgver>.tar.zst`, `SHA256SUMS`, `README`) y
  `--with-kbi` añade el PE y el initramfs. Pendiente `source=()` en el
  `PKGBUILD`, chroot limpio, SBOM y publicación firmada.

## Inventario

| Documento o fichero | Propósito | Contenido y secciones clave | Cuándo abrirlo |
|---|---|---|---|
| [`../README.md`](../README.md) | Índice del repositorio | Enlaces a las páginas de `docs/` | Primera lectura |
| [`proposito-y-estado.md`](proposito-y-estado.md) | Propósito y estado | Alcance, estado, validación local, pendientes y workspace | Primera lectura |
| [`paquetes.md`](paquetes.md) | Paquetes | Metadatos, contenido instalado y política | Para cambiar un paquete |
| [`build-e-instalacion.md`](build-e-instalacion.md) | Build e instalación | `makepkg`, xpkg/repo local legado, tarball, tests, `xinstall` online/legado e ISO oficial/legado | Para construir o instalar |
| [`instalador-y-iso.md`](instalador-y-iso.md) | Instalador y live | Índice + subpáginas en [`instalador-y-iso/`](instalador-y-iso/): estado/alcance/estructura, initramfs/empaquetado/aprovisionamiento, instalador, medio live/pruebas | Para usar o cambiar el instalador |
| [`kbi-y-secure-boot.md`](kbi-y-secure-boot.md) | Arranque seguro | KBI, cmdline, initramfs, firma, claves, OVMF y smokes | Para preparar, firmar o verificar el arranque |
| [`tpm2-diseno.md`](tpm2-diseno.md) | TPM2 en Kavrion | Implementación actual, evidencia QEMU y límites | Para revisar TPM2 |
| [`licencia.md`](licencia.md) | Licencia | Doble licencia y archivos | Distribución |
| [`../PKGBUILD`](../PKGBUILD) | Receta de `kavrion-kernel` | Metadatos, `provides=('linux')`, `build()`, `package()` | Para cambiar el paquete del kernel |
| [`../initramfs/init.c`](../initramfs/init.c) | Init oficial | Cmdline, root/UUID/escaneo ext4, montajes, copia de `/etc/resolv.conf` y exec de systemd con `argv` terminado en `NULL` | Para cambiar el arranque temprano |
| [`../initramfs/build.sh`](../initramfs/build.sh) | Build initramfs | Compila `init` y genera `initramfs.cpio` reproducible | Para regenerar el initramfs |
| [`../kavrion-kernel.install`](../kavrion-kernel.install) | Fallback de instalación | Sin `mkinitcpio`/`depmod`; llama al sync | Para usar con pacman/makepkg |
| [`../kavrion-kernel-sync`](../kavrion-kernel-sync) | Sync con `x kernel sync` | Idempotente; no falla si `x` falta | Para KBI |
| [`../policy/PKGBUILD`](../policy/PKGBUILD) | Receta de la política | Paquete de datos, sha256, schema | Para actualizar la política |
| [`../policy/XBUILD`](../policy/XBUILD) | Receta xpkg de la política | Mismo paquete de datos en `.xp` | Para el repo local con xpkg |
| [`../policy/policy.toml`](../policy/policy.toml) | Política | Perfiles, reglas, hooks, acciones y módulos | Para cambiar bloqueos/perfiles |
| [`../scripts/`](../scripts/) | Aprovisionamiento | CLI `x`, fases root/user, helpers de xpm y KBI y `scripts/tools/hyprland-install.sh` (despliegue upstream de equisdots, sin snapshot vendorizado) | Para cambiar `x setup`/`x kernel sync` o el escritorio Hyprland |
| [`../installer/`](../installer/) | `xinstall` | Configurador, autoinstalación, `install.sh`, `validate.sh`, helpers, listas y regla udev | Para cambiar la instalación |
| [`../installer/70-kavrion-input.rules`](../installer/70-kavrion-input.rules) | Regla udev de entrada | Permisos/dispositivos de entrada en el target | Al ajustar input/evdev |
| [`../installer/desktop.sh`](../installer/desktop.sh) | Helpers de escritorio | XKB desde `KEYMAP`, entradas `wayland-sessions`, SDDM Wayland (`weston`/`kwin_wayland`) y GNOME/GDM | Al cambiar teclado o sesiones gráficas |
| [`../installer/xpm_conf.sh`](../installer/xpm_conf.sh) | Generador de `xpm.conf` | `kavrion_write_xpm_conf` (online sin repo Kavrion; legado con repo firmado), mirrors Arch oficiales, firmas, hooks y allowlist; lectura de listas | Al cambiar la configuración de xpm |
| [`../installer/guard.sh`](../installer/guard.sh) | Guarda de entorno live | Rechaza `xinstall` sobre un sistema ya instalado salvo override de laboratorio | Al tocar la entrada del instalador |
| [`../installer/network.sh`](../installer/network.sh) | Red del live | Ethernet/WiFi con NetworkManager, DHCP/DNS, sondeo de mirrors oficiales, WiFi por env/JSON y persistencia al target | Al cambiar la red del instalador |
| [`../installer/ui.sh`](../installer/ui.sh) | Interfaz del configurador | `gum` solo en terminal (salvo `X_INSTALL_PLAIN=1`) y fallback de texto con cancelación segura | Al cambiar prompts o UI |
| [`../installer/packages/virtualization.x86_64`](../installer/packages/virtualization.x86_64) | Lista de virtualización | `qemu-desktop`, `qemu-system-aarch64`, `edk2-ovmf`, `edk2-aarch64`, `virt-manager`, `swtpm`, `dmidecode`, etc. | Al cambiar el stack de virtualización |
| [`../tools/build-packages.sh`](../tools/build-packages.sh) | Empaquetado xpkg legado | `.xp` de kernel/política/scripts/xpm/xpkg/xpm-aur, extras AUR prebuilt y repo local firmado para `KAVRION_ONLINE=0` | Para probar el modo offline o el perfil ISO legado |
| [`../iso/`](../iso/) | Perfil ISO legado | `profiledef.sh`, `packages.x86_64`, GRUB, `build-iso.sh` (mkarchiso; el oficial es `mkxiso`) | Solo referencia/laboratorio histórico |
| [`../tests/run.sh`](../tests/run.sh) | Pruebas locales | Sintaxis, initramfs con doble build reproducible, guardas upstream-only de Hyprland, KBI/instalador, esquema, shasum, guardas y `sb-sign-test.sh` | Antes de tocar el empaquetado |
| [`../tests/kernel-sync-test.sh`](../tests/kernel-sync-test.sh) | Prueba KBI | KBI, `.kavrion`, entrada `systemd-boot`, idempotencia | Al tocar `x kernel sync` |
| [`../tests/installer-test.sh`](../tests/installer-test.sh) | Prueba instalador | Plan `X_DRY=1`, NetworkManager, JSON, listas, xpm.conf, configurador/EOF/cancelación, ESP manual, dualboot, espacio, extras, brand X, ext4 sin journal, desmontaje limpio, título sin Linux/Arch y hooks ISO | Al tocar el instalador |
| [`../scripts/tools/hyprland-install.sh`](../scripts/tools/hyprland-install.sh) | Despliegue Hyprland/equisdots | Clona `equisdots/dots` upstream, ejecuta `dots install` y aplica helpers X (wallpaper, xwww, SDDM, PAM, servicios); no hay snapshot vendorizado | Al cambiar el escritorio Hyprland o el payload equisdots |
| [`../scripts/install/user-seed.sh`](../scripts/install/user-seed.sh) | Configuración de usuario | Siembra home/skel, `user-input.lua` (teclado, XWayland, blur/animaciones en llvmpipe), `environment.d` y configs mínimas Sway/Niri | Al tocar teclado/locale o overrides de usuario |
| [`../tests/check-policy.py`](../tests/check-policy.py) | Validador TOML | Schema, acciones, globs, perfiles y sha256 | Al editar la política |
| [`../tests/sb-sign-test.sh`](../tests/sb-sign-test.sh) | Pruebas de firma | Sintaxis, argumentos, `keygen`, firma, `--in-place` y `verify` con PE mínimo | Al tocar `sb-sign.sh` |
| [`../kernel.preset`](../kernel.preset) | Legado mkinitcpio | `ALL_kver`, `PRESETS`, `default_image` | Solo como referencia histórica |
| [`../uki.conf`](../uki.conf) | Plantilla UKI legada | Splash; cmdline y firma comentados | Solo referencia histórica |
| [`../sb-sign.sh`](../sb-sign.sh) | Firma manual | `keygen`/`sign`/`verify`, `--output`/`--in-place`, `sbsign`/`sbverify` | Para firmar o verificar una imagen a mano |
| [`tecnica.md`](tecnica.md) | Diseño detallado | Paquete, política, initramfs, KBI, `[x]`, versionado y testing | Para entender o cambiar el empaquetado |
| [`estructura.md`](estructura.md) | Organización y flujos | Árbol, responsabilidades y dónde añadir piezas | Antes de añadir una pieza nueva |
| [`../LICENSE`](../LICENSE) y [`../NOTICE`](../NOTICE) | Licencia y atribución | GPL-3.0-or-later/comercial y copyright | Distribución |

## Mapa por tarea

| Necesito... | Documento y sección | Fichero o pieza | Estado |
|---|---|---|---|
| Entender metadatos y nombres | `tecnica.md` §2 | `PKGBUILD`, `XBUILD` | `kavrion-kernel`, `provides=('linux')` |
| Construir paquetes con xpkg | `build-e-instalacion.md` | `tools/build-packages.sh` | Funcional; repositorio local firmado validado como modo legado offline (`KAVRION_ONLINE=0`); el ISO online no lo usa |
| Instalar el sistema con xinstall | `instalador-y-iso.md` | `installer/` | Online por defecto; validación histórica: autoinstall `core` y `full`/Hyprland interactivo con AUR vía `xpm-aur` (`final65`); modo offline local legado disponible |
| Cambiar bloqueos o perfiles | `tecnica.md` §3 | `policy/policy.toml` | Funcional; validado con DBs Arch |
| Añadir una acción de transacción | `tecnica.md` §3 y §5 | `[[actions]]` | Solo acciones conocidas por xpm |
| Construir KBI | `tecnica.md` §4 | `x kernel sync` | Implementado; arranque real verificado |
| Firmar para Secure Boot | `tecnica.md` §4.1 | `sb-sign.sh` | Manual; `--output`/`--in-place` explícitos |
| Inscribir claves propias en OVMF | `kbi-y-secure-boot.md` §4 | `virt-fw-vars` / `efitools` | Documentado; smoke QEMU verificado |
| Verificar Secure Boot en QEMU | `tecnica.md` §4.2 | `repos/tests/qemu/secureboot-smoke.py` | Verificado (negativo, positivo y KBI) |
| Verificar TPM2 | `tecnica.md` §4.3 | `repos/tests/qemu/tpm-smoke.py`, `tpm2-diseno.md` | Kernel + firmware verificado; hardware pendiente |
| Construir ISO | `instalador-y-iso/04-medio-live-y-pruebas.md` §7 | `scripts/build-iso-online.sh` + `mkxiso` (oficial, perfiles `profile`/`profile-full`); `iso/build-iso.sh` legado | Última ISO construida 2026-12-25 con live Kavrion real, reproducible bit a bit y validada en libvirt (`live`, `auto` core, `installed`); re-ejecutada en el cierre 2026-12-30; `mkarchiso` legado |
| Publicar en `[x]` | `tecnica.md` §6 | — | No implementado; pendiente SBOM y publicación firmada |
| Validar el empaquetado | `tecnica.md` §9 | `tests/run.sh` | `bash tests/run.sh` OK (2026-12-30); validación histórica 2026-12-25: 252 checks `ok -`, shellcheck y guards |
| Probar la instalación completa | `tecnica.md` §9.1 | paquetes, libvirt | Validación histórica desde el ISO online con live Kavrion (`live`, `auto` core e `installed`); E2E interactivo full/Hyprland y login gráfico SDDM con `final65` históricos |

## Comprobaciones rápidas

```bash
bash tests/run.sh
(cd . && makepkg -f --nodeps --noconfirm)
(cd policy && makepkg -f --nodeps --noconfirm)
bash tools/build-packages.sh   # repo local firmado legado (KAVRION_ONLINE=0)
# ISO online oficial (desde la raíz del workspace):
# bash scripts/build-iso-online.sh
```

No hay `cargo test` en este repo. El build del kernel requiere el workspace
(`cargo xtask uefi --release`) o un `kernel.efi` local; la validación del
workspace usa `cargo test --workspace`, `cargo fmt --check` y `cargo clippy`
(host y UEFI).

## Pendientes del propietario

Cerrados el 2026-12-17:

1. Identidad del kernel: versión/release Kavrion (`0.1.0-kavrion`) y `sysname`
   `Linux` por ABI.
2. Tiempo de arranque: ~28 s de pared en la validación de 2026-12-17
   (`Startup finished in 250ms (kernel) + 24.897s (userspace) = 25.148s`),
   con caché de directorios ext4.
3. Completitud de `xinstall`: validación post-instalación fatal y E2E de
   `core`/autoinstalación con `cidata` hasta `KAVRION_INSTALL_DONE`.

Cerrados el 2026-12-22:

1. ISO online reproducible con `mkxiso` y live Kavrion real
   (`out/kavrion-live-final65/kavrion-2026.12.20-x86_64.iso`, SHA-256
   `616997ff3358909a37fbee90251b6f1ecc8ce667f5e96a9510e171d2924cb665`,
   `SOURCE_DATE_EPOCH=1797724800`).
2. Flujo online por defecto en `xinstall`: xpm solo contra repos oficiales
   Arch y activos Kavrion copiados directamente; modo offline con repo local
   firmado conservado como legado (`KAVRION_ONLINE=0`).
3. E2E libvirt `live`, `auto` `core` + arranque del disco instalado con
   Kavrion; el E2E interactivo `full`/Hyprland con `final65` quedó como
   histórico (wrapper de 3 h agotado en `x setup --user`, finalización manual y
   login SDDM con contraseña/autologin validados).
4. Marca visible X + Kavrion en `os-release`, `issue`, menús y KBI; títulos de
   arranque sin Linux/Arch.

Cortes del 2026-12-30:

1. Antes de la pasada de extracción/neutralización: repositorios commiteados y
   mergeados a `main`/`dev`, con árbol limpio.
2. Corte actual de extracción/neutralización: cambios commiteados, pusheados a `dev` y mergeados a `main` mediante PR en
   `abi-linux`, `core`, `drivers`, `fs`, `gfx`, `net`, `services` y `tests`,
   además de la documentación actualizada; validación vigente con 3251 tests
   (0 failed, 7 ignored), `fmt`/`clippy` host, bare-metal y UEFI OK, builds
   native-only/UEFI release OK, `cargo tree` default sin `abi-linux`,
   `repos/packaging/tests/run.sh` OK y `repos/tests/userland/build.sh` gateado;
   sin re-ejecutar QEMU/libvirt/E2E, ISO/`xtask image`/`mkxiso`/`xpm`/`xpkg`/
   `xpm-aur`.

## Límites y próximos pasos

1. Cablear un `source=()` reproducible en el `PKGBUILD` que consuma el tarball
   de `xtask dist` y validarlo en chroot limpio.
2. Publicar la release firmada de `[x]` con SBOM (kernel, política, scripts,
   módulos y herramientas), con claves de producción fuera del repositorio.
3. Validar Secure Boot y TPM 2.0 en hardware físico UEFI.
4. Live Kavrion completo cerrado (ISO9660/SquashFS/loop + initramfs live +
   KBI UEFI); pendientes repetir el E2E interactivo full/Hyprland con el live
   actual, el release firmado y el hardware físico UEFI/Secure Boot/TPM.
5. La capa equisdots ya no se vendoriza en el repositorio: se despliega desde
   `equisdots/dots` upstream mediante `scripts/tools/hyprland-install.sh`; si
   se quiere distribuir como paquetes/perfil/sesión independiente queda como
   opción futura.

Limitaciones conocidas: LUKS y btrfs están fuera del MVP (solo UEFI + raíz
ext4 sin journal); ISO9660, SquashFS, loop y overlay ya están implementados y
son la base del live Kavrion; `systemd` marca taint `old-kernel` porque el
número `0.1.0` es menor que el umbral base 5.14 (benigno); en el perfil `core`
mínimo falta `polkitd` y `polkit.service` falla; en la VM `full`/Hyprland
`systemd` queda `degraded` solo por `power-profiles-daemon`; hardware físico
UEFI/Secure Boot/TPM 2.0 pendiente.

## Documentos relacionados

- [`tools/docs/README.md`](../../tools/docs/README.md): `xtask`
  que produce el PE y la ESP de staging (package `kernel-tools` en
  `repos/tools`).
- [`kernel/docs/README.md`](../../kernel/docs/README.md): kernel que se
  empaqueta y contrato de arranque (`repos/kernel`).
- [`boot/docs/README.md`](../../boot/docs/README.md): `BootInfo`
  y versión del protocolo de arranque (`repos/boot`, package `kernel-boot`).
- [`tests/docs/README.md`](../../tests/docs/README.md): smokes de
  arranque y matriz QEMU/OVMF (`repos/tests`).
- Repo privado `kavrion/meta`: `docs/24-abi-modulos-kavrion.md` y
  `docs/25-kavrion-kernel-policy.md` (diseño KMA y política).

## Cómo mantener este índice

1. Al cambiar el `PKGBUILD`, la política, los scripts o el instalador,
   actualiza las páginas afectadas, `tecnica.md` y este documento.
2. Mantén alineados `pkgver`, el directorio `/usr/lib/kavrion/kernel/<ver>` y
   la metadata que consumen `x` y `xpm`.
3. No guardes claves, certificados privados, paquetes, SBOM ni checksums
   generados en el repo.
4. Verifica que los enlaces relativos resuelven y que no se cuelan rutas
   locales absolutas ni secretos.
