# Propósito y estado

Empaquetado Arch/Kavrion del kernel: recetas `kavrion-kernel` y
`kavrion-kernel-policy`, initramfs oficial, CLI de aprovisionamiento
`kavrion-scripts`, instalador `xinstall` y perfil ISO. Este repo **no es un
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
- El instalador `xinstall` usa xpm con mirrors oficiales de Arch + repositorio
  Kavrion firmado (`sig_level="required"` para paquetes y bases Kavrion; Arch
  con paquetes `required` y base `optional`) generado por `xpkg` (`.xp` +
  `.sig` + `kavrion.db`/`kavrion.files`/`kavrion.pub`), incluidas `xpm`, `xpkg`
  y `xpm-aur` como herramientas obligatorias. Prepara los keyrings
  `/etc/xpm/gnupg` y `/etc/pacman.d/gnupg`, escribe `/etc/xpm.conf` con
  `alpm_hooks=false`, `arch_repositories=true`, `arch_keyring_dir` y
  `scriptlet_allowlist`, y rechaza repositorios sin firmar. Crea raíz ext4,
  instala paquetes oficiales y AUR (estos con `xpm-aur` como usuario normal;
  offline usa `.xp` prebuilt firmados del repo), aprovisiona, instala
  `systemd-boot` + KBI y valida UEFI. No ofrece LUKS ni btrfs. `install.sh`
  aplica identidad Kavrion en `/etc/os-release`, `/usr/lib/os-release` e
  `/etc/issue`, elimina el generador `10-arch`, enmascara
  `archlinux-keyring-wkd-sync.timer`, marca systemd como `<version>-kavr` de
  forma independiente de la versión (`detecta el token -arch del binario`) y
  sustituye `Detected architecture ` por `Detected machine type `, pre-genera/
  copia `hwdb.bin`, enmascara `systemd-hwdb-update.service`, habilita
  `getty@tty1`, deshabilita `serial-getty@ttyS0`, escribe
  `/etc/NetworkManager/conf.d/10-kavrion-dns.conf` (`dns=default`,
  `rc-manager=file`), configura SDDM Wayland (`DisplayServer=wayland` +
  `CompositorCommand` weston o kwin_wayland), entradas de sesión
  Hyprland/Sway/Niri/KDE/GNOME y teclado XKB desde `KEYMAP`. NetworkManager
  queda habilitado por defecto y se desactiva con `"networkmanager":"no"` o
  `KAVRION_ENABLE_NETWORKMANAGER=0`. Los fallos de aprovisionamiento y de
  validación son fatales: `installer/validate.sh` valida el target (incluido
  `/etc/xpm.conf`, keyrings, SDDM/sesiones y teclado) y `install.sh` muere con
  `post-install validation failed` antes de `KAVRION_INSTALL_DONE`. La
  autoinstalación acepta `KAVRION_AUTO=1` o `kavrion.auto=1`/`xauto=1` y falla
  de forma no cero si falta `cidata` o el JSON. No incluye instrumentación de
  debug.
- Identidad y arranque instalados (2026-12-17): `uname -a` muestra
  `Linux kavrion 0.1.0-kavrion #1 Kavrion 0.1.0 x86_64 GNU/Linux`,
  `hostnamectl` muestra `Operating System: Kavrion` / `Kernel: Linux
  0.1.0-kavrion` y `/proc/sys/kernel/osrelease` es `0.1.0-kavrion` (`sysname`
  sigue siendo `Linux`). El arranque baja a ~28 s de pared desde el lanzamiento
  de QEMU (`Startup finished in 250ms (kernel) + 24.897s (userspace) =
  25.148s`, antes ~41 s).
- Secure Boot en QEMU/OVMF con claves propias está verificado (imagen sin firmar
  rechazada, PE firmado y KBI firmado arrancando); `tpm-smoke.py` verifica
  ACPI TPM2 CRB, actividad del firmware con `swtpm` y el TPM del kernel
  (`/dev/tpm0`, `/sys/class/tpm/tpm0`, PCR 16). Hardware físico pendiente.
- `cargo xtask dist` produce el tarball fuente reproducible
  (`kavrion-kernel-src-<pkgver>.tar.zst`/`.tar.gz`, `SHA256SUMS` y `README`),
  pero el `PKGBUILD` todavía no declara ese tarball en `source=()` ni se
  valida en un chroot limpio.
- `iso/` contiene el perfil **legado** de `mkarchiso`, `build-iso.sh`,
  `.bash_profile`/`.zlogin` con autologin en `getty@tty1` y hooks de arranque
  del instalador; está marcado como legado y el generador oficial de ISO es
  `mkxiso` (`<workspace>/mkxiso`). `build-iso.sh` mantiene la verificación de
  `kavrion.db`/`.files` y al menos 6 `.xp`, con firmas requeridas (sin
  niveles deshabilitados), pero su uso para release queda retirado. La ISO
  real con `mkxiso` sigue pendiente.

## Validación local

- **2026-12-19 (esta oleada):** `bash tests/run.sh` OK (204 comprobaciones
  `ok`, 0 fallos; `policy: ok`, `kernel-sync-test: OK` con KBI verificado,
  staging y rollback, `installer-test: OK`, `shellcheck -S warning` limpio;
  `sb-sign-test` omitido por falta de `sbsign`/`sbverify`/`openssl`).
  `tools/build-packages.sh` con `CARGO_TARGET_DIR` y una clave OpenPGP de
  laboratorio fuera del repo generó 11 `.xp` firmados (6 base + 5 extras AUR),
  `kavrion.db`/`.files`/`history.json` con `.sig` y `kavrion.pub`;
  `KAVRION_REQUIRE_SIGNED_REPO=1` sin clave falla como se espera. Con el `xpm`
  construido, un `sync` contra el repo `file://` firmado y la instalación de
  `kavrion-kernel-policy` verificaron las firmas con el keyring del target.
  No se repitió la E2E QEMU/OVMF (requiere ISO/medio y claves de producción).
