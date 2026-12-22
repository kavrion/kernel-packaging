# Propósito y estado

> **Actualización 2026-12-21:** el live Kavrion real ya está integrado: la ISO
> `out/kavrion-live-final3/kavrion-2026.12.20-x86_64.iso` (SHA-256
> `9eb1eb00956505fcccbad4f5763465ea75d92221cc8c7449c1df35bc231f0137`) arranca
> con KBI/initramfs live Kavrion (ISO9660 + SquashFS + loop + overlay,
> systemd-boot UEFI), sin kernel Arch ni `quiet`, y está validada en libvirt
> (`live`, `auto` core, `installed`). Las menciones posteriores a un live de
> compatibilidad Arch con `quiet` o a un "próximo hito" quedan superadas por
> esta actualización.
>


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
- Identidad y arranque (2026-12-20): la marca visible es X + Kavrion
  (`os-release` `NAME/PRETTY_NAME="X"`/`ID=x`/`ID_LIKE=arch`, `/etc/issue`
  `X (Kavrion) (\l)`, títulos `X (Kavrion <version>)` y
  `X (Kavrion previous <version>)`), `/proc/version` es
  `Kavrion version 0.1.0-kavrion (Kavrion) #1 Kavrion 0.1.0` y `uname -s`
  sigue siendo `Linux` por ABI; el live de compatibilidad usa kernel Arch
  `linux` + `mkinitcpio-archiso` con `quiet`. El sistema instalado arranca por
  `systemd-boot` -> KBI -> init oficial -> raíz ext4 sin journal -> systemd
  (`running` / target gráfico con SDDM en la E2E `full`/Hyprland).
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
  herramientas directos. ISO online final (2026-12-20):
  `out/kavrion-online/kavrion-2026.12.20-x86_64.iso`, SHA-256
  `82243b58d2250a49b7fc25ee6b1905a849e3af086358465d6a7964bdd640b8a0`,
  reproducible bit a bit con `SOURCE_DATE_EPOCH=1797724800` en dos builds con
  workdirs limpios. El perfil `iso/` basado en `mkarchiso` queda legado
  (`build-iso.sh` verifica `kavrion.db`/`.files` y >=6 `.xp`, firmas
  requeridas). El live actual usa el kernel de compatibilidad Arch `linux` +
  `mkinitcpio-archiso` con `quiet`; siguiente hito: live Kavrion completo
  (ISO9660/SquashFS/loop + initramfs live + UEFI KBI).

## Validación local

- **2026-12-20 (estado actual):** `bash tests/run.sh` OK (252 comprobaciones
  `ok -`, shellcheck y guards); `mkxiso/tests/test.sh` 785/785;
  `scripts/ci-release-matrix.sh` 16 PASS / 0 FAIL / 7 SKIP.
  - ISO online final `out/kavrion-online/kavrion-2026.12.20-x86_64.iso`
    (SHA-256 `82243b58d2250a49b7fc25ee6b1905a849e3af086358465d6a7964bdd640b8a0`),
    reproducible bit a bit con `SOURCE_DATE_EPOCH=1797724800` en dos builds con
    workdirs limpios.
  - E2E QEMU/OVMF/KVM desde el ISO online: autoinstalación `core`
    (`X_AUR_TOOLS=0`) hasta `KAVRION_INSTALL_DONE` y arranque del qcow2
    instalado con Kavrion (`kavrion-init: root mounted`), systemd `running` y
    login `x`/`kavrion`; sin `target is busy` ni fallback perezoso.
  - E2E interactivo `full`/Hyprland (14 GiB/4 vCPU) con AUR vía `xpm-aur`
    (`xfetch-core-bin`/`xtop-bin` incluidos): 1257 s, validación completa,
    desmontaje limpio sin `umount:`; el qcow2 instalado arranca hasta
    Graphical Interface con SDDM y login `x`/`kavrion`, `/proc/version`
    Kavrion y `os-release` X; `systemd` queda `degraded` solo por
    `power-profiles-daemon` en la VM.
  - Marca/identidad: `os-release` `NAME/PRETTY_NAME="X"`/`ID=x`/`ID_LIKE=arch`,
    `/etc/issue` `X (Kavrion) (\l)`, `/proc/version`
    `Kavrion version 0.1.0-kavrion (Kavrion) #1 Kavrion 0.1.0`, `uname -s`
    `Linux` por ABI; sin cadenas de marca ajenas (Linux/Arch) en arranque o
    login salvo `uname -s`; el live de compatibilidad pasa `quiet`.
  - Logs y artefactos locales de laboratorio bajo `cache/`, no versionados.
- **Histórico:** la validación local de 2026-12-19 quedó superada por la de
  2026-12-20; 2026-12-17 validó la E2E offline `core` (210 paquetes
  consultables, 36 obligatorios), autoinstalación con `cidata` en 58 s y
  arranque ~28 s
  (`Startup finished in 250ms (kernel) + 24.897s (userspace) = 25.148s`).
  Ambas quedan superadas por la validación online de 2026-12-20.

## Pendientes obligatorios del propietario

Cerrados el 2026-12-17:

1. Identidad del kernel corregida (`uname`/`hostnamectl` muestran Kavrion;
   `sysname` `Linux` se mantiene por ABI).
2. Tiempo de arranque reducido a ~28 s de pared (25.148 s de startup de
   systemd en aquella validación).
3. `xinstall` completado con validación (`validate.sh`), aprovisionamiento
   fatal y E2E de `core` y autoinstalación con `cidata`.

Cerrados el 2026-12-20:

1. ISO online reproducible con `mkxiso` y perfil `full`/Hyprland validado.
2. Flujo online por defecto en `xinstall` (repos Arch oficiales + activos
   Kavrion directos) con modo offline legado conservado.
3. Marca visible X + Kavrion, desmontaje limpio sin fallback perezoso y
   validación de arranque instalado hasta SDDM/login `x`.

## Pendientes restantes

- Cablear `source=()` en el `PKGBUILD` desde el tarball de `xtask dist` y
  validar en chroot limpio.
- Publicar la release firmada de `[x]` con SBOM (kernel, política, scripts,
  módulos y herramientas), con claves de producción fuera del repositorio.
- Validar Secure Boot/TPM 2.0 en hardware físico UEFI.
- Completar el live Kavrion (ISO9660/SquashFS/loop + initramfs live + UEFI
  KBI); el live actual usa el kernel de compatibilidad Arch `linux` +
  `mkinitcpio-archiso` con `quiet`.
- Separar la capa opcional equisdots como paquetes/perfil/sesión independiente
  si se quiere distribuir fuera del perfil `full`/Hyprland.

## Limitaciones conocidas

- LUKS y btrfs están fuera del MVP (solo UEFI + raíz ext4 sin journal).
- El kernel aún no implementa ISO9660/SquashFS/loop para arrancar un live
  propio; hasta el próximo hito el live usa el kernel de compatibilidad Arch
  con `quiet`.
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
