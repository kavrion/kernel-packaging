# Propósito y estado


> **Estado 2026-12-29 (corte de extracción/neutralización):** cambios
> commiteados y pusheados a `dev` (sin merge a `main`) en `abi-linux`, `core`, `drivers`, `fs`, `gfx`, `net`,
> `services` y `tests`, además de la documentación actualizada. Validación
> vigente: workspace con 3067 tests (0 failed, 1 ignored), `fmt`/`clippy`
> (workspace all-targets, bare-metal default/`abi-linux` y UEFI
> `--features uefi,abi-linux`) OK, builds native-only y UEFI release OK,
> `cargo tree -p kernel` default sin `abi-linux`, `repos/packaging/tests/run.sh`
> OK y `repos/tests/userland/build.sh` gateado (default rc=2; explícito
> `KAVRION_ABI=linux` OK). En esta oleada no se re-ejecutaron
> QEMU/libvirt/E2E, builds de ISO, `xtask image`, `mkxiso`, `xpm`/`xpkg`/
> `xpm-aur`; la última pasada histórica de `mkxiso` dio 785/786 (fallo
> preexistente del caso 629).

> **Histórico 2026-12-25 (última ISO construida):** están integradas las
> correcciones de teclado PS/2/VGA, SMP con 10-16 vCPU, `O_NONBLOCK` de consola
> (systemd 263), branding de systemd sin punto de versión y la consola GOP
> monocroma a pantalla completa (sin franjas de color, con ANSI/cursor/UTF-8
> para el TUI). La última ISO construida es
> `out/kavrion-live-final69/kavrion-2026.12.20-x86_64.iso` (871.362.560 bytes,
> SHA-256
> `bb7c9166efcc76690623df12dda4ddad0a54dc50f8584d3664b7c623cb87e038`,
> `SOURCE_DATE_EPOCH=1797724800`, systemd 263-1), reproducible bit a bit en
> `out/kavrion-live-final70/`; `libvirt-live-smoke.py --phase all` pasa
> `live`, `auto` core e `installed`, y `ps2-tui-smoke.py` recorre el
> configurador completo con teclado PS/2/VGA. Evidencia en
> `.local/tmp/final69-all/`. La validación interactiva full/Hyprland con
> `final65` queda como histórica.

> **Histórico 2026-12-22:** la ISO final
> `out/kavrion-live-final65/kavrion-2026.12.20-x86_64.iso` (870.498.304 bytes,
> SHA-256
> `616997ff3358909a37fbee90251b6f1ecc8ce667f5e96a9510e171d2924cb665`,
> `SOURCE_DATE_EPOCH=1797724800`) arranca con KBI/initramfs live Kavrion
> (ISO9660 + SquashFS + loop + overlay, systemd-boot UEFI), sin kernel Arch ni
> `quiet`; el segundo build `out/kavrion-live-final66/` es idéntico. Libvirt
> `--phase all` (`live`, `auto` core con `X_AUR_TOOLS=0`, `installed`) verde en
> 13 min 25 s (autoinstalación core ~12 min 20 s). El instalador usa
> `parallel_downloads = 32` y `xpm` extrae ficheros regulares con `BufWriter` de
> 1 MiB (`XPM_EXTRACT_WORKERS=1`).


Empaquetado del kernel Kavrion para X: recetas `kavrion-kernel` y
`kavrion-kernel-policy`, initramfs oficial, CLI de aprovisionamiento
`kavrion-scripts`, instalador `xinstall` y perfiles ISO. Este repo **no es un
crate**: no tiene `Cargo.toml` y no se compila con `cargo`.

## Estado actual

- `kavrion-kernel` se empaqueta con `makepkg` y con `xpkg kavrion kernel`
  (`tools/build-packages.sh`). El paquete provee `linux` para resolver
  dependencias Arch, pero **no instala un kernel Linux**, no usa
  `/usr/lib/modules/<uname -r>/` y no ejecuta `mkinitcpio` ni `depmod`.
- El paquete instala `kernel.efi` e `initramfs.cpio` bajo
  `/usr/lib/kavrion/kernel/<version>-kavrion/`. El initramfs oficial es un
  `/init` freestanding (`initramfs/init.c`) que resuelve `root=`/UUID/LABEL o
  escanea dispositivos ext4, monta la raíz RW y arranca systemd. Antes del
  chroot/exec copia `/etc/resolv.conf` desde el initramfs a
  `/mnt/etc/resolv.conf`; si el archivo del initramfs no existe, no pisa el
  del sistema. El `argv` de `execve` tiene 3 entradas con `NULL` final; la
  falta de terminador anterior causaba `execve rc=-14` al crecer el binario.
