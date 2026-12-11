# kernel-packaging — documentación

Esta carpeta documenta el empaquetado Arch del kernel: receta `PKGBUILD`,
preset de mkinitcpio, plantilla de UKI, firma Secure Boot y el objetivo de
publicación en `[x]`. Este repositorio **no es un crate**: no tiene
`Cargo.toml`, no se compila con `cargo` y no contiene código de kernel.

El estado actual es un esqueleto. El artefacto de arranque F0.1 se produce fuera
de este repo con el `xtask` del workspace; el paquete Arch instalable es
todavía un objetivo de F3. No ejecutes `makepkg` esperando un kernel funcional:
`build()` no compila y `_package` no instala `vmlinuz` ni módulos.

## Estado actual

- [`../PKGBUILD`](../PKGBUILD) es válido como Bash pero **no funcional**:
  `source=()` y `sha256sums=()` están vacíos, `build()` solo imprime un aviso,
  `_package` crea el directorio de módulos y escribe `pkgbase`, y
  `_package-headers` crea directorios y el symlink `/usr/src/kernel`, pero no
  instala headers.
- [`../kernel.preset`](../kernel.preset) es una plantilla para
  `/etc/mkinitcpio.d/`. `ALL_kver` apunta a
  `/usr/lib/modules/0.1.0-kernel/vmlinuz`, que el paquete aún no instala; solo
  define el preset `default` y `default_uki` está comentado.
- [`../uki.conf`](../uki.conf) es una plantilla `[UKI]`; no está instalada por
  el `PKGBUILD` ni referenciada por el preset, y las opciones de cmdline y
  firma están comentadas.
- [`../sb-sign.sh`](../sb-sign.sh) firma manualmente una imagen con
  `sbsign`/`sbverify`; no hay post-hook de mkinitcpio ni de pacman que lo
  invoque.
- No hay hook de pacman, `kernel.install`, SBOM, publicación ni tests
  automatizados.
- El artefacto F0.1 (`kernel-uefi.efi` y la ESP de staging) lo produce
  [`kernel-tools`](../../kernel-tools/docs/README.md) desde la raíz del
  workspace, no `makepkg`.

## Inventario de documentos y ficheros

| Documento o fichero | Propósito | Contenido y secciones clave | Cuándo abrirlo |
|---|---|---|---|
| [`../README.md`](../README.md) | Vista rápida | Estado, contrato con Arch, build F0.1 y firma manual | Primera lectura |
| [`../PKGBUILD`](../PKGBUILD) | Receta Arch | Metadatos, dependencias, `prepare`, `build`, `_package` y `_package-headers` | Para cablear el paquete |
| [`../kernel.preset`](../kernel.preset) | Preset de mkinitcpio | `ALL_config`, `ALL_kver`, `PRESETS`, `default_image` y `default_options` | Para generar la initramfs |
| [`../uki.conf`](../uki.conf) | Plantilla de UKI | Splash activo; cmdline y firma comentados | Para preparar arranque unificado |
| [`../sb-sign.sh`](../sb-sign.sh) | Firma Secure Boot manual | `KERNEL_SB_KEY`, `KERNEL_SB_CERT`, `sbverify` y `sbsign` | Para firmar una imagen a mano |
| [`../rust-toolchain.toml`](../rust-toolchain.toml) | Pin de toolchain del workspace | Canal 1.100.0 y targets | Solo como referencia; `makepkg` no lo usa |
| [`tecnica.md`](tecnica.md) | Diseño detallado | Paquete, ruta de build, mkinitcpio, UKI, Secure Boot, `[x]`, versionado, integración con X y testing | Para entender o cambiar el empaquetado |
| [`estructura.md`](estructura.md) | Organización y flujos | Árbol, responsabilidad de cada fichero, flujo previsto, dónde añadir presets/hooks/UKI y límites | Antes de añadir una pieza nueva |
| [`../LICENSE`](../LICENSE) y [`../NOTICE`](../NOTICE) | Licencia y atribución | doble licencia GPL-3.0-or-later/comercial y copyright | Distribución |

## Mapa por tarea

| Necesito... | Documento y sección | Fichero o pieza | Estado o verificación |
|---|---|---|---|
| Entender metadatos, dependencias y nombres de paquete | `tecnica.md` §2; `README.md` raíz | [`../PKGBUILD`](../PKGBUILD) | `pkgbase=kernel`; `pkgname=(kernel kernel-headers)`; `depends=(coreutils initramfs kmod)` |
| Cablear la compilación y la instalación del kernel | `tecnica.md` §3 y §3.1 | `build()`, `_package()` | Pendiente: falta `source`, `vmlinuz`, módulos y headers |
| Generar la initramfs con mkinitcpio | `tecnica.md` §4 | [`../kernel.preset`](../kernel.preset) | Plantilla; `ALL_kver` apunta a un `vmlinuz` que aún no existe |
| Preparar una UKI | `tecnica.md` §5 | [`../uki.conf`](../uki.conf) | Plantilla; no cableada al preset ni instalada |
| Firmar una imagen para Secure Boot | `tecnica.md` §5 | [`../sb-sign.sh`](../sb-sign.sh) | Manual; no hay hook automático |
| Entender el contrato con Arch y el versionado | `tecnica.md` §2, §6 y §7 | `PKGBUILD`, `kernel.preset` | Objetivo F3; hoy no se cumple la instalación |
| Publicar en `[x]` o preparar un release | `tecnica.md` §6 | — | No implementado; no hay SBOM, checksums ni firmas de release |
| Validar sintaxis y metadatos | `tecnica.md` §9 | `PKGBUILD`, `sb-sign.sh` | `bash -n`; `makepkg --printsrcinfo` cuando el paquete esté cableado |
| Probar la instalación completa | `tecnica.md` §9.2 | `PKGBUILD`, preset, UKI | Futuro: `makepkg` en chroot, QEMU/OVMF, `mkinitcpio -P`, boot con/sin Secure Boot y rollback |

