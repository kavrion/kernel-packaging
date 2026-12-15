# kernel-packaging

Empaquetado Arch/Kavrion del kernel: receta `kavrion-kernel`, política
`kavrion-kernel-policy`, plantillas de arranque (KBI, Secure Boot) y pruebas
locales. No es un crate: no tiene `Cargo.toml` y no se compila con `cargo`.

Estado: ambos paquetes se empaquetan e instalan en local; `xtask dist` produce
el tarball fuente reproducible con `SHA256SUMS`, y la publicación firmada en
`[x]` sigue pendiente. El `PKGBUILD` todavía construye desde el workspace o
desde artefactos locales, no desde `source=()` del tarball.

## Release

```bash
# En la raíz del workspace:
cargo xtask dist
cd dist && sha256sum -c SHA256SUMS

# Desde un checkout limpio extraído del tarball:
source scripts/env.sh
cargo xtask image --release --offline
cd repos/kernel-packaging
makepkg -f --nodeps --noconfirm
```

`dist` incluye `repos/kernel-packaging` y el resto de `repos/kernel*`, además
de `vendor/`, `libs/` y `.cargo/`, así que el build puede hacerse offline. Ver
[`docs/build-e-instalacion.md`](docs/build-e-instalacion.md).

| Documento | Contenido |
|---|---|
| [`docs/proposito-y-estado.md`](docs/proposito-y-estado.md) | Propósito, estado actual y nota de workspace. |
| [`docs/paquetes.md`](docs/paquetes.md) | Metadatos, contenido instalado y política de `kavrion-kernel` y `kavrion-kernel-policy`. |
| [`docs/build-e-instalacion.md`](docs/build-e-instalacion.md) | Build local con `makepkg`, comprobaciones y instalación con xpm. |
| [`docs/kbi-y-secure-boot.md`](docs/kbi-y-secure-boot.md) | KBI, alcance de la firma, claves, inscripción OVMF y smokes Secure Boot/TPM. |
| [`docs/tpm2-diseno.md`](docs/tpm2-diseno.md) | Evidencia TPM2 en QEMU y diseño mínimo de kernel (ACPI TPM2, CRB/TIS, medición). |
| [`docs/licencia.md`](docs/licencia.md) | Licencia doble y archivos de licencia. |
| [`docs/tecnica.md`](docs/tecnica.md) | Paquete, política, KBI, versionado, integración con xpm y testing. |
| [`docs/estructura.md`](docs/estructura.md) | Árbol, responsabilidades, flujos y dónde añadir piezas. |

Diseño interno: `docs/23`, `docs/24` y `docs/25` de `kernel-meta`.

Portal de documentación: [`docs/README.md`](docs/README.md) (índice y estado).

Licencia: doble GPL-3.0-or-later o comercial Kavrion - X - Xscriptor; ver [`LICENSE`](LICENSE), [`LICENSE-GPL-3.0`](LICENSE-GPL-3.0) y [`COMMERCIAL.md`](COMMERCIAL.md).
