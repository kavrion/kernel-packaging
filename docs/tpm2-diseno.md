# TPM 2.0 en Kavrion — implementación y diseño

**Estado (actualizado 2026-12-30; evidencia QEMU de 2026-12-15):** el kernel
implementa el mínimo de TPM2: parser ACPI `TPM2`, CRB por polling,
`GetCapability`, `PCR_Read` y `PCR_Extend` SHA-256 en PCR 16, `/dev/tpm0`
(10:224) y `/sys/class/tpm/tpm0` (`dev=10:224`, `tpm_version_major=2`).
`tpm-smoke.py` verifica firmware (`swtpm` + `tpm-crb`) y el TPM del kernel. Las
rutas de módulos usan los repositorios actuales (`repos/drivers`,
`repos/services`, `repos/fs`, `repos/boot`, `repos/kernel`, `repos/abi-linux`).
Las secciones de diseño conservan el plan original y el estado de lo
implementado; lo que queda pendiente es log TCG2/`BootInfo.tpm_event_log`,
`/dev/tpmrm0`, TIS/TPM 1.2 real, sellado y atestación, y validación en hardware
físico. Sin crates externos y sin `unsafe` fuera del TCB (`kernel-core`/`arch`).

## 1. Evidencia verificada en QEMU (2026-12-15)

Entorno: QEMU 11.1.3, `-machine q35 -m 8G -smp 1 -accel tcg`,
`OVMF_CODE.4m.fd`/`OVMF_VARS.4m.fd` y `swtpm` 0.10.2 con `-tpmdev
emulator,id=tpm0` + `-device tpm-crb,tpmdev=tpm0` (`swtpm socket --tpm2
--flags not-need-init,startup-clear`).

- El arranque de la imagen actual no regresa con el TPM adjunto: llega a
  `kernel-uefi: start`, `kernel: boot ok`, `kernel: entering userland` y
  `kernel> `.
- El firmware expone la tabla ACPI `TPM2` (leída de la memoria física del
  guest por QMP `pmemsave`, sin intervención del kernel):
  `revision=4`, `platform_class=0` (cliente),
  `control_address=0xfed40040`, `start_method=7` (CRB / command response
  buffer), área de log en `0x7fed3000` con longitud mínima 65536 bytes.
  Tablas ACPI observadas: `FACP,APIC,HPET,TPM2,MCFG,WAET,BGRT`.
- `swtpm` registra tráfico TPM2 real de OVMF durante el arranque (en una
  ejecución: `Startup=2`, `GetCapability=74`, `PCR_Read=32`, `PCR_Extend=31`,
  `Shutdown=2`; los conteos varían con el arranque) y deja el estado
  `tpm2-00.permall` no vacío (4473 bytes). Los `PCR_Extend` confirman que
  OVMF mide el arranque a través del CRB.
- En la evidencia inicial el kernel no participaba (`/sys/class/tpm` y
  `/dev/tpm*` ausentes, `BootInfo.tpm_event_log = None`). La implementación
  posterior añade el TPM del kernel; el stub sigue entregando
  `BootInfo.tpm_event_log = None`.

`repos/tests/qemu/tpm-smoke.py` comprueba la evidencia de firmware y,
con el driver actual, `/dev/tpm0`, `/sys/class/tpm/tpm0` y la medición del
kernel.

## 2. Piezas de kernel (implementadas y límites)

### 2.1 Inventario ACPI `TPM2`

- `repos/drivers/src/acpi/tables.rs` (`AcpiTables`) reconoce
  `FACP`/`DSDT`/`SSDT`/`DMAR` y `TPM2`. El parser de la tabla vive en
  `repos/drivers/src/acpi/tpm2.rs` con la estructura de la tabla `TPM2`:
  cabecera ACPI validada (longitud y checksum ya los valida
  `read_table`/`TableHeader`), `platform_class`, `control_address`,
  `start_method` y el trailer de revisión 4 (`method_parameters[12]`,
  `minimum_log_length`, `log_area_address`).
- `AcpiTables` guarda `pub tpm2: Option<Tpm2>` con getter `tpm2()` y emite una
  línea estable, por ejemplo
  `kernel: acpi tpm2 rev=4 crb=0xfed40040 sm=7 log=0x... len=65536`, más un
  tag de error si la tabla es inválida.
- Pruebas host en `repos/drivers/src/acpi/tpm2_tests.rs` con tablas sintéticas
  (longitudes límite, dirección nula, `start_method` desconocido, trailer
  corto) siguiendo el patrón de `tables.rs` y `dmar.rs`.

### 2.2 Driver TPM2 CRB (y TIS para hardware físico)

