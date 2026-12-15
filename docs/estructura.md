# kernel-packaging — estructura

## Árbol

```text
kernel-packaging/
├── PKGBUILD                  # receta de kavrion-kernel
├── kavrion-kernel.install    # fallback de instalación (sin mkinitcpio/depmod)
├── kavrion-kernel-sync       # sync con x kernel sync (idempotente)
├── policy/
│   ├── PKGBUILD              # receta de kavrion-kernel-policy (datos)
│   └── policy.toml           # política, perfiles y acciones
├── tests/
│   ├── check-policy.py       # valida el TOML y el sha256 del PKGBUILD
│   ├── sb-sign-test.sh       # pruebas de sb-sign.sh (PE mínimo, claves, firma)
│   └── run.sh                # sintaxis + esquema + sb-sign + metadatos + guardas
├── kernel.preset             # legado (mkinitcpio), solo referencia
├── uki.conf                  # plantilla UKI legada; el flujo actual es KBI
├── sb-sign.sh                # keygen/sign/verify Secure Boot manual
├── rust-toolchain.toml       # pin compartido con el workspace; makepkg no lo usa
├── LICENSE
├── NOTICE
├── COMMERCIAL.md
├── README.md
└── docs/
    ├── README.md
    ├── tecnica.md
    ├── kbi-y-secure-boot.md  # KBI, claves, OVMF y smokes SB/TPM
    ├── tpm2-diseno.md        # diseño mínimo TPM2 para kernel
    └── estructura.md
```

No hay `Cargo.toml`, `src/` ni `tests/` de Cargo. El repo está excluido del
workspace de Cargo de la raíz.

## Responsabilidad de cada archivo

| Archivo | Responsabilidad |
|---|---|
| `PKGBUILD` | Metadatos, dependencias, `build()` y `package()` de `kavrion-kernel`; instala en `/usr/lib/kavrion/kernel/` |
| `kavrion-kernel.install` | `post_install`/`post_upgrade` llaman al sync; nunca a `mkinitcpio`/`depmod` |
| `kavrion-kernel-sync` | Ejecuta `x kernel sync` si existe; no falla si `x` falta |
| `policy/PKGBUILD` | Paquete de datos `arch=(any)`; instala la política y su schema |
| `policy/policy.toml` | Esquema TOML: perfiles, reglas, hooks, acciones y módulos |
| `tests/check-policy.py` | Valida esquema, acciones, globs, perfiles y sha256 |
| `tests/sb-sign-test.sh` | Prueba `sb-sign.sh` con un PE mínimo y herramientas locales; omite con aviso si faltan |
| `tests/run.sh` | Ejecuta las comprobaciones locales, `sb-sign-test.sh` y `makepkg --printsrcinfo` |
| `kernel.preset` | Plantilla histórica de mkinitcpio; el flujo actual no la usa |
| `uki.conf` | Plantilla `[UKI]` legada; Kavrion usa KBI y no systemd-stub/ukify |
| `sb-sign.sh` | Helper manual `keygen`/`sign`/`verify` con `sbsign`/`sbverify`; salida explícita (`--output`/`--in-place`), claves de laboratorio y sin instalación automática |
| `rust-toolchain.toml` | Pin de toolchain compartido con el workspace |
| `README.md` | Resumen, estado, build, instalación y licencia |
| `docs/README.md` | Índice y estado |
| `docs/tecnica.md` | Diseño detallado de paquete, política, KBI, Secure Boot, TPM y testing |
| `docs/kbi-y-secure-boot.md` | KBI, alcance de firma, custodia de claves, inscripción OVMF y smokes QEMU |
| `docs/tpm2-diseno.md` | Evidencia TPM2 en QEMU y diseño mínimo de kernel (ACPI TPM2, CRB/TIS, medición) |
| `docs/estructura.md` | Este mapa |

## Flujo

```text
workspace
  cargo xtask uefi --release
        │
        └── target/x86_64-unknown-uefi/release/kernel-uefi.efi
                │
                ▼
  PKGBUILD build()/package()
        │
        ├── /usr/lib/kavrion/kernel/<version>/{kernel.efi,initramfs.cpio}
        ├── /usr/lib/kavrion/kernel/<version>/{abi,arch,module-abi,pkgbase,version}
        └── /usr/lib/kavrion/kernel/current -> <version>

xpm -S kavrion-kernel kavrion-kernel-policy
        │
        ├── política: bloquea linux* salvo --force
        ├── provee linux: dependencias Arch -> kavrion-kernel
        └── acción kernel-sync -> x kernel sync -> KBI/generación
```

## Dónde añadir piezas nuevas

### Un módulo Kavrion

- El paquete va en `kavrion-module-<nombre>` (repo aparte o split futuro); no
  se instala en este `PKGBUILD`.
- Debe instalar en `/usr/lib/kavrion/modules/<kernel-version>/` y declarar
  `provides=('kavrion-module(<nombre>=<version>)')`.
- La política `kavrion-kernel-policy` decide firma/clave permitida; ver
  `docs/24` y `docs/25`.

### Un perfil nuevo

- Añade `[profiles.<nombre>]` en `policy/policy.toml`, actualiza
  `[defaults]`/`validate` y el instalador.
- No dupliques reglas: usa `profiles = [...]` en las existentes.
- Actualiza `docs/tecnica.md`, `docs/25` y `tests/check-policy.py` si el
  conjunto de perfiles cambia.

### Una acción de transacción

- Declara `[[actions]]` con una acción conocida por xpm (`kernel-sync`,
  `policy-reload`, `module-index`, `boot-sync`).
- No añadas comandos arbitrarios: xpm rechaza acciones desconocidas.
- Documenta la implementación en xpm y añade un test de política.

### Un hook de pacman/mkinitcpio

- No se usa para el kernel. Si algún día se necesita, debe ser un hook propio
  de Kavrion y la política debe permitirlo; los hooks de kernel Arch se
  bloquean.
- Cualquier hook nuevo se documenta en `docs/tecnica.md` y en `docs/25`.

### KBI

- El flujo actual es `x kernel sync`: añade la sección `.kavrion` con el
  initramfs al PE de Kavrion, deja el initramfs de fallback en la ESP y
  registra la generación. No se usa systemd-stub/ukify.
- Firma el KBI final, no el PE suelto, si hay Secure Boot: el initramfs
  externo de la ESP no está cubierto por la firma del PE.
- Prueba el arranque con solo el KBI en la ESP (initramfs embebido) y con el
  fichero externo como fallback. `repos/kernel-tests/qemu/secureboot-smoke.py`
  cubre la variante OVMF Secure Boot con claves propias; los logs locales van a
  `cache/sb/logs/`.
- Para probar TPM2 de firmware usa `repos/kernel-tests/qemu/tpm-smoke.py`; no
  añadas soporte TPM simulado al kernel: el trabajo mínimo de kernel está en
  `docs/tpm2-diseno.md`.
