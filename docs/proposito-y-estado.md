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
  `x info`, `x update`), las fases de aprovisionamiento y los scripts de
  `xinstall`.
- `x kernel sync` construye el KBI (PE + sección `.kavrion` con el initramfs),
  escribe la entrada `systemd-boot` y el initramfs de fallback. No incluye
  `xgen`; las generaciones/rollback quedan como integración futura.
- El instalador `xinstall` usa xpm con repos Arch + repositorio local
  `kavrion` generado por `xpkg` (`.xp` + `kavrion.db`/`kavrion.files`). Crea
  raíz ext4, instala paquetes, aprovisiona, instala `systemd-boot` + KBI y
  valida UEFI. No ofrece LUKS ni btrfs. `install.sh` aplica identidad Kavrion
  en `/etc/os-release`, `/usr/lib/os-release` e `/etc/issue`, elimina el
  generador `10-arch`, enmascara `archlinux-keyring-wkd-sync.timer`, parchea
  systemd a `262.2-1-kavr` y `Detected machine type`, pre-genera/copia
  `hwdb.bin` y enmascara `systemd-hwdb-update.service`, habilita
  `getty@tty1`, deshabilita `serial-getty@ttyS0` y deja NetworkManager como
  opt-in con `/etc/NetworkManager/conf.d/10-kavrion-dns.conf` (`dns=default`,
  `rc-manager=file`). No incluye instrumentación de debug.
- Secure Boot en QEMU/OVMF con claves propias está verificado (imagen sin firmar
  rechazada, PE firmado y KBI firmado arrancando); `tpm-smoke.py` verifica
  ACPI TPM2 CRB, actividad del firmware con `swtpm` y el TPM del kernel
  (`/dev/tpm0`, `/sys/class/tpm/tpm0`, PCR 16). Hardware físico pendiente.
- `cargo xtask dist` produce el tarball fuente reproducible
  (`kavrion-kernel-src-<pkgver>.tar.zst`/`.tar.gz`, `SHA256SUMS` y `README`),
  pero el `PKGBUILD` todavía no declara ese tarball en `source=()` ni se
  valida en un chroot limpio.
- `iso/` contiene el perfil `mkarchiso` y `build-iso.sh`; la ISO real desde el
  medio queda pendiente de construirse en un host con `mkarchiso` y root.

## Validación local

- `cargo test --workspace`, `cargo fmt --check` y `cargo clippy` (host y UEFI)
  en el workspace: OK. `tests/run.sh` de `kernel-packaging`: OK.
- QEMU/OVMF: instalación offline completa con `KAVRION_INSTALL_DONE` y
  arranque final del disco instalado hasta `Reached target Multi-User System`
  en ~41 s, con 0 unidades fallidas.
- Con NetworkManager habilitado, gestiona `lo` y `eth0` como connected
  (externally); `ip a`/`route` responden, `/etc/resolv.conf` contiene
  `nameserver 10.0.2.3` y HTTP/TCP a `10.0.2.2` funcionan. Solo aparece
  `enosys 467` benigno.
- Evidencia local (fuera de git): imagen `cache/live-test/target.qcow2` y log
  `cache/live-test/final3-serial.log`.

## Pendientes obligatorios del propietario

1. Corregir la identidad del kernel: `hostnamectl`/`uname` muestran
   `Linux 0.1.0` y deben mostrar Kavrion sin romper la compatibilidad Linux
   (systemd/glibc/NetworkManager/iproute2).
2. Disminuir el tiempo de arranque del kernel: medir fases; el arranque total
   es ~41 s con userspace dominante y el kernel ~0.2-0.25 s.
3. Garantizar la instalación completa de todo lo que contempla `xinstall`
   (paquetes, servicios, bootloader, usuario, NetworkManager,
   perfiles/autoinstall) sin fallos silenciosos y con validación
   post-instalación.

## Limitaciones conocidas

- `ping` falla porque el kernel no ofrece sockets ICMP.
- El DNS externo no es verificable en la validación local.
- LUKS y btrfs están fuera del MVP (solo UEFI + raíz ext4).
- `systemd` marca taint `old-kernel` porque `uname` informa `0.1.0`.

## Otros pendientes

- Construir la ISO real en un host con `mkarchiso` y validar `xinstall`
  interactivo y autoinstalación desde el medio.
- Probar el perfil `full` y los escritorios; integrar/commitear `xpm`/`xpkg`
  en su rama `feature/kavrion-kernel` y publicar el repositorio `[x]`.
- Cablear `source=()` en el `PKGBUILD` desde el tarball de `xtask dist` y
  validar en chroot limpio.
- Validar Secure Boot/TPM 2.0 en hardware físico y la capa opcional equisdots.

## Workspace

Este repositorio forma parte del workspace de kernel, pero está excluido del
workspace de Cargo porque no contiene un crate. Los artefactos que empaqueta
los produce `kernel`/`xtask` desde la raíz.
