# kernel-packaging — documentación

Esta carpeta documenta el empaquetado Arch/Kavrion del kernel: recetas
`kavrion-kernel` y `kavrion-kernel-policy`, initramfs oficial, CLI de
aprovisionamiento `kavrion-scripts`, instalador `xinstall`, perfil ISO y firma
Secure Boot. Este repositorio **no es un crate**: no tiene `Cargo.toml`, no se
compila con `cargo` y no contiene código de kernel.

## Estado actual

- [`../PKGBUILD`](../PKGBUILD) empaqueta `kavrion-kernel` desde `cargo xtask
  uefi --release` + `initramfs/build.sh` o desde `kernel.efi`/`initramfs.cpio`
  locales. El initramfs oficial es un `/init` freestanding que resuelve
  `root=`/UUID/LABEL o escanea ext4 y arranca systemd; copia
  `/etc/resolv.conf` desde el initramfs a `/mnt/etc/resolv.conf` antes del
  chroot (si no existe el archivo del initramfs no pisa el del sistema) y usa
  un `argv` de 3 entradas con `NULL` final (la falta de terminador causaba
  `execve rc=-14`).
- El paquete provee `linux`, conflictúa/reemplaza kernels Arch y instala en
  `/usr/lib/kavrion/kernel/`; **no** instala un `vmlinuz` Linux, no usa
  `/usr/lib/modules/<uname -r>/` y no ejecuta `mkinitcpio`/`depmod`.
- [`../policy/XBUILD`](../policy/XBUILD) y [`../policy/PKGBUILD`](../policy/PKGBUILD)
  empaquetan `kavrion-kernel-policy` (datos TOML, sin código).
- [`../scripts/XBUILD`](../scripts/XBUILD) empaqueta `kavrion-scripts` (CLI
  `x` con `setup`, `kernel sync|list|rollback`, `info`, `update`; fases de
  aprovisionamiento y scripts de `xinstall`).
- [`../tools/build-packages.sh`](../tools/build-packages.sh) construye con
  `xpkg` los 6 `.xp` base (kernel, política, scripts, `xpm`, `xpkg`, `xpm-aur`),
  importa los 5 extras AUR de Hyprland desde paquetes prebuilt si están en
  caché y crea el repositorio local `kavrion.db`/`kavrion.files` para xpm. Con
  `KAVRION_REPO_SIGN_KEY` firma paquetes, bases e historia (`repo-add --sign`),
  publica `kavrion.pub` y exige que no falte ninguna firma;
  `KAVRION_REQUIRE_SIGNED_REPO=1` hace fatal la falta de clave. Respeta
  `CARGO_TARGET_DIR`. `xpm-aur` declara `xpm>=0.1.0-30`, `git`, `xz`,
  `gcc-libs` y `arch-install-scripts`, con `base-devel`/`pacman` opcionales.
- [`../installer/`](../installer/) contiene `xinstall` adaptado a Kavrion:
  UEFI + GPT (ESP FAT32 + raíz ext4), xpm con mirrors oficiales de Arch + repo
  Kavrion firmado (`sig_level=required`), keyrings xpm/Arch,
  `/etc/xpm.conf` con `alpm_hooks=false`/`scriptlet_allowlist`, listas
  oficiales vs `.aur` (estas con `xpm-aur` como usuario normal y fallback
  offline a `.xp` firmados), aprovisionamiento con `x`, y arranque
  `systemd-boot` + KBI. `install.sh` aplica branding Kavrion
  (`/etc/os-release`, `/usr/lib/os-release`, `/etc/issue`), elimina `10-arch`,
  enmascara `archlinux-keyring-wkd-sync.timer`, marca systemd como
  `<version>-kavr` de forma agnóstica a la versión y aplica
  `Detected machine type`, pre-genera/copia `hwdb.bin`, enmascara
  `systemd-hwdb-update.service`, habilita `getty@tty1`, deshabilita
  `serial-getty@ttyS0`, escribe `/etc/NetworkManager/conf.d/10-kavrion-dns.conf`
  y configura SDDM Wayland/sesiones/XKB desde `KEYMAP` (`installer/desktop.sh`,
  `installer/xpm_conf.sh`). NetworkManager queda habilitado por defecto y se
  desactiva con `"networkmanager":"no"` en el JSON o
  `KAVRION_ENABLE_NETWORKMANAGER=0`. Instala `xpm-aur` como herramienta
  obligatoria y, si la red/AUR está disponible, instala `xfetch-core-bin` y
  `xtop-bin` con `xpm-aur` como usuario normal (aviso claro y no fatal por
  defecto; `X_AUR_XFETCH`/`X_AUR_XTOP` cambian los paquetes,
  `X_AUR_TOOLS=0` lo omite y `KAVRION_AUR_TOOLS_STRICT=1` lo hace fatal).
  Los fallos de aprovisionamiento son fatales y `installer/validate.sh`
  valida el target antes de `KAVRION_INSTALL_DONE`. Los perfiles de paquetes
  son `core`/`full` con escritorios `sway`/`hyprland`/`niri`/`kde`/`gnome` y
  virtualización opcional; la autoinstalación acepta `KAVRION_AUTO=1` o
  `kavrion.auto=1`/`xauto=1` y un disco `cidata`.