- `cargo test --workspace`, `cargo fmt --check` y `cargo clippy` (host y UEFI)
  en el workspace: OK (última ejecución de la oleada anterior).
  `tests/run.sh` de `kernel-packaging`: OK (incluye
  `bash -n installer/validate.sh` y las pruebas ampliadas de
  `installer-test.sh`).
- E2E QEMU/OVMF offline del perfil `core` con validación: 210 paquetes
  consultables, 36 paquetes obligatorios, NetworkManager habilitado y
  conectado, validación sin fallos y `KAVRION_INSTALL_DONE`. La autoinstalación
  con `cidata` ext4 (`/dev/vdc`, `x-install.env`) pasó en 58 s.
- Arranque del disco instalado: ~28 s de pared desde el lanzamiento de QEMU;
  systemd `Startup finished in 250ms (kernel) + 24.897s (userspace) =
  25.148s` (antes ~41 s y ~37.3 s de userspace). Tras sellar
  `/etc/.updated` y `/var/.updated` con `systemd-update-done` al final del
  instalador, la imagen nueva `hyprland-target-w2.qcow2` (misma configuración
  `full`/Hyprland) arranca en `313ms (kernel) + 20.401s (userspace)` (~22 s de
  pared); `ldconfig`, `systemd-sysusers` y `systemd-update-done` ya no se
  ejecutan. El initramfs monta `/run` con `mode=0755` y `/dev/shm` con
  `mode=1777`, y systemd usa el target de journal por defecto con
  `--show-status=yes` (el journal contiene `systemd[1]`; `journalctl -k` sigue
  pendiente de `/dev/kmsg`/`syslog(2)` en el kernel). Fases: firmware 0.506 s,
  `kernel-uefi: start` 0.633 s, `kernel: boot ok` 0.640 s, userland 0.816 s,
  systemd start 1.163 s, local-fs 11.793 s, sysinit 22.375 s, basic 22.881 s,
  multi-user 25.879 s, login 26.288 s. La caché de directorios ext4 acelera
  `stat` 15x y `scandir+stat` de `/usr/bin` 7.3x.
- Identidad: `uname -a` muestra
  `Linux kavrion 0.1.0-kavrion #1 Kavrion 0.1.0 x86_64 GNU/Linux`;
  `hostnamectl` muestra `Operating System: Kavrion` y
  `Kernel: Linux 0.1.0-kavrion`; `/proc/sys/kernel/osrelease` es
  `0.1.0-kavrion` y el sysname sigue siendo `Linux`.
- En la VM instalada, `nmcli` muestra `lo`/`eth0` como connected (externally),
  `eth0` `10.0.2.15/24`, ruta por defecto `10.0.2.2` y el usuario `x` uid 1000
  en `wheel/video/render/input/audio`. `polkit.service` falla en el perfil
  `core` mínimo (falta `polkitd`); el resto de servicios core arrancan.
- Evidencia local (fuera de git, ignorada):
  `cache/live-test/install-test-serial.log`, `install-e2e.log`, `auto-e2e.log`,
  imágenes `install-target.qcow2` y `auto-target.qcow2`, y
  `cache/live-test/final4-serial.log`.

## Pendientes obligatorios del propietario

Cerrados el 2026-12-17:

1. Identidad del kernel corregida (`uname`/`hostnamectl` muestran Kavrion;
   sysname `Linux` se mantiene).
2. Tiempo de arranque reducido a ~28 s de pared (25.148 s de startup de
   systemd).
3. `xinstall` completado con validación (`validate.sh`), aprovisionamiento
   fatal y E2E de `core` y autoinstalación con `cidata`.

## Pendientes restantes

- Construir la ISO real con `mkxiso` (generador oficial) y validar `xinstall`
  interactivo y autoinstalación desde el medio; el perfil `mkarchiso` de
  `iso/` es legado.
- Probar el perfil `full` y los escritorios (el repo offline solo tiene el
  conjunto `core`).
- Integrar/commitear `xpm`/`xpkg` en su rama `feature/kavrion-kernel` y
  publicar el repositorio `[x]`.
- Validar Secure Boot/TPM 2.0 en hardware físico y la capa opcional equisdots.
- Cablear `source=()` en el `PKGBUILD` desde el tarball de `xtask dist` y
  validar en chroot limpio.

## Limitaciones conocidas

- `ping` falla porque el kernel no ofrece sockets ICMP.
- El DNS externo no es verificable en la validación local.
- LUKS y btrfs están fuera del MVP (solo UEFI + raíz ext4).
- `systemd` marca taint `old-kernel` porque el número `0.1.0` es menor que el
  umbral base 5.14; el aviso es benigno.
- `polkit.service` falla en el perfil `core` mínimo por falta de `polkitd` y
  journal tiene limitaciones de ACL conocidas.

## Workspace

Este repositorio forma parte del workspace de kernel, pero está excluido del
workspace de Cargo porque no contiene un crate. Los artefactos que empaqueta
los produce `kernel`/`xtask` desde la raíz.
