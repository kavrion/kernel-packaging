# Instalador, scripts y medio live


> **Actualización 2026-12-25:** están integradas las correcciones de teclado PS/2/VGA,
> SMP con 10-16 vCPU, `O_NONBLOCK` de consola (systemd 263), branding de
> systemd sin punto de versión y la consola GOP monocroma a pantalla completa
> (sin franjas de color, con ANSI/cursor/UTF-8 para el TUI). La ISO vigente es
> `out/kavrion-live-final69/kavrion-2026.12.20-x86_64.iso` (871.362.560 bytes,
> SHA-256
> `bb7c9166efcc76690623df12dda4ddad0a54dc50f8584d3664b7c623cb87e038`,
> `SOURCE_DATE_EPOCH=1797724800`, systemd 263-1), reproducible bit a bit en
> `out/kavrion-live-final70/`; `libvirt-live-smoke.py --phase all` pasa
> `live`, `auto` core e `installed`, y `ps2-tui-smoke.py` recorre el
> configurador completo con teclado PS/2/VGA. Evidencia en
> `.local/tmp/final69-all/`. La validación interactiva full/Hyprland con
> `final65` queda como histórica.

> **Actualización 2026-12-22 (live Kavrion real):** la ISO final vigente es
> `out/kavrion-live-final65/kavrion-2026.12.20-x86_64.iso` (870.498.304 bytes,
> SHA-256
> `616997ff3358909a37fbee90251b6f1ecc8ce667f5e96a9510e171d2924cb665`,
> `SOURCE_DATE_EPOCH=1797724800`), con segundo build reproducible en
> `out/kavrion-live-final66/` (mismo SHA-256). El live arranca el KBI/initramfs
> live de Kavrion (ISO9660 + SquashFS + loop + overlay, systemd-boot UEFI), sin
> kernel Arch ni `quiet`, y está validado en libvirt `--phase all` (`live`,
> `auto` core con `X_AUR_TOOLS=0` e `installed`) en 13 min 25 s; la
> autoinstalación core bajó a ~12 min 20 s (~24 min antes) con la extracción regular
> `BufWriter` de 1 MiB en `xpm` y `parallel_downloads = 32` en el instalador.
>
> **Modo online del ISO (Kavrion kernel):** el medio live de producción no
> incluye repositorio local ni paquetes `.xp`. El ISO lleva los activos del
> kernel Kavrion (`kernel.efi` + `initramfs.cpio`) para el target, los scripts
> de aprovisionamiento/instalador y los binarios `xpm`/`xpkg`/`xpm-aur` como
> archivos directos.
> `xinstall` instala el userland de compatibilidad desde mirrors oficiales
> online, instala los extras AUR con `xpm-aur`, copia esos activos directos al
> target y deja `/etc/xpm.conf` apuntando solo a repos oficiales (sin
> `[[repo]] kavrion` ni `/var/lib/kavrion/repo`). El ISO se construye con
> `scripts/build-iso-online.sh` del workspace (generador `mkxiso`, perfiles
> `profile`/`profile-full`) y es reproducible bit a bit con
> `SOURCE_DATE_EPOCH` fijo (ver `../../../docs/build-y-pruebas.md`). El modo
> con repo local firmado (`KAVRION_ONLINE=0`) queda como compatibilidad
> histórica para pruebas y para el perfil `iso/` legado.
>
> **Marca visible:** X (distro) + Kavrion (kernel). La interfaz visible no
> muestra "Linux" ni "Arch Linux"; el live arranca el kernel Kavrion real con
> trazas propias `X (Kavrion): ...` y los menús hablan de `X (Kavrion)`.
> `/etc/os-release` y
> `/usr/lib/os-release` llevan `NAME="X"`, `PRETTY_NAME="X"`, `ID=x` e
> `ID_LIKE=arch`; `/etc/issue` es `X (Kavrion) (\l)`; los títulos de arranque
> son `X (Kavrion <version>)` y `X (Kavrion previous <version>)`; el sistema
> instalado publica `/proc/version` `Kavrion version 0.1.0-kavrion (Kavrion) #1
> Kavrion 0.1.0` y mantiene `uname -s = Linux` por ABI. El `tty1` del live
> autologuea root y ejecuta `xinstall`; al salir o con `kavrion.no_tui=1` queda
> una shell autologueada con `xpm`/`xpm-aur` y `/etc/xpm.conf` listos para
> instalar a mano. El configurador iguala las opciones de equislinux aplicables
> a Kavrion (disco excluyendo el medio live, wipe/dualboot con hueco libre
> validado, ESP auto 2 GiB o manual 4/6/8/10, idioma/locale, teclado, zona
> horaria, hostname por defecto `x`, usuario, perfil, escritorio
> none/sway/hyprland/niri/kde/gnome, extras, virtualización y NetworkManager),
> con cancelación segura sin JSON y log completo en `/tmp/kavrion-install.log`.

## Estado vigente (2026-12-22)

- **ISO online final:** `out/kavrion-live-final65/kavrion-2026.12.20-x86_64.iso`
  (870.498.304 bytes, SHA-256
  `616997ff3358909a37fbee90251b6f1ecc8ce667f5e96a9510e171d2924cb665`),
  reproducible bit a bit en dos builds con workdirs limpios
  (`out/kavrion-live-final66/`) y `SOURCE_DATE_EPOCH=1797724800`; generador
  `mkxiso` con perfiles `profile` (online) y `profile-full` (Hyprland); `iso/`
  queda legado. El live arranca con KBI/initramfs live de Kavrion (ISO9660 +
  SquashFS + loop + overlay, systemd-boot UEFI), sin kernel Arch ni `quiet`,
  y `Startup finished` quedó en ~2,3-3,6 s.
- **Marca y arranque:** visible X + Kavrion en menús (`X (Kavrion)`), MOTD,
  `/etc/issue` (`X (Kavrion) (\l)`), `os-release` (`NAME="X"`,
  `PRETTY_NAME="X"`, `ID=x`, `ID_LIKE=arch`), login e instalador; títulos
  `X (Kavrion <version>)` / `X (Kavrion previous <version>)`; `bootctl` con
  descripción `X`; el live y el kernel instalado arrancan con Kavrion
  (KBI/initramfs live; ISO9660 + SquashFS + loop + overlay) sin kernel Arch ni
  `quiet`; el kernel instalado publica
  `Kavrion version 0.1.0-kavrion (Kavrion) #1 Kavrion 0.1.0` en
  `/proc/version` y mantiene `uname -s = Linux` por ABI.
- **Autoinstalación e instalación interactiva:** configurador con paridad de
  opciones (disco excluyendo el medio live, wipe/dualboot, ESP auto 2 GiB o
  manual 4/6/8/10 GiB, idioma/locale, teclado, timezone, hostname por defecto
  `x`, usuario, perfil `full`/`core`, escritorio
  none/sway/hyprland/niri/kde/gnome, extras, virtualización, NetworkManager
  por defecto `yes`), cancelación/EOF sin JSON y log completo en
  `/tmp/kavrion-install.log`; `autoinstall.sh` acepta `cidata` con
  `x-install.env`/JSON, WiFi del JSON, carga `ui.sh`, exporta `X_AUTO=1` antes
  de la red y sanea la cmdline en debug.
- **Desmontaje limpio del target:** se corrigió el EBUSY de `/mnt` causado por
  propagación de mounts entre namespaces de systemd y por `gpg-agent`/
  `scdaemon` vivos con `--homedir /mnt/...` que retenían sockets Unix bajo el
  target. `prepare_disk` hace `mount --make-rprivate /`; `bind_pseudo` usa
  montajes frescos de proc/sysfs/devtmpfs/devpts/tmpfs (sin `rbind` de
  `/sys`/`/dev`/`/proc`); `prepare_keyrings`, `refresh_target_keyring` y
  `unmount_target` ejecutan `gpgconf --kill all` para ambos keyrings;
  `stop_target_processes` revisa root/cwd/exe/fd/maps/cmdline bajo `/mnt` y
  `unmount_target` hace rprivate/gpgconf/sync con hasta 10 reintentos y
  diagnóstico de holders. En E2E no fue necesario el fallback perezoso:
  `umount -Rl` queda solo como último recurso tras 10 reintentos, sin
  `target is busy`, y el ext4 arranca montable (sin `ext4 none`/`no ext4 root`).