- [`../iso/`](../iso/) contiene el perfil `mkarchiso` **legado** y
  `build-iso.sh` (marcado legado; el generador oficial es `mkxiso`) con
  `.bash_profile`/`.zlogin`, autologin en `getty@tty1` y verificación del repo
  (`kavrion.db`/`.files` y al menos 6 `.xp`); su `/etc/xpm.conf` live usa
  firmas requeridas. La ISO real de release con `mkxiso` sigue pendiente.
- [`../tests/run.sh`](../tests/run.sh) valida sintaxis (incluidos
  `installer/validate.sh`, `xpm_conf.sh` y `desktop.sh`), compila el initramfs,
  ejecuta `kernel-sync-test.sh` (KBI, staging, fallback/backup y rollback) y
  `installer-test.sh` (NetworkManager, listas oficiales vs `.aur`, xpm.conf
  firmado, helpers SDDM/sesiones/XKB, provisioning usuario, kernel/ISO legado),
  valida el esquema TOML, el sha256, metadatos, `shellcheck` y guardas de
  layout.
- Validación local: `cargo test --workspace`, `cargo fmt --check` y
  `cargo clippy` (host y UEFI) OK; `tests/run.sh` OK. E2E QEMU/OVMF offline del
  perfil `core` (2026-12-17): instalación con validación (210 paquetes
  consultables, 36 obligatorios), NetworkManager habilitado y conectado,
  `KAVRION_INSTALL_DONE`; autoinstalación con `cidata` ext4 (`/dev/vdc`,
  `x-install.env`) en 58 s. El disco arranca en ~28 s de pared desde el
  lanzamiento de QEMU (`Startup finished in 250ms (kernel) + 24.897s
  (userspace) = 25.148s`, antes ~41 s) con identidad
  `Linux kavrion 0.1.0-kavrion #1 Kavrion 0.1.0 x86_64 GNU/Linux`
  (`hostnamectl`: `Operating System: Kavrion`, `Kernel: Linux 0.1.0-kavrion`;
  sysname Linux). En la VM, `nmcli` muestra `lo`/`eth0` connected (externally),
  `eth0` `10.0.2.15/24`, ruta por defecto `10.0.2.2` y el usuario `x` uid 1000
  en `wheel/video/render/input/audio`; `polkit.service` falla en el perfil
  `core` mínimo (falta `polkitd`) y journal tiene limitaciones de ACL
  conocidas. Evidencia local (fuera de git, ignorada):
  `cache/live-test/install-test-serial.log`, `install-e2e.log`, `auto-e2e.log`,
  `install-target.qcow2`, `auto-target.qcow2` y `final4-serial.log`. Límites:
  `ping` falla por falta de sockets ICMP, DNS externo no verificable,
  LUKS/btrfs fuera del MVP y aviso `old-kernel` de systemd porque el número
  `0.1.0` es menor que el umbral base 5.14 (benigno).
- [`../kernel.preset`](../kernel.preset) y [`../uki.conf`](../uki.conf) quedan
  marcados como LEGADO/NO SOPORTADO (mkinitcpio/UKI); el flujo actual es
  `x kernel sync` (KBI).
- [`../sb-sign.sh`](../sb-sign.sh) tiene subcomandos `keygen`, `sign` y
  `verify`; firma con `sbsign`, verifica con `sbverify`, exige `--output` o
  `--in-place` explícito y no modifica la entrada sin permiso.
- Secure Boot en QEMU con claves propias verificado el 2026-12-15 mediante
  `repos/kernel-tests/qemu/secureboot-smoke.py`: rechazo de la imagen sin
  firmar y arranque del PE firmado y del KBI firmado (initramfs embebido).
