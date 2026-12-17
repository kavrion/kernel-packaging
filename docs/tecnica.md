# kernel-packaging — documentación técnica

**Versión:** 0.8 · **Estado:** `kavrion-kernel` y `kavrion-kernel-policy`
empaquetables con `makepkg` y con `xpkg`; `tools/build-packages.sh` genera el
repositorio local `kavrion.db` con kernel, política, `kavrion-scripts` y
`xpm`/`xpkg`; el initramfs oficial y el KBI arrancan en QEMU/OVMF hasta
`Multi-User System`; el instalador `xinstall` usa xpm y crea raíz ext4 +
`systemd-boot` + KBI (UEFI), con branding Kavrion, `hwdb.bin` pre-generado y
`getty@tty1` habilitado. La instalación offline y el arranque final se
validaron en QEMU/OVMF (~41 s hasta `Multi-User System`, 0 unidades
fallidas); la ISO real desde el medio queda pendiente de un host con
`mkarchiso` y root. KBI probado en QEMU/OVMF; Secure Boot en QEMU con claves
propias; TPM2 implementado en kernel y verificado con `swtpm`/`tpm-crb`;
hardware físico y los tres pendientes obligatorios del propietario (§10)
quedan pendientes.

## 1. Propósito

Empaquetar el kernel Kavrion de forma instalable y reversible, sustituyendo al
kernel Linux sin romper las dependencias Arch: `kavrion-kernel` provee `linux`
y `kavrion-kernel-policy` aplica la política de kernels y hooks. Este repo
contiene las recetas, la política, el initramfs oficial, los scripts de
aprovisionamiento/instalación y las plantillas de arranque, no el código del
kernel ni un crate Rust.

## 2. Paquete `kavrion-kernel`

| Campo | Valor |
|---|---|
| `pkgname` | `kavrion-kernel` |
| `pkgver` / `pkgrel` | `0.1.0` / `1` |
| `arch` | `x86_64` |
| `license` | `GPL-3.0-or-later OR LicenseRef-Kavrion-Commercial` |
| `provides` | `linux`, `kavrion-kernel-abi=1`; `.xp`: además `kavrion-kernel=0.1.0-kavrion` |
| `conflicts`/`replaces` | `linux`, `linux-lts`, `linux-zen`, `linux-hardened`, `linux-rt`, `linux-rt-lts` |
| `depends` | ninguno |
| `optdepends` | `linux-firmware`, `kavrion-kernel-policy` |
| `makedepends` | `rust`, `cargo`, `binutils`, `gcc`, `cpio`, `zstd`, `git` |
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
  initramfs.cpio    initramfs oficial (initramfs/build.sh)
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

### 2.2 Initramfs oficial

`initramfs/init.c` es un PID 1 freestanding enlazado con `init.ld` a
`0x400000` y compilado con `-mno-sse -mno-sse2 -mno-mmx -mno-80387 -nostdlib`
por `initramfs/build.sh` (salida `init` + `initramfs.cpio` newc reproducible,
~13 KiB). Flujo:

1. Monta `/proc` y lee `/proc/cmdline` (poblado por el kernel desde
   `BootInfo.cmdline`).
2. Resuelve `root=`: `/dev/...`, `UUID=...`/`LABEL=...` comparando el
   superbloque ext4 de los nodos `DT_BLK` de `/dev`, o escaneo de dispositivos
   ext4 buscando el `init` solicitado (`root=auto` o sin `root=`). No abre
   nodos de caracteres (evita bloquearse en consola).
3. Desmonta el montaje RO automático de `/mnt`, monta la raíz ext4 en RW y
   monta proc, sysfs, cgroup2, devtmpfs, devpts, tmpfs en `/dev/shm` y `/run`.
4. Copia `/etc/resolv.conf` desde el initramfs a `/mnt/etc/resolv.conf` antes
   del chroot/exec de systemd; si el archivo del initramfs no existe, no pisa
   el del sistema.
5. `chroot /mnt`, `chdir("/")` y `execve` de `/usr/lib/systemd/systemd
   --log-target=console` (o `/usr/lib/systemd/systemd`/`init=`). El `argv`
   tiene 3 entradas con `NULL` final; la falta de terminador anterior causaba
   `execve rc=-14` al crecer el binario.

El stub UEFI lee `LoadOptions` de `LoadedImage`, acepta UTF-16LE de UEFI o
bytes ASCII, lo limita a 512 bytes, lo copia al heap estático antes de
`ExitBootServices` y lo entrega en `BootInfo.cmdline`; `kernel/src/init.rs`
lo publica en `/proc/cmdline`.