- **Validación local (2026-12-22):** `kernel-packaging/tests/run.sh` OK (252
  checks `ok -`, shellcheck y guards), `mkxiso/tests/test.sh` 786/786,
  `xpm` 564, `xpkg` 335, `xpm-aur` 83; libvirt real
  `libvirt-live-smoke.py --phase all` (`live`, `auto` core con
  `X_AUR_TOOLS=0`, `installed`) verde en 13 min 25 s, con
  `KAVRION_INSTALL_DONE`, `post-install validation passed`, sin `target is
  busy` ni `warning: target filesystems busy`; el arranque instalado muestra
  `kavrion-init: root mounted /dev/vda2 init=/usr/lib/systemd/systemd`,
  login `x`/`kavrion`, `/proc/version` Kavrion y `os-release` X. El E2E
  interactivo full/Hyprland con AUR vía `xpm-aur` del ciclo anterior
  (1257 s sobre live Arch) queda como referencia histórica; repetirlo con el
  nuevo live Kavrion está pendiente.

Este documento describe el port a Kavrion de los scripts de instalación y
aprovisionamiento de X/equislinux, el empaquetado online directo y el legado
con `xpkg`, y la construcción del medio live con `xinstall`.

## 1. Alcance

El objetivo es instalar un sistema X/Arch completo usando **xpm** como gestor
de paquetes y **xpkg** como constructor, con el kernel Kavrion como proveedor
de `linux`:

- `kavrion-kernel` aporta `kernel.efi` e `initramfs.cpio` y provee `linux`.
- `kavrion-kernel-policy` aporta la política opt-in que xpm aplica en el
  sistema instalado.
- `kavrion-scripts` aporta `x` (`x setup`, `x kernel sync`, `x kernel list`,
  `x info`, `x update`) y los scripts de `xinstall`.
- En el modo online por defecto, el ISO lleva `xpm`, `xpkg` y `xpm-aur` como
  binarios directos y el instalador los copia al target; en el modo legado
  offline (`KAVRION_ONLINE=0`) se empaquetan como `.xp` en el repositorio local
  para que el sistema conserve las herramientas nativas. `xpm-aur` es
  obligatorio (helper AUR que tramita las transacciones por `xpm`).

Restricciones actuales del kernel Kavrion que el instalador respeta:

- **Solo UEFI.** El kernel es una aplicación PE/EFI; no hay arranque BIOS.
- **Raíz ext4 sin journal.** El VFS solo monta ext4 (RW/RO), tmpfs, proc,
  sysfs, cgroup2, devtmpfs, devpts, 9p, cpio/initramfs y overlay. El kernel no
  reproduce el journal (`INCOMPAT_RECOVER`), así que el instalador crea la raíz
  con `mkfs.ext4 -F -L kavrion-root -O ^has_journal` y comprueba con `dumpe2fs`
  que no tenga `has_journal`; no ofrece btrfs.
- **Sin LUKS/dm-crypt.** LUKS se rechaza en la validación del instalador.
- **Sin módulos Linux/DKMS.** Los drivers son los del kernel/KMA; las fases de
  hardware no instalan módulos Linux ni NVIDIA DKMS. El escritorio Wayland y
  los paquetes de usuario se instalan con xpm.
- **Arranque:** `systemd-boot` + Kavrion Boot Image (KBI) en
  `/boot/EFI/Linux/kavrion-<version>.efi`, con entrada
  `/boot/loader/entries/kavrion.conf` titulada `X (Kavrion <version>)`,
  fallback `kavrion-previous.conf` con `X (Kavrion previous <version>)` y
  `root=UUID=<root> rw`; `bootctl` usa descripción `X` y dualboot conserva el
  `BOOTX64.EFI` existente. El live arranca el KBI/initramfs live de Kavrion
  (ISO9660 + SquashFS + loop + overlay, systemd-boot UEFI), sin kernel Arch ni
  `quiet`.
- **Marca visible:** X (distro) + Kavrion (kernel). El sistema instalado usa
  `NAME="X"`, `PRETTY_NAME="X"`, `ID=x`, `ID_LIKE=arch` en `/etc/os-release` y
  `/usr/lib/os-release`, `/etc/issue` `X (Kavrion) (\l)` y `/proc/version`
  `Kavrion version 0.1.0-kavrion (Kavrion) #1 Kavrion 0.1.0`; `uname -s` sigue
  siendo `Linux` por ABI.

El escritorio Hyprland con equisdots/Quickshell se instala solo cuando se elige
`desktop=hyprland` (con `profile=full` o `core`); la capa equisdots separada
como paquetes/perfil/sesión independiente queda como opción futura.

## 2. Estructura

```text
kernel-packaging/
├── initramfs/              # /init genérico (ELF freestanding + cpio reproducible)
├── scripts/                # CLI x, fases de aprovisionamiento, tools/hyprland-install.sh y config/equisdots
├── installer/              # xinstall, configurador, autoinstalación, helpers, validate.sh y listas
├── tools/build-packages.sh # LEGADO offline: xpkg + repositorio local kavrion.db
└── iso/                    # perfil mkarchiso LEGADO y build-iso.sh (oficial: scripts/build-iso-online.sh + mkxiso)
```

## 3. Initramfs oficial

`initramfs/init.c` es un `/init` freestanding (sin libc) enlazado con
`initramfs/init.ld` a `0x400000`. Lo compila `initramfs/build.sh`, que fija
`umask 0022`, `LC_ALL=C.UTF-8`, `TZ=UTC`, `-fno-ident`, `-ffile-prefix-map`,
`-Wl,--build-id=none`, mtime 0 y `cpio -o -H newc -R 0:0 --reproducible`, y
genera `init` y un `initramfs.cpio` newc reproducible de ~13 KiB. `tests/run.sh`
hace doble build y compara ambos binarios (uid/gid/mtime 0, sin ruta fuente
embebida).

Flujo de `init`:

1. Monta `/proc`, lee `/proc/cmdline` (el stub UEFI lo rellena desde
   `LoadOptions`).
2. Resuelve `root=`:
   - `/dev/...` directo;
   - `UUID=...` o `LABEL=...` comparando el superbloque ext4 de los nodos
     `DT_BLK` de `/dev`;
   - `root=auto` o ausencia de `root=`: escanea dispositivos ext4 y elige el
     primero que contenga el `init` solicitado.
3. Desmonta el montaje RO automático de `/mnt`, monta la raíz en RW y monta
   proc, sysfs, cgroup2, devtmpfs, devpts y tmpfs con datos explícitos:
   `/dev/shm` con `mode=1777` y `/run` con `mode=0755`. Así `/run` no queda
   sticky world-writable (el default tmpfs del kernel es 1777) y systemd no
   marca sus ficheros generados como world-writable.
4. Antes del chroot copia `/etc/resolv.conf` desde el initramfs a
   `/mnt/etc/resolv.conf`; si el archivo del initramfs no existe, no pisa el
   del sistema.
5. `chroot /mnt`, `chdir("/")` y `execve` de `/usr/lib/systemd/systemd` (o del
   `init=` indicado) sin forzar `SYSTEMD_LOG_TARGET=console`: el nivel queda en
   `SYSTEMD_LOG_LEVEL=info` y el target por defecto de systemd
   (`journal`/`journal-or-kmsg`), de modo que `journalctl -b` conserva los
   mensajes de `systemd[1]`; para systemd se pasa `--show-status=yes` y la
   consola sigue mostrando el estado de arranque. El `argv` termina en `NULL`;
   la falta de terminador anterior provocaba `execve rc=-14` al crecer el
   binario. El kernel expone `/dev/kmsg`/`syslog(2)` y `journalctl -k` funciona
   en la validación actual.

El stub UEFI (`kernel/src/bin/uefi.rs`) acepta las opciones de arranque que
entrega `systemd-boot`/`LoadImage` (UTF-16LE de UEFI o bytes ASCII) y las pasa
en `BootInfo.cmdline`; `kernel/src/init.rs` las publica en `/proc/cmdline`.
El `PKGBUILD` usa este initramfs oficial al construir desde el workspace.

