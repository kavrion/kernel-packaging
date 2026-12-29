# packaging — documentación técnica


> **Estado 2026-12-29 (corte de extracción/neutralización):** cambios
> commiteados y pusheados a `dev` (sin merge a `main`) en `abi-linux`, `core`, `drivers`, `fs`, `gfx`, `net`,
> `services` y `tests`, además de la documentación actualizada; workspace con
> 3067 tests (0 failed, 1 ignored), `fmt`/`clippy` (workspace all-targets,
> bare-metal default/`abi-linux` y UEFI `--features uefi,abi-linux`) OK, builds
> native-only y UEFI release OK, `cargo tree -p kernel` default sin
> `abi-linux`, `repos/packaging/tests/run.sh` OK y
> `repos/tests/userland/build.sh` gateado (default rc=2; explícito
> `KAVRION_ABI=linux` OK). Sin re-ejecutar QEMU/libvirt/E2E, ISO/`xtask image`/
> `mkxiso`/`xpm`/`xpkg`/`xpm-aur` en esta oleada; última pasada histórica de
> `mkxiso`: 785/786 (caso 629 preexistente).
>
> **Histórico 2026-12-25 (última ISO construida):** `final69`
> (`out/kavrion-live-final69/kavrion-2026.12.20-x86_64.iso`, 871.362.560 bytes,
> SHA-256 `bb7c9166efcc76690623df12dda4ddad0a54dc50f8584d3664b7c623cb87e038`,
> `SOURCE_DATE_EPOCH=1797724800`, systemd 263-1), reproducible en `final70`;
> `libvirt-live-smoke.py --phase all` (`live`, `auto` core e `installed`) y
> `ps2-tui-smoke.py` verdes. Incluye PS/2/VGA, SMP 10-16 vCPU, `O_NONBLOCK`
> (systemd 263), branding systemd sin punto de versión y consola GOP monocroma
> con ANSI/cursor/UTF-8. **Histórico 2026-12-22:** `final65` reproducible en
> `final66`, KBI/initramfs live (ISO9660 + SquashFS + loop + overlay,
> systemd-boot UEFI), libvirt en 13 min 25 s; la validación interactiva
> full/Hyprland con `final65` queda como histórica.
>
>