- TPM2: el kernel implementa ACPI `TPM2`, CRB por polling, PCR 16 SHA-256,
  `/dev/tpm0` y `/sys/class/tpm/tpm0`; `tpm-smoke.py` verifica firmware con
  `swtpm` + TPM del kernel. Hardware físico y TPM 1.2/TIS real quedan
  pendientes; detalle en [`tpm2-diseno.md`](tpm2-diseno.md).
- El stub UEFI captura `LoadOptions` (cmdline de `systemd-boot`/UEFI) y el
  kernel la publica en `/proc/cmdline`. Validado en QEMU/OVMF: `systemd-boot`
  -> KBI -> init oficial -> raíz ext4 por UUID -> systemd hasta el login
  prompt.
- `cargo xtask dist` genera el tarball fuente reproducible
  (`kavrion-kernel-src-<pkgver>.tar.zst`, `SHA256SUMS`, `README`) y
  `--with-kbi` añade el PE y el initramfs. Pendiente `source=()` en el
  `PKGBUILD`, chroot limpio, SBOM, publicación firmada y e2e desde la ISO real.

## Inventario

| Documento o fichero | Propósito | Contenido y secciones clave | Cuándo abrirlo |
|---|---|---|---|
| [`../README.md`](../README.md) | Índice del repositorio | Enlaces a las páginas de `docs/` | Primera lectura |
| [`proposito-y-estado.md`](proposito-y-estado.md) | Propósito y estado | Alcance, estado, validación local, pendientes y workspace | Primera lectura |
| [`paquetes.md`](paquetes.md) | Paquetes | Metadatos, contenido instalado y política | Para cambiar un paquete |
| [`build-e-instalacion.md`](build-e-instalacion.md) | Build e instalación | `makepkg`, xpkg/repo local, tarball, tests, `xinstall` e ISO | Para construir o instalar |
| [`instalador-y-iso.md`](instalador-y-iso.md) | Instalador y live | Initramfs oficial, `scripts/`, `xinstall`, autoinstalación, validación VM y perfil ISO | Para usar o cambiar el instalador |
| [`kbi-y-secure-boot.md`](kbi-y-secure-boot.md) | Arranque seguro | KBI, cmdline, initramfs, firma, claves, OVMF y smokes | Para preparar, firmar o verificar el arranque |
| [`tpm2-diseno.md`](tpm2-diseno.md) | TPM2 en Kavrion | Implementación actual, evidencia QEMU y límites | Para revisar TPM2 |
| [`licencia.md`](licencia.md) | Licencia | Doble licencia y archivos | Distribución |
| [`../PKGBUILD`](../PKGBUILD) | Receta de `kavrion-kernel` | Metadatos, `provides=('linux')`, `build()`, `package()` | Para cambiar el paquete del kernel |
| [`../initramfs/init.c`](../initramfs/init.c) | Init oficial | Cmdline, root/UUID/escaneo ext4, montajes, copia de `/etc/resolv.conf` y exec de systemd con `argv` terminado en `NULL` | Para cambiar el arranque temprano |
| [`../initramfs/build.sh`](../initramfs/build.sh) | Build initramfs | Compila `init` y genera `initramfs.cpio` reproducible | Para regenerar el initramfs |
| [`../kavrion-kernel.install`](../kavrion-kernel.install) | Fallback de instalación | Sin `mkinitcpio`/`depmod`; llama al sync | Para usar con pacman/makepkg |
| [`../kavrion-kernel-sync`](../kavrion-kernel-sync) | Sync con `x kernel sync` | Idempotente; no falla si `x` falta | Para KBI |
| [`../policy/PKGBUILD`](../policy/PKGBUILD) | Receta de la política | Paquete de datos, sha256, schema | Para actualizar la política |
| [`../policy/XBUILD`](../policy/XBUILD) | Receta xpkg de la política | Mismo paquete de datos en `.xp` | Para el repo local con xpkg |
| [`../policy/policy.toml`](../policy/policy.toml) | Política | Perfiles, reglas, hooks, acciones y módulos | Para cambiar bloqueos/perfiles |
| [`../scripts/`](../scripts/) | Aprovisionamiento | CLI `x`, fases root/user, helpers de xpm y KBI | Para cambiar `x setup`/`x kernel sync` |
| [`../installer/`](../installer/) | `xinstall` | Configurador, autoinstalación, `install.sh`, `validate.sh`, listas | Para cambiar la instalación |
| [`../tools/build-packages.sh`](../tools/build-packages.sh) | Empaquetado xpkg | `.xp` de kernel/política/scripts/xpm/xpkg/xpm-aur, extras AUR prebuilt y repo local | Para publicar/probar paquetes |
| [`../iso/`](../iso/) | Perfil ISO | `profiledef.sh`, `packages.x86_64`, GRUB, `build-iso.sh` | Para construir el medio live |
| [`../tests/run.sh`](../tests/run.sh) | Pruebas locales | Sintaxis, initramfs, sintexis KBI/instalador, esquema, shasum, guardas y `sb-sign-test.sh` | Antes de tocar el empaquetado |
| [`../tests/kernel-sync-test.sh`](../tests/kernel-sync-test.sh) | Prueba KBI | KBI, `.kavrion`, entrada `systemd-boot`, idempotencia | Al tocar `x kernel sync` |
| [`../tests/installer-test.sh`](../tests/installer-test.sh) | Prueba instalador | Plan `X_DRY=1`, NetworkManager, rechazos, listas, validación y hooks ISO | Al tocar el instalador |
| [`../tests/check-policy.py`](../tests/check-policy.py) | Validador TOML | Schema, acciones, globs, perfiles y sha256 | Al editar la política |
| [`../tests/sb-sign-test.sh`](../tests/sb-sign-test.sh) | Pruebas de firma | Sintaxis, argumentos, `keygen`, firma, `--in-place` y `verify` con PE mínimo | Al tocar `sb-sign.sh` |
| [`../kernel.preset`](../kernel.preset) | Legado mkinitcpio | `ALL_kver`, `PRESETS`, `default_image` | Solo como referencia histórica |
| [`../uki.conf`](../uki.conf) | Plantilla UKI legada | Splash; cmdline y firma comentados | Solo referencia histórica |
| [`../sb-sign.sh`](../sb-sign.sh) | Firma manual | `keygen`/`sign`/`verify`, `--output`/`--in-place`, `sbsign`/`sbverify` | Para firmar o verificar una imagen a mano |
| [`tecnica.md`](tecnica.md) | Diseño detallado | Paquete, política, initramfs, KBI, `[x]`, versionado y testing | Para entender o cambiar el empaquetado |
| [`estructura.md`](estructura.md) | Organización y flujos | Árbol, responsabilidades y dónde añadir piezas | Antes de añadir una pieza nueva |
| [`../LICENSE`](../LICENSE) y [`../NOTICE`](../NOTICE) | Licencia y atribución | GPL-3.0-or-later/comercial y copyright | Distribución |