- El stub UEFI captura `LoadOptions` (cmdline de `systemd-boot`/UEFI) y la
  publica en `/proc/cmdline`; el `init` la usa para encontrar la raíz.
- `kavrion-kernel-policy` es un paquete de datos TOML que xpm lee y valida; no
  ejecuta código en el gestor.
- `kavrion-scripts` aporta `x` (`x setup`, `x kernel sync`, `x kernel list`,
  `x kernel rollback`, `x info`, `x update`), las fases de aprovisionamiento y
  los scripts de `xinstall`.
- `x kernel sync` construye el KBI (PE + sección `.kavrion` con el initramfs),
  lo verifica (PE/EFI/subsistema/bytes del initramfs) antes de cambiar el
  default, escribe la entrada `systemd-boot`, el initramfs de fallback, una
  entrada `kavrion-previous.conf` y backups; conserva `current`. `--stage`
  prepara la actualización offline en `/var/lib/kavrion/boot-stage` y
  `x kernel rollback` vuelve a una versión anterior verificada. No incluye
  `xgen`; las generaciones completas quedan como integración futura.
- El instalador `xinstall` tiene modo **online por defecto** (`KAVRION_ONLINE=auto`
  detecta activos directos): xpm usa solo los repositorios oficiales Arch
  `core`/`extra`/`multilib`, sin repositorio local Kavrion ni
  `[[repo]] kavrion`; el medio copia directamente `kernel.efi`/`initramfs.cpio`,
  política, scripts, instalador y binarios `xpm`/`xpkg`/`xpm-aur`, y el
  `/etc/xpm.conf` del target queda solo con repos oficiales. El modo offline con
  repositorio local firmado (`KAVRION_ONLINE=0`, `.xp` + `.sig` +
  `kavrion.db`/`kavrion.files`/`kavrion.pub`, copia a `/var/lib/kavrion/repo`
  <=512 MiB) se conserva como compatibilidad histórica. Prepara los keyrings
  `/etc/xpm/gnupg` y `/etc/pacman.d/gnupg` y ejecuta `gpgconf --kill all` en
  ambos keyrings; escribe `/etc/xpm.conf` con `sig_level="required"`,
  `alpm_hooks=false`, `arch_repositories=true`, `arch_keyring_dir` y
  `scriptlet_allowlist` (Arch con paquetes `required`/base `optional`; legado
  con repo Kavrion `required`), y rechaza repositorios sin firmar. Crea raíz
  ext4 **sin journal** (`mkfs.ext4 -F -L kavrion-root -O ^has_journal`,
  verificado con `dumpe2fs`), GPT con ESP FAT32 (2 GiB automática o manual
  4/6/8/10 GiB) y `systemd-boot` + KBI (UEFI only). En `wipe` borra el disco;
  en `dualboot` valida el hueco libre, reutiliza el ESP existente y conserva
  `BOOTX64.EFI`. No ofrece LUKS ni btrfs.
