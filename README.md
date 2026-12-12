# kernel-packaging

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
- La receta es funcional para desarrollo; el build reproducible desde tarball
  para release (`xtask dist`) aún no está cableado.

## Paquetes

### kavrion-kernel

| Campo | Valor |
|---|---|
| `pkgname` | `kavrion-kernel` |
| `provides` | `linux`, `kavrion-kernel-abi=1` |
| `conflicts`/`replaces` | `linux`, `linux-lts`, `linux-zen`, `linux-hardened`, `linux-rt`, `linux-rt-lts` |
| `license` | `GPL-3.0-or-later OR LicenseRef-Kavrion-Commercial` |
| `install` | `kavrion-kernel.install` (sin mkinitcpio/depmod) |

Contenido:

```text
/usr/lib/kavrion/kernel/<version>/
  kernel.efi
  initramfs.cpio
  abi
  arch
  module-abi
  pkgbase
  version
/usr/lib/kavrion/kernel/current -> <version>
/usr/lib/kavrion/kernel/kavrion-kernel-sync
/usr/share/licenses/kavrion-kernel/
```

### kavrion-kernel-policy

Paquete `arch=(any)`, sin dependencias duras ni scriptlets. Instala:

```text
/usr/share/kavrion/kernel-policy/policy.toml
/usr/lib/kavrion/kernel-policy/schema.txt
/usr/lib/kavrion/kernel-policy/README
```

La política define perfiles `kavrion` y `arch-compat`, bloquea kernels Arch
salvo `--force`, protege los paquetes `kavrion-kernel*`, avisa sobre DKMS y
declara acciones integradas (`kernel-sync`, `policy-reload`, `module-index`).
La acción `module-index` se aplica a `kavrion-module-*` y regenera
`modules.dep` al instalar/actualizar/eliminar módulos. El diseño completo está
en la documentación interna `docs/25`.

## Build local

El `PKGBUILD` de `kavrion-kernel` acepta dos fuentes:

1. `kernel.efi` en el directorio del `PKGBUILD` (build con artefacto externo).
2. El workspace local: detecta `../../Cargo.toml` y ejecuta
   `cargo xtask uefi --release --offline`. Se puede forzar con
   `KAVRION_WORKSPACE=/ruta/al/workspace`.

```bash
# Desde la raíz del workspace:
cargo xtask uefi --release

# Kernel:
cd repos/kernel-packaging
makepkg -f --nodeps --noconfirm

# Política:
cd policy
makepkg -f --nodeps --noconfirm

# Comprobaciones locales (sin root, sin red, sin QEMU):
bash tests/run.sh
```

`tests/run.sh` valida sintaxis Bash, el esquema TOML, el sha256 de la política
fijado en su `PKGBUILD`, `makepkg --printsrcinfo` y que el paquete del kernel
no instala en `/usr/lib/modules` ni llama a `mkinitcpio`/`depmod`.

## Instalación con xpm

```bash
xpm -S kavrion-kernel kavrion-kernel-policy
```

- `xpm` aplica `kavrion-kernel-policy` antes de resolver y después del plan:
  `linux` se bloquea salvo `--force`; los paquetes que dependen de `linux` se
  resuelven con `kavrion-kernel` por `provides`.
- Los scriptlets de `kavrion-kernel` no se ejecutan; xpm ejecuta la acción
  `kernel-sync` (KBI/generaciones) según la política.
- El `.INSTALL` incluido es un fallback para `pacman`/`makepkg` y también evita
  `mkinitcpio`/`depmod`.

## KBI, generaciones y Secure Boot

- `kernel.preset` y `uki.conf` quedan como material de referencia del modelo
  anterior basado en mkinitcpio; el flujo actual es `x kernel sync` (KBI).
- El KBI es el PE de Kavrion con una sección `.kavrion` (nombre lógico
  `.kavrion.initrd`) que contiene el initramfs; el stub prefiere la sección y
  cae al fichero `EFI/BOOT/initramfs.cpio` de la ESP.
- `sb-sign.sh` sigue siendo un helper manual de firma; no instala claves ni se
  ejecuta desde el paquete. Secure Boot firma el KBI completo.
- El KBI y la entrada de arranque se generan fuera del `PKGBUILD`; el paquete
  solo instala el PE, el initramfs y los metadatos.

## Documentación

- [`docs/README.md`](docs/README.md): índice y estado.
- [`docs/tecnica.md`](docs/tecnica.md): paquete, política, KBI, versionado y
  testing.
- [`docs/estructura.md`](docs/estructura.md): árbol, responsabilidades y dónde
  añadir piezas.
- Documentación interna: `docs/23`, `docs/24` y `docs/25` de `kernel-meta`.

## Licencia

Doble licencia: GPL-3.0-or-later o comercial Kavrion - X - Xscriptor.
Copyright (C) 2026 Kavrion - X - Xscriptor <x@xscriptor.com>. Ver `LICENSE`,
`LICENSE-GPL-3.0` y `COMMERCIAL.md`.

## Workspace

Este repositorio forma parte del workspace de kernel, pero está excluido del
workspace de Cargo porque no contiene un crate. Los artefactos que empaqueta
los produce `kernel`/`xtask` desde la raíz.