`systemd-boot` con `efi` + `options root=UUID=...` está validado en
QEMU/OVMF: el kernel arranca desde el KBI con initramfs embebido, `init`
encuentra la raíz por UUID y systemd llega al login prompt. La identidad
instalada combina la marca visible X + Kavrion: `/etc/os-release` y
`/usr/lib/os-release` (`NAME="X"`, `PRETTY_NAME="X"`, `ID=x`, `ID_LIKE=arch`),
`/etc/issue` `X (Kavrion) (\l)`, títulos de arranque `X (Kavrion <version>)` y
`X (Kavrion previous <version>)`; `/proc/version` es
`Kavrion version 0.1.0-kavrion (Kavrion) #1 Kavrion 0.1.0` y `uname -s` sigue
siendo `Linux` por ABI. `validate.sh` rechaza títulos de arranque con
Linux/Arch; el live Kavrion arranca sin `quiet` y muestra `X (Kavrion): ...`.

## 4. Empaquetado con xpkg

`tools/build-packages.sh [OUT_DIR]` (por defecto `cache/kavrion-repo` en el
workspace) implementa el **modo legado offline** (`KAVRION_ONLINE=0`) y el
perfil `iso/` legado. El ISO online de producción no usa `.xp` ni repositorio
local: `scripts/build-iso-online.sh` construye `xpm`/`xpkg`/`xpm-aur` y el
kernel, y el medio copia directamente kernel, política, scripts, instalador y
binarios (ver §7). El script legado realiza:

1. `cargo xtask uefi --release --offline` (perfil Arch-compat:
   `--features uefi,abi-linux`, compila `kernel-services` + `abi-linux` +
   `kernel`) y `initramfs/build.sh`.
2. Prepara `artifacts/` (`kernel.efi`, `initramfs.cpio`, `version`, `abi`,
   `arch`, `module-abi`, `pkgbase`).
3. `xpkg kavrion kernel --artifacts ... --outdir ... --release <pkgrel>`.
4. `xpkg build -f policy/XBUILD` (`kavrion-kernel-policy`).
5. `xpkg build -f scripts/XBUILD` (`kavrion-scripts`, que incluye `installer/`).
6. Empaqueta los binarios `xpm` y `xpkg` construidos desde `repos/` y
   `xpm-aur` (`XPM_AUR_BIN`, `repos/xpm-aur` o el fixture de `cache/`) como
   paquetes `.xp` para el repositorio local. `xpm-aur` declara
   `xpm>=0.1.0-30`, `git`, `xz`, `gcc-libs` y `arch-install-scripts`, con
   `base-devel`/`pacman` opcionales. En online, los tres binarios se copian
   directamente al target sin pasar por `.xp`.
6b. Importa como `.xp` los extras AUR del escritorio Hyprland
   (`quickshell-git`, `swayosd-git`, `bibata-cursor-theme`, `mpvpaper`,
   `networkmanager-dmenu-git`) desde paquetes Arch prebuilt
   (`KAVRION_AUR_PREBUILT_DIR`, `cache/aur-packages`,
   `~/.cache/xpm-aur/packages` o `/var/cache/pacman/pkg`). La receta temporal
   conserva dependencias, `provides` y `conflicts` del `.PKGINFO` y extrae el
   contenido con `bsdtar`. Sin paquetes prebuilt avisa y continúa con los 6
   paquetes base; `KAVRION_REQUIRE_AUR_EXTRAS=1` falla si falta alguno. La
   lista oficial `desktop-hyprland.x86_64` no incluye estos nombres: viven en
   `desktop-hyprland.aur` y se instalan con `xpm-aur` como usuario normal en
   instalaciones online; los `.xp` prebuilt firmados del repo local son el
   fallback offline/legado. `xpm-aur` usa `--jobs 1` bajo 12 GiB de RAM y
   `xpm-makepkg` elige jobs según memoria (`XPM_BUILD_JOBS` override; 1 bajo
   10 GiB, `min(CPU,4)` bajo 16 GiB, `min(CPU,8)` resto; exporta `MAKEFLAGS`,
   `CARGO_BUILD_JOBS` y `CMAKE_BUILD_PARALLEL_LEVEL`). `xpkg` emite extensiones
   GNU long-name para rutas largas de Quickshell.
7. Crea el repositorio local en `OUT_DIR/repo/`:
   - copia los `.xp` (y `.xp.sig` si hay firma) al directorio;
   - ejecuta `xpkg repo-add [--sign] "$repo/kavrion.db" <pkg>` por paquete.
   - Firma: con `KAVRION_REPO_SIGN_KEY` (clave secreta OpenPGP fuera del
     repo) `xpkg.conf` usa `sign = true` + `sign_key`; `repo-add --sign` firma
     `kavrion.db`, `kavrion.files` e `history.json`, y se publica
     `kavrion.pub` (desde `KAVRION_REPO_PUBLIC_KEY` o exportada con `gpg`).
     `KAVRION_REQUIRE_SIGNED_REPO=1` hace fatal la falta de firma. Sin clave el
     script avisa y genera un repo sin firmar que el instalador legado rechaza
     por defecto. Las claves de release son decisión del propietario.

Nota de contrato: `xpm sync` busca exactamente `<repo>.db` y `<repo>.files`.
Por eso el `repo-add` debe usar `kavrion.db` (no `kavrion.db.tar.zst`) y los
`.xp` deben estar copiados en el mismo directorio que la base.

El paquete `.xp` de `kavrion-kernel` generado por `xpkg kavrion kernel` sigue
el layout documentado en `repos/xpkg/docs/kavrion.md` (kernel, initramfs y
metadatos bajo `usr/lib/kavrion/kernel/<ver>-kavrion/`). El instalador crea el
symlink `current` y `x kernel sync` acepta un único directorio `<ver>-kavrion`
aunque `current` falte. En online, `install_online_direct_assets` copia
directamente `kernel.efi`, `initramfs.cpio`, metadatos, política, scripts,
configuración equisdots, instalador y binarios herramientas, y crea `current`.

## 5. Aprovisionamiento (`scripts/`)

El paquete `kavrion-scripts` instala `/usr/share/kavrion/scripts` y el enlace
`/usr/bin/x`.

| Comando | Efecto |
|---|---|
| `x setup` | Fases root `config` -> `hardware` -> `login` -> `post-install`. |
| `x setup --user` | Siembra el home desde `/etc/skel` y sincroniza `config/` con backups. |
| `x kernel sync [--cmdline TEXT] [--dry-run] [--stage]` | Construye el KBI con `objcopy`, lo verifica (PE/EFI/subsistema/initramfs embebido) antes de cambiar el default, publica entrada `systemd-boot` con título `X (Kavrion <version>)`, initramfs de fallback, `kavrion-previous.conf` con `X (Kavrion previous <version>)` y backups; `--stage` escribe en `/var/lib/kavrion/boot-stage` con marca `PENDING`. |
| `x kernel list` | Muestra versiones instaladas, `current`, KBI válido/inválido, entrada de arranque/fallback y staging pendiente. |
| `x kernel rollback [--to VERSION] [--list]` | Verifica el KBI destino y cambia `current` y la entrada por defecto a una versión anterior; conserva la versión revertida como fallback y backup. |
| `x info` | Resumen de sistema, perfil, kernel/KBI (`kbi-state`), entrada de arranque y versión de xpm. |
| `x update` | Comprueba antes de tocar paquetes que la ESP o el stage offline son escribibles y hay `objcopy`/`objdump`; ejecuta `xpm upgrade`; refresca `current` y sincroniza el KBI (o lo deja en stage si la ESP no está montada). |

Las fases root son idempotentes y no instalan módulos Linux ni DKMS. Los
helpers de paquetes usan xpm por defecto y conservan un fallback explícito a
pacman (`X_PKG_BACKEND=pacman`) solo para sistemas mixtos. `login.sh` habilita
y desenmascara NetworkManager por defecto y lo enmascara cuando
`X_ENABLE_NETWORKMANAGER=0`; ya no intenta iniciar servicios dentro del chroot.
En la validación local, NetworkManager gestionó `lo` y `eth0` como connected
(externally), con `ip a`/`route` operativos, `/etc/resolv.conf` con
`nameserver 10.0.2.3` y HTTP/TCP a `10.0.2.2` funcionando; el instalador lo
deja habilitado por defecto.

