# kernel-packaging — documentación técnica

**Versión:** 0.6 · **Estado:** `kavrion-kernel` y `kavrion-kernel-policy`
empaquetables en local; tarball de release reproducible con `xtask dist`;
`PKGBUILD` sin `source=()` y build en chroot limpio pendientes; KBI probado en
QEMU/OVMF; Secure Boot en QEMU verificado con claves propias y KBI firmado;
TPM2 de firmware verificado con `swtpm`/`tpm-crb` (el kernel aún no tiene
driver TPM); hardware físico pendiente.

## 1. Propósito

Empaquetar el kernel Kavrion de forma instalable y reversible, sustituyendo al
kernel Linux sin romper las dependencias Arch: `kavrion-kernel` provee `linux`
y `kavrion-kernel-policy` aplica la política de kernels y hooks. Este repo
contiene las recetas, la política y las plantillas de arranque, no el código
del kernel ni un crate Rust.

## 2. Paquete `kavrion-kernel`

| Campo | Valor |
|---|---|
| `pkgname` | `kavrion-kernel` |
| `pkgver` / `pkgrel` | `0.1.0` / `1` |
| `arch` | `x86_64` |
| `license` | `GPL-3.0-or-later OR LicenseRef-Kavrion-Commercial` |
| `provides` | `linux`, `kavrion-kernel-abi=1` |
| `conflicts`/`replaces` | `linux`, `linux-lts`, `linux-zen`, `linux-hardened`, `linux-rt`, `linux-rt-lts` |
| `depends` | ninguno |
| `optdepends` | `linux-firmware`, `kavrion-kernel-policy` |
| `makedepends` | `rust`, `cargo`, `binutils`, `cpio`, `zstd`, `git` |
| `install` | `kavrion-kernel.install` |

`provides=('linux')` es un metadato: no instala Linux ni su código; solo dice
al resolvedor que `kavrion-kernel` cubre la dependencia llamada `linux`. Las
dependencias versionadas (`linux>=6.12`, `linux=6.12.1`) no se satisfacen con
un provide sin versión; xpm debe fallar o usar `--assume-installed` de forma
explícita.

### 2.1 Contenido instalado

```text
/usr/lib/kavrion/kernel/<pkgver>-kavrion/
  kernel.efi        PE/COFF del kernel (artefacto de xtask)
  initramfs.cpio    initramfs de arranque (artefacto de xtask image)
  abi               1
  arch              x86_64
  module-abi        KMA 1
  pkgbase           kavrion-kernel
  version           <pkgver>
/usr/lib/kavrion/kernel/current -> <pkgver>-kavrion
/usr/lib/kavrion/kernel/kavrion-kernel-sync
/usr/share/licenses/kavrion-kernel/
```

No se instala `/usr/lib/modules/<uname -r>/vmlinuz`, `System.map`, `config` ni
módulos Linux. Así los hooks de mkinitcpio/depmod de Arch no se disparan por
ruta y `depmod` no encuentra un árbol Linux falso.

### 2.2 Build

`build()` acepta dos fuentes:

1. `kernel.efi` e `initramfs.cpio` en el directorio del `PKGBUILD` (artefactos
   prebuilt).
2. `KAVRION_WORKSPACE` o el workspace detectado en `../..`: ejecuta
   `cargo xtask image --release --offline` y copia
   `esp/EFI/BOOT/BOOTX64.EFI` e `esp/EFI/BOOT/initramfs.cpio`.

`cargo xtask dist` genera el tarball fuente reproducible
`kavrion-kernel-src-<pkgver>.tar.zst` (o `.tar.gz`) con `SHA256SUMS` y `README`;
`--with-kbi` añade `kbi/kernel.efi` e `kbi/initramfs.cpio`. Desde un checkout
limpio extraído del tarball: `cargo xtask image --release --offline` y
`makepkg`. El `PKGBUILD` todavía no declara el tarball en `source=()` ni se ha
validado en un chroot limpio; la receta actual es funcional para desarrollo y
CI local.

### 2.3 Instalación y scriptlets

- xpm omite los scriptlets de `kavrion-kernel*` y ejecuta la acción
  `kernel-sync` declarada en la política.
- `kavrion-kernel.install` es un fallback para `pacman`/`makepkg`; llama a
  `kavrion-kernel-sync`, que ejecuta `x kernel sync` si existe y no falla si
  `x` aún no está instalado.
- `kavrion-kernel-sync` nunca llama a `mkinitcpio` ni `depmod`.

## 3. Paquete `kavrion-kernel-policy`

Paquete de datos `arch=(any)`, sin dependencias duras ni scriptlets.