**Versión:** 0.11 · **Estado:** `kavrion-kernel` y `kavrion-kernel-policy`
empaquetables con `makepkg` y con `xpkg`; `tools/build-packages.sh` mantiene el
modo legado offline con repositorio local firmado
(`kavrion.db`/`.files`/`.sig`/`kavrion.pub`) con kernel, política,
`kavrion-scripts` y `xpm`/`xpkg`/`xpm-aur`. El flujo online es el
predeterminado en `xinstall` y en el ISO de producción: xpm usa solo repos
oficiales Arch `core`/`extra`/`multilib`, sin repo Kavrion local ni
`[[repo]] kavrion`, y el medio copia directamente
`kernel.efi`/`initramfs.cpio`, política, scripts, instalador y binarios
`xpm`/`xpkg`/`xpm-aur`. El instalador crea raíz ext4 **sin journal**
(`mkfs.ext4 -F -L kavrion-root -O ^has_journal`, verificado con `dumpe2fs`),
keyrings xpm/Arch con `gpgconf --kill all`, `/etc/xpm.conf` con
`alpm_hooks=false` + allowlist de scriptlets, UEFI + `systemd-boot` + KBI,
marca visible X + Kavrion (`os-release` `NAME/PRETTY_NAME="X"`, `ID=x`,
`ID_LIKE=arch`; `/etc/issue` `X (Kavrion) (\l)`; títulos
`X (Kavrion <version>)` y `X (Kavrion previous <version>)`; `/proc/version`
Kavrion y `uname -s` Linux por ABI), systemd/`systemd-udevd`/`libsystemd-*`
marcados `<version>-kavr`, `hwdb.bin` pre-generado con
`systemd-hwdb-update` y `archlinux-keyring-wkd-sync.timer` enmascarados, SDDM
Wayland/sesiones/XKB, GNOME/GDM, NetworkManager por defecto, virtualización con
red `default` de libvirt en autostart y desmontaje limpio con reintentos
(`umount -Rl` solo último recurso). Los escritorios
`none`/`sway`/`hyprland`/`niri`/`kde`/`gnome` separan listas oficiales y
`.aur` (con `xpm-aur` obligatorio como usuario normal, `--jobs 1` bajo 12 GiB;
`xpm-makepkg` jobs por memoria según `XPM_BUILD_JOBS`). `x kernel sync` verifica
el KBI antes de cambiar el default, conserva `current`/backup/fallback y
soporta `--stage` offline; `x kernel rollback` y `x update` completan el ciclo.
Validación vigente (2026-12-29): `repos/packaging/tests/run.sh` OK; en el
workspace pasan los 3067 tests (0 failed, 1 ignored), `fmt`/`clippy` (workspace
all-targets, bare-metal default/`abi-linux` y UEFI `--features uefi,abi-linux`)
y builds native-only/UEFI release OK, `cargo tree -p kernel` default sin
`abi-linux`, y `repos/tests/userland/build.sh` está gateado (default rc=2;
explícito `KAVRION_ABI=linux` OK). No se re-ejecutaron QEMU/libvirt/E2E, builds
de ISO, `xtask image`, `mkxiso`, `xpm`/`xpkg`/`xpm-aur` en esta oleada; la
última pasada histórica de `mkxiso` dio 785/786 (fallo preexistente del caso
629). Histórico 2026-12-25: `tests/run.sh` OK
(252 checks `ok -`, shellcheck y guards), `mkxiso` 786/786, `xpm` 564, `xpkg`
335 y `xpm-aur` 83; última ISO construida reproducible
(`out/kavrion-live-final69/kavrion-2026.12.20-x86_64.iso`, SHA-256
`bb7c9166efcc76690623df12dda4ddad0a54dc50f8584d3664b7c623cb87e038`,
`SOURCE_DATE_EPOCH=1797724800`, systemd 263-1) en
`out/kavrion-live-final70/`; libvirt `--phase all` (`live`, `auto` core e
`installed`) verde y `ps2-tui-smoke.py` completando el configurador con teclado
PS/2/VGA. Histórico 2026-12-22: ISO `final65` reproducible en
`out/kavrion-live-final66/`, libvirt en 13 min 25 s, `KAVRION_INSTALL_DONE`,
`post-install validation passed`, login `x`/`kavrion`, `/proc/version` Kavrion,
`os-release` X y `Startup finished` ~2,3-3,6 s en live. El generador oficial de
ISO es `mkxiso` (`mkxiso/profile` online, `mkxiso/profile-full` Hyprland);
`iso/` (`mkarchiso`) queda legado. Secure Boot en QEMU con claves propias y
TPM2 con `swtpm`/`tpm-crb` verificados; hardware físico pendiente.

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
por `initramfs/build.sh`. El build fija `umask 0022`, `LC_ALL=C.UTF-8`,
`TZ=UTC`, `-fno-ident`, `-ffile-prefix-map="$here"=/build`,
`-Wl,--build-id=none`, copia `init` con mtime 0 y empaqueta con
`cpio -o -H newc -R 0:0 --reproducible --quiet` (salida `init` +
`initramfs.cpio` newc reproducible, ~13 KiB). `tests/run.sh` ejecuta un doble
build y exige `init` e `initramfs.cpio` idénticos, uid/gid/mtime 0 en el cpio
y ausencia de la ruta fuente en `init`. Flujo:

1. Monta `/proc` y lee `/proc/cmdline` (poblado por el kernel desde
   `BootInfo.cmdline`).
2. Resuelve `root=`: `/dev/...`, `UUID=...`/`LABEL=...` comparando el
   superbloque ext4 de los nodos `DT_BLK` de `/dev`, o escaneo de dispositivos
   ext4 buscando el `init` solicitado (`root=auto` o sin `root=`). No abre
   nodos de caracteres (evita bloquearse en consola).
3. Desmonta el montaje RO automático de `/mnt`, monta la raíz ext4 en RW y
   monta proc, sysfs, cgroup2, devtmpfs, devpts y tmpfs con datos explícitos:
   `/dev/shm` con `mode=1777` y `/run` con `mode=0755`. El servicio neutral
   `tmpfs` usa por defecto `mode=0755`; el perfil Linux inyecta `mode=1777`
   desde `abi-linux/src/dispatch/fs/mount.rs` cuando falta `mode=`, y `init`
   pasa ambos modos explícitos para que `/run` no quede sticky world-writable.
