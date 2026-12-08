# kernel-packaging — estructura

## Árbol

```text
kernel-packaging/
├── PKGBUILD              # receta Arch (esqueleto, no funcional)
├── kernel.preset         # preset de mkinitcpio (plantilla)
├── uki.conf              # plantilla de configuración de UKI
├── sb-sign.sh            # firma Secure Boot manual
├── rust-toolchain.toml   # pin de toolchain del workspace; no lo usa makepkg
├── LICENSE
├── NOTICE
├── README.md             # propósito, estado y firma manual
└── docs/
    ├── README.md         # índice y estado
    ├── tecnica.md        # diseño, estado y testing
    └── estructura.md     # este documento
```

No hay `Cargo.toml`, `src/` ni `tests/`. El repo está excluido del workspace de
Cargo de la raíz.

## Responsabilidad de cada archivo

| Archivo | Responsabilidad |
|---|---|
| `PKGBUILD` | Metadatos, dependencias, `build()` y `_package`/`_package-headers`; hoy es un esqueleto |
| `kernel.preset` | Plantilla de `/etc/mkinitcpio.d/`; define `ALL_kver`, `PRESETS`, `default_image` y opciones |
| `uki.conf` | Plantilla `[UKI]` (splash, cmdline y firma comentados); no está cableada |
| `sb-sign.sh` | Helper manual `sbverify`/`sbsign`; no instala ni firma automáticamente |
| `rust-toolchain.toml` | Pin de toolchain compartido con el workspace; irrelevante para `makepkg` |
| `README.md` | Resumen y estado |
| `docs/README.md` | Índice y estado |
| `docs/tecnica.md` | Detalle de paquete, mkinitcpio, UKI, Secure Boot y versionado |
| `docs/estructura.md` | Este mapa |

## Flujo previsto

```text
raíz del workspace
  cargo xtask uefi / image
        │
        ├── target/x86_64-unknown-uefi/.../kernel-uefi.efi
        └── esp/EFI/BOOT/BOOTX64.EFI

F3 (pendiente)
  PKGBUILD build()  -> instala kernel como vmlinuz + módulos + pkgbase
  PKGBUILD package  -> kernel + kernel-headers
  kernel.preset     -> mkinitcpio genera initramfs/UKI
  sb-sign.sh        -> firma manual o post-hook futuro
  pacman/[x]        -> instalación y publicación
```

Hoy solo existe la primera parte (artefacto F0.1). El paquete no se genera.

## Dónde añadir piezas nuevas

### Un preset nuevo (por ejemplo, un kernel flavor)

- Crea `<nombre>.preset` con el mismo formato que `kernel.preset` y un nombre
  que coincida con `/etc/mkinitcpio.d/<nombre>.preset`.
- Ajusta `ALL_kver` a la ruta real de módulos que instale el paquete
  (`/usr/lib/modules/<pkgver>-<flavor>/vmlinuz`).
- Usa `default_image`/`default_uki` con nombres únicos para no pisar otras
  entradas.
- Añade el `install -Dm644` correspondiente en `_package`; un preset que no se
  instala no existe para mkinitcpio.
- Actualiza `docs/tecnica.md` y este documento.

### Un paquete o variante nueva

- La receta actual es un `pkgbase` con dos `pkgname` (`kernel` y
  `kernel-headers`). Para una variante, decide si es otro `pkgbase` (otro
  fichero `PKGBUILD` en su propio directorio) o un split package; no mezcles
  flavors en el mismo `pkgbase` sin cambiar también las rutas de módulos y
  presets.
- Mantén `pkgver`/`pkgrel` alineados con el directorio de módulos y con
  `ALL_kver`.
- No dupliques el código del kernel: el `source=()` debe apuntar al tarball/tag
  o al artefacto que produzca `xtask`.

### Un hook de pacman o de mkinitcpio

- Hook de pacman: añade `kernel.install` y `install=kernel.install` al
  `PKGBUILD`; implementa `post_install`/`post_upgrade` para `depmod` y
  `mkinitcpio -P`.
- Post-hook de firma: añade el hook en `/etc/mkinitcpio.d/` o en
  `/etc/pacman.d/hooks/` según el disparador; debe llamar a `sb-sign.sh` con la
  imagen generada.
- Documenta qué usuario/permisos necesita y dónde están las claves; las claves
  no entran en el repo.

### UKI (Unified Kernel Image)

- Cablea `uki.conf` en el flujo de mkinitcpio (`default_uki` o
  `/etc/mkinitcpio.d/uki.conf` según la configuración de Arch que se adopte).
- Define `Cmdline` antes de firmar; el cmdline embebido manda en Secure Boot.
- Añade la ruta de salida a la ESP y prueba con y sin Secure Boot.

### Una firma o artefacto de release

- Extiende `sb-sign.sh` solo si sigue siendo un helper sin estado; la
  publicación (SBOM, `SHA256SUMS`, firma de repo) va en scripts/CI aparte.
- No guardes claves, certificados privados ni paquetes firmados en el repo.

## Dónde van los tests

- No hay tests automatizados en este repo.
- Validación sintáctica: `bash -n PKGBUILD sb-sign.sh`.
- Validación de metadatos: `makepkg --printsrcinfo` cuando el `PKGBUILD` esté
  cableado.
- E2E de empaquetado (F3): `makepkg` en chroot/CI, instalación en QEMU/OVMF,
  `mkinitcpio -P`, boot con/sin Secure Boot, rollback y `pacman -Qkk kernel`.
- Los tests del kernel y del artefacto F0.1 viven en `kernel-tests`/`xtask`, no
  aquí.

## Qué no debe entrar

- Código fuente del kernel, crates, `Cargo.toml` o `src/`.
- Binarios, PE/EFI, initramfs, paquetes `.pkg.tar.zst`, SBOM o checksums
  generados.
- Claves privadas, certificados, contraseñas o material de firma.
- Tarballs de fuentes o dependencias vendorizadas.
- Configuración de otros paquetes o de la distro que no sea de este kernel.
- Hooks que instalen o modifiquen el sistema sin documentar y sin prueba de
  rollback.

## Límites y convenciones

- Un solo `pkgbase` `kernel` mientras no se decida una variante; los nombres de
  paquete son `kernel` y `kernel-headers`.
- `depends` usa proveedores (`initramfs`), no paquetes concretos de una distro
  concreta, salvo que se documente.
- Las rutas de módulos y preset deben coincidir; si cambia `pkgver`, cambia
  también `ALL_kver`.
- Documentación en español; nombres de ficheros, variables y comandos en
  inglés.
- Cualquier automatización nueva debe ser reproducible y no depender de rutas
  locales absolutas.
