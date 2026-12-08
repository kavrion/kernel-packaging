# kernel-packaging — documentación

## Propósito

Definir el empaquetado Arch del kernel: receta `PKGBUILD`, preset de
mkinitcpio, plantilla de UKI, firma Secure Boot y, en el futuro, publicación en
`[x]`. Es un repo de artefactos y configuración, no un crate Rust.

## Estado actual

- `PKGBUILD` válido como Bash pero **no funcional**: `source`/`sha256sums`
  vacíos, `build()` solo avisa y `_package` no instala `vmlinuz` ni módulos.
- `kernel.preset` es una plantilla; apunta a
  `/usr/lib/modules/0.1.0-kernel/vmlinuz`, que el paquete no instala.
- `uki.conf` es una plantilla sin cablear al preset ni al paquete.
- `sb-sign.sh` firma manualmente; no hay post-hook de mkinitcpio.
- No hay hook de pacman, SBOM, publicación ni tests automatizados.

El artefacto de arranque F0.1 sí se produce, pero fuera de este repo, con
`cargo xtask uefi`/`image` desde la raíz del workspace.

## Documentos

| Documento | Contenido |
|---|---|
| [`../README.md`](../README.md) | propósito, estado, contrato con Arch y firma manual |
| [`tecnica.md`](tecnica.md) | paquete, build, mkinitcpio, UKI, Secure Boot, versionado y testing |
| [`estructura.md`](estructura.md) | árbol, responsabilidades, flujos y dónde añadir piezas |

## Por dónde empezar

1. Lee `../README.md` para distinguir el artefacto F0.1 del paquete F3.
2. Lee `tecnica.md` §3 para el estado exacto del `PKGBUILD`.
3. Lee `tecnica.md` §4 y §5 para el preset, UKI y firma.
4. Antes de añadir un preset, hook o firma automática, lee `estructura.md`
   §"Dónde añadir piezas".

## Comprobaciones rápidas

```bash
bash -n PKGBUILD sb-sign.sh
```

No hay `cargo test` en este repo y `makepkg` no debe usarse todavía esperando un
paquete funcional. Las pruebas reales de empaquetado son F3.

## Límites

- Sin código de kernel, sin crate y sin workspace Cargo propio.
- Sin binarios, EFI, tarballs, paquetes ni claves en el repo.
- Sin hooks ni automatización de release todavía.
- La fuente del kernel y los artefactos viven fuera; aquí solo se declara cómo
  empaquetarlos.