```text
/usr/share/kavrion/kernel-policy/policy.toml
/usr/lib/kavrion/kernel-policy/schema.txt
/usr/lib/kavrion/kernel-policy/README
```

### 3.1 Esquema

`schema = 1`. El fichero define:

- `[defaults]`: perfil por defecto (`kavrion`) y `require_policy`.
- `[kernel]`: proveedor (`kavrion-kernel`) y `provides`/`conflicts` esperados.
- `[profiles.kavrion]` y `[profiles.arch-compat]`: repos Arch, módulos, DKMS,
  firmware, api-headers y headers.
- `[[rules]]`: `block`, `protect`, `warn`, `require`, `map`, `deny`, con
  `packages`, `patterns`, `exceptions`, `provides`, `depends`, `repos`,
  `profiles` y `provider`.
- `[hooks]`: `deny_targets`, `deny_commands`, `skip_scriptlets`.
- `[[actions]]`: acciones integradas de xpm (`kernel-sync`, `policy-reload`,
  `module-index`, `boot-sync`); `package` acepta exacto o glob
  (`kavrion-module-*`).
- `[[modules]]`: reglas de firma/clave para KMA.

Precedencia: `deny` > `block` > `protect` > `require` > `map` > `warn` >
`allow`. `--force` exime `block`/`protect`/`warn`, nunca `deny` ni las firmas.

### 3.2 Perfiles

- `kavrion` (predeterminado): sin repos Arch; solo `[x]`/Kavrion.
- `arch-compat`: repos Arch habilitados; `kavrion-kernel` sigue cubriendo
  `linux`; los kernels Arch siguen bloqueados.

El perfil activo se lee de `/etc/kavrion/profile`; el instalador lo escribe y
`xpm profile` lo cambia de forma atómica. Si falta, se usa `kavrion`.

### 3.3 Validación

`tests/check-policy.py` comprueba schema, perfiles, acciones, globs, reglas y
el sha256 de `policy.toml` fijado en `policy/PKGBUILD`. `tests/run.sh` añade
sintaxis Bash, `makepkg --printsrcinfo` y guardas de layout
(`/usr/lib/modules`, `mkinitcpio`, `depmod`).

## 4. KBI, generaciones y Secure Boot

- `kernel.preset` y `uki.conf` quedan como referencia del modelo mkinitcpio
  anterior; el flujo actual es `x kernel sync` (KBI).
- `x kernel sync` añade al PE la sección `.kavrion` (nombre lógico
  `.kavrion.initrd`, truncado a 8 bytes) con `initramfs.cpio`, calcula la VMA
  tras `SizeOfImage` y deja el KBI en
  `/boot/EFI/Linux/kavrion-<version>.efi`; también mantiene el initramfs de
  fallback en la ESP.
- El stub (`repos/kernel/src/bin/uefi.rs`) lee primero la sección embebida y
  cae a `EFI/BOOT/initramfs.cpio` de la ESP si no existe. Secure Boot solo
  autentica el PE cargado: firmar el KBI cubre kernel e initramfs; el
  initramfs externo de la ESP no queda cubierto por la firma del PE y solo es
  aceptable como fallback de desarrollo o con una ESP confiable.
- Cada transacción que cambie el kernel crea una generación con versión, KBI,
  cmdline, ABI de módulos, política aplicada y fecha.
- `x gen rollback` selecciona la generación anterior; si existe una entrada
  Linux, puede volver a ella.

### 4.1 Firma y claves

- `sb-sign.sh` es un helper manual con subcomandos `keygen`, `sign` y
  `verify`. Firma con `sbsign`, verifica con `sbverify` y no modifica nunca la
  imagen de entrada sin `--in-place` explícito; `--output` escribe un fichero
  nuevo (temporal + `sbverify` + renombrado atómico). Si la imagen ya está
  firmada por el certificado, informa y copia/omite.
- `keygen --dir DIR` crea `pk`, `kek` y `db` (`.key`/`.crt` RSA-2048
  autofirmados, claves `0600`, directorio `0700`; `--force` para
  sobrescribir). Son claves de laboratorio: nunca se usan en producción, no se
  commitean y se guardan fuera de los repositorios (`cache/sb` en pruebas;
  claves offline/HSM y `dbx`/rotación para release).
- No hay post-hook de firma ni instalación automática de claves. Se firma el
  KBI completo (PE con initramfs embebido); el paquete no toca claves.
- `tests/sb-sign-test.sh` valida sintaxis, argumentos, `keygen`, firma a
  `--output`, rechazo de `--output` igual a la entrada, `--in-place` atómico y
  verificación con un PE mínimo; se ejecuta desde `tests/run.sh` y se omite con
  aviso si no hay `sbsign`/`sbverify`/`openssl`.