4. Copia `/etc/resolv.conf` desde el initramfs a `/mnt/etc/resolv.conf` antes
   del chroot/exec de systemd; si el archivo del initramfs no existe, no pisa
   el del sistema.
5. `chroot /mnt`, `chdir("/")` y `execve` de `/usr/lib/systemd/systemd` (o del
   `init=` indicado) con `SYSTEMD_LOG_LEVEL=info` y sin
   `SYSTEMD_LOG_TARGET=console` ni `--log-target=console`, para que systemd
   use su target por defecto y sus mensajes queden en el journal; se pasa
   `--show-status=yes` para conservar el estado de arranque en consola. El
   `argv` termina en `NULL`; la falta de terminador anterior causaba
   `execve rc=-14` al crecer el binario. El kernel expone
   `/dev/kmsg`/`syslog(2)` y `journalctl -k` funciona en la validación actual.

El stub UEFI lee `LoadOptions` de `LoadedImage`, acepta UTF-16LE de UEFI o
bytes ASCII, lo limita a 512 bytes, lo copia al heap estático antes de
`ExitBootServices` y lo entrega en `BootInfo.cmdline`;
`repos/kernel/src/init.rs` lo registra en el backend de procesos y se publica
en `/proc/cmdline`. `cargo xtask uefi` compila el stub con
`--features uefi,abi-linux` (perfil Arch-compat: `kernel-services` + `abi-linux`
+ `kernel`); el `kernel` por defecto es native-only y el paquete opcional
`kavrion-abi-linux` (manifiesto `abi-linux.toml` + `PKGBUILD`) vive en
`repos/abi-linux`.

### 2.3 Build

`PKGBUILD` acepta dos fuentes:

1. `kernel.efi` e `initramfs.cpio` en el directorio del `PKGBUILD` (artefactos
   prebuilt).
2. `KAVRION_WORKSPACE` o el workspace detectado en `../..`: ejecuta
   `cargo xtask uefi --release --offline`, copia
   `target/x86_64-unknown-uefi/release/kernel-uefi.efi` y ejecuta
   `initramfs/build.sh` para generar `initramfs.cpio`.

`tools/build-packages.sh` implementa el **modo legado offline**
(`KAVRION_ONLINE=0`): prepara `artifacts/` y construye el `.xp` de
`kavrion-kernel` con `xpkg kavrion kernel --artifacts ... --outdir ...
--release <pkgrel>`, y construye con `xpkg build` los `.xp` de
`kavrion-kernel-policy`, `kavrion-scripts`, `xpm`, `xpkg` y `xpm-aur`; importa
además los extras AUR de Hyprland (`quickshell-git`, `swayosd-git`,
`bibata-cursor-theme`, `mpvpaper`, `networkmanager-dmenu-git`) desde paquetes
Arch prebuilt si están en `KAVRION_AUR_PREBUILT_DIR`, `cache/aur-packages`,
`~/.cache/xpm-aur/packages` o `/var/cache/pacman/pkg`, y después copia los
`.xp` al directorio del repositorio y ejecuta `xpkg repo-add kavrion.db <pkg>`
por paquete. El ISO online de producción no usa `.xp` ni repo local:
`scripts/build-iso-online.sh` compila `xpm`/`xpkg`/`xpm-aur`, y el medio copia
kernel, scripts, instalador y binarios directamente al target.
`xpkg` usa extensiones GNU long-name para rutas largas (QML de Quickshell).
`xpm-aur` se empaqueta desde `XPM_AUR_BIN`,
`repos/xpm-aur/target/release/xpm-aur` o `cache/xpm/xpm-aur/bin/xpm-aur`
(`0.1.4-7`) y declara `xpm>=0.1.0-30`, `git`, `xz`, `gcc-libs` y
`arch-install-scripts`, con `base-devel`/`pacman` opcionales. El instalador lo
trata como herramienta obligatoria y valida `/usr/bin/xpm-aur` y
`xpm-aur --version`; `xfetch-core-bin`/`xtop-bin` son opcionales (modo `auto`
por defecto con rutas prebuilt/offline y online). En AUR, `xpm-aur` usa
`--jobs 1` bajo 12 GiB de RAM; `xpm-makepkg` elige jobs de build según memoria
(`XPM_BUILD_JOBS` override; 1 bajo 10 GiB, `min(CPU,4)` bajo 16 GiB,
`min(CPU,8)` resto) y exporta `MAKEFLAGS`, `CARGO_BUILD_JOBS` y
`CMAKE_BUILD_PARALLEL_LEVEL`. `xpm sync` exige
`<repo>.db`/`<repo>.files`, por lo que la base debe llamarse `kavrion.db` (no
`kavrion.db.tar.zst`) y los `.xp` deben estar junto a ella.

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
  `loader/entries/kavrion.conf` con título `X (Kavrion <version>)` y
  `loader/entries/kavrion-previous.conf` con
  `X (Kavrion previous <version>)` (`validate.sh` rechaza títulos con
  Linux/Arch), guarda `kavrion.conf.bak`/`loader.conf.bak`, conserva el KBI
  anterior; crea/repair `current`, normaliza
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
  versionan y se guardan fuera de los repositorios.