- `install.sh` aplica la marca visible X + Kavrion: `NAME="X"`,
  `PRETTY_NAME="X"`, `ID=x`, `ID_LIKE=arch` en `/etc/os-release` y
  `/usr/lib/os-release`; `/etc/issue` `X (Kavrion) (\l)`; títulos de arranque
  `X (Kavrion <version>)` y `X (Kavrion previous <version>)`; `bootctl` con
  descripción `X`; `/proc/version` instalado
  `Kavrion version 0.1.0-kavrion (Kavrion) #1 Kavrion 0.1.0`; `uname -s` sigue
  siendo `Linux` por ABI; la validación rechaza títulos con Linux/Arch. Elimina
  el generador `10-arch`, enmascara `archlinux-keyring-wkd-sync.timer`, marca
  `systemd`, `systemd-udevd`, `libsystemd-shared-*` y `libsystemd-core-*`
  (`<num>-arch` -> `<num>-kavr`) y aplica `Detected machine type`,
  pre-genera/copia `hwdb.bin`, enmascara `systemd-hwdb-update.service`, habilita
  `getty@tty1`, deshabilita `serial-getty@ttyS0`, escribe
  `/etc/NetworkManager/conf.d/10-kavrion-dns.conf` (`dns=default`,
  `rc-manager=file`), configura SDDM Wayland/sesiones/XKB y GNOME/GDM;
  NetworkManager queda habilitado por defecto con opt-out por JSON o
  `KAVRION_ENABLE_NETWORKMANAGER=0`. Virtualización opcional con lista
  corregida (`qemu-desktop`, `qemu-system-aarch64`, `edk2-ovmf`,
  `edk2-aarch64`, `virt-manager`, `swtpm`, `dmidecode`, etc.) y red `default`
  de libvirt en autostart. `xpm-aur` es obligatorio; los extras AUR de
  escritorio se instalan con `xpm-aur` como usuario normal (prebuilt firmados
  como fallback offline/legado), con `--jobs 1` bajo 12 GiB de RAM;
  `xpm-makepkg` elige jobs según memoria (`XPM_BUILD_JOBS` override; 1 bajo
  10 GiB, `min(CPU,4)` bajo 16 GiB, `min(CPU,8)` resto; exporta `MAKEFLAGS`,
  `CARGO_BUILD_JOBS` y `CMAKE_BUILD_PARALLEL_LEVEL`). Las herramientas AUR
  opcionales son `auto` por defecto, con rutas prebuilt/offline y online. Los
  fallos de aprovisionamiento y validación son fatales: `validate.sh` valida el
  target y `install.sh` muere con `post-install validation failed` antes de
  `KAVRION_INSTALL_DONE`.
- Configurador, autoinstalación y desmontaje: el configurador excluye el medio
  live, valida hueco libre y tamaño mínimo de raíz (10 GiB base, +5 `full`,
  +15 escritorio, +6 virtualización), ofrece ESP auto 2 GiB o manual 4/6/8/10,
  idioma/locale, teclado, timezone, hostname por defecto `x`,
  usuario/contraseña, perfil `full`/`core`, escritorio
  `none`/`sway`/`hyprland`/`niri`/`kde`/`gnome`, paquetes extra,
  virtualización y NetworkManager (por defecto `yes`); cancelar/EOF aborta sin
  escribir JSON y el log queda en `/tmp/kavrion-install.log`. Antes de AUR de
  escritorio exige 8 GiB libres y 4 GiB antes de AUR tools. `autoinstall.sh`
  acepta `cidata` con `x-install.env`/JSON, lee WiFi del JSON, carga `ui.sh`,
  exporta `X_AUTO=1` antes de la red y sanea la cmdline en debug. El
  desmontaje limpio usa `mount --make-rprivate /`, montajes frescos de
  proc/sysfs/devtmpfs/devpts/tmpfs (sin `rbind` de live), `gpgconf --kill all`
  para ambos keyrings, `stop_target_processes` sobre root/cwd/exe/fd/maps/cmdline
  bajo `/mnt` (detecta `gpg-agent`/`scdaemon` con sockets Unix bajo el target) y
  `unmount_target` con rprivate/gpgconf/sync, reintentos y diagnóstico de
  holders; `umount -Rl` queda como último recurso tras 10 reintentos y no fue
  necesario en E2E. `install.sh` no añade instrumentación de debug; la
  autoinstalación admite `X_AUTO_DEBUG=1` con cmdline saneada.
- Identidad y arranque (2026-12-22): la marca visible es X + Kavrion
  (`os-release` `NAME/PRETTY_NAME="X"`/`ID=x`/`ID_LIKE=arch`, `/etc/issue`
  `X (Kavrion) (\l)`, títulos `X (Kavrion <version>)` y
  `X (Kavrion previous <version>)`), `/proc/version` es
  `Kavrion version 0.1.0-kavrion (Kavrion) #1 Kavrion 0.1.0` y `uname -s`
  sigue siendo `Linux` por ABI. El live arranca con KBI/initramfs live de
  Kavrion (ISO9660 + SquashFS + loop + overlay, systemd-boot UEFI), sin kernel
  Arch ni `quiet`, con `Startup finished` ~2,3-3,6 s en la última validación; el
  sistema instalado arranca por `systemd-boot` -> KBI -> init oficial -> raíz
  ext4 sin journal -> systemd (`running` / target gráfico con SDDM en la E2E
  `full`/Hyprland anterior).