### 4.2 Secure Boot en QEMU (verificado 2026-12-15)

- `repos/kernel-tests/qemu/secureboot-smoke.py [ESP]` genera claves
  desechables PK/KEK/db, crea un `OVMF_VARS` propio con
  `virt-fw-vars --set-pk ... --add-kek ... --add-db ... --sb` a partir de
  `OVMF_VARS.4m.fd`, y arranca con `OVMF_CODE.secboot.4m.fd`.
- Comprobaciones: `sbverify` rechaza el PE sin firmar y acepta el firmado;
  arranque negativo rechazado por el firmware (`BdsDxe: ... Access Denied --
  rejected probably by Secure Boot`) sin llegar al kernel; arranque positivo
  del PE firmado hasta `kernel-uefi: start`, `kernel: boot ok`,
  `kernel: entering userland` y `kernel> `; arranque opcional del KBI firmado
  con initramfs embebido (`initrd: embedded size=`).
- Evidencia local en `cache/sb/logs/secureboot-{unsigned,signed,kbi}.log`.
  Salida del smoke: `SKIP` (0) si faltan herramientas/firmware (`SB_STRICT=1`
  devuelve 2), fallo (1) ante ESP ausente o comprobación incorrecta.
- Requisitos de inscripción de claves propias en OVMF (vía `virt-fw-vars` y
  alternativa `efitools`/setup mode), comandos exactos y custodía de claves en
  [kbi-y-secure-boot.md](kbi-y-secure-boot.md). Las herramientas pueden
  instalarse por paquete o extraerse sin root en `cache/tools/root`
  (`SB_TOOLS_DIR`). Hardware físico UEFI con Secure Boot queda pendiente de la
  fase física.

### 4.3 TPM 2.0

- `repos/kernel-tests/qemu/tpm-smoke.py [ESP]` arranca con `swtpm` y
  `tpm-crb` (`tpmdev emulator` + `tpm-crb`), verifica que el arranque no
  regresa y comprueba la parte firmware sin driver de kernel: tabla ACPI `TPM2`
  leída de la memoria física del guest por QMP (`revision=4`,
  `control_address=0xfed40040`, `start_method=7` CRB, área de log), actividad
  TPM2 de OVMF en el log de `swtpm` (incluye `PCR_Extend`) y estado no vacío
  `tpm2-00.permall`.
- El kernel actual no soporta TPM: no parsea `TPM2`, no hay driver CRB/TIS, no
  existen `/sys/class/tpm` ni `/dev/tpm*`, `BootInfo.tpm_event_log` es `None`
  y no hay medición del kernel. El smoke lo reporta explícitamente y falla si
  falta la evidencia de firmware. Logs locales en `cache/sb/logs/tpm-boot.log`,
  `cache/sb/logs/tpm-swtpm.log` y `cache/sb/logs/tpm-acpi.txt`; estado en
  `cache/sb/tpm-state`.
- Trabajo mínimo de kernel (ACPI `TPM2`, CRB/TIS, `/dev/tpm0` y
  `/sys/class/tpm0`, log de eventos, medición de initramfs/KBI/cmdline,
  pruebas y criterios de aceptación) en [tpm2-diseno.md](tpm2-diseno.md).

## 5. Integración con xpm

- xpm es el gestor oficial; no se adopta pacman como backend.
- xpm lee ALPM (`core.db`, `extra.db`, paquetes y firmas) y el repo `[x]`.
- La política se aplica antes de resolver (peticiones explícitas), después del
  plan (candidatos) y en commit (hooks/scriptlets/acciones).
- xpm filtra los candidatos bloqueados antes del resolvedor para que `linux`
  no desplace a `kavrion-kernel` por nombre; el proveedor sigue disponible vía
  `provides`.
- Un paquete Arch con `depends=('linux')` se resuelve con `kavrion-kernel`.
- `xpm -S linux` falla con un mensaje claro; `--force` lo permite y lo
  registra.

## 6. Repositorio `[x]` y release

Diseño previsto, sin automatización todavía:

- `kavrion-kernel` y `kavrion-kernel-policy` firmados en `[x]`.
- Versión de paquete independiente de la versión de kernel.
- Artefactos: paquete, headers KMA, SBOM, `SHA256SUMS` y firma. El tarball
  fuente (`xtask dist`) ya se genera y verifica con `sha256sum`; falta firmarlo
  y publicarlo.
- Claves de firma separadas de las de X Linux; rotación documentada.

