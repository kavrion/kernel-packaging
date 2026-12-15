# Propósito y estado

Empaquetado Arch/Kavrion del kernel: receta `kavrion-kernel`, política de
instalación `kavrion-kernel-policy`, plantillas de arranque (KBI, Secure Boot)
y pruebas locales. Este repo **no es un crate**: no tiene `Cargo.toml` y no se
compila con `cargo`.

## Estado actual

- `kavrion-kernel` ya se empaqueta y se instala con `makepkg`/xpm a partir del
  artefacto UEFI que produce `cargo xtask uefi --release` en el workspace.
- El paquete provee `linux` para resolver dependencias Arch, pero **no instala
  un kernel Linux**, no usa `/usr/lib/modules/<uname -r>/` y no ejecuta
  `mkinitcpio` ni `depmod`.
- El kernel vive en `/usr/lib/kavrion/kernel/<version>/{kernel.efi,initramfs.cpio}`; el KBI, las
  generaciones y la entrada de arranque los gestiona el tooling `x`.
- `kavrion-kernel-policy` es un paquete de datos TOML que xpm lee y valida; no
  ejecuta código en el gestor.
- `x kernel sync` construye el KBI (PE + sección `.kavrion` con el initramfs)
  y `xgen` archiva kernel/initramfs/KBI para generaciones y rollback.
- Secure Boot en QEMU/OVMF con claves propias está verificado (imagen sin firmar
  rechazada, PE firmado y KBI firmado arrancando); `tpm-smoke.py` verifica la
  parte firmware TPM2 (tabla ACPI `TPM2` CRB y medición de OVMF con `swtpm`).
  El kernel no tiene driver TPM todavía; el mínimo está en `tpm2-diseno.md`.
- La receta es funcional para desarrollo. `cargo xtask dist` ya produce el
  tarball fuente reproducible (`kavrion-kernel-src-<pkgver>.tar.zst`/`.tar.gz`,
  `SHA256SUMS` y `README`), pero el `PKGBUILD` todavía no declara ese tarball
  en `source=()` ni se valida en un chroot limpio.

## Workspace

Este repositorio forma parte del workspace de kernel, pero está excluido del
workspace de Cargo porque no contiene un crate. Los artefactos que empaqueta
los produce `kernel`/`xtask` desde la raíz.
