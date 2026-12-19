# kernel-packaging — documentación técnica

**Versión:** 0.10 · **Estado:** `kavrion-kernel` y `kavrion-kernel-policy`
empaquetables con `makepkg` y con `xpkg`; `tools/build-packages.sh` genera el
repositorio local firmable (`kavrion.db`/`.files`/`.sig`/`kavrion.pub`) con
kernel, política, `kavrion-scripts` y `xpm`/`xpkg`/`xpm-aur`; el initramfs
oficial y el KBI arrancan en QEMU/OVMF hasta el login prompt; el instalador
`xinstall` usa xpm con mirrors oficiales de Arch + repo Kavrion firmado
(`sig_level=required`), keyrings xpm/Arch, `/etc/xpm.conf` con
`alpm_hooks=false` + allowlist de scriptlets, raíz ext4 + `systemd-boot` + KBI
(UEFI), branding Kavrion, `hwdb.bin` pre-generado, systemd marcado
`<version>-kavr` de forma agnóstica a la versión, SDDM Wayland/sesiones/XKB
desde `KEYMAP`, `getty@tty1` habilitado y NetworkManager habilitado por
defecto. Los escritorios (`hyprland`, `kde`, `sway`, `niri`, `gnome`) separan
listas oficiales y `.aur` (estas con `xpm-aur` como usuario normal y fallback
offline a `.xp` firmados). `x kernel sync` verifica el KBI antes de cambiar el
default, conserva `current`/backup/fallback y soporta `--stage` offline;
`x kernel rollback` y `x update` preflight+stage completan el ciclo. La
instalación offline `core` y la autoinstalación con `cidata` se validaron en
QEMU/OVMF el 2026-12-17; las pruebas E2E con el repo firmado y los escritorios
completos quedan pendientes de clave de propietario/entorno online. La ISO
oficial es `mkxiso`; el perfil `mkarchiso` de `iso/` queda marcado como
legado. KBI probado en QEMU/OVMF; Secure Boot en QEMU con claves propias; TPM2
implementado en kernel y verificado con `swtpm`/`tpm-crb`; hardware físico
pendiente.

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
   monta proc, sysfs, cgroup2, devtmpfs, devpts y tmpfs con datos explícitos:
   `/dev/shm` con `mode=1777` y `/run` con `mode=0755`.
4. Copia `/etc/resolv.conf` desde el initramfs a `/mnt/etc/resolv.conf` antes
   del chroot/exec de systemd; si el archivo del initramfs no existe, no pisa
   el del sistema.
5. `chroot /mnt`, `chdir("/")` y `execve` de `/usr/lib/systemd/systemd` (o del
   `init=` indicado) con `SYSTEMD_LOG_LEVEL=info` y sin
   `SYSTEMD_LOG_TARGET=console` ni `--log-target=console`, para que systemd
   use su target por defecto y sus mensajes queden en el journal; se pasa
   `--show-status=yes` para conservar el estado de arranque en consola. El
   `argv` termina en `NULL`; la falta de terminador anterior causaba
   `execve rc=-14` al crecer el binario. `journalctl -k` requiere que el kernel
   exponga `/dev/kmsg`/`syslog(2)`.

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
`kavrion-scripts`, `xpm`, `xpkg` y `xpm-aur`; importa además los extras AUR
de Hyprland (`quickshell-git`, `swayosd-git`, `bibata-cursor-theme`,
`mpvpaper`, `networkmanager-dmenu-git`) desde paquetes Arch prebuilt si están
en `KAVRION_AUR_PREBUILT_DIR`, `cache/aur-packages`, `~/.cache/xpm-aur/packages`
o `/var/cache/pacman/pkg`, y después copia los `.xp` al directorio del
repositorio y ejecuta `xpkg repo-add kavrion.db <pkg>` por paquete.
`xpkg` usa extensiones GNU long-name para rutas largas (QML de Quickshell).
`xpm-aur` se empaqueta desde `XPM_AUR_BIN`,
`repos/xpm-aur/target/release/xpm-aur` o `cache/xpm/xpm-aur/bin/xpm-aur`
(`0.1.4-7`) y declara `xpm>=0.1.0-30`, `git`, `xz`, `gcc-libs` y
`arch-install-scripts`, con `base-devel`/`pacman` opcionales. El instalador lo
trata como herramienta obligatoria y valida `/usr/bin/xpm-aur` y
`xpm-aur --version`; `xfetch-core-bin`/`xtop-bin` son opcionales.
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
  `kavrion-kernel-sync`, que ejecuta `x kernel sync` si existe, intenta
  `--stage` si la ESP no está montada y propaga el fallo si ambos fallan.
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
- `[profiles.kavrion]` y `[profiles.arch-compat]`: ambos con
  `arch_repositories = true` (userland Arch; el kernel sigue siendo
  `kavrion-kernel`), módulos, DKMS, firmware, api-headers y headers.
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

