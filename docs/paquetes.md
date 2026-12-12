# Paquetes

Detalle canónico: [tecnica.md](tecnica.md) §2 y §3.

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