`x kernel sync`:

- lee `/usr/lib/kavrion/kernel/current` (o el único `<ver>-kavrion`);
- construye `<ESP>/EFI/Linux/kavrion-<version>.efi` añadiendo la sección
  `.kavrion.initrd` con `objcopy`, con VMA tras `SizeOfImage`;
- normaliza `TimeDateStamp` y `CheckSum` del PE y usa un stamp SHA-256 para
  ser idempotente;
- deja `<ESP>/EFI/BOOT/initramfs.cpio` como fallback;
- escribe `<ESP>/loader/entries/kavrion.conf` con título
  `X (Kavrion <version>)`, `efi` y `options`; crea `kavrion-previous.conf` con
  `X (Kavrion previous <version>)` y crea `loader.conf` si falta con
  `default kavrion.conf` y `timeout 0` (normaliza `default`/`timeout` de
  imágenes anteriores y conserva el resto de claves); `validate.sh` rechaza
  títulos con Linux/Arch;
- obtiene la cmdline de `--cmdline`, `X_KERNEL_CMDLINE`,
  `/etc/kernel/cmdline` o `/proc/cmdline` (derivando `root=UUID=... rw` si
  falta).

Payload equisdots desplegado por `x setup --user` / `scripts/tools/hyprland-install.sh`:

- el snapshot vendorizado en `scripts/config/equisdots/` incluye
  `equisdots/shell/core/sdk/` copiado de `equisdots/plugin-sdk/qml`
  (Apache-2.0; ver `core/sdk/LICENSE` y `NOTICE`);
- `plugins-registry.json` se copia del snapshot o se siembra como registro
  JSON válido vacío (`{"version":1,"plugins":[]}`) si no hay plugins;
- se despliega `kavrion-default.png` en `~/Pictures/Wallpapers` y
  `~/.config/hypr/wallpapers`, y se copia a
  `~/.cache/quickshell/wallpaper_picker/current_wallpaper.png` si falta;
- `autostart.lua` lanza `quickshell-start.sh` con
  `QT_QUICK_BACKEND=${QT_QUICK_BACKEND:-software}`; el helper busca
  `quickshell`/`qs`, completa `WAYLAND_DISPLAY` si el socket existe y ejecuta
  `Shell.qml`. `lib/backend.lua` detecta Kavrion/llvmpipe (`/proc/version`,
  `LIBGL_ALWAYS_SOFTWARE=1`) y desactiva blur de ventanas y reglas de capa en
  software (`blur = false`, logs de debug desactivados; forzable con
  `HYPRLAND_SOFTWARE=0|1`), manteniendo el aspecto completo en hardware;
- `swayosd-libinput-backend.service` de sistema se enmascara: falla en bucle
  por seat/D-Bus en Kavrion y el shell ya dibuja su propio OSD;
  `swayosd-server` no se autostartea y `volume_listener.sh` ya no invoca
  `swayosd-client`.
- La pila de wallpaper escribe `~/.local/bin/davinci` (y alias
  `davincix`) apuntando a `~/.local/share/equisdots/davinci/davinci.sh`; el
  snapshot `davincix` se migra a `davinci`. `xwww`/`xwww-daemon` se instalan
  con versión fijada (`XWWW_VERSION=v0.13.2`) y checksum obligatorio, o desde
  `X_HYPR_XWWW_BIN_DIR`; `ensure_default_wallpaper` siembra
  `current_wallpaper.png`. Los plugins vendorizados (p. ej. `timex`) se
  despliegan en `quickshell/ui/plugins/<id>` y `~/.config/hypr/plugins/<id>`,
  y el registro `plugins-registry.json` se siembra desde sus manifiestos.
- `hyprland-install.sh` usa refs fijadas por defecto (`X_HYPR_REF=v1.0.0`,
  `X_APP_REF=v1.0.0`), URL de fuente fijada y timeout, y `X_HYPR_FONT_SHA256`
  opcional; el modo offline (snapshot vendorizado) sigue siendo el predeterminado.
- El teclado ya no está fijo a `es`: `settings.lua` lee
  `XKB_DEFAULT_LAYOUT/VARIANT` y `hyprland.lua` carga
  `~/.config/hypr/config/user-keyboard.lua`, generado por
  `x setup --user` desde `KEYMAP`/locale; Sway/Niri reciben su configuración
  mínima y `environment.d/10-kavrion-locale.conf` exporta `LANG`/XKB.

## 6. Instalador (`installer/`)

`installer/xinstall` ejecuta `installer.sh`; si `KAVRION_AUTO=1` o la cmdline
lleva `kavrion.auto=1`/`xauto=1` ejecuta `autoinstall.sh` (que acepta ambas
vías y falla con código distinto de cero si faltan `cidata` o el JSON). El
flujo interactivo llama a `network.sh`, al configurador y a `install.sh`:

`xinstall` es solo para el medio live; en un sistema ya instalado (raíz con
label `kavrion-root` o `/etc/kavrion/profile` sin `/run/archiso`) se niega a
ejecutarse salvo `KAVRION_ALLOW_INSTALL_FROM_INSTALLED=1`, para no reinstalar
sobre la raíz en marcha. En el sistema instalado se usa `xpm` (por ejemplo
`sudo xpm install hyprland`) y `x` para aprovisionar.

1. **Configuración** (`configurator.sh`): interfaz de texto con `gum` o
   fallback (`ui.sh`; `X_INSTALL_PLAIN=1` fuerza texto y `gum` solo se usa con
   terminal). Excluye el medio live de la lista de discos y ofrece: disco, modo
   wipe/dualboot (en dualboot valida hueco libre y salta la pregunta de ESP),
   ESP auto 2 GiB o manual 4/6/8/10 GiB, idioma/locale, teclado, timezone,
   hostname (por defecto `x`), usuario/contraseña, perfil `full`/`core`,
   escritorio opcional (`none`/`sway`/`hyprland`/`niri`/`kde`/`gnome`),
   paquetes extra, virtualización opcional y NetworkManager (por defecto
   `yes`, opt-out con `KAVRION_ENABLE_NETWORKMANAGER=no`). Valida raíz mínima
   de 10 GiB base (+5 `full`, +15 escritorio, +6 virtualización) frente al
   disco o hueco libre y aborta sin JSON si es insuficiente. No ofrece LUKS ni
   btrfs; fija `backend=xpm`, `bootloader=systemd-boot`, `kernel=kavrion-kernel`
   y `encryption=no`. Cancelar/EOF en cualquier prompt (o la confirmación de
   wipe/dualboot) aborta sin escribir JSON. Escribe el JSON en
   `/tmp/x-install.json` (permisos `0600`) con `esp_size`, `extra_packages`,
   `virtualization`, `networkmanager`, etc.; el log completo de `install.sh`
   queda en `/tmp/kavrion-install.log`.
2. **Disco** (`install.sh`): exige UEFI y rechaza el disco que contiene el medio
   live; en `wipe` espera a que aparezcan los dispositivos de bloque y crea GPT
   con ESP FAT32 (`esp_size`) + raíz ext4; en `dualboot` exige GPT, registra
   las particiones existentes, reutiliza el ESP y crea la raíz ext4 en el hueco
   libre (mínimo `min_size`, 8 GiB por defecto o el mínimo requerido por
   perfil/escritorio/virtualización), y tras `sgdisk` selecciona la única
   partición nueva (sin `tail -1` a ciegas). Crea la raíz con
   `mkfs.ext4 -F -L kavrion-root -O ^has_journal` y verifica con `dumpe2fs -h`
   que no tenga journal; monta raíz y ESP en `/mnt` y `/mnt/boot`. Antes de
   montar hace `mount --make-rprivate /` y marca raíz y ESP privados.