## Contrato con Arch (objetivo)

El paquete debe comportarse como un kernel Arch de primera clase, instalable y
reversible, sin reemplazar a `linux`:

- `/usr/lib/modules/$(uname -r)/vmlinuz` y el fichero `pkgbase`.
- Headers en `/usr/lib/modules/$(uname -r)/build` y `/usr/src/kernel`.
- Módulos comprimidos con zstd y `depmod` ejecutado por un hook de pacman.
- Preset en `/etc/mkinitcpio.d/kernel.preset`.
- Dependencias `coreutils`, `initramfs` (proveedor de mkinitcpio) y `kmod`;
  `linux-firmware` como opcional.
- Entrada de arranque separada y convivencia con `linux`; el rollback debe
  devolver el control a Linux.

Hoy solo existe la primera parte del flujo: `cargo xtask uefi` genera el PE y
`cargo xtask image` prepara la ESP de staging. Ese PE no es un `vmlinuz` Linux
ni un módulo `.ko`, y el `PKGBUILD` no lo instala.

## Comprobaciones rápidas

```bash
bash -n PKGBUILD sb-sign.sh
```

No hay `cargo test` en este repo. `makepkg` no debe usarse todavía como prueba
del paquete porque `build()` no construye nada y `_package` no instala el
kernel. Las pruebas reales de empaquetado son F3 y están descritas en
`tecnica.md` §9.2.

## Límites y próximos pasos

1. Cablear `source=()` con el tarball/tag o el artefacto real y `sha256sums`.
2. Implementar `build()` y `_package` para instalar `vmlinuz`, `pkgbase`,
   módulos zstd y headers; validar `depmod`.
3. Instalar y validar `kernel.preset`; decidir si se añade un preset
   `fallback`.
4. Añadir `kernel.install` o un hook de pacman para `mkinitcpio -P` y `depmod`.
5. Cablear `uki.conf` en el flujo de mkinitcpio y definir el cmdline antes de
   firmar.
6. Añadir el post-hook de firma con `sb-sign.sh`; las claves siguen fuera del
   repo.
7. Producir artefactos firmados, SBOM, `SHA256SUMS` y publicar en `[x]` con
   `SigLevel = Required`.
8. Probar la instalación e2e en QEMU/OVMF: `makepkg` en chroot, instalación,
   `mkinitcpio -P`, boot con y sin Secure Boot, `pacman -Qkk kernel` y rollback
   a la generación anterior.

Límites actuales: un solo `pkgbase` (`kernel`) y dos `pkgname` (`kernel`,
`kernel-headers`); no hay flavors, hooks ni automatización de release. Las
rutas de módulos, `ALL_kver` y `pkgver` deben coincidir cuando se cablee el
paquete.

## Documentos relacionados

- [`kernel-tools/docs/README.md`](../../kernel-tools/docs/README.md): `xtask`
  que produce el PE y la ESP de staging.
- [`kernel/docs/README.md`](../../kernel/docs/README.md): kernel que se
  empaqueta y contrato de arranque.
- [`kernel-boot/docs/README.md`](../../kernel-boot/docs/README.md): `BootInfo`
  y versión del protocolo de arranque.
- [`kernel-tests/docs/README.md`](../../kernel-tests/docs/README.md): smokes de
  arranque y matriz QEMU/OVMF que validan el artefacto, no el paquete.
- [`kernel-tests/qemu/README.md`](../../kernel-tests/qemu/README.md):
  requisitos de QEMU/OVMF para una futura prueba de instalación.

## Cómo mantener este índice

1. Al cablear una función del `PKGBUILD`, actualiza el estado de este
   documento, el README raíz y `tecnica.md` en el mismo cambio.
2. Al añadir un preset, hook o pieza de UKI, documenta dónde se instala y cómo
   se prueba; no dejes plantillas sin referencia.
3. Mantén alineados `pkgver`, el directorio `/usr/lib/modules/<ver>-kernel`,
   `ALL_kver` y las rutas de la UKI.
4. No guardes claves, certificados privados, paquetes, SBOM ni checksums
   generados en el repo.
5. Verifica que los enlaces relativos resuelven y que no se cuelan rutas
   locales absolutas ni secretos.