- `kavrion` (predeterminado): userland desde repos Arch oficiales
  (`arch_repositories = true`) más el repo Kavrion firmado; `kavrion-kernel`
  cubre `linux` y los kernels Arch siguen bloqueados.
- `arch-compat`: igual con `linux_headers = deny-unless-forced`; los kernels
  Arch siguen bloqueados.

El perfil activo se lee de `/etc/kavrion/profile`; el instalador lo escribe y
`xpm kavrion profile` lo cambia de forma atómica. Si falta, se usa `kavrion`.

### 3.3 Validación

`tests/check-policy.py` comprueba schema, perfiles, acciones, globs, reglas y
el sha256 de `policy.toml` fijado en `policy/PKGBUILD`. `tests/run.sh` añade
sintaxis, `makepkg --printsrcinfo`, guardas de layout y las pruebas de
initramfs, KBI e instalador.

## 4. KBI, arranque y Secure Boot

- `kernel.preset` y `uki.conf` están marcados como LEGADO/NO SOPORTADO
  (mkinitcpio/UKI, ADR-0026); no se instalan y el flujo actual es
  `x kernel sync` (KBI).
- `x kernel sync` añade al PE la sección `.kavrion` (nombre lógico
  `.kavrion.initrd`, truncado a 8 bytes) con `initramfs.cpio`, calcula la VMA
  tras `SizeOfImage`, **verifica** el PE resultante (cabecera MZ, subsistema
  EFI, sección `.kavrion` y `cmp` del initramfs embebido) antes de sustituir el
  KBI o el default y lo deja en `/boot/EFI/Linux/kavrion-<version>.efi`.
  Mantiene el initramfs de fallback en `EFI/BOOT/initramfs.cpio`, escribe
  `loader/entries/kavrion.conf`, guarda `kavrion.conf.bak`/
  `loader.conf.bak`, conserva el KBI anterior y crea
  `loader/entries/kavrion-previous.conf`; crea/repair `current`, normaliza
  `loader.conf` (`default kavrion.conf`, `timeout 0`) y normaliza
  `TimeDateStamp`/`CheckSum` para ser reproducible e idempotente. `--stage`
  construye el mismo árbol en `/var/lib/kavrion/boot-stage` con `PENDING` y
  `x kernel rollback` revierte a una versión instalada verificada.
- La entrada de `systemd-boot` pasa `options root=UUID=<root> rw` (o la cmdline
  de `/etc/kernel/cmdline`/`--cmdline`) al KBI. El stub la entrega al kernel y
  `/proc/cmdline` la expone al init.
- El stub (`repos/kernel/src/bin/uefi.rs`) lee primero la sección embebida y
  cae a `EFI/BOOT/initramfs.cpio` de la ESP si no existe. Secure Boot solo
  autentica el PE cargado: firmar el KBI cubre kernel e initramfs; el
  initramfs externo de la ESP no queda cubierto por la firma del PE y solo es
  aceptable como fallback de desarrollo o con una ESP confiable.
- El port Kavrion de `scripts/` no incluye `xgen`; `x kernel rollback` cubre
  el rollback básico entre versiones instaladas/KBI verificados y las
  generaciones completas quedan como integración futura.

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
- El instalador copia el repositorio local al target (`/var/lib/kavrion/repo`)
  si ocupa <=512 MiB, salvo `KAVRION_COPY_REPO=0` explícito (avisa si no se
  copia), y escribe `/etc/xpm.conf` apuntando a él junto a los repos Arch.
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
  (`ui.sh`), autoinstalación desde `cidata` (`KAVRION_AUTO=1` o
  `kavrion.auto=1`/`xauto=1`; ver `instalador-y-iso.md` §6 para las
  condiciones exactas; falla de forma no cero si falta `cidata` o el JSON),
  partición GPT (ESP FAT32 + raíz ext4), instalación con xpm, aprovisionamiento
  y arranque `systemd-boot` + KBI. Los perfiles de paquetes son `core` y
  `full`, con listas `desktop-{sway,hyprland,niri,kde}` y `virtualization`
  según elección.