- No hay post-hook de firma ni instalación automática de claves. Se firma el
  KBI completo (PE con initramfs embebido); el paquete no toca claves.
- `tests/sb-sign-test.sh` valida sintaxis, argumentos, `keygen`, firma a
  `--output`, rechazo de `--output` igual a la entrada, `--in-place` atómico y
  verificación con un PE mínimo; se omite con aviso si faltan
  `sbsign`/`sbverify`/`openssl`.

### 4.2 Secure Boot en QEMU (verificado 2026-12-15)

- `repos/tests/qemu/secureboot-smoke.py [ESP]` genera claves
  desechables PK/KEK/db, crea un `OVMF_VARS` propio con
  `virt-fw-vars --set-pk ... --add-kek ... --add-db ... --sb` a partir de
  `OVMF_VARS.4m.fd`, y arranca con `OVMF_CODE.secboot.4m.fd`.
- Comprobaciones: `sbverify` rechaza el PE sin firmar y acepta el firmado;
  arranque negativo rechazado por el firmware sin llegar al kernel; arranque
  positivo del PE firmado hasta `kernel-uefi: start`, `kernel: boot ok`,
  `kernel: entering userland` y `kernel> `; arranque opcional del KBI firmado
  con initramfs embebido (`initrd: embedded size=`).
- Logs locales de laboratorio bajo `cache/sb/logs/` (no versionados).
  Salida del smoke: `SKIP` (0) si faltan herramientas/firmware (`SB_STRICT=1`
  devuelve 2), fallo (1) ante ESP ausente o comprobación incorrecta.
- Hardware físico UEFI con Secure Boot queda pendiente de la fase física.

### 4.3 TPM 2.0

- El kernel implementa ACPI `TPM2`, CRB por polling, `GetCapability`,
  `PCR_Read`/`PCR_Extend` SHA-256 en PCR 16, `/dev/tpm0` (`10:224`) y
  `/sys/class/tpm/tpm0` (`dev=10:224`, `tpm_version_major=2`).
- `repos/tests/qemu/tpm-smoke.py [ESP]` arranca con `swtpm` y
  `tpm-crb`, verifica que el arranque no regresa, comprueba la tabla ACPI
  `TPM2` CRB (`revision=4`, `control_address=0xfed40040`, `start_method=7`),
  la actividad TPM2 de OVMF/de `swtpm` (incluido `PCR_Extend`) y la presencia
  del TPM del kernel (`/dev/tpm0`, `/sys/class/tpm/tpm0`, medición PCR 16).
- Límites actuales: TIS/TPM 1.2, `/dev/tpmrm0`, log de eventos TCG2 y sellado
  LUKS/atestación no están implementados; detalle en
  [tpm2-diseno.md](tpm2-diseno.md). Hardware físico pendiente.

## 5. Integración con xpm

- xpm es el gestor oficial; no se adopta pacman como backend de instalación.
- xpm lee ALPM (`core`/`extra`/`multilib`: `core.db`, `extra.db`, paquetes y
  firmas) de repos oficiales Arch; en el modo legado offline añade el
  repositorio local `kavrion` (`.xp` + `kavrion.db`), mientras que en online no
  hay repo Kavrion y los activos se copian directamente al target.
- La política se aplica antes de resolver (peticiones explícitas), después del
  plan (candidatos) y en la transacción (hooks/scriptlets/acciones).
- xpm filtra los candidatos bloqueados antes del resolver para que `linux`
  no desplace a `kavrion-kernel` por nombre; el proveedor sigue disponible vía
  `provides`.
