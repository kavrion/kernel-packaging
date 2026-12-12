# KBI, generaciones y Secure Boot

Detalle canónico: [tecnica.md](tecnica.md) §4.

- `kernel.preset` y `uki.conf` quedan como material de referencia del modelo
  anterior basado en mkinitcpio; el flujo actual es `x kernel sync` (KBI).
- El KBI es el PE de Kavrion con una sección `.kavrion` (nombre lógico
  `.kavrion.initrd`) que contiene el initramfs; el stub prefiere la sección y
  cae al fichero `EFI/BOOT/initramfs.cpio` de la ESP.
- `sb-sign.sh` sigue siendo un helper manual de firma; no instala claves ni se
  ejecuta desde el paquete. Secure Boot firma el KBI completo.
- El KBI y la entrada de arranque se generan fuera del `PKGBUILD`; el paquete
  solo instala el PE, el initramfs y los metadatos.