### 2.3 Build

`PKGBUILD` acepta dos fuentes:

1. `kernel.efi` e `initramfs.cpio` en el directorio del `PKGBUILD` (artefactos
   prebuilt).
2. `KAVRION_WORKSPACE` o el workspace detectado en `../..`: ejecuta
   `cargo xtask uefi --release --offline`, copia
   `target/x86_64-unknown-uefi/release/kernel-uefi.efi` y ejecuta
   `initramfs/build.sh` para generar `initramfs.cpio`.

`tools/build-packages.sh` prepara `artifacts/` y construye el `.xp` oficial
con `xpkg kavrion kernel --artifacts ... --outdir ... --release <pkgrel>`, y
construye con `xpkg build` los `.xp` de `kavrion-kernel-policy`,
`kavrion-scripts`, `xpm` y `xpkg`; después copia los `.xp` al directorio del
repositorio y ejecuta `xpkg repo-add kavrion.db <pkg>` por paquete.
`xpm sync` exige `<repo>.db`/`<repo>.files`, por lo que la base debe llamarse
`kavrion.db` (no `kavrion.db.tar.zst`) y los `.xp` deben estar junto a ella.

`cargo xtask dist` genera el tarball fuente reproducible
`kavrion-kernel-src-<pkgver>.tar.zst` (o `.tar.gz`) con `SHA256SUMS` y `README`;
`--with-kbi` añade `kbi/kernel.efi` e `kbi/initramfs.cpio`. El `PKGBUILD`
todavía no declara el tarball en `source=()` ni se ha validado en un chroot
limpio.

### 2.4 Instalación y scriptlets

- xpm omite los scriptlets de `kavrion-kernel*` y ejecuta la acción
  `kernel-sync` declarada en la política, que invoca `x kernel sync`.
- `kavrion-kernel.install` es un fallback para `pacman`/`makepkg`; llama a
  `kavrion-kernel-sync`, que ejecuta `x kernel sync` si existe y no falla si
  `x` aún no está instalado.
- `kavrion-kernel-sync` nunca llama a `mkinitcpio` ni `depmod`.
- El `.xp` de `xpkg kavrion kernel` instala el layout del kernel sin `current`,
  sin `kavrion-kernel-sync` y sin licencias; `install.sh` crea `current` y
  `x kernel sync` acepta un único directorio `<version>-kavrion` cuando el
  enlace falta.

## 3. Paquete `kavrion-kernel-policy`

Paquete de datos `arch=(any)`, sin dependencias duras ni scriptlets, construido
por `policy/PKGBUILD` o `policy/XBUILD`.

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
  `module-index`, `boot-sync`); `package` acepta exacto o glob.
- `[[modules]]`: reglas de firma/clave para KMA.

Precedencia: `deny` > `block` > `protect` > `require` > `map` > `warn` >
`allow`. `--force` exime `block`/`protect`/`warn`, nunca `deny` ni las firmas.

### 3.2 Perfiles

- `kavrion` (predeterminado): sin repos Arch; solo `[x]`/Kavrion.
- `arch-compat`: repos Arch habilitados; `kavrion-kernel` sigue cubriendo
  `linux`; los kernels Arch siguen bloqueados.

El perfil activo se lee de `/etc/kavrion/profile`; el instalador lo escribe y
`xpm kavrion profile` lo cambia de forma atómica. Si falta, se usa `kavrion`.

### 3.3 Validación

`tests/check-policy.py` comprueba schema, perfiles, acciones, globs, reglas y
el sha256 de `policy.toml` fijado en `policy/PKGBUILD`. `tests/run.sh` añade
sintaxis, `makepkg --printsrcinfo`, guardas de layout y las pruebas de
initramfs, KBI e instalador.

## 4. KBI, arranque y Secure Boot

- `kernel.preset` y `uki.conf` quedan como referencia del modelo mkinitcpio
  anterior; el flujo actual es `x kernel sync` (KBI).
- `x kernel sync` añade al PE la sección `.kavrion` (nombre lógico
  `.kavrion.initrd`, truncado a 8 bytes) con `initramfs.cpio`, calcula la VMA
  tras `SizeOfImage` y deja el KBI en `/boot/EFI/Linux/kavrion-<version>.efi`;
  también mantiene el initramfs de fallback en `EFI/BOOT/initramfs.cpio`,
  escribe `loader/entries/kavrion.conf` (`efi` + `options`) y normaliza
  `TimeDateStamp`/`CheckSum` del PE para ser reproducible e idempotente.