- Un paquete Arch con `depends=('linux')` se resuelve con `kavrion-kernel`.
- `xpm -S linux` falla con un mensaje claro; `--force` lo permite y lo
  registra.
- El instalador usa `XPM_KAVRION=0` durante la instalación para no depender del
  `x` del live al copiar o instalar el kernel; tras escribir
  `/etc/kavrion/profile=kavrion` el sistema instalado activa la política.

## 6. Repositorio local y release

- `tools/build-packages.sh` construye los `.xp` y el repositorio local con
  `kavrion.db`/`kavrion.files` para el modo legado offline (`KAVRION_ONLINE=0`);
  `xpm sync` lo consume por `file://`. En el modo online por defecto no hay
  repo Kavrion local: `xinstall` copia `kernel.efi`, `initramfs.cpio`,
  política, scripts, instalador y binarios directamente, y el `/etc/xpm.conf`
  del target apunta solo a repos oficiales Arch (sin `[[repo]] kavrion` ni
  `/var/lib/kavrion/repo`).
- En legado, el instalador copia el repositorio local al target
  (`/var/lib/kavrion/repo`) si ocupa <=512 MiB, salvo `KAVRION_COPY_REPO=0`
  explícito (avisa si no se copia), y escribe `/etc/xpm.conf` apuntando a él
  junto a los repos Arch.
- Diseño previsto para `[x]`, sin automatización todavía: publicación firmada
  de kernel, política, scripts y módulos; SBOM; `SHA256SUMS`; claves de firma
  separadas de la marca X; rotación documentada.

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

- `scripts/` porta el aprovisionamiento de X/equislinux a Kavrion: CLI `x`,
  fases root/user, `x kernel sync`, `scripts/tools/hyprland-install.sh` (clona
  `equisdots/dots` upstream y ejecuta `dots install`; no hay snapshot
  vendorizado en el repositorio) y `scripts/install/user-seed.sh` para los
  overrides de usuario (teclado/XWayland, locale, Sway/Niri).
- `installer/` porta `xinstall`: configurador de texto con `gum` o fallback
  (`ui.sh`), autoinstalación desde `cidata` (`KAVRION_AUTO=1` o
  `kavrion.auto=1`/`xauto=1`; falla de forma no cero si falta `cidata` o el
  JSON, lee WiFi del JSON, carga `ui.sh`, exporta `X_AUTO=1` antes de la red y
  sanea la cmdline con `sanitize_cmdline` en debug), GPT con ESP FAT32 (2 GiB
  auto o manual 4/6/8/10 GiB) y raíz ext4 **sin journal**
  (`mkfs.ext4 -F -L kavrion-root -O ^has_journal`, verificado con `dumpe2fs`;
  dualboot valida hueco libre, reutiliza ESP y conserva `BOOTX64.EFI`),
  instalación online por defecto (xpm solo con repos oficiales Arch y activos
  Kavrion copiados directamente, sin repo local) o legado offline
  (`KAVRION_ONLINE=0`, repo local firmado), aprovisionamiento y arranque
  `systemd-boot` + KBI. Los perfiles son `core`/`full`, con escritorios
  `none`/`sway`/`hyprland`/`niri`/`kde`/`gnome`, paquetes extra,
  `virtualization.x86_64` (qemu-desktop, qemu-system-aarch64, edk2-ovmf,
  edk2-aarch64, virt-manager, swtpm, dmidecode, etc., con red `default` de
  libvirt en autostart) y NetworkManager habilitado por defecto con drop-in
  DNS y opt-out por JSON/`KAVRION_ENABLE_NETWORKMANAGER=0`. `xpm-aur` es
  obligatorio; AUR de escritorio como usuario normal con prebuilt
  offline/legado, `--jobs 1` bajo 12 GiB y `xpm-makepkg` jobs según memoria
  (`XPM_BUILD_JOBS` override; 1 bajo 10 GiB, `min(CPU,4)` bajo 16 GiB,
  `min(CPU,8)` resto; exporta `MAKEFLAGS`, `CARGO_BUILD_JOBS` y
  `CMAKE_BUILD_PARALLEL_LEVEL`); 8 GiB libres antes de AUR de escritorio y
  4 GiB antes de AUR tools. El configurador excluye el medio live, valida raíz
  mínima (10 GiB base, +5 `full`, +15 escritorio, +6 virtualización), aborta
  sin JSON en cancelación/EOF y deja el log en `/tmp/kavrion-install.log`.