## Mapa por tarea

| Necesito... | Documento y sección | Fichero o pieza | Estado |
|---|---|---|---|
| Entender metadatos y nombres | `tecnica.md` §2 | `PKGBUILD`, `XBUILD` | `kavrion-kernel`, `provides=('linux')` |
| Construir paquetes con xpkg | `build-e-instalacion.md` | `tools/build-packages.sh` | Funcional; repo local validado |
| Instalar el sistema con xinstall | `instalador-y-iso.md` | `installer/` | Offline `core` + autoinstall E2E con validación (~28 s de arranque); ISO real y perfil `full` pendientes |
| Cambiar bloqueos o perfiles | `tecnica.md` §3 | `policy/policy.toml` | Funcional; validado con DBs Arch |
| Añadir una acción de transacción | `tecnica.md` §3 y §5 | `[[actions]]` | Solo acciones conocidas por xpm |
| Construir KBI | `tecnica.md` §4 | `x kernel sync` | Implementado; arranque real verificado |
| Firmar para Secure Boot | `tecnica.md` §4.1 | `sb-sign.sh` | Manual; `--output`/`--in-place` explícitos |
| Inscribir claves propias en OVMF | `kbi-y-secure-boot.md` §4 | `virt-fw-vars` / `efitools` | Documentado; smoke QEMU verificado |
| Verificar Secure Boot en QEMU | `tecnica.md` §4.2 | `kernel-tests/qemu/secureboot-smoke.py` | Verificado (negativo, positivo y KBI) |
| Verificar TPM2 | `tecnica.md` §4.3 | `kernel-tests/qemu/tpm-smoke.py`, `tpm2-diseno.md` | Kernel + firmware verificado; hardware pendiente |
| Construir ISO | `instalador-y-iso.md` §7 | `mkxiso` (oficial); `iso/build-iso.sh` legado | Falta ISO real con `mkxiso`/QEMU; perfil `mkarchiso` marcado legado |
| Publicar en `[x]` | `tecnica.md` §6 | — | No implementado |
| Validar el empaquetado | `tecnica.md` §9 | `tests/run.sh` | `bash tests/run.sh` |
| Probar la instalación completa | `tecnica.md` §9.1 | paquetes, QEMU/OVMF | Validada en VM (`core` y autoinstall); falta desde ISO real y perfil `full` |

