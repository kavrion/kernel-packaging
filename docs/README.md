# kernel-packaging — documentación

Esta carpeta documenta el empaquetado Arch/Kavrion del kernel: receta
`kavrion-kernel`, política `kavrion-kernel-policy`, plantillas de arranque,
firma Secure Boot y el objetivo de publicación en `[x]`. Este repositorio
**no es un crate**: no tiene `Cargo.toml`, no se compila con `cargo` y no
contiene código de kernel.

## Estado actual

- [`../PKGBUILD`](../PKGBUILD) empaqueta `kavrion-kernel` desde el artefacto
  UEFI de `cargo xtask uefi --release` o desde un `kernel.efi` local.
- El paquete provee `linux`, conflictúa/reemplaza kernels Arch y instala en
  `/usr/lib/kavrion/kernel/`; **no** instala un `vmlinuz` Linux, no usa
  `/usr/lib/modules/<uname -r>/` y no ejecuta `mkinitcpio`/`depmod`.
- [`../policy/PKGBUILD`](../policy/PKGBUILD) empaqueta
  `kavrion-kernel-policy` (datos TOML, sin código).
- [`../tests/run.sh`](../tests/run.sh) valida sintaxis, esquema, sha256,
  metadatos y guardas de layout.
- [`../kernel.preset`](../kernel.preset) y [`../uki.conf`](../uki.conf) quedan
  como referencia del modelo mkinitcpio anterior; el flujo actual es
  `x kernel sync` (KBI).
- [`../sb-sign.sh`](../sb-sign.sh) firma manualmente; no hay hook automático.
- `x kernel sync`/xgen construyen y archivan el KBI; arranque real verificado
  en QEMU/OVMF con initramfs embebido.
- `cargo xtask dist` genera el tarball fuente reproducible
  (`kavrion-kernel-src-<pkgver>.tar.zst`, `SHA256SUMS`, `README`) y
  `--with-kbi` añade el PE y el initramfs. Pendiente `source=()` en el
  `PKGBUILD`, chroot limpio, SBOM, publicación firmada y e2e de instalación.

## Inventario

| Documento o fichero | Propósito | Contenido y secciones clave | Cuándo abrirlo |
|---|---|---|---|
| [`../README.md`](../README.md) | Índice del repositorio | Enlaces a las páginas de `docs/` | Primera lectura |
| [`proposito-y-estado.md`](proposito-y-estado.md) | Propósito y estado | Alcance del repo, estado de paquetes y workspace | Primera lectura |
| [`paquetes.md`](paquetes.md) | Paquetes | Metadatos, contenido instalado y política | Para cambiar un paquete |
| [`build-e-instalacion.md`](build-e-instalacion.md) | Build e instalación | `makepkg`, tarball de `xtask dist`, `tests/run.sh` e instalación con xpm | Para construir o instalar |
| [`kbi-y-secure-boot.md`](kbi-y-secure-boot.md) | Arranque | KBI, generaciones, fallback del initramfs y firma | Para preparar o firmar el arranque |
| [`licencia.md`](licencia.md) | Licencia | Doble licencia y archivos | Distribución |
| [`../PKGBUILD`](../PKGBUILD) | Receta de `kavrion-kernel` | Metadatos, `provides=('linux')`, `build()`, `package()` | Para cambiar el paquete del kernel |
| [`../kavrion-kernel.install`](../kavrion-kernel.install) | Fallback de instalación | Sin `mkinitcpio`/`depmod`; llama al sync | Para usar con pacman/makepkg |
| [`../kavrion-kernel-sync`](../kavrion-kernel-sync) | Sync con `x kernel sync` | Idempotente; no falla si `x` falta | Para KBI/generaciones |
| [`../policy/PKGBUILD`](../policy/PKGBUILD) | Receta de la política | Paquete de datos, sha256, schema | Para actualizar la política |
| [`../policy/policy.toml`](../policy/policy.toml) | Política | Perfiles, reglas, hooks, acciones y módulos | Para cambiar bloqueos/perfiles |
| [`../tests/run.sh`](../tests/run.sh) | Pruebas locales | Sintaxis, esquema, shasum, `--printsrcinfo`, guardas | Antes de tocar el empaquetado |
| [`../tests/check-policy.py`](../tests/check-policy.py) | Validador TOML | Schema, acciones, globs, perfiles y sha256 | Al editar la política |
| [`../kernel.preset`](../kernel.preset) | Legado mkinitcpio | `ALL_kver`, `PRESETS`, `default_image` | Solo como referencia histórica |
| [`../uki.conf`](../uki.conf) | Plantilla UKI legada | Splash; cmdline y firma comentados | Solo referencia histórica |
| [`../sb-sign.sh`](../sb-sign.sh) | Firma manual | `KERNEL_SB_KEY`, `KERNEL_SB_CERT`, `sbsign` | Para firmar una imagen a mano |
| [`tecnica.md`](tecnica.md) | Diseño detallado | Paquete, política, KBI, `[x]`, versionado y testing | Para entender o cambiar el empaquetado |
| [`estructura.md`](estructura.md) | Organización y flujos | Árbol, responsabilidades y dónde añadir piezas | Antes de añadir una pieza nueva |
| [`../LICENSE`](../LICENSE) y [`../NOTICE`](../NOTICE) | Licencia y atribución | GPL-3.0-or-later/comercial y copyright | Distribución |