- `install.sh` aplica la marca visible X + Kavrion: `NAME="X"`,
  `PRETTY_NAME="X"`, `ID=x`, `ID_LIKE=arch` en `/etc/os-release` y
  `/usr/lib/os-release`; `/etc/issue` `X (Kavrion) (\l)`; `bootctl` con
  descripción `X`; títulos `X (Kavrion <version>)` y
  `X (Kavrion previous <version>)` (`validate.sh` rechaza títulos con
  Linux/Arch); `/proc/version` instalado
  `Kavrion version 0.1.0-kavrion (Kavrion) #1 Kavrion 0.1.0`; `uname -s`
  sigue siendo `Linux` por ABI. Elimina el generador `10-arch`, enmascara
  `archlinux-keyring-wkd-sync.timer`, marca `systemd`, `systemd-udevd`,
  `libsystemd-shared-*` y `libsystemd-core-*` (`<num>-arch` -> `<num>-kavr`) y
  aplica `Detected machine type`, pre-genera/copia `hwdb.bin`, enmascara
  `systemd-hwdb-update.service`, habilita `getty@tty1`, deshabilita
  `serial-getty@ttyS0`, ejecuta `systemd-update-done` tras `touch /usr` para
  sellar `/etc/.updated` y `/var/.updated`, escribe el drop-in DNS de
  NetworkManager, prepara keyrings xpm/Arch (`gpgconf --kill all`), escribe
  SDDM Wayland/sesiones/XKB (`installer/desktop.sh`) o GDM con GNOME y, con
  `alpm_hooks=false`, ejecuta finalizers de caché (`glib-compile-schemas`,
  iconos, mime, gdk-pixbuf, fuentes). Los fallos de aprovisionamiento y
  validación son fatales: `validate.sh` valida paquetes, ejecutables, usuario,
  servicios, red, branding X y systemd, bootloader/KBI, initramfs de fallback,
  virtualización y (con `desktop=hyprland`) Quickshell, SDK de plugin
  desplegado por upstream (`core/sdk`), `plugins-registry.json`, wallpaper/caché
  `current_wallpaper.png`, override `user-input.lua` con `QT_QUICK_BACKEND` y
  blur software, XWayland, swayosd enmascarado, Bibata, mpvpaper,
  networkmanager-dmenu, portales y unidades de sesión; `install.sh` muere con
  `post-install validation failed` antes de `KAVRION_INSTALL_DONE`. El
  desmontaje limpio usa `mount --make-rprivate /`, pseudo-montajes frescos sin
  `rbind` de `/sys`/`/dev`/`/proc`, `gpgconf --kill all` para ambos keyrings,
  `stop_target_processes` sobre root/cwd/exe/fd/maps/cmdline bajo `/mnt` y
  `unmount_target` con reintentos y diagnóstico de holders; `umount -Rl` es
  solo último recurso tras 10 reintentos (no usado en E2E). Sin
  instrumentación de debug en `install.sh`.
- Restricciones: solo UEFI, raíz ext4 sin journal, sin LUKS/btrfs y sin
  módulos Linux/DKMS. El escritorio Wayland se instala con paquetes xpm y el
  perfil Hyprland despliega equisdots desde `equisdots/dots` upstream mediante
  `scripts/tools/hyprland-install.sh`; la capa equisdots separada como
  paquetes/perfil/sesión independiente queda como opción futura.