3. **Paquetes con xpm**: prepara los keyrings en `/mnt/etc/xpm/gnupg` y
   `/mnt/etc/pacman.d/gnupg` (incluye `pubring.kbx` y claves Arch) y escribe
   la configuración temporal de xpm:
   - **Online (por defecto)**: xpm solo con repos oficiales Arch
     `core`/`extra`/`multilib` (mirrors oficiales o `KAVRION_ARCH_REPO_URL` en
     tests), sin `[[repo]] kavrion` ni repo local; ejecuta `sync`,
     `filesystem`/`bash` y `archlinux-keyring` con `--scriptlets=skip`, `base`
     con `--scriptlets=auto`, `install_online_direct_assets` (copia directa de
     `kernel.efi`/`initramfs.cpio`, metadatos, `policy.toml`, scripts,
     `config/equisdots`, instalador y binarios `xpm`/`xpkg`/`xpm-aur`, crea
     `current` y `/etc/kavrion/profile`), y las listas `core.x86_64` +
     `full.x86_64` (solo `full`) + `desktop-<escritorio>.x86_64` (incluye
     `gnome`) + `virtualization.x86_64` + `extra_packages`; deja el
     `/etc/xpm.conf` del target solo con repos oficiales y limpia
     `/var/cache/xpm/pkg`.
   - **Legado offline (`KAVRION_ONLINE=0`)**: añade el repositorio local
     firmado (`file://$KAVRION_REPO_DIR`) con `sig_level` y
     `database_sig_level` `required`, instala `kavrion-kernel-policy`, `xpm`,
     `xpkg` y `xpm-aur` desde `.xp`, instala `kavrion-kernel` y
     `kavrion-scripts`, crea `current` y copia el repo local a
     `/var/lib/kavrion/repo` si ocupa <=512 MiB (`KAVRION_COPY_REPO=0` lo
     omite); el `/etc/xpm.conf` del target apunta a ese repo firmado.
   Arch usa `sig_level="required"` y `database_sig_level="optional"`;
   `alpm_hooks=false` y `scriptlet_allowlist` limitan hooks y scriptlets; la
   política deniega `pacman`/`depmod`/`mkinitcpio`/`systemd-hook`/`dkms`/
   `dracut`. Que falten listas, `xpm`, `xpkg`, `xpm-aur` o el repo local
   (legado) es fatal. Tras instalar, `unbind_pseudo` debe desmontar limpio y
   `finalize_installed_packages` ejecuta de forma estricta `ldconfig`,
   `systemd-sysusers`, `systemd-tmpfiles`, `systemd-machine-id-setup`,
   `systemd-hwdb update`, finalizers de caché de escritorio
   (`glib-compile-schemas`, iconos, mime, gdk-pixbuf, fuentes; la validación
   exige `gschemas.compiled` con escritorio o `full`), copia
   `/usr/lib/udev/hwdb.bin` a `/etc/udev/hwdb.bin`, enmascara
   `systemd-hwdb-update.service`, actualiza el catálogo de journal y ejecuta
   `update-ca-trust` si existe. `prepare_keyrings`/`refresh_target_keyring`
   ejecutan `gpgconf --kill all` para ambos keyrings.
4. **Sistema**: escribe `/etc/kernel/cmdline` (`root=UUID=<root> rw` más
   `kernel_params`), `/etc/fstab` (solo `/tmp`), locale, teclado, timezone,
   hostname, marca visible X + Kavrion (`NAME="X"`, `PRETTY_NAME="X"`, `ID=x`,
   `ID_LIKE=arch` en `/etc/os-release` y `/usr/lib/os-release`; `/etc/issue`
   `X (Kavrion) (\l)`), usuario, grupos, sudoers y servicios. En concreto:
   - comprueba que exista la zona horaria, exige que `locale.gen` habilite el
     locale y que `locale-gen` termine bien;
   - elimina el generador
     `/usr/lib/systemd/system-environment-generators/10-arch`;
   - enmascara `archlinux-keyring-wkd-sync.timer`;
   - marca `systemd`, `systemd-udevd`, `libsystemd-shared-*` y
     `libsystemd-core-*` de forma independiente de la versión: detecta el token
     `<num>-arch`, lo sustituye por `<num>-kavr` y en `systemd` cambia
     `Detected architecture ` por `Detected machine type `; verifica ambos
     cambios;
   - escribe `/etc/NetworkManager/conf.d/10-kavrion-dns.conf` con
     `dns=default` y `rc-manager=file`;
   - con `networkmanager=yes` o `KAVRION_ENABLE_NETWORKMANAGER=1` (por
     defecto; la variable de entorno tiene prioridad sobre el JSON) habilita y
     desenmascara `NetworkManager.service`; con `networkmanager=no` o
     `KAVRION_ENABLE_NETWORKMANAGER=0` enmascara
     `NetworkManager.service`, `systemd-resolved.service` y
     `systemd-networkd.service`;
   - habilita `getty@tty1.service` y deshabilita
     `serial-getty@ttyS0.service`;
   - habilita globalmente `pipewire`, `pipewire-pulse` y `wireplumber`;
   - con `gnome` habilita `gdm`; en KDE deshabilita `plasmalogin` y habilita
     `sddm`; con `hyprland` enmascara `swayosd-libinput-backend.service` y
     exige portales; con virtualización habilita `libvirtd.socket` y
     `virtlogd.socket` y la red `default` de libvirt en autostart
     (`/etc/libvirt/qemu/networks/autostart/default.xml`);
   - persiste las conexiones WiFi usadas si las hubo.
   El usuario recibe shell y grupos `wheel`, `video`, `render`, `input` y
   `audio` (y `kvm`/`libvirt` con virtualización); si el usuario ya existía se
   corrigen shell y `wheel` con `usermod`. Los fallos al añadir grupos son
   fatales (grupos inexistentes avisan). `sudoers` se valida con `visudo`, con
   drop-in de respaldo si falla. El skel se siembra en el home. No hay
   instrumentación de debug en `install.sh`.
   Antes de AUR de escritorio exige 8 GiB libres en el target; 4 GiB antes de
   AUR tools. Con NetworkManager habilitado, `configure_system` elimina el
   `resolv.conf` heredado del live para que lo gestione NetworkManager; justo
   antes de las fases AUR (`prepare_aur_resolv_conf`) se restaura una copia
   temporal en el target para que `arch-chroot` resuelva DNS y se borra al
   terminar (`cleanup_aur_resolv_conf` y trap `EXIT`). `install_desktop_aur_packages` instala los paquetes de los
   `desktop-*.aur` con `xpm-aur -S --aur --needed --noconfirm` como usuario
   normal (con `HOME`/`USER` y `XPM_ALPM_HOOKS_DIRS`), mediante un drop-in
   temporal `x-aur-install` (`%wheel ALL=(ALL) NOPASSWD: ALL`,
   `Defaults env_keep += "XPM_ALPM_HOOKS_DIRS"`) que se valida con `visudo` y
   se elimina siempre; limpia `transaction.lock` antes/después. Bajo 12 GiB de
   RAM pasa `--jobs 1`; `xpm-makepkg` elige jobs de build según memoria
   (`XPM_BUILD_JOBS` override; 1 bajo 10 GiB, `min(CPU,4)` bajo 16 GiB,
   `min(CPU,8)` resto; exporta `MAKEFLAGS`, `CARGO_BUILD_JOBS` y
   `CMAKE_BUILD_PARALLEL_LEVEL`). En offline/legado (`KAVRION_OFFLINE=1` o repo
   Arch `file://`) o si AUR no responde y hay prebuilt, usa los `.xp` firmados
   del repo Kavrion; si falta alguno o falla `xpm-aur`, el fallo es fatal (la
   validación posterior también falla). Después, `install_aur_tools` instala
   `xfetch-core-bin` y `xtop-bin` (`X_AUR_XFETCH`/`X_AUR_XTOP`) con modo
   `X_AUR_TOOLS=auto` por defecto: usa rutas prebuilt/offline y online; se
   omite con `X_AUR_TOOLS=0` o en `auto` si está offline; un fallo se reporta
   con aviso claro y no aborta por defecto (`KAVRION_AUR_TOOLS_STRICT=1` lo
   hace fatal). `xpm-aur` en sí es obligatorio y su ausencia en el target es
   fatal. Al terminar limpia `/var/lib/archbuild/xpm-aur`,
   `~/.cache/xpm-aur` y `/var/cache/xpm/pkg`.
5. **Aprovisionamiento**: `arch-chroot /mnt /usr/bin/x setup` (con
   `X_ENABLE_NETWORKMANAGER` propagado) y `runuser -u <user> -- x setup
   --user`; los fallos de aprovisionamiento de sistema y usuario son fatales.
   `post-install.sh` no registra éxito de identidad si no hay
   `x-release-apply`: conserva el branding del instalador y trata el fallo
   como fatal. `config.sh` copia los subdirectorios y ficheros de nivel
   superior de `/etc` salvo `README.md`; `jget` usa `jq` si está disponible
   con fallback `sed` mejorado.