- Secure Boot en QEMU/OVMF con claves propias está verificado (imagen sin firmar
  rechazada, PE firmado y KBI firmado arrancando); `tpm-smoke.py` verifica
  ACPI TPM2 CRB, actividad del firmware con `swtpm` y el TPM del kernel
  (`/dev/tpm0`, `/sys/class/tpm/tpm0`, PCR 16). Hardware físico pendiente.
- `cargo xtask dist` produce el tarball fuente reproducible
  (`kavrion-kernel-src-<pkgver>.tar.zst`/`.tar.gz`, `SHA256SUMS` y `README`),
  pero el `PKGBUILD` todavía no declara ese tarball en `source=()` ni se
  valida en un chroot limpio.
- ISO: el generador oficial es `mkxiso` con los perfiles `mkxiso/profile`
  (online) y `mkxiso/profile-full` (Hyprland); `scripts/build-iso-online.sh`
  construye el ISO online sin `.xp` ni repo local, con kernel, scripts y
  herramientas directos. La última ISO construida (2026-12-25; no re-ejecutada
  en la oleada 2026-12-29) es
  `out/kavrion-live-final69/kavrion-2026.12.20-x86_64.iso` (871.362.560 bytes,
  SHA-256
  `bb7c9166efcc76690623df12dda4ddad0a54dc50f8584d3664b7c623cb87e038`,
  `SOURCE_DATE_EPOCH=1797724800`, systemd 263-1), reproducible bit a bit en
  `out/kavrion-live-final70/`; la ISO histórica `final65` (2026-12-22) quedó
  reproducible en `out/kavrion-live-final66/`. El perfil `iso/` basado en
  `mkarchiso` queda legado (`build-iso.sh` verifica `kavrion.db`/`.files` y
  >=6 `.xp`, firmas requeridas). El live arranca con KBI/initramfs live de
  Kavrion (ISO9660 + SquashFS + loop + overlay, systemd-boot UEFI), sin kernel
  Arch ni `quiet`; `xpm` amortigua la extracción regular con `BufWriter` de
  1 MiB y el instalador usa `parallel_downloads = 32` con
  `XPM_EXTRACT_WORKERS=1`.

## Validación local

- **2026-12-29 (estado vigente, corte de extracción/neutralización):** hay
  cambios commiteados y pusheados a `dev` (sin merge a `main`) en `abi-linux`, `core`, `drivers`, `fs`, `gfx`,
  `net`, `services` y `tests`, además de la documentación actualizada. En el
  workspace pasan los 3067 tests (0 failed, 1 ignored), `fmt`/`clippy`
  (workspace all-targets, bare-metal default/`abi-linux` y UEFI
  `--features uefi,abi-linux`) y builds native-only/UEFI release OK,
  `cargo tree -p kernel` default sin `abi-linux`; `repos/packaging/tests/run.sh`
  OK y `repos/tests/userland/build.sh` gateado (default rc=2; explícito
  `KAVRION_ABI=linux` OK). En esta oleada no se re-ejecutaron
  QEMU/libvirt/E2E, builds de ISO, `xtask image`, `mkxiso`, `xpm`/`xpkg`/
  `xpm-aur`; la última pasada histórica de `mkxiso` dio 785/786 (fallo
  preexistente del caso 629).
- **Histórico 2026-12-25:** `bash tests/run.sh` OK (252 comprobaciones `ok -`,
  shellcheck y guards); `mkxiso/tests/test.sh` 786/786 (pasada histórica
  anterior a la del caso 629); `xpm` 564, `xpkg` 335, `xpm-aur` 83.
  - Última ISO construida `out/kavrion-live-final69/kavrion-2026.12.20-x86_64.iso`
    (871.362.560 bytes, SHA-256
    `bb7c9166efcc76690623df12dda4ddad0a54dc50f8584d3664b7c623cb87e038`,
    `SOURCE_DATE_EPOCH=1797724800`, systemd 263-1), reproducible bit a bit en
    `out/kavrion-live-final70/`; `libvirt-live-smoke.py --phase all` (`live`,
    `auto` core e `installed`) verde y `ps2-tui-smoke.py` completando el
    configurador con teclado PS/2/VGA; evidencia en `.local/tmp/final69-all/`.
  - Histórico 2026-12-22: ISO `out/kavrion-live-final65/kavrion-2026.12.20-x86_64.iso`
    (870.498.304 bytes, SHA-256
    `616997ff3358909a37fbee90251b6f1ecc8ce667f5e96a9510e171d2924cb665`,
    `SOURCE_DATE_EPOCH=1797724800`), reproducible bit a bit en
    `out/kavrion-live-final66/`; live Kavrion real en libvirt (`--phase all`):
    ISO9660 + SquashFS + loop + overlay, `X (Kavrion): ...`, `Startup finished
    in 3.628s`; `/proc/version` Kavrion, `uname -s=Linux` por ABI, `/etc/issue`
    `X (Kavrion)`, `os-release` X y nodos `/dev/sr0`, `/dev/vda`, `/dev/loop0`,
    `/dev/loop-control`; autoinstalación `core` (`X_AUR_TOOLS=0`) por `cidata`
    hasta `KAVRION_INSTALL_DONE`, `post-install validation passed`, sin `target
    is busy` ni `warning: target filesystems busy`; arranque del disco instalado
    con Kavrion, login `x`/`kavrion`, `/proc/version` Kavrion y `os-release` X;
    ciclo `--phase all` completo en 13 min 25 s (autoinstalación core ~12 min
    20 s frente a ~24 min de la referencia anterior).
  - Logs y artefactos locales de laboratorio (no versionados).