- ISO: generador oficial `mkxiso` con perfiles `mkxiso/profile` (online) y
  `mkxiso/profile-full` (Hyprland); `scripts/build-iso-online.sh` construye el
  ISO online sin `.xp` ni repo local con activos directos. Última ISO construida
  (2026-12-25; no re-ejecutada en la oleada 2026-12-29):
  `out/kavrion-live-final69/kavrion-2026.12.20-x86_64.iso`, SHA-256
  `bb7c9166efcc76690623df12dda4ddad0a54dc50f8584d3664b7c623cb87e038`,
  reproducible bit a bit con `SOURCE_DATE_EPOCH=1797724800` en
  `out/kavrion-live-final70/`. Histórico 2026-12-22:
  `out/kavrion-live-final65/kavrion-2026.12.20-x86_64.iso`, SHA-256
  `616997ff3358909a37fbee90251b6f1ecc8ce667f5e96a9510e171d2924cb665`,
  reproducible bit a bit en `out/kavrion-live-final66/`. El live arranca con
  KBI/initramfs live de Kavrion (ISO9660 + SquashFS + loop + overlay,
  systemd-boot UEFI), sin kernel Arch ni `quiet`; el instalador usa
  `parallel_downloads = 32` y la extracción regular de `xpm` amortigua con
  `BufWriter` de 1 MiB (`XPM_EXTRACT_WORKERS=1`). El perfil `iso/`
  (`mkarchiso`) queda **legado**: `build-iso.sh` avisa, usa
  firmas requeridas (sin `never`), verifica `kavrion.db`/`.files` y >=6 `.xp` y
  ejecuta `mkarchiso`; conserva `.bash_profile`/`.zlogin`, autologin de
  `getty@tty1` y script de automatización.
- Rollback básico cubierto por `x kernel rollback` (versión instalada + KBI
  verificado + fallback/backup); staging offline (`x kernel sync --stage` +
  `PENDING`) y preflight de `x update` implementados. Quedan pendientes la
  aplicación automática del stage al arrancar el live, las generaciones
  completas (`xgen`) y la publicación `[x]` firmada.

## 9. Testing

### 9.1 Hoy

- `bash tests/run.sh`: sintaxis de `PKGBUILD`, initramfs, scripts, instalador
  (incluidos `validate.sh`, `xpm_conf.sh`, `desktop.sh`, `guard.sh`,
  `network.sh`, `configurator.sh`, `autoinstall.sh`, `ui.sh`), tools e ISO
  legado; compilación del initramfs con doble build reproducible (binarios y
  cpio idénticos, uid/gid/mtime 0, sin ruta fuente), ELF estático y datos de
  montaje; guardas upstream-only de Hyprland (sin snapshot `scripts/config` y
  con `equisdots/dots`); `kernel-sync-test.sh` (KBI verificado,
  `.kavrion`, entrada `systemd-boot`, idempotencia, backup/fallback, `--stage`,
  fallo sin cambiar default, segunda versión y `x kernel rollback`);
  `installer-test.sh` (plan `X_DRY=1`, NetworkManager por defecto/opt-out/JSON,
  JSON con `jq`, rechazos de pacman/LUKS, listas oficiales vs `.aur`,
  `xpm.conf` firmado instalación/target/offline, helpers SDDM/sesiones/XKB,
  provisioning de usuario, configurador interactivo/EOF/cancelación/wipe/
  dualboot/espacio libre/extras, ESP manual, brand X, systemd branding, ext4
  sin journal, desmontaje limpio, título sin Linux/Arch, keyrings, AUR/online
  y guardas de kernel/ISO legado); esquema, sha256, metadatos, guardas,
  `shellcheck -S warning` y `sb-sign-test.sh`. Validación vigente (2026-12-29):
  `repos/packaging/tests/run.sh` OK; en el workspace pasan los 3067 tests
  (0 failed, 1 ignored), `fmt`/`clippy` host, bare-metal y UEFI OK, builds
  native-only/UEFI release OK, `cargo tree` default sin `abi-linux` y
  `repos/tests/userland/build.sh` gateado; sin re-ejecutar
  QEMU/libvirt/E2E/ISO/`xtask image`/`mkxiso`/`xpm`/`xpkg`/`xpm-aur` en la
  oleada. Histórico 2026-12-25: OK (252 checks `ok -`, shellcheck y guards).
- Histórico 2026-12-25: `mkxiso` 786/786 (pasada posterior: 785/786, caso
  629), `xpm` 564, `xpkg` 335 y `xpm-aur` 83; última ISO `final69` (SHA-256
  `bb7c9166efcc76690623df12dda4ddad0a54dc50f8584d3664b7c623cb87e038`,
  reproducible en `final70`), libvirt `--phase all` y `ps2-tui-smoke.py` con
  evidencia en `.local/tmp/final69-all/`. Histórico 2026-12-22: `final65`
  reproducible en `final66`, libvirt en 13 min 25 s, identidad X + Kavrion y
  `Startup finished` ~2,3-3,6 s. Logs/artefactos locales no versionados.
