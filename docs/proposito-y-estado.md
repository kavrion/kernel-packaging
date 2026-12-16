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
  escanea dispositivos ext4, monta la raíz RW y arranca systemd.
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
  valida UEFI. No ofrece LUKS ni btrfs.
- Secure Boot en QEMU/OVMF con claves propias está verificado (imagen sin firmar
  rechazada, PE firmado y KBI firmado arrancando); `tpm-smoke.py` verifica
  ACPI TPM2 CRB, actividad del firmware con `swtpm` y el TPM del kernel
  (`/dev/tpm0`, `/sys/class/tpm/tpm0`, PCR 16). Hardware físico pendiente.
- `cargo xtask dist` produce el tarball fuente reproducible
  (`kavrion-kernel-src-<pkgver>.tar.zst`/`.tar.gz`, `SHA256SUMS` y `README`),
  pero el `PKGBUILD` todavía no declara ese tarball en `source=()` ni se
  valida en un chroot limpio.
- `iso/` contiene el perfil `mkarchiso` y `build-iso.sh`; la ISO real desde el
  medio queda pendiente de construirse en un host con `mkarchiso` y root. La
  instalación limpia en VM (perfil `core`, repo Arch offline + repo local) y
  el arranque posterior del disco con UEFI/OVMF hasta `Multi-User System` ya
  están validados en QEMU/KVM.

## Workspace

Este repositorio forma parte del workspace de kernel, pero está excluido del
workspace de Cargo porque no contiene un crate. Los artefactos que empaqueta
los produce `kernel`/`xtask` desde la raíz.