- `install.sh` aplica branding Kavrion en `/etc/os-release`,
  `/usr/lib/os-release` e `/etc/issue`, elimina el generador `10-arch`,
  enmascara `archlinux-keyring-wkd-sync.timer`, marca systemd como
  `<version>-kavr` detectando el token `-arch` del binario (sin versión
  literal) y aplica `Detected machine type`, pre-genera/copia `hwdb.bin` y
  enmascara `systemd-hwdb-update.service`, habilita `getty@tty1`, deshabilita
  `serial-getty@ttyS0`, ejecuta `systemd-update-done` tras `touch /usr` para
  dejar `/etc/.updated` y `/var/.updated` al día (evita los rebuilds de
  `ConditionNeedsUpdate` en cada arranque), escribe
  `/etc/NetworkManager/conf.d/10-kavrion-dns.conf` (`dns=default`,
  `rc-manager=file`), prepara los keyrings xpm/Arch e importa la clave del
  repo Kavrion, escribe SDDM Wayland/sesiones/XKB y entradas de sesión
  (`installer/desktop.sh`) y, con `alpm_hooks=false`, ejecuta finalizers de
  caché (`glib-compile-schemas`, iconos, mime, gdk-pixbuf, fuentes). NetworkManager queda habilitado por defecto y se
  desactiva con `"networkmanager":"no"` en el JSON o
  `KAVRION_ENABLE_NETWORKMANAGER=0`. Los fallos de aprovisionamiento y de
  validación son fatales: `installer/validate.sh` (sourced por `install.sh`)
  valida paquetes, ejecutables, usuario, servicios, red, branding, bootloader,
  KBI e initramfs de fallback (y, con `desktop=hyprland`, Quickshell, su SDK
  de plugin vendorizado `core/sdk`, `plugins-registry.json` JSON válido,
  wallpaper/caché `current_wallpaper.png`, fallback `QT_QUICK_BACKEND` y
  guardas de blur software, XWayland, swayosd con la unidad de sistema
  enmascarada, Bibata, mpvpaper, networkmanager-dmenu, portales y unidades de
  sesión), y `install.sh` muere con `post-install validation failed` antes de
  `KAVRION_INSTALL_DONE`. Sin instrumentación de debug.
- Restricciones: solo UEFI, raíz ext4, sin LUKS/btrfs y sin módulos
  Linux/DKMS. El escritorio Wayland se instala con paquetes xpm; equisdots es
  una capa opcional, no parte de la imagen base.
- `iso/` aporta el perfil `mkarchiso` **legado**, `build-iso.sh`,
  `.bash_profile`/`.zlogin`, autologin de `getty@tty1` (drop-in y enlace en
  `getty.target.wants`) y el script de automatización (espera máxima de 120 s
  por red); `build-iso.sh` avisa de que es legado, usa firmas requeridas
  (sin `never`), verifica `kavrion.db`/`.files` y al menos 6 `.xp` y falla si
  no produce una ISO no vacía. El generador oficial es `mkxiso`. El live usa
  el kernel Arch `linux`; el sistema instalado arranca Kavrion.
- Rollback básico cubierto por `x kernel rollback` (versión instalada + KBI
  verificado + fallback/backup); staging offline (`x kernel sync --stage` +
  `PENDING`) y preflight de `x update` implementados. Quedan pendientes la
  aplicación automática del stage al arrancar el live, las generaciones
  completas (`xgen`) y la publicación `[x]` firmada.

## 9. Testing

### 9.1 Hoy

- `bash tests/run.sh`: sintaxis de `PKGBUILD`, initramfs, scripts, instalador
  (incluidos `validate.sh`, `xpm_conf.sh`, `desktop.sh`), tools e ISO legado;
  compilación del initramfs oficial; `kernel-sync-test.sh` (KBI verificado,
  `.kavrion`, entrada `systemd-boot`, idempotencia, backup/fallback, `--stage`,
  fallo sin cambiar default, segunda versión y `x kernel rollback`);
  `installer-test.sh` (plan `X_DRY=1`, NetworkManager por defecto/opt-out/JSON,
  JSON con `jq`, rechazos de pacman/LUKS, listas oficiales vs `.aur`, TOML de
  `/etc/xpm.conf` firmado, helpers SDDM/sesiones/XKB, provisioning de usuario,
  guardas de kernel/ISO legado); esquema, sha256, metadatos, guardas,
  `shellcheck -S warning` y `sb-sign-test.sh`.
- Workspace: `cargo test --workspace`, `cargo fmt --check` y `cargo clippy`
  (host y UEFI) OK; `cargo xtask uefi --release --offline` OK.
- `tools/build-packages.sh`: construye los 6 `.xp` base (más extras AUR
  prebuilt si existen), el repositorio local y, con `KAVRION_REPO_SIGN_KEY`,
  las firmas (`*.sig`) y `kavrion.pub`; también usa `CARGO_TARGET_DIR`. La
  build local de tools depende de los checkouts `repos/xpm`, `repos/xpkg` y
  `repos/xpm-aur`.
- `xpm` sincroniza el repositorio local y resuelve/instala
  `kavrion-kernel`, `kavrion-kernel-policy` y `kavrion-scripts` (instalación
  local en root temporal; el root real lo hace `install.sh`).