- La entrada de `systemd-boot` pasa `options root=UUID=<root> rw` (o la cmdline
  de `/etc/kernel/cmdline`/`--cmdline`) al KBI. El stub la entrega al kernel y
  `/proc/cmdline` la expone al init.
- El stub (`repos/kernel/src/bin/uefi.rs`) lee primero la sección embebida y
  cae a `EFI/BOOT/initramfs.cpio` de la ESP si no existe. Secure Boot solo
  autentica el PE cargado: firmar el KBI cubre kernel e initramfs; el
  initramfs externo de la ESP no queda cubierto por la firma del PE y solo es
  aceptable como fallback de desarrollo o con una ESP confiable.
- El port Kavrion de `scripts/` no incluye `xgen`; las generaciones/rollback
  quedan como integración futura.

### 4.1 Firma y claves

- `sb-sign.sh` es un helper manual con subcomandos `keygen`, `sign` y
  `verify`. Firma con `sbsign`, verifica con `sbverify` y no modifica nunca la
  imagen de entrada sin `--in-place` explícito; `--output` escribe un fichero
  nuevo (temporal + `sbverify` + renombrado atómico). Si la imagen ya está
  firmada por el certificado, informa y copia/omite.
- `keygen --dir DIR` crea `pk`, `kek` y `db` (`.key`/`.crt` RSA-2048
  autofirmados, claves `0600`, directorio `0700`; `--force` para
  sobrescribir). Son claves de laboratorio: nunca se usan en producción, no se
  commitean y se guardan fuera de los repositorios.
- No hay post-hook de firma ni instalación automática de claves. Se firma el
  KBI completo (PE con initramfs embebido); el paquete no toca claves.
- `tests/sb-sign-test.sh` valida sintaxis, argumentos, `keygen`, firma a
  `--output`, rechazo de `--output` igual a la entrada, `--in-place` atómico y
  verificación con un PE mínimo; se omite con aviso si faltan
  `sbsign`/`sbverify`/`openssl`.

### 4.2 Secure Boot en QEMU (verificado 2026-12-15)

- `repos/kernel-tests/qemu/secureboot-smoke.py [ESP]` genera claves
  desechables PK/KEK/db, crea un `OVMF_VARS` propio con
  `virt-fw-vars --set-pk ... --add-kek ... --add-db ... --sb` a partir de
  `OVMF_VARS.4m.fd`, y arranca con `OVMF_CODE.secboot.4m.fd`.
- Comprobaciones: `sbverify` rechaza el PE sin firmar y acepta el firmado;
  arranque negativo rechazado por el firmware sin llegar al kernel; arranque
  positivo del PE firmado hasta `kernel-uefi: start`, `kernel: boot ok`,
  `kernel: entering userland` y `kernel> `; arranque opcional del KBI firmado
  con initramfs embebido (`initrd: embedded size=`).
- Evidencia local en `cache/sb/logs/secureboot-{unsigned,signed,kbi}.log`.
  Salida del smoke: `SKIP` (0) si faltan herramientas/firmware (`SB_STRICT=1`
  devuelve 2), fallo (1) ante ESP ausente o comprobación incorrecta.
- Hardware físico UEFI con Secure Boot queda pendiente de la fase física.

### 4.3 TPM 2.0

- El kernel implementa ACPI `TPM2`, CRB por polling, `GetCapability`,
  `PCR_Read`/`PCR_Extend` SHA-256 en PCR 16, `/dev/tpm0` (`10:224`) y
  `/sys/class/tpm/tpm0` (`dev=10:224`, `tpm_version_major=2`).
- `repos/kernel-tests/qemu/tpm-smoke.py [ESP]` arranca con `swtpm` y
  `tpm-crb`, verifica que el arranque no regresa, comprueba la tabla ACPI
  `TPM2` CRB (`revision=4`, `control_address=0xfed40040`, `start_method=7`),
  la actividad TPM2 de OVMF/de `swtpm` (incluido `PCR_Extend`) y la presencia
  del TPM del kernel (`/dev/tpm0`, `/sys/class/tpm/tpm0`, medición PCR 16).
- Límites actuales: TIS/TPM 1.2, `/dev/tpmrm0`, log de eventos TCG2 y sellado
  LUKS/atestación no están implementados; detalle en
  [tpm2-diseno.md](tpm2-diseno.md). Hardware físico pendiente.

## 5. Integración con xpm

