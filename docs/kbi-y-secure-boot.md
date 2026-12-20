# KBI, generaciones y Secure Boot

Detalle canónico: [tecnica.md](tecnica.md) §4. Diseño de TPM2 para la
siguiente oleada: [tpm2-diseno.md](tpm2-diseno.md).

## 1. KBI, stub y alcance de la firma

- `kernel.preset` y `uki.conf` están marcados como LEGADO/NO SOPORTADO
  (mkinitcpio/UKI); el flujo actual es `x kernel sync` (KBI).
- El KBI es el PE de Kavrion con una sección `.kavrion` (nombre lógico
  `.kavrion.initrd`) que contiene el initramfs oficial (`initramfs/init.c`).
- El stub (`repos/kernel/src/bin/uefi.rs`) prefiere esa sección embebida y, si
  no existe, cae al fichero `EFI/BOOT/initramfs.cpio` de la ESP. También lee
  `LoadOptions` (cmdline de `systemd-boot`/UEFI) y la pasa al kernel, que la
  publica en `/proc/cmdline`; el init usa `root=UUID=...` para montar la raíz,
  copia `/etc/resolv.conf` desde el initramfs a `/mnt/etc/resolv.conf` si
  existe (sin pisar el del sistema si falta) y ejecuta systemd con un `argv`
  de 3 entradas y `NULL` final.
- `x kernel sync` construye el KBI en un temporal, lo verifica (MZ,
  subsistema EFI, sección `.kavrion` y comparación del initramfs embebido) y
  solo entonces lo instala; escribe `<ESP>/loader/entries/kavrion.conf` con
  título `X (Kavrion <version>)`, `efi` + `options`, y un KBI anterior como
  `kavrion-previous.conf` con `X (Kavrion previous <version>)`; `validate.sh`
  rechaza títulos de entrada que contengan Linux o Arch. Conserva
  `kavrion.conf.bak`/`loader.conf.bak`, crea/repara `current` y normaliza
  `loader.conf` con `default kavrion.conf` y `timeout 0`. `--stage` escribe el
  mismo árbol en `/var/lib/kavrion/boot-stage` con `PENDING`;
  `x kernel rollback [--to VERSION]` cambia `current` y la entrada por defecto
  a una versión anterior solo tras verificar su KBI. El port Kavrion de
  `scripts/` no incluye `xgen`; las generaciones completas quedan como
  integración futura.
- Secure Boot autentica el PE que carga el firmware. Por tanto:
  - firmar el KBI cubre kernel e initramfs embebido en una sola imagen;
  - el `EFI/BOOT/initramfs.cpio` externo **no** está cubierto por la firma del
    PE. Usarlo con Secure Boot es válido solo si la ESP se considera confiable
    (o en desarrollo); para integridad de extremo a extremo se firma el KBI.
- El KBI y la entrada de arranque se generan fuera del `PKGBUILD`; el paquete
  solo instala el PE, el initramfs y los metadatos. No hay hook automático de
  firma ni instalación de claves.
- La UKI de systemd-stub no aplica a Kavrion (ADR-0026).

## 2. Claves y custodia

`sb-sign.sh` no instala claves en el firmware; solo firma/verifica imágenes y
puede generar un juego de laboratorio:

```bash
# Genera pk/kek/db (.key y .crt autofirmados RSA-2048) en un directorio local.
repos/kernel-packaging/sb-sign.sh keygen --dir cache/sb/keys
```

- `keygen` crea el directorio con modo `0700` y las claves privadas con `0600`.
  No sobrescribe material existente sin `--force`; `--days` fija la validez.
- Las claves generadas son **de laboratorio/desarrollo**. Nunca deben usarse en
  producción ni en hardware real, ni guardarse en el repositorio. El `.gitignore` de la raíz
  ignora `*.key`, pero no es la única protección: mantén las claves fuera de
  los repositorios (por ejemplo en `cache/sb/` para pruebas o en
  `/etc/kernel/secure-boot/` con permisos de root en una máquina de
  producción).
- Para release se recomienda clave offline o HSM, claves PK/KEK/db separadas,
  rotación documentada y revocación por `dbx`. Una clave `db` filtrada permite
  firmar cualquier imagen; una `PK` filtrada permite reemplazar toda la cadena.
- No reutilices las claves de laboratorio de OVMF en una máquina física.

`sb-sign.sh` nunca modifica la imagen sin una petición explícita:

```bash
# Firma a un fichero nuevo y verifica el resultado con sbverify.
repos/kernel-packaging/sb-sign.sh sign \
  --key cache/sb/keys/db.key --cert cache/sb/keys/db.crt \
  --output cache/sb/BOOTX64.signed.efi esp/EFI/BOOT/BOOTX64.EFI

# Verificación independiente; sale con != 0 si la firma no valida.
repos/kernel-packaging/sb-sign.sh verify \
  --cert cache/sb/keys/db.crt cache/sb/BOOTX64.signed.efi

# Reemplazo atómico, solo con opt-in explícito.
repos/kernel-packaging/sb-sign.sh sign \
  --key cache/sb/keys/db.key --cert cache/sb/keys/db.crt \
  --in-place esp/EFI/BOOT/BOOTX64.EFI
```