- **Histórico 2026-12-17:** E2E offline `core` con repo Arch offline y repo
  Kavrion local (210 paquetes consultables, 36 obligatorios), autoinstalación
  con `cidata` en 58 s y arranque ~28 s
  (`Startup finished in 250ms (kernel) + 24.897s (userspace) = 25.148s`);
  superado por la validación online actual.
- `tools/build-packages.sh` (modo legado offline): construye los 6 `.xp` base
  (más extras AUR prebuilt si existen), el repositorio local y, con
  `KAVRION_REPO_SIGN_KEY`, las firmas (`*.sig`) y `kavrion.pub`; también usa
  `CARGO_TARGET_DIR`. La build local de tools depende de los checkouts
  `repos/xpm`, `repos/xpkg` y `repos/xpm-aur`. `xpm` sincroniza el repositorio
  local legado y resuelve/instala `kavrion-kernel`, `kavrion-kernel-policy` y
  `kavrion-scripts` (instalación local en root temporal; el root real lo hace
  `install.sh`).
- Límites de la validación: LUKS/btrfs fuera del MVP; ISO9660, SquashFS,
  loop y overlay implementados y usados por el live Kavrion; aviso `old-kernel`
  de systemd porque `0.1.0` es menor que el umbral base 5.14 (benigno);
  `polkit.service` falla en el perfil `core` mínimo por falta de `polkitd`; en
  la VM `full`/Hyprland `systemd` queda `degraded` solo por
  `power-profiles-daemon`; el E2E interactivo full/Hyprland y el login gráfico
  SDDM con `final65` quedan como históricos; quedan pendientes el release
  firmado y el hardware físico UEFI/Secure Boot/TPM.
- `secureboot-smoke.py` y `tpm-smoke.py` validan Secure Boot y TPM2 en QEMU.

### 9.2 Pendiente

Pendientes obligatorios del propietario (cerrados el 2026-12-17):

1. Identidad del kernel corregida (`uname`/`hostnamectl` muestran Kavrion;
   sysname `Linux` se mantiene).
2. Tiempo de arranque reducido a ~28 s de pared (25.148 s de startup de
   systemd en aquella validación).
3. `xinstall` completado con validación (`validate.sh`), aprovisionamiento
   fatal y E2E de `core` y autoinstalación con `cidata`.

Cerrados el 2026-12-22:

1. Live Kavrion real (ISO9660/SquashFS/loop + initramfs live + UEFI KBI) con
   ISO online reproducible bit a bit (`out/kavrion-live-final65/` y
   `out/kavrion-live-final66/`) y validada en libvirt (`live`, `auto` core,
   `installed`).
2. Autoinstalación `core` reducida de ~24 min a ~12 min 20 s con extracción regular
   `BufWriter` de 1 MiB en `xpm` y `parallel_downloads = 32`.
3. Perfil `full`/Hyprland validado históricamente con el live Kavrion
   (`final65`; paquetes/AUR, login gráfico SDDM con contraseña y autologin;
   Hyprland 0.57.2 + Quickshell; wrapper de 3 h agotado en `x setup --user`,
   finalización manual).

Otros pendientes:

- `makepkg` en chroot limpio y `source=()` desde el tarball de `xtask dist`.
- Publicar la release firmada de `[x]` con SBOM (kernel, política, scripts,
  módulos y herramientas).
- Validar Secure Boot/TPM en hardware físico UEFI con claves propias.
- Repetir el E2E interactivo full/Hyprland con el live actual (la validación
  con `final65` es histórica).
- Aplicación automática del stage offline desde el live y generaciones
  completas (`xgen`); capa opcional equisdots separada si se distribuye fuera
  del perfil `full`/Hyprland (el despliegue actual usa `equisdots/dots`
  upstream, sin snapshot vendorizado).

## 10. Próximos pasos

1. Cablear un `source=()` reproducible en el `PKGBUILD` que consuma el tarball
   de `xtask dist` y validarlo en chroot limpio.
2. Publicar la release firmada de `[x]` con SBOM.
3. Validar Secure Boot y TPM 2.0 en hardware físico UEFI.
4. Repetir el E2E interactivo full/Hyprland y el login gráfico SDDM con el live
   actual (la validación con `final65` es histórica).
5. Aplicación automática del stage offline desde el live, generaciones
   completas (`xgen`) y capa opcional equisdots separada.
