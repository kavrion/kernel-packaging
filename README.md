# kernel-packaging

Empaquetado Arch/Kavrion del kernel: recetas `kavrion-kernel` y
`kavrion-kernel-policy`, initramfs oficial, CLI de aprovisionamiento
`kavrion-scripts`, instalador `xinstall` y perfil ISO. No es un crate: no
tiene `Cargo.toml` y no se compila con `cargo`.

Estado: ambos paquetes se empaquetan con `makepkg` y con `xpkg`
(`tools/build-packages.sh`), que además genera el repositorio local
`kavrion.db` con `kavrion-kernel`, la política, los scripts y
`xpm`/`xpkg`/`xpm-aur`. El instalador usa xpm y crea raíz ext4 +
`systemd-boot` + KBI (UEFI only); instala y valida `xpm-aur`, e intenta
instalar `xfetch-core-bin`/`xtop-bin` vía `xpm-aur` como usuario normal si la
red/AUR está disponible (no fatal por defecto; `X_AUR_TOOLS=0` lo omite).
NetworkManager queda habilitado por defecto (opt-out por JSON o
`KAVRION_ENABLE_NETWORKMANAGER=0`) y `installer/validate.sh` valida el target
antes de `KAVRION_INSTALL_DONE`. El initramfs oficial y la entrada
`systemd-boot` con `root=UUID=...` están validados en QEMU/OVMF hasta el login
prompt; la E2E offline del perfil `core` y la autoinstalación con `cidata`
pasaron el 2026-12-17 (~28 s de arranque, identidad `Linux kavrion
0.1.0-kavrion ...`). La ISO real desde el medio (perfil `iso/`) y la
instalación desde ella quedan pendientes de un host con `mkarchiso` y root.

## Uso rápido

```bash
# En la raíz del workspace:
source scripts/env.sh
bash repos/kernel-packaging/tools/build-packages.sh
# xpm-aur se empaqueta desde XPM_AUR_BIN, repos/xpm-aur o
# cache/xpm/xpm-aur/bin/xpm-aur (por defecto 0.1.4-7).

# Kernel Arch package (makepkg):
cd repos/kernel-packaging
makepkg -f --nodeps --noconfirm

# Comprobaciones locales (sin root, sin red, sin QEMU):
bash tests/run.sh

# Instalador (en el live o con X_DRY=1 para ver el plan):
xinstall
X_DRY=1 X_INSTALL_JSON=/tmp/x-install.json bash repos/kernel-packaging/installer/install.sh

# ISO (requiere archiso/root):
bash repos/kernel-packaging/iso/build-iso.sh
```

`dist` incluye `repos/kernel-packaging` y el resto de `repos/kernel*`, además
de `vendor/`, `libs/` y `.cargo/`, así que el build puede hacerse offline. Ver
[`docs/build-e-instalacion.md`](docs/build-e-instalacion.md).

| Documento | Contenido |
|---|---|
| [`docs/proposito-y-estado.md`](docs/proposito-y-estado.md) | Propósito, estado actual y nota de workspace. |
| [`docs/paquetes.md`](docs/paquetes.md) | Metadatos, contenido instalado y política de los paquetes. |
| [`docs/build-e-instalacion.md`](docs/build-e-instalacion.md) | Build con makepkg/xpkg, repositorio local, tests, instalación e ISO. |
| [`docs/instalador-y-iso.md`](docs/instalador-y-iso.md) | Initramfs oficial, CLI `x`, `xinstall`, autoinstalación y perfil ISO. |
| [`docs/kbi-y-secure-boot.md`](docs/kbi-y-secure-boot.md) | KBI, alcance de la firma, claves, inscripción OVMF y smokes Secure Boot/TPM. |
| [`docs/tpm2-diseno.md`](docs/tpm2-diseno.md) | TPM2 en Kavrion: implementación actual, evidencia QEMU y límites. |
| [`docs/licencia.md`](docs/licencia.md) | Licencia doble y archivos de licencia. |
| [`docs/tecnica.md`](docs/tecnica.md) | Paquete, política, initramfs, KBI, versionado, integración con xpm y testing. |
| [`docs/estructura.md`](docs/estructura.md) | Árbol, responsabilidades, flujos y dónde añadir piezas. |

Diseño interno: `docs/23`, `docs/24` y `docs/25` de `kernel-meta`.

Portal de documentación: [`docs/README.md`](docs/README.md) (índice y estado).

Licencia: doble GPL-3.0-or-later o comercial Kavrion - X - Xscriptor; ver [`LICENSE`](LICENSE), [`LICENSE-GPL-3.0`](LICENSE-GPL-3.0) y [`COMMERCIAL.md`](COMMERCIAL.md).