- `--output` y `--in-place` son mutuamente excluyentes; sin ninguno de los dos
  el script falla y no toca la entrada.
- La firma se escribe en un temporal del mismo directorio, se verifica con
  `sbverify` y solo entonces se instala en el destino. Si el destino es la
  entrada sin `--in-place`, se rechaza.
- Si la imagen ya está firmada por el certificado indicado, se informa y se
  copia a `--output` (o se omite en `--in-place`).
- `SBSIGN`, `SBVERIFY`, `OPENSSL` y `SB_TOOLS_DIR` permiten usar binarios
  locales sin root. `KERNEL_SB_KEY`/`KERNEL_SB_CERT` siguen siendo los valores
  por defecto de clave/certificado (por defecto
  `/etc/kernel/secure-boot/db.{key,crt}`).

Para firmar un KBI se construye primero el PE con la sección embebida
(`repos/kernel-tests/qemu/build-kbi.sh` o `x kernel sync`) y se firma el
fichero resultante completo con `--output`; el initramfs embebido queda dentro
de la imagen firmada.

## 3. Herramientas locales sin root

Las pruebas de este repo y los smokes de `kernel-tests` usan `sbsign`,
`sbverify` (sbsigntools), `virt-fw-vars` (virt-firmware) y `openssl`. Se pueden
instalar con los paquetes del sistema o extraer los paquetes Arch en
`cache/tools/root` sin root:

- Paquetes: `sbsigntools`, `efitools`, `virt-firmware`, `python-cryptography`,
  `python-cffi`, `python-pycparser`, `python-pefile`, `python-yaml`.
- Extracción local: `bsdtar -xf <pkg.tar.zst> -C cache/tools/root` y usar
  `SB_TOOLS_DIR=cache/tools/root` o anteponer
  `cache/tools/root/usr/bin` al `PATH`.
- `virt-fw-vars` es un script Python: si se usa la extracción local hay que
  añadir `cache/tools/root/usr/lib/python3.X/site-packages` a `PYTHONPATH`
  (ajusta `3.X` a la versión de Python del host). `secureboot-smoke.py` lo
  detecta automáticamente.

## 4. Inscripción de claves propias en OVMF

Requisitos para probar Secure Boot en QEMU:

- `OVMF_CODE.secboot.4m.fd` y `OVMF_VARS.4m.fd` (paquete `edk2-ovmf`).
- Un almacén de variables propio por arranque: OVMF escribe variables y
  entradas de arranque; no uses el `OVMF_VARS` del sistema directamente. Copia
  la plantilla a un fichero de trabajo antes de cada arranque.
- Claves propias PK/KEK/db. Si el almacén viene con claves de fábrica, hay que
  entrar en modo setup (borrar PK) o partir de una plantilla vacía; para
  laboratorio se enrollan solo las claves propias, nunca las de Microsoft o
  Red Hat.

### 4.1 Vía reproducible sin interfaz: `virt-fw-vars`

Es la vía que usa `secureboot-smoke.py`. Con `cache/sb/keys` ya generado:

```bash
export PYTHONPATH="$PWD/cache/tools/root/usr/lib/python3.14/site-packages"
export PATH="$PWD/cache/tools/root/usr/bin:$PATH"

virt-fw-vars \
  -i /usr/share/edk2/x64/OVMF_VARS.4m.fd \
  -o cache/sb/OVMF_VARS.sb.fd \
  --set-pk 11111111-2222-3333-4444-555555555555 cache/sb/keys/pk.crt \
  --add-kek 11111111-2222-3333-4444-555555555555 cache/sb/keys/kek.crt \
  --add-db 11111111-2222-3333-4444-555555555555 cache/sb/keys/db.crt \
  --sb

virt-fw-vars -i cache/sb/OVMF_VARS.sb.fd --print \
  | grep -E 'PK|KEK|db|SecureBootEnable'
```

El GUID `11111111-2222-3333-4444-555555555555` es el propietario de las
variables en este ejemplo; puede usarse otro GUID no nulo. `--sb` activa
`SecureBootEnable` y OVMF sale de modo setup al tener PK.

Arranque manual de comprobación (usando una copia mutable de las variables):

```bash
cp cache/sb/OVMF_VARS.sb.fd cache/sb/OVMF_VARS.run.fd
qemu-system-x86_64 -machine q35 -m 2G -smp 1 -accel tcg \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.secboot.4m.fd \
  -drive if=pflash,format=raw,file=cache/sb/OVMF_VARS.run.fd \
  -drive format=raw,file=fat:rw:esp \
  -serial file:cache/sb/logs/secureboot-signed.log \
  -display none -no-reboot
```

### 4.2 Vía efitools para firmware/setup mode