## 7. Versionado

| Artefacto | Esquema |
|---|---|
| kernel/ABI (`kernel`) | 0.x semver |
| paquete (`kavrion-kernel`) | `<kernel>-<pkgrel>` |
| política (`kavrion-kernel-policy`) | entero + pkgrel |
| boot protocol | `BOOT_VERSION` |
| ABI de módulos | `KMA <major>.<minor>` |
| directorio del kernel | `${pkgver}-kavrion` |

Un cambio incompatible de la ABI de módulos sube `abi_major`; nunca se cambia
un struct o número existente. `pkgver` y `pkgrel` del `PKGBUILD` deben coincidir
con el directorio del kernel y con la metadata que consume `x`.

## 8. Integración con X (diseño)

- Entrada de boot por generación; `x-rescue` intacto.
- Rollback: `x gen rollback` debe volver a Linux si existe esa entrada.
- La ISO incluye Kavrion kernel y Linux; el menú elige.
- `xpm` instala el paquete; `x update` conserva rollback.

Nada de esto está cableado en este repo; son requisitos de integración.

## 9. Testing

### 9.1 Hoy

- `bash tests/run.sh`: sintaxis, esquema, sha256, metadatos, guardas y
  `tests/sb-sign-test.sh` (claves, firma con `--output`, `--in-place`,
  verificación y rechazo de la entrada sin modo explícito; se omite con aviso
  si faltan `sbsign`/`sbverify`/`openssl`).
- `makepkg -f --nodeps` de ambos paquetes (kernel desde el workspace).
- `pacman -Qip`/`bsdtar` para verificar metadatos y contenido.
- Instalación real con xpm en un root temporal:
  `kavrion-kernel` (sin hooks), `arch-needs-linux` (dependencia `linux`
  cubierta por el proveedor) e `iana-etc` real de Arch.
- `cargo test --workspace`, smokes de QEMU y `cargo xtask screenshot` validan
  el kernel/artefacto, no el paquete.
- `python3 repos/kernel-tests/qemu/secureboot-smoke.py esp`: Secure Boot en
  OVMF con claves propias de laboratorio; rechazo del PE sin firmar, arranque
  del PE firmado y del KBI firmado con initramfs embebido. Verificado el
  2026-12-15; logs en `cache/sb/logs/secureboot-*.log`.
- `python3 repos/kernel-tests/qemu/tpm-smoke.py esp`: TPM2 con `swtpm` y
  `tpm-crb`; sin regresión de arranque, tabla ACPI `TPM2` CRB y actividad
  `PCR_Extend` del firmware, y ausencia honesta de soporte TPM en el kernel.
  Verificado el 2026-12-15; logs en `cache/sb/logs/tpm-*`.

### 9.2 Pendiente

- `makepkg` en chroot limpio/CI y `source=()` desde el tarball de `xtask dist`.
- Instalación en QEMU/OVMF con `x kernel sync` y KBI (arranque real verificado).
- Secure Boot en hardware físico UEFI con claves propias (la variante OVMF con
  claves propias ya está verificada) y prueba e2e del paquete/instalador.
- TPM2 en kernel: parser ACPI `TPM2`, driver CRB/TIS, `/dev/tpm0` y
  `/sys/class/tpm0`, log de eventos y medición de initramfs/KBI/cmdline;
  ver [tpm2-diseno.md](tpm2-diseno.md).
- Cablear `secureboot-smoke.py` y `tpm-smoke.py` en la matriz/CI y en el índice
  de `kernel-tests` (fuera de este repo).
- Rollback de generación y vuelta a Linux.
- `xpm -Qkk kavrion-kernel` y auditoría de hooks.
- Suite de política con DBs Arch reales en CI (hoy validada en local con
  `core.db`/`extra.db` del mirror).

## 10. Próximos pasos

1. Cablear un `source=()` reproducible en el `PKGBUILD` que consuma el tarball
   de `xtask dist` y validarlo en chroot limpio.
2. Validar `x kernel sync`/KBI y la generación de arranque en hardware real, e
   inscribir claves propias de Secure Boot en firmware físico.
3. Implementar el mínimo TPM2 de kernel descrito en
   [tpm2-diseno.md](tpm2-diseno.md) y ampliar `tpm-smoke.py` cuando exista
   driver.
4. Integrar la política en xpm (parser, plan, hooks y acciones) y mergear el
   prototipo validado.
5. Añadir la suite de política y los smokes de Secure Boot/TPM a CI con un
   mirror local o herramientas extraídas.
6. Firmar paquetes y publicar en `[x]` con SBOM.
7. Prueba e2e de instalación y rollback.