## Mapa por tarea

| Necesito... | Documento y sección | Fichero o pieza | Estado |
|---|---|---|---|
| Entender metadatos y nombres | `tecnica.md` §2 | `PKGBUILD` | `kavrion-kernel`, `provides=('linux')` |
| Instalar el kernel con xpm | `tecnica.md` §2 y §5 | `PKGBUILD`, política | Funcional en local |
| Cambiar bloqueos o perfiles | `tecnica.md` §3 | `policy/policy.toml` | Funcional; validado con DBs Arch |
| Añadir una acción de transacción | `tecnica.md` §3 y §5 | `[[actions]]` | Solo acciones conocidas por xpm |
| Preparar KBI/generaciones | `tecnica.md` §4 | `x kernel sync` | Implementado; arranque real verificado |
| Firmar para Secure Boot | `tecnica.md` §4 | `sb-sign.sh` | Manual |
| Publicar en `[x]` | `tecnica.md` §6 | — | No implementado |
| Validar el empaquetado | `tecnica.md` §9 | `tests/run.sh` | `bash tests/run.sh` |
| Probar la instalación completa | `tecnica.md` §9.2 | paquetes, QEMU/OVMF | Pendiente e2e de instalación |

## Comprobaciones rápidas

```bash
bash tests/run.sh
(cd . && makepkg -f --nodeps --noconfirm)
(cd policy && makepkg -f --nodeps --noconfirm)
```

No hay `cargo test` en este repo. El build del kernel requiere el workspace
(`cargo xtask uefi --release`) o un `kernel.efi` local. Las pruebas e2e de
arranque/KBI pertenecen al workstream de F5 y se describen en `tecnica.md`
§9.2.

## Límites y próximos pasos

1. Cablear un `source=()` reproducible en el `PKGBUILD` que consuma el tarball
   de `xtask dist` y validarlo en chroot limpio.
2. Validar `x kernel sync`/KBI y la generación de arranque en hardware real.
3. Integrar la política en xpm (prototipo validado; ver `kernel-meta`).
4. Añadir la suite de política a CI con un mirror local.
5. Firmar paquetes y publicar en `[x]` con SBOM.
6. Probar instalación y rollback e2e.

## Documentos relacionados

- [`kernel-tools/docs/README.md`](../../kernel-tools/docs/README.md): `xtask`
  que produce el PE y la ESP de staging.
- [`kernel/docs/README.md`](../../kernel/docs/README.md): kernel que se
  empaqueta y contrato de arranque.
- [`kernel-boot/docs/README.md`](../../kernel-boot/docs/README.md): `BootInfo`
  y versión del protocolo de arranque.
- [`kernel-tests/docs/README.md`](../../kernel-tests/docs/README.md): smokes de
  arranque y matriz QEMU/OVMF.
- `kernel-meta/docs/24-abi-modulos-kavrion.md` y
  `kernel-meta/docs/25-kavrion-kernel-policy.md`: diseño KMA y política.

## Cómo mantener este índice

1. Al cambiar el `PKGBUILD` o la política, actualiza las páginas afectadas
   (`paquetes.md`, `build-e-instalacion.md`), `tecnica.md` y este documento.
2. Mantén alineados `pkgver`, el directorio `/usr/lib/kavrion/kernel/<ver>` y
   la metadata que consume `x`.
3. No guardes claves, certificados privados, paquetes, SBOM ni checksums
   generados en el repo.
4. Verifica que los enlaces relativos resuelven y que no se cuelan rutas
   locales absolutas ni secretos.