6. **Arranque**: `bootctl --esp-path=/boot
   --efi-boot-option-description="X" install`; si falla, avisa y usa el
   fallback EFI explícito. En dualboot guarda y restaura el `BOOTX64.EFI`
   existente; copia `systemd-boot` en `EFI/BOOT/BOOTX64.EFI` si falta y valida
   tanto `EFI/BOOT/BOOTX64.EFI` como `EFI/systemd/systemd-bootx64.efi`
   (cabeceras PE); ejecuta `x kernel sync --cmdline ...`, que exige una ESP
   vfat montada (salvo `X_KERNEL_ESP_DIR` o `X_KERNEL_ESP_IS_DIR=1`; falla
   claro en un sistema instalado con `/boot` ext4), escribe la entrada
   `X (Kavrion <version>)` y el fallback `X (Kavrion previous <version>)`,
   corrige `loader.conf` (`default kavrion.conf`, `timeout 0`) y exige el KBI
   `kavrion-*.efi` en `/boot/EFI/Linux`.
   `validate.sh` rechaza títulos de entrada con Linux/Arch.
   Después ejecuta `finalize_update_state`: `touch /usr`,
   `/usr/lib/systemd/systemd-update-done` (o fallback con
   `TIMESTAMP_NSEC` del mtime de `/usr`) y garantiza que
   `/etc/.updated` y `/var/.updated` existen y no son más antiguos que `/usr`.
   En el siguiente arranque `ConditionNeedsUpdate` se evalúa falso y se saltan
   `ldconfig`, `systemd-sysusers`, `systemd-tmpfiles` y `systemd-update-done`
   de primer arranque; el hwdb pregenerado y las unidades enmascaradas se
   mantienen.
7. **Validación post-instalación** (`validate.sh`, sourced por `install.sh`):
   `validate_target` comprueba antes de desmontar:
   - montajes (raíz ext4, ESP vfat) y UUID de raíz;
   - consulta de xpm (`--format tsv` con fallback plano), paquetes
     obligatorios (online: `filesystem`, `bash`, `base`, `archlinux-keyring` +
     listas `core`/`full`/`desktop`/`virtualization`, `.aur` y extras; legado
     además `kavrion-kernel-policy`, `kavrion-kernel`, `kavrion-scripts`,
     `xpm`, `xpkg`, `xpm-aur`) y ausencia de kernels Arch;
   - ejecutables (systemd, `x`, `xinstall`, `xpm`, `xpkg`, `xpm-aur` con
     `xpm-aur --version`, bash, sudo, nmcli, ssh, objcopy, objdump, bootctl,
     shell del usuario, binarios de escritorio/virtualización), layout del
     kernel, `/etc/kavrion/profile`, política, `x info` y `x kernel list`;
     `/etc/xpm.conf` con `sig_level="required"`, `alpm_hooks=false`,
     `scriptlet_allowlist`, `arch_keyring_dir`, sin `sig_level="never"` ni
     mirrors de prueba; en online exige ausencia de `name = "kavrion"` y de
     repo local, `/var/lib/kavrion/repo` inexistente y `x`/config/instalador
     directos; en legado exige repo Kavrion firmado; keyrings xpm y pacman con
     claves públicas;
   - escritorio Hyprland (solo con `desktop=hyprland`): binarios
     `Hyprland`/`start-hyprland`/`hyprctl`/`Xwayland`, entrada
     `/usr/share/wayland-sessions/hyprland.desktop`, target
     `hyprland-session.target`, `~/.config/hypr/hyprland.lua` y
     `Shell.qml`, SDK de plugin (`core/sdk/qmldir` y `PluginHost.qml`),
     `plugins-registry.json` como JSON válido, wallpaper por defecto y caché
     `current_wallpaper.png`, fallback `QT_QUICK_BACKEND` en `autostart.lua`,
     guardas de blur software en `settings.lua`/`layers.lua`, XWayland
     habilitado en `settings.lua`, regla tmpfiles de `/tmp/.X11-unix`,
     `quickshell`/`qs`, `swayosd-server`/`swayosd-client`, tema
     `Bibata-Modern-Classic`, `mpvpaper`, `networkmanager_dmenu`,
     configuración y unidades de portales XDG (Hyprland y base) y unidades
     dbus de usuario. Con `sway`/`niri`/`kde` se exige su binario/sesión/SDDM;
     con `gnome` se exige `gnome-shell`, sesión `gnome.desktop` y `gdm`
     habilitado; el perfil `core` sin escritorio no ejecuta comprobaciones de
     escritorio;
   - hostname/hosts, `os-release`/`issue` con identidad X
     (`NAME/PRETTY_NAME="X"`, `ID=x`, `/etc/issue` `X (Kavrion)`),
     locale/locale generado, `vconsole.conf`, timezone/localtime, `fstab`,
     cmdline, eliminación de `10-arch`, marcas `.updated` de `/etc` y `/var`
     relativas a `/usr`, `hwdb.bin`, systemd/udevd/libsystemd `-kavr` y
     `Detected machine type`;
   - usuario (existencia, home y owner, shell, hash de contraseña, grupos
     `wheel`/`video`/`render`/`input`/`audio` y `kvm`/`libvirt` con
     virtualización), sintaxis de sudoers, regla de `wheel`, ausencia del
     drop-in temporal `x-aur-install`, semillas del skel;
   - servicios: `getty@tty1` habilitado, `serial-getty@ttyS0` no habilitado,
     `systemd-hwdb-update` y `archlinux-keyring-wkd-sync.timer` enmascarados,
     estado de NetworkManager según política (habilitado/no enmascarado o
     enmascarado), drop-in DNS, unidades user de PipeWire globalmente
     habilitadas con perfil `full` o cualquier escritorio,
     `swayosd-libinput-backend.service` enmascarado con Hyprland,
     `sddm` Wayland + sesión con Hyprland/Sway/Niri/KDE, `gdm` con GNOME,
     `plasmalogin` sin habilitar, `libvirtd`/`virtlogd` con virtualización y
     perfiles WiFi si `X_WIFI_USED=1`; teclado XKB y `user-keyboard.lua`/
     `environment.d` del usuario, wrappers `davinci`/`davincix` y plugin
     `timex` desplegado con Hyprland;
   - arranque: `BOOTX64.EFI` y `EFI/systemd/systemd-bootx64.efi` con cabecera
     PE, `loader.conf` default `kavrion.conf` con `timeout 0`, entrada KBI con
     `efi` existente, `options` iguales a la cmdline, título sin Linux/Arch,
     sección `.kavrion` en el KBI y sha256 del initramfs de fallback igual al
     del paquete.
   Cada fallo incrementa `VALIDATION_FAILURES`; `install.sh` muere con
   `post-install validation failed` antes de `KAVRION_INSTALL_DONE`.

**Desmontaje limpio del target:** `prepare_disk` hace `mount --make-rprivate /`
antes de montar `/mnt` y marca raíz y ESP privados; `bind_pseudo` crea montajes
frescos (`mount -t proc`, `sysfs`, `devtmpfs`, `devpts`, `tmpfs` para
`/dev/shm` y `/tmp`) y no hace `rbind` de `/sys`, `/dev` o `/proc` live;
`prepare_keyrings`, `refresh_target_keyring` y `unmount_target` ejecutan
`gpgconf --kill all` para ambos keyrings; `stop_target_processes` revisa
root/cwd/exe/fd/maps/cmdline bajo `/mnt` y detecta helpers como
`gpg-agent`/`scdaemon` con `--homedir /mnt/...` que retienen sockets Unix bajo
el target; `unmount_target` hace rprivate/gpgconf/sync y hasta 10 reintentos de
`umount` con diagnóstico de holders (`log_target_holders`). `umount -Rl` queda
como último recurso tras 10 reintentos; en la E2E no fue necesario
(`no target is busy`, sin fallback perezoso).