- **Histórico anterior:** 2026-12-21 validó el live Kavrion con ISO anterior
  (`out/kavrion-live-final3/`, SHA-256 `9eb1eb00...`); 2026-12-20 validó el
  ciclo online con kernel Arch de compatibilidad y el E2E interactivo
  full/Hyprland antiguo; 2026-12-17 validó la E2E offline `core` con
  autoinstalación en 58 s y arranque ~28 s.

## Pendientes obligatorios del propietario

Cerrados el 2026-12-17:

1. Identidad del kernel corregida (`uname`/`hostnamectl` muestran Kavrion;
   `sysname` `Linux` se mantiene por ABI).
2. Tiempo de arranque reducido a ~28 s de pared (25.148 s de startup de
   systemd en aquella validación).
3. `xinstall` completado con validación (`validate.sh`), aprovisionamiento
   fatal y E2E de `core` y autoinstalación con `cidata`.

Cerrados el 2026-12-22:

1. Live Kavrion real (ISO9660/SquashFS/loop + initramfs live + UEFI KBI) con
   ISO online reproducible bit a bit y validada en libvirt (`live`, `auto` core
   con `X_AUR_TOOLS=0` e `installed`).
2. Autoinstalación core reducida de ~24 min a ~12 min 20 s con extracción regular
   `BufWriter` de 1 MiB y `parallel_downloads = 32`.
3. Marca visible X + Kavrion, `/proc/version` Kavrion y `Startup finished`
   ~2,3-3,6 s en live.

## Pendientes restantes

- Cablear `source=()` en el `PKGBUILD` desde el tarball de `xtask dist` y
  validar en chroot limpio.
- Publicar la release firmada de `[x]` con SBOM (kernel, política, scripts,
  módulos y herramientas), con claves de producción fuera del repositorio.
- Validar Secure Boot/TPM 2.0 en hardware físico UEFI.
- Repetir el E2E interactivo full/Hyprland con el live actual; la validación
  con `final65` queda como histórica (wrapper de 3 h agotado en
  `x setup --user`, finalización manual y login SDDM con contraseña/autologin
  validados).
- La capa equisdots ya no se vendoriza: se despliega desde `equisdots/dots`
  upstream mediante `scripts/tools/hyprland-install.sh`; separarla como
  paquetes/perfil/sesión independiente queda como opción futura.

## Limitaciones conocidas

- LUKS y btrfs están fuera del MVP (solo UEFI + raíz ext4 sin journal).
- ISO9660 (Rock Ridge/Joliet), SquashFS (gzip/LZ4), dispositivos loop y overlay
  están implementados y son la base del live Kavrion.
- `systemd` marca taint `old-kernel` porque el número `0.1.0` es menor que el
  umbral base 5.14; el aviso es benigno.
- `polkit.service` falla en el perfil `core` mínimo por falta de `polkitd`; en
  la VM `full`/Hyprland `systemd` queda `degraded` solo por
  `power-profiles-daemon`.
- Hardware físico UEFI con Secure Boot/TPM 2.0 reales pendiente.

## Workspace

Este repositorio forma parte del workspace de kernel, pero está excluido del
workspace de Cargo porque no contiene un crate. Los artefactos que empaqueta
los produce `kernel`/`xtask` desde la raíz.