- **Instalación offline E2E (2026-12-17):** perfil `core` en QEMU/OVMF con
  repo Arch offline y repo Kavrion local; la validación post-instalación pasó
  (210 paquetes consultables, 36 obligatorios), NetworkManager habilitado y
  conectado, `KAVRION_INSTALL_DONE` y poweroff. La validación detectó 3 bugs
  reales en la primera ejecución. **Autoinstalación E2E:** disco `cidata` ext4
  (`/dev/vdc`, `x-install.env`) con instalación y validación completas en 58 s.
- El disco instalado arranca solo con UEFI/OVMF (systemd-boot -> KBI `kavrion-0.1.0.efi`
  -> kernel -> init oficial -> ext4 por UUID -> systemd hasta login). Arranque
  de ~28 s de pared desde el lanzamiento de QEMU; systemd `Startup finished in
  250ms (kernel) + 24.897s (userspace) = 25.148s` (antes ~41 s y ~37.3 s de
  userspace). Fases: firmware 0.506 s, `kernel-uefi: start` 0.633 s,
  `kernel: boot ok` 0.640 s, userland 0.816 s, systemd start 1.163 s,
  local-fs 11.793 s, sysinit 22.375 s, basic 22.881 s, multi-user 25.879 s,
  login 26.288 s. La caché de directorios ext4 acelera `stat` 15x y
  `scandir+stat` de `/usr/bin` 7.3x.
- Identidad instalada: `uname -a` muestra
  `Linux kavrion 0.1.0-kavrion #1 Kavrion 0.1.0 x86_64 GNU/Linux`;
  `hostnamectl` muestra `Operating System: Kavrion` y
  `Kernel: Linux 0.1.0-kavrion`; `/proc/sys/kernel/osrelease` es
  `0.1.0-kavrion`; el sysname sigue siendo `Linux`.
- En la VM instalada, `nmcli` muestra `lo`/`eth0` connected (externally),
  `eth0` `10.0.2.15/24`, ruta por defecto `10.0.2.2` y el usuario `x` uid 1000
  en `wheel/video/render/input/audio`; `polkit.service` falla en el perfil
  `core` mínimo (falta `polkitd`) y journal tiene limitaciones de ACL
  conocidas. Evidencia local (fuera de git, ignorada):
  `cache/live-test/install-test-serial.log`, `install-e2e.log`, `auto-e2e.log`,
  `install-target.qcow2`, `auto-target.qcow2` y `final4-serial.log`.
- Límites de la validación: `ping` falla por falta de sockets ICMP; el DNS
  externo no es verificable; LUKS/btrfs fuera del MVP; aviso `old-kernel` de
  systemd porque el número `0.1.0` es menor que el umbral base 5.14 (benigno);
  `polkit.service` falla en el perfil `core` mínimo por falta de `polkitd` y
  journal tiene limitaciones de ACL conocidas.
- `secureboot-smoke.py` y `tpm-smoke.py` validan Secure Boot y TPM2 en QEMU.

### 9.2 Pendiente


Pendientes obligatorios del propietario (cerrados el 2026-12-17):

1. Identidad del kernel corregida (`uname`/`hostnamectl` muestran Kavrion;
   sysname `Linux` se mantiene).
2. Tiempo de arranque reducido a ~28 s de pared (25.148 s de startup de
   systemd).
3. `xinstall` completado con validación (`validate.sh`), aprovisionamiento
   fatal y E2E de `core` y autoinstalación con `cidata`.

Otros pendientes:

- Construir la ISO real con `mkxiso` y validar `xinstall`
  interactivo/autoinstalación desde el medio en QEMU/OVMF; el perfil
  `mkarchiso` de `iso/` queda como legado.
- `makepkg` en chroot limpio y `source=()` desde el tarball de `xtask dist`.
- Probar el perfil `full`, escritorios y autoinstalación desde el medio.
- Secure Boot/TPM en hardware físico UEFI con claves propias.
- Integrar `xpm`/`xpkg` en `feature/kavrion-kernel` (commit/push autorizados)
  y publicar el repositorio `[x]` firmado con SBOM.
- E2E con repo firmado real y escritorios completos; aplicación automática del
  stage offline desde el live; generaciones completas (`xgen`) y capa opcional
  equisdots.

## 10. Próximos pasos

1. Cablear un `source=()` reproducible en el `PKGBUILD` que consuma el tarball
   de `xtask dist` y validarlo en chroot limpio.
2. Construir la ISO real con `mkxiso` y ejecutar la e2e interactiva y de
   autoinstalación desde el medio en VM.
3. Probar el perfil `full` y los escritorios (el repo offline solo tiene el
   conjunto `core`).
4. Integrar `xpm`/`xpkg` en `feature/kavrion-kernel` (commit/push autorizados)
   y publicar el repositorio `[x]` con SBOM.
5. Validar Secure Boot y TPM 2.0 en hardware físico; después la capa opcional
   equisdots.