`autoinstall.sh` se activa con `KAVRION_AUTO=1` o
`kavrion.auto=1`/`xauto=1` en `/proc/cmdline`, y falla con código distinto de
cero si se pidió autoinstalación pero faltan `cidata` o el JSON. Monta el disco
con etiqueta `cidata` en `/run/cidata`, carga `x-install.env` antes de
`network_setup`, busca `x-install.json` o `kavrion-install.json`, carga
`ui.sh`/`network.sh`, lee `wifi_ssid`/`wifi_password` del JSON si no vienen de
entorno, exporta `X_AUTO=1` antes de `network_setup` (que respeta
`KAVRION_OFFLINE=1`), ejecuta `install.sh` con `X_INSTALL_JSON` y deja el log
en `/tmp/kavrion-install.log` (mensajes también por `ttyS0`/consola). El debug
con `X_AUTO_DEBUG=1` usa `bash -x` pero imprime la cmdline saneada con
`sanitize_cmdline` (elimina `archiso`/`img_`/`cow_`/`initrd=`); comprueba el
desmontaje de `cidata`. `installer.sh` unifica `X_INSTALL_JSON` y
`X_CONFIG_OUT`. El servicio `kavrion-autoinstall.service` lo arranca en el
live. `install.sh` apaga al terminar solo con `X_AUTO=1` y `X_POWEROFF=1` o con
`kavrion.poweroff=1`/`xfull.poweroff=1` en la cmdline.

Variables útiles de `install.sh`: `KAVRION_ONLINE` (`1`/`0`/`auto`),
`KAVRION_KERNEL_DIR`, `KAVRION_SCRIPTS_DIR`, `KAVRION_X_CONFIG_DIR` (activos
directos online); `KAVRION_REPO_DIR`, `KAVRION_COPY_REPO` (`0` evita copiar el
repo local), `KAVRION_REPO_PUBLIC_KEY` (modo legado offline; clave pública del
repo firmado si no está en `$KAVRION_REPO_DIR/kavrion.pub`),
`KAVRION_ARCH_REPO_URL` (repositorio Arch local/offline),
`KAVRION_OFFLINE=1`, `X_KAVRION_ARCH_MIRROR` (primer mirror Arch),
`KAVRION_ENABLE_NETWORKMANAGER` (`0` desactiva NetworkManager; por defecto
habilitado), `X_AUR_TOOLS`, `X_AUR_XFETCH`, `X_AUR_XTOP`,
`KAVRION_AUR_TOOLS_STRICT`, `XPM_BUILD_JOBS`, `X_KERNEL_ESP_DIR`,
`X_KERNEL_ESP_IS_DIR=1`, `X_KERNEL_STAGE_DIR`, `X_INSTALL_JSON`,
`X_CONFIG_OUT`, `X_DRY=1`, `X_AUTO=1`, `X_AUTO_DEBUG=1`, `X_POWEROFF=1`,
`X_INSTALL_LOG`, `X_INSTALL_KERNEL_PARAMS`, `X_INSTALL_EXTRA_PACKAGES`. No hay
variables para desactivar firmas: la verificación es obligatoria.

NetworkManager queda habilitado por defecto (`networkmanager=yes` en el JSON o
`KAVRION_ENABLE_NETWORKMANAGER=1`); se desactiva con `"networkmanager":"no"` en
el JSON o `KAVRION_ENABLE_NETWORKMANAGER=0`, en cuyo caso el instalador
enmascara `NetworkManager.service`, `systemd-resolved.service` y
`systemd-networkd.service`. Siempre escribe
`/etc/NetworkManager/conf.d/10-kavrion-dns.conf` (`dns=default`,
`rc-manager=file`). La red puede activarse o desactivarse después con
`systemctl unmask NetworkManager && systemctl enable --now NetworkManager` o
enmascarando los servicios. En la validación E2E, NetworkManager gestionó
`lo`/`eth0` como connected (externally), `eth0` tuvo `10.0.2.15/24`, la ruta
por defecto `10.0.2.2`, `/etc/resolv.conf` contenía `nameserver 10.0.2.3` y
HTTP/TCP a `10.0.2.2` funcionó.

El instalador escribe `/etc/fstab` solo con `/tmp`: `kavrion-init` monta la
raíz ext4 y `systemd-boot` lee la ESP; el kernel Kavrion no tiene driver vfat,
así que `/boot` no debe montarse en runtime. Por la misma razón la
actualización del KBI se hace desde el live/instalador, no desde el sistema
instalado con el kernel Kavrion.

## 7. Medio live (`iso/`, legado) y `mkxiso` (oficial)

El generador oficial de ISO de X (kernel Kavrion) es **`mkxiso`** con los
perfiles `mkxiso/profile` (online) y `mkxiso/profile-full` (Hyprland); desde la
raíz del workspace se construye con `scripts/build-iso-online.sh`:

```bash
bash scripts/build-iso-online.sh
KAVRION_ISO_PROFILE=mkxiso/profile-full bash scripts/build-iso-online.sh
```

El script compila `xpm`, `xpkg`, `xpm-aur` y el kernel UEFI, genera el
initramfs oficial, normaliza el timestamp PE y llama a `mkxiso`; el ISO no
lleva `.xp` ni repo Kavrion local. ISO online final (2026-12-22):
`out/kavrion-live-final65/kavrion-2026.12.20-x86_64.iso`, SHA-256
`616997ff3358909a37fbee90251b6f1ecc8ce667f5e96a9510e171d2924cb665`,
reproducible bit a bit con `SOURCE_DATE_EPOCH=1797724800` (dos workdirs limpios:
`out/kavrion-live-final65/` y `out/kavrion-live-final66/`;
`KAVRION_ALA_DATE=YYYY/MM/DD` congela paquetes online si se necesita). El live
arranca el KBI/initramfs live de Kavrion (ISO9660 + SquashFS + loop + overlay,
systemd-boot UEFI), sin kernel Arch ni `quiet`, con trazas `X (Kavrion): ...`;
los menús usan `X (Kavrion)`, `Startup finished` quedó en ~2,3-3,6 s y el hook de
branding escribe `os-release` `NAME/PRETTY_NAME="X"`/`ID=x`/`ID_LIKE=arch`,
`/etc/issue` `X (Kavrion)`, hostname `x`, MOTD X, elimina `/etc/arch-release`,
enmascara el timer de `archlinux-keyring` y marca los binarios systemd live
(`-arch` -> `-kavr`). `tty1` autologuea root y ejecuta `xinstall`; al salir o
con `kavrion.no_tui=1` queda shell con `xpm`/`xpm-aur` y `/etc/xpm.conf`
online. El sistema instalado arranca con Kavrion y su initramfs. El instalador
fija `parallel_downloads = 32` y `xpm` amortigua la extracción regular con
`BufWriter` de 1 MiB (`XPM_EXTRACT_WORKERS=1`), reduciendo la autoinstalación
core de ~24 min a ~12 min 20 s.

El perfil `iso/` de este repo basado en `mkarchiso` queda **marcado como
legado** (encabezados de `build-iso.sh`/`profiledef.sh` y aviso al ejecutarse);
se conserva para no romper laboratorios existentes, pero no es la ruta de
release. Su `/etc/xpm.conf` live usa firmas requeridas y no contiene mirrors de
prueba.

`iso/` es un perfil `mkarchiso`:

- paquetes Arch del live (`base`, `linux`, `linux-firmware`,
  `archlinux-keyring`, `arch-install-scripts`, `mkinitcpio-archiso`,
  `dosfstools`, `e2fsprogs`, `gptfdisk`, `grub`, `systemd` (incluye
  systemd-boot), `efibootmgr`, `networkmanager`, `iwd`, `gum`, etc.);
- `grub/grub.cfg` con entrada interactiva y entrada de autoinstalación
  (`kavrion.auto=1 console=ttyS0 kavrion.poweroff=1`);
- `airootfs` con autologin root en `tty1`/`ttyS0`, `.zlogin`,
  `root/.bash_profile` (ejecuta `.automated_script.sh` y luego `xinstall` en
  `tty1`; con `auto`/`no_tui` en cmdline no lanza `xinstall`), drop-in
  `getty@tty1.service.d/autologin.conf` (`agetty --autologin root --noclear`),
  enlace `getty.target.wants/getty@tty1.service`, script de automatización y
  `xinstall`; `.automated_script.sh` espera como máximo 120 s a la red y avisa
  si falla;