- xpm es el gestor oficial; no se adopta pacman como backend de instalación.
- xpm lee ALPM (`core.db`, `extra.db`, paquetes y firmas) y el repositorio
  local `kavrion` (`.xp` + `kavrion.db`).
- La política se aplica antes de resolver (peticiones explícitas), después del
  plan (candidatos) y en commit (hooks/scriptlets/acciones).
- xpm filtra los candidatos bloqueados antes del resolver para que `linux`
  no desplace a `kavrion-kernel` por nombre; el proveedor sigue disponible vía
  `provides`.
- Un paquete Arch con `depends=('linux')` se resuelve con `kavrion-kernel`.
- `xpm -S linux` falla con un mensaje claro; `--force` lo permite y lo
  registra.
- El instalador usa `XPM_KAVRION=0` durante la instalación para no depender del
  `x` del live al instalar el kernel; tras escribir
  `/etc/kavrion/profile=kavrion` el sistema instalado activa la política.

## 6. Repositorio local y release

- `tools/build-packages.sh` construye los `.xp` y el repositorio local con
  `kavrion.db`/`kavrion.files`; `xpm sync` lo consume por `file://`.
- El instalador puede copiar el repositorio local al target
  (`/var/lib/kavrion/repo`) si es pequeño (<=128 MiB) y escribe
  `/etc/xpm.conf` apuntando a él junto a los repos Arch.
- Diseño previsto para `[x]`, sin automatización todavía: publicación firmada
  de kernel, política, scripts y módulos; SBOM; `SHA256SUMS`; claves de firma
  separadas de X Linux; rotación documentada.

## 7. Versionado

| Artefacto | Esquema |
|---|---|
| kernel/ABI (`kernel`) | 0.x semver |
| paquete (`kavrion-kernel`) | `<kernel>-<pkgrel>` |
| política (`kavrion-kernel-policy`) | entero + pkgrel |
| scripts (`kavrion-scripts`) | 0.1.0 + pkgrel |
| boot protocol | `BOOT_VERSION` |
| ABI de módulos | `KMA <major>.<minor>` |
| directorio del kernel | `${pkgver}-kavrion` |

Un cambio incompatible de la ABI de módulos sube `abi_major`; nunca se cambia
un struct o número existente. `pkgver` y `pkgrel` del `PKGBUILD` deben coincidir
con el directorio del kernel y con la metadata que consume `x`.

## 8. Integración con X (instalador y live)

- `scripts/` porta el aprovisionamiento de X Linux/equislinux a Kavrion: CLI
  `x`, fases root/user y `x kernel sync`.
- `installer/` porta `xinstall`: configurador de texto con `gum` o fallback
  (`ui.sh`), autoinstalación desde `cidata` (`kavrion.auto=1`/`xauto=1`; ver
  `instalador-y-iso.md` §6 para las condiciones exactas), partición GPT (ESP
  FAT32 + raíz ext4), instalación con xpm, aprovisionamiento y arranque
  `systemd-boot` + KBI. Los perfiles de paquetes son `core` y `full`, con
  listas `desktop-{sway,hyprland,niri,kde}` y `virtualization` según elección.
- `install.sh` aplica branding Kavrion en `/etc/os-release`,
  `/usr/lib/os-release` e `/etc/issue`, elimina el generador `10-arch`,
  enmascara `archlinux-keyring-wkd-sync.timer`, parchea systemd a
  `262.2-1-kavr` y `Detected machine type`, pre-genera/copia `hwdb.bin` y
  enmascara `systemd-hwdb-update.service`, habilita `getty@tty1`, deshabilita
  `serial-getty@ttyS0` y deja NetworkManager opt-in con
  `/etc/NetworkManager/conf.d/10-kavrion-dns.conf` (`dns=default`,
  `rc-manager=file`). Sin instrumentación de debug.
- Restricciones: solo UEFI, raíz ext4, sin LUKS/btrfs y sin módulos
  Linux/DKMS. El escritorio Wayland se instala con paquetes xpm; equisdots es
  una capa opcional, no parte de la imagen base.
- `iso/` aporta el perfil `mkarchiso` y `build-iso.sh`; el live usa el kernel
  Arch `linux`, el sistema instalado arranca Kavrion.
- Generaciones/rollback (`xgen`) y publicación `[x]` quedan pendientes.

## 9. Testing

### 9.1 Hoy

- `bash tests/run.sh`: sintaxis de `PKGBUILD`, initramfs, scripts, instalador,
  tools e ISO; compilación del initramfs oficial; `kernel-sync-test.sh`
  (KBI, `.kavrion`, entrada `systemd-boot`, idempotencia); `installer-test.sh`
  (plan `X_DRY=1`, rechazos de pacman/LUKS y listas sin kernels Linux);
  esquema, sha256, metadatos, guardas y `sb-sign-test.sh`.