`cert-to-efi-sig-list` y `sign-efi-sig-list` (efitools) generan las listas y
actualizaciones autenticadas que se inscriben desde la interfaz del firmware,
KeyTool.efi o `efi-updatevar` en un sistema con `efivarfs` (con root). Para
modo setup, el firmware debe aceptar PK sin firmar por PK existente; si hay PK
de fábrica, primero se borra desde la UI o se usa una plantilla de variables
vacía:

```bash
GUID=11111111-2222-3333-4444-555555555555
cert-to-efi-sig-list -g "$GUID" cache/sb/keys/pk.crt PK.esl
cert-to-efi-sig-list -g "$GUID" cache/sb/keys/kek.crt KEK.esl
cert-to-efi-sig-list -g "$GUID" cache/sb/keys/db.crt db.esl

sign-efi-sig-list -g "$GUID" -k cache/sb/keys/pk.key -c cache/sb/keys/pk.crt \
  PK PK.esl PK.auth
sign-efi-sig-list -g "$GUID" -k cache/sb/keys/pk.key -c cache/sb/keys/pk.crt \
  KEK KEK.esl KEK.auth
sign-efi-sig-list -g "$GUID" -k cache/sb/keys/kek.key -c cache/sb/keys/kek.crt \
  db db.esl db.auth
```

Orden de inscripción: `PK.auth` (deja el firmware fuera de setup mode),
`KEK.auth` y `db.auth`. `sign-efi-sig-list` para `KEK` se firma con la clave
`PK`; la de `db` con la clave `KEK`. En hardware físico, la inscripción se hace
con la UI de firmware o KeyTool y las claves de laboratorio no deben usarse;
Secure Boot en hardware real sigue pendiente de la fase física.

## 5. Smoke de Secure Boot en QEMU

```bash
python3 repos/kernel-tests/qemu/secureboot-smoke.py esp
```

El script:

1. localiza herramientas en `PATH`, `SB_TOOLS_DIR` o `cache/tools/root`;
2. genera claves PK/KEK/db desechables por ejecución y un
   `OVMF_VARS` con ellas y `SecureBootEnable`;
3. comprueba en host que `sbverify` rechaza el PE sin firmar y acepta el
   firmado con la clave `db`;
4. arranque negativo: con `OVMF_CODE.secboot.4m.fd` y esas variables, la
   imagen sin firmar debe ser rechazada por el firmware (`BdsDxe: ... Access
   Denied -- rejected probably by Secure Boot` o violación equivalente) y no
   debe aparecer `kernel-uefi: start` ni `kernel: boot ok`;
5. arranque positivo: el PE firmado con el initramfs externo debe llegar a
   `kernel-uefi: start`, `kernel: boot ok`, `kernel: entering userland` y
   `kernel> `;
6. si existe `build-kbi.sh`, construye el KBI con initramfs embebido, lo firma
   y comprueba que arranca solo en la ESP (`initrd: embedded size=`).

Resultado verificado (2026-12-15): negativo y positivo correctos, con KBI
firmado arrancando. Evidencia en `cache/sb/logs/secureboot-unsigned.log`,
`secureboot-signed.log` y `secureboot-kbi.log` (logs locales del workspace, no
versionados).

Semántica de salida: si faltan herramientas o firmware opcionales imprime
`SKIP` y sale con 0 (con `SB_STRICT=1` sale con 2); una ESP ausente o una
comprobación fallida sale con 1. Variables útiles: `OVMF_CODE`, `OVMF_VARS`,
`QEMU`, `ACCEL`, `TIMEOUT`, `NEG_TIMEOUT`, `SB_TOOLS_DIR`, `SB_WORK_DIR`,
`SB_LOG_DIR`, `SB_KBI=0`, `SB_KEEP=1`, `SB_STRICT=1`.

## 6. TPM 2.0 y alcance restante

- `repos/kernel-tests/qemu/tpm-smoke.py esp` arranca la ESP con `swtpm` y
  `tpm-crb`, verifica que no hay regresión de arranque y comprueba la tabla
  ACPI `TPM2` extraída de la memoria física del guest por QMP (`revision=4`,
  `platform_class=0`, `control_address=0xfed40040`, `start_method=7` CRB, área
  de log en `0x7fed3000` de 64 KiB), la actividad TPM2 en el log de `swtpm`
  (`PCR_Extend`, `PCR_Read`, `Startup`, `Shutdown`) y el TPM del kernel.
- El kernel implementa ACPI `TPM2`, CRB por polling, `GetCapability`,
  `PCR_Read`/`PCR_Extend` SHA-256 en PCR 16, `/dev/tpm0` (`10:224`) y
  `/sys/class/tpm/tpm0` (`dev=10:224`, `tpm_version_major=2`). El stub sigue
  pasando `BootInfo.tpm_event_log = None`; el log TCG2, `/dev/tpmrm0`,
  TIS/TPM 1.2, sellado/atestación y hardware físico quedan pendientes (ver
  [tpm2-diseno.md](tpm2-diseno.md)).