- `iso/profiledef.sh` declara permisos de los ficheros del live;
- `iso/build-iso.sh` construye antes el repositorio local con
  `tools/build-packages.sh`, verifica `kavrion.db`/`kavrion.files` y al menos
  6 `.xp` en el repo preparado, superpone `xpm`, `xpkg`, `scripts/`,
  `installer/` y el repo local en `airootfs`, ejecuta `mkarchiso` y falla si
  no se produce una ISO no vacía.

El live legado basado en `mkarchiso` usa el kernel Arch `linux`; la ruta oficial
`mkxiso` ya arranca con Kavrion real (ISO9660 + SquashFS + loop + overlay,
initramfs live y KBI UEFI). Queda pendiente repetir el E2E interactivo
full/Hyprland con el nuevo live, el release firmado y el hardware físico.

## 8. Pruebas

`tests/run.sh` ejecuta:

- sintaxis de `PKGBUILD`, `scripts/`, `installer/` (incluidos `validate.sh`,
  `guard.sh`, `xpm_conf.sh`, `desktop.sh`, `network.sh`, `configurator.sh`,
  `autoinstall.sh` y `ui.sh`), `tools/` e `iso/`;
- compilación del initramfs oficial con doble build reproducible (`init` e
  `initramfs.cpio` idénticos, uid/gid/mtime 0, sin ruta fuente), ELF estático y
  datos de montaje (`/run` 0755, `/dev/shm` 1777) sin
  `SYSTEMD_LOG_TARGET=console` pero con `--show-status=yes`;
- pruebas Lua de Hyprland (`hypr-software-defaults-test.lua` y
  `settings_version_gate_test.lua`) si hay `lua5.5`;
- `tests/kernel-sync-test.sh`: KBI, sección `.kavrion`, entrada `systemd-boot`,
  idempotencia y `x kernel list`;
- `tests/installer-test.sh`: plan `X_DRY=1`, NetworkManager por defecto y
  opt-out (env y JSON), JSON con `jq`, rechazo de pacman/LUKS, listas sin
  kernels Linux, requisitos de `xpm-aur` y herramientas AUR opcionales,
  configuración xpm firmada (instalación/target/offline), helpers
  SDDM/sesiones/XKB, provisioning usuario, configurador interactivo en texto
  (opciones, EOF/cancelación, wipe, dualboot, disco pequeño, extras inválidos),
  ESP manual, brand X, systemd branding, ext4 sin journal, desmontaje limpio,
  título de arranque sin Linux/Arch, keyrings, AUR/online y guardas de ISO
  legado;
- validador de política, `shellcheck` y guardas de layout del kernel.

Validación local realizada en libvirt real (2026-12-22):

- `kernel-packaging/tests/run.sh` OK (252 checks `ok -`, shellcheck y guards),
  `mkxiso/tests/test.sh` 786/786, `xpm` 564, `xpkg` 335 y `xpm-aur` 83.
- ISO online final `out/kavrion-live-final65/kavrion-2026.12.20-x86_64.iso`
  (870.498.304 bytes, SHA-256
  `616997ff3358909a37fbee90251b6f1ecc8ce667f5e96a9510e171d2924cb665`),
  reproducible bit a bit con `SOURCE_DATE_EPOCH=1797724800` en dos builds con
  workdirs limpios (`out/kavrion-live-final66/`).
- **Live Kavrion real:** `libvirt-live-smoke.py --phase live` OK (dentro de
  `--phase all`): ISO9660 + SquashFS + loop + overlay, `X (Kavrion): ...`,
  `Startup finished in 3.628s`, `/proc/version` Kavrion, `uname -s=Linux` por
  ABI, `/etc/issue` `X (Kavrion)`, `os-release` X y nodos `/dev/sr0`,
  `/dev/vda`, `/dev/loop0`, `/dev/loop-control`; captura en `live-screen.ppm`.
- **Autoinstalación E2E `core` (`X_AUR_TOOLS=0`) e `installed`:** desde el ISO
  online con `cidata` hasta `KAVRION_INSTALL_DONE`, validación completa, sin
  `target is busy` ni `warning: target filesystems busy`; el qcow2 instalado
  arranca solo por `systemd-boot` -> KBI -> Kavrion (`kavrion-init: root
  mounted /dev/vda2 init=/usr/lib/systemd/systemd`), login `x`/`kavrion`,
  `/proc/version` Kavrion y `os-release` X. Ciclo `--phase all` completo:
  13 min 25 s (autoinstalación core ~12 min 20 s frente a ~24 min antes).
- **E2E interactivo `full`/Hyprland:** el ciclo anterior con live de
  compatibilidad Arch (1257 s, AUR vía `xpm-aur`, SDDM/login `x`) queda como
  referencia histórica; repetirlo con el nuevo live Kavrion está pendiente.
- **Marca/identidad:** `os-release` `NAME/PRETTY_NAME="X"`/`ID=x`/`ID_LIKE=arch`,
  `/etc/issue` `X (Kavrion) (\l)`, títulos de arranque `X (Kavrion ...)`,
  `/proc/version` `Kavrion version 0.1.0-kavrion (Kavrion) #1 Kavrion 0.1.0`,
  `uname -s` `Linux` por ABI; sin cadenas de marca ajenas en arranque/login
  (salvo `uname -s`); el live Kavrion no usa `quiet`.
- **Histórico 2026-12-17:** E2E offline `core` con repo Arch offline y repo
  Kavrion local (210 paquetes consultables, 36 obligatorios), autoinstalación
  con `cidata` en 58 s y arranque ~28 s
  (`Startup finished in 250ms (kernel) + 24.897s (userspace) = 25.148s`);
  superado por la validación online actual. El modo legado con
  `tools/build-packages.sh` (6 `.xp` base + 5 extras AUR, repo firmado) sigue
  disponible para pruebas offline.
- Logs y artefactos locales de laboratorio (no versionados).

Limitaciones de la validación:

- LUKS y btrfs están fuera del MVP (solo UEFI + raíz ext4 sin journal).
- ISO9660, SquashFS, loop y overlay están implementados y son la base del live
  Kavrion; quedan pendientes el E2E interactivo full/Hyprland con el nuevo
  live, el release firmado y el hardware físico UEFI/Secure Boot/TPM.
- `systemd` marca taint `old-kernel` porque el número `0.1.0` es menor que el
  umbral base 5.14; el aviso es benigno.
- `polkit.service` falla en el perfil `core` mínimo por falta de `polkitd`; en
  la VM `full`/Hyprland `systemd` queda `degraded` solo por
  `power-profiles-daemon`.
- Hardware físico UEFI con Secure Boot/TPM 2.0 reales pendiente.

Pendientes obligatorios del propietario (cerrados el 2026-12-17):

1. Identidad del kernel corregida (`uname`/`hostnamectl` muestran Kavrion;
   sysname `Linux` se mantiene).
2. Tiempo de arranque reducido a ~28 s de pared (25.148 s de startup de
   systemd).
3. `xinstall` completado con validación (`validate.sh`), aprovisionamiento
   fatal y E2E de `core` y autoinstalación con `cidata`.

Cerrados el 2026-12-22:

1. Live Kavrion real (ISO9660/SquashFS/loop/overlay, initramfs live, KBI UEFI)
   con ISO online reproducible bit a bit y validada en libvirt (`live`, `auto`
   core con `X_AUR_TOOLS=0` e `installed`).
2. Autoinstalación core reducida de ~24 min a ~12 min 20 s con `BufWriter` de 1 MiB y bins por tamaño en el heap del kernel (`free-list-alloc`)
   en la extracción regular de `xpm` y `parallel_downloads = 32`.
3. Desmontaje limpio sin fallback perezoso y marca X + Kavrion en live e
   instalado.

Otros pendientes:

- cablear `source=()` en el `PKGBUILD` desde el tarball de `xtask dist` y
  validar en chroot limpio;
- publicar la release firmada de `[x]` con SBOM (kernel, política, scripts,
  módulos y herramientas);
- validar hardware físico UEFI, Secure Boot/TPM reales;
- E2E interactivo full/Hyprland con `final65` y login gráfico SDDM validados;
- separar la capa opcional equisdots si se quiere distribuir fuera del perfil
  `full`/Hyprland.