Módulo en `repos/drivers/src/tpm2/` (`mod.rs`, `transport.rs`, `crb.rs`,
`commands.rs` y `tests.rs`), `no_std`, con separación CRB/TIS/TPM2 y tests
host sobre un back-end de registros simulado.

- **Mapeo:** el `control_address` de la tabla apunta al área de control
  (`CRB_CTRL_REQ`, `0xfed40040` en QEMU); la cabecera CRB (`CRB_LOC_STATE`,
  `CRB_LOC_CTRL`, `CRB_LOC_STS`, `CRB_INTF_ID`) está en `control_address -
  0x40` y el buffer de datos empieza en `0x80` respecto a la base
  (`0xfed40000`). Mapear la página de 4 KiB como supervisor, lectura/escritura,
  no ejecutable y cache-disabled usando el contrato seguro de MMIO existente
  (`MmioMapper`/`repos/services/src/mmio_mapper.rs`, o una API equivalente en
  `repos/core/src/mmio.rs`). El
  `unsafe` de acceso volatile queda en el wrapper de MMIO del TCB, con
  `// SAFETY:`.
- **Protocolo CRB mínimo (polling, sin IRQ):**
  1. comprobar `CRB_LOC_STATE.tpmRegValidSts`;
  2. pedir localidad 0 (`CRB_LOC_CTRL.requestAccess`) y esperar
     `CRB_LOC_STS.granted`;
  3. `CRB_CTRL_REQ = cmdReady` y esperar a que se limpie; comprobar
     `CRB_CTRL_STS.tpmIdle == 0`;
  4. localizar el buffer de comando/respuesta desde
     `CRB_CTRL_CMD_LADDR/HADDR`, `CRB_CTRL_CMD_SIZE`,
     `CRB_CTRL_RSP_ADDR`, `CRB_CTRL_RSP_SIZE` (o el buffer base + 0x80 con
     tamaño acotado a la ventana mapeada);
  5. escribir la petición TPM2 en el buffer, fijar `CRB_CTRL_CMD_SIZE`, escribir
     `CRB_CTRL_START.start = 1` y esperar a que la respuesta esté completa;
     validar tamaño de respuesta (`<=` capacidad) y leerla;
  6. liberar localidad 0 (`CRB_LOC_CTRL.relinquishAccess`).
  Todos los bucles de espera con deadline basado en el reloj calibrado
  (`kernel_core::time`), no bucles infinitos; si el TPM no responde, error
  tipado y el arranque sigue (política inicial no bloqueante).
- **TIS:** el hardware real puede exponer `start_method=6` (memory mapped/TIS)
  con registros `TPM_ACCESS`, `TPM_STS`, `TPM_DATA_FIFO`, `TPM_INTF_CAPABILITY`
  y `TPM_DID_VID` en la ventana MMIO. Implementar TIS como segundo backend de
  la misma abstracción de transporte; QEMU `tpm-crb` solo valida CRB en esta
  oleada. No asumir CRB en hardware físico.
- **Comandos TPM2 mínimos:** `TPM2_Startup` (si el firmware no lo hizo; OVMF sí
  lo hace), `TPM2_GetCapability`, `TPM2_PCR_Read`, `TPM2_PCR_Extend` con
  SHA-256, y `TPM2_PCR_Event` si se quiere huella + evento. Validar tamaños y
  tags de la respuesta (`TPM_ST_NO_SESSIONS`, `TPM_ST_SESSIONS`) sin pánicos.

### 2.3 Exposición a usuario y sysfs

- La vista Linux en `repos/abi-linux/src/linux_views/sysfs/catalog.rs` publica
  las clases `tty`, `block`, `net`, `input`, `tpm` y `drm`. La clase `tpm`
  publica `tpm0` (y como mínimo `dev` con `major:minor = 10:224`, `uevent`,
  `subsystem` y `tpm_version_major`), manteniendo el formato Linux para que
  udev/systemd no necesiten casos especiales.
- `repos/fs/src/devfs/nodes.rs` expone `register_tpm_device`/`unregister_tpm_device`
  y el catálogo Linux de `repos/abi-linux/src/linux_views/devfs/mod.rs` define
  `/dev/tpm0` (char 10:224), que se publica cuando el driver está inicializado;
  `/dev/tpmrm0` (10:232) y el resource manager pueden quedar para después. Las
  operaciones de lectura/escritura de comandos TPM2 están acotadas (máximo
  4096 bytes).
- Sin `/dev/tpm0` no hay userspace TPM: la medición de arranque (`PCR_Extend` en
  PCR 16) se hace internamente; el log TCG2/`/dev/tpmrm0` queda pendiente.

### 2.4 Medición de arranque y log de eventos