- Workspace: `cargo test --workspace`, `cargo fmt --check` y `cargo clippy`
  (host y UEFI) OK; `cargo xtask uefi --release --offline` OK.
- `tools/build-packages.sh`: construye los 5 `.xp` y el repositorio local;
  validado en local con `xpkg 0.1.0` y `xpm 0.1.1`.
- `xpm` sincroniza el repositorio local y resuelve/instala
  `kavrion-kernel`, `kavrion-kernel-policy` y `kavrion-scripts` (instalación
  local en root temporal; el root real lo hace `install.sh`).
- **Instalación offline en QEMU/OVMF:** live Arch + `install.sh` en modo no
  interactivo con repo Arch offline y repo Kavrion local, perfil `core`,
  `KAVRION_INSTALL_DONE` y poweroff. El disco instalado arranca solo con
  UEFI/OVMF (systemd-boot -> KBI -> kernel -> init oficial -> ext4 por UUID ->
  systemd `Reached target Multi-User System`) en ~41 s, con 0 unidades
  fallidas.
- Con NetworkManager habilitado, gestiona `lo`/`eth0` como connected
  (externally); `ip a`/`route` responden, `/etc/resolv.conf` contiene
  `nameserver 10.0.2.3` y HTTP/TCP a `10.0.2.2` funcionan. Solo aparece
  `enosys 467` benigno. Evidencia local (fuera de git): imagen
  `cache/live-test/target.qcow2` y log `cache/live-test/final3-serial.log`.
- Límites de la validación: `ping` falla por falta de sockets ICMP; el DNS
  externo no es verificable; LUKS/btrfs fuera del MVP; taint `old-kernel` por
  `uname` `0.1.0`.
- `secureboot-smoke.py` y `tpm-smoke.py` validan Secure Boot y TPM2 en QEMU.

### 9.2 Pendiente

Pendientes obligatorios del propietario:

1. Corregir la identidad del kernel: `hostnamectl`/`uname` muestran
   `Linux 0.1.0`; debe mostrarse Kavrion sin romper la compatibilidad Linux
   (systemd/glibc/NetworkManager/iproute2).
2. Disminuir el tiempo de arranque del kernel: medir fases; el total es ~41 s
   con userspace dominante y el kernel ~0.2-0.25 s.
3. Garantizar la instalación completa de todo lo que contempla `xinstall`
   (paquetes, servicios, bootloader, usuario, NetworkManager,
   perfiles/autoinstall) sin fallos silenciosos y con validación
   post-instalación.

Otros pendientes:

- Construir la ISO con `mkarchiso` en un host con root y validar
  `xinstall`/autoinstalación limpia en QEMU/OVMF y medir tamaño.
- `makepkg` en chroot limpio/CI y `source=()` desde el tarball de `xtask dist`.
- Probar el perfil `full`, escritorios y autoinstalación desde el medio.
- Secure Boot/TPM en hardware físico UEFI con claves propias.
- Cablear los smokes de Secure Boot/TPM y del instalador en la matriz/CI.
- Instalación/rollback de generaciones (`xgen`) y publicación `[x]` firmada.
- Capa opcional equisdots y escritorio de usuario final.

## 10. Próximos pasos

1. Corregir la identidad del kernel (`hostnamectl`/`uname` -> Kavrion) sin
   romper systemd/glibc/NetworkManager/iproute2.
2. Medir fases y reducir el tiempo de arranque; hoy ~41 s totales con
   userspace dominante y kernel ~0.2-0.25 s.
3. Garantizar que la instalación de `xinstall` completa paquetes, servicios,
   bootloader, usuario, NetworkManager y perfiles/autoinstall sin fallos
   silenciosos, con validación post-instalación.
4. Cablear un `source=()` reproducible en el `PKGBUILD` que consuma el tarball
   de `xtask dist` y validarlo en chroot limpio.
5. Construir la ISO y ejecutar la e2e de instalación limpia y arranque en VM.
6. Integrar `xpm`/`xpkg` en `feature/kavrion-kernel` (commit/push autorizados)
   y publicar el repositorio `[x]` con SBOM.
7. Añadir la suite de política y los smokes de Secure Boot/TPM/instalador a CI
   con un mirror local o herramientas extraídas.
8. Validar Secure Boot y TPM 2.0 en hardware físico; después la capa opcional
   equisdots.