## Comprobaciones rápidas

```bash
bash tests/run.sh
(cd . && makepkg -f --nodeps --noconfirm)
(cd policy && makepkg -f --nodeps --noconfirm)
bash tools/build-packages.sh
```

No hay `cargo test` en este repo. El build del kernel requiere el workspace
(`cargo xtask uefi --release`) o un `kernel.efi` local; la validación del
workspace usa `cargo test --workspace`, `cargo fmt --check` y `cargo clippy`
(host y UEFI).

## Pendientes del propietario

Cerrados el 2026-12-17:

1. Identidad del kernel: `uname -a` muestra
   `Linux kavrion 0.1.0-kavrion #1 Kavrion 0.1.0 x86_64 GNU/Linux`,
   `hostnamectl` muestra `Operating System: Kavrion` y
   `Kernel: Linux 0.1.0-kavrion`; `/proc/sys/kernel/osrelease` es
   `0.1.0-kavrion` y `sysname` sigue siendo `Linux`.
2. Tiempo de arranque: ~28 s de pared desde el lanzamiento de QEMU, con
   `Startup finished in 250ms (kernel) + 24.897s (userspace) = 25.148s`
   (antes ~41 s con ~37.3 s de userspace); la caché de directorios ext4 acelera
   `stat` 15x y `scandir+stat` de `/usr/bin` 7.3x.
3. Completitud de `xinstall`: `installer/validate.sh` valida el target y la
   E2E de `core` y autoinstalación con `cidata` pasó con
   `KAVRION_INSTALL_DONE`.

## Límites y próximos pasos

1. Cablear un `source=()` reproducible en el `PKGBUILD` que consuma el tarball
   de `xtask dist` y validarlo en chroot limpio.
2. Construir la ISO real con `mkxiso` (generador oficial) y validar
   `xinstall` interactivo y autoinstalación desde el medio; el perfil
   `mkarchiso` de `iso/` queda como legado.
3. Probar el perfil `full` y los escritorios (el repo offline solo tiene el
   conjunto `core`).
4. Integrar `xpm`/`xpkg` en su rama `feature/kavrion-kernel` (commit/push
   autorizados) y publicar el repositorio `[x]` con SBOM.
5. Validar Secure Boot y TPM 2.0 en hardware físico.
6. Capa opcional equisdots como paquetes/perfil/sesión.

Limitaciones conocidas: `ping` falla por falta de sockets ICMP; el DNS externo
no es verificable; LUKS y btrfs están fuera del MVP; `systemd` marca taint
`old-kernel` porque el número `0.1.0` es menor que el umbral base 5.14
(benigno); `polkit.service` falla en el perfil `core` mínimo (falta `polkitd`)
y journal tiene limitaciones de ACL conocidas.

## Documentos relacionados

- [`kernel-tools/docs/README.md`](../../kernel-tools/docs/README.md): `xtask`
  que produce el PE y la ESP de staging.
- [`kernel/docs/README.md`](../../kernel/docs/README.md): kernel que se
  empaqueta y contrato de arranque.
- [`kernel-boot/docs/README.md`](../../kernel-boot/docs/README.md): `BootInfo`
  y versión del protocolo de arranque.
- [`kernel-tests/docs/README.md`](../../kernel-tests/docs/README.md): smokes de
  arranque y matriz QEMU/OVMF.
- `kernel-meta/docs/24-abi-modulos-kavrion.md` y
  `kernel-meta/docs/25-kavrion-kernel-policy.md`: diseño KMA y política.

## Cómo mantener este índice

1. Al cambiar el `PKGBUILD`, la política, los scripts o el instalador,
   actualiza las páginas afectadas, `tecnica.md` y este documento.
2. Mantén alineados `pkgver`, el directorio `/usr/lib/kavrion/kernel/<ver>` y
   la metadata que consumen `x` y `xpm`.
3. No guardes claves, certificados privados, paquetes, SBOM ni checksums
   generados en el repo.
4. Verifica que los enlaces relativos resuelven y que no se cuelan rutas
   locales absolutas ni secretos.