- `kernel-boot::BootInfo` (en `repos/boot/src/info.rs`) ya tiene
  `tpm_event_log: Option<PhysRange>`, pero el stub
  (`repos/kernel/src/bin/uefi.rs`) siempre pasa `None`. OVMF mide el PE y
  la configuración de arranque por CRB, y la tabla `TPM2` expone un área de log
  (`log_address`, `minimum_log_length`; en QEMU 0x7fed3000/64 KiB). El stub
  debe localizar el log de firmware antes de `ExitBootServices` (área de log
  de la tabla ACPI `TPM2` o log final de `EFI_TCG2_PROTOCOL` si se usa) y
  copiarlo a memoria propia o pasarlo como rango reservado validado en
  `BootInfo.tpm_event_log`.
- El kernel debe validar el rango, parsear el log TCG2 (cabeceras, algoritmos,
  eventos `TCG_PCClientPCREvent`, límites de longitud) y publicarlo para
  auditoría/atestación (sysfs/procfs dedicado; `securityfs` cuando exista).
  No confiar en el log como sustituto de la verificación de firmas.
- Política de medición del kernel para lo que el firmware no mide: digerir y
  extender el initramfs/KBI (incluido el caso de sección embebida), cmdline,
  versión/ABI y módulos KMA cargados en PCRs acordadas (por ejemplo PCR 9 para
  initrd/cmdline o una PCR de política documentada). Cada `PCR_Extend` debe ir
  acompañado de un evento en el log con el mismo digest (SHA-256), y hay que
  evitar medir dos veces el mismo objeto si el firmware ya lo midió.
- No implementar en esta oleada: sellado de claves/LUKS, atestación remota,
  `TPM2_Create`/`Unseal`, TPM 1.2, PPI/ACPI start method, ARM SMC, Pluton ni
  actualización de firmware. `tpm_event_log=None` debe seguir siendo explícito
  hasta que el stub lo rellene; no se debe fingir medición.

### 2.5 Integración y orden de arranque

1. Inventario ACPI temprano (`repos/services/src/acpi.rs`): parsear `TPM2` y
   registrar `PlatformInfo` (dirección de control, start method, log). Línea
   de log estable y tolerante a ausencia. El bootstrap está en
   `repos/kernel/src/init.rs`, que llama a `acpi::probe` y a `tpm::init`.
2. Tras `paging active` y con el `MmioMapper` disponible (como DRM/IOMMU),
   inicializar el driver TPM2 en `repos/services/src/tpm.rs`; si el firmware ya
   hizo `Startup`, comprobar estado en vez de reinicializar a ciegas.
3. Antes de `entering userland`, medir los artefactos de arranque que
   correspondan y conservar/validar el log de firmware.
4. Publicar `/sys/class/tpm/tpm0` (y `/dev/tpm0` cuando el probe tiene éxito) y
   registrar la línea `kernel: tpm2 ...` o `kernel: tpm2 none/error`.
5. Actualizar `repos/kernel/src/init.rs`/`lib.rs` y la documentación de
   `repos/drivers`, `repos/fs`, `repos/boot`, `repos/services`, `repos/kernel`
   y `repos/abi-linux`; sin dependencias circulares ni crates externos.

## 3. Pruebas y criterios de aceptación (estado actual y pendientes)

- Tests host de `repos/drivers` para el parser ACPI `TPM2`
  (`src/acpi/tpm2_tests.rs`) y la máquina de estados CRB con MMIO simulado
  (`src/tpm2/tests.rs`: timeouts, respuesta corta, error de TPM).
- Tests host de `repos/services/src/tpm/tests.rs` para la integración TPM2 y de
  `repos/abi-linux/src/linux_views/sysfs/tpm_tests.rs` y
  `repos/abi-linux/src/linux_views/devfs/tests.rs` para
  `/sys/class/tpm/tpm0` y `dev` 10:224.
- `repos/tests/qemu/tpm-smoke.py` verifica firmware (`swtpm` + `tpm-crb`), la
  tabla ACPI `TPM2` CRB, la actividad de OVMF/de `swtpm` y el TPM del kernel
  (`/dev/tpm0`, `/sys/class/tpm/tpm0`, medición PCR 16). Pendiente de ampliar
  para exigir el log TCG2 y `PCR_Extend` adicionales del kernel (por ejemplo
  PCR de initramfs) sin perder los de firmware.
- QEMU con `swtpm` y OVMF tanto en arranque normal como con Secure Boot
  (TPM + claves propias); sin regresión de los smokes de arranque/F6.
- Criterio de seguridad: sin `unsafe` fuera del TCB, todos los `unsafe` con
  `// SAFETY:`, MMIO supervisor/no ejecutable/cache-disabled, tamaños y
  direcciones ACPI validados, timeouts acotados, sin filtrar estado del TPM a
  userland no privilegiado y sin bloquear el arranque ante un TPM ausente o
  defectuoso.
