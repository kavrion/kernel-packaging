# 02 — Initramfs, empaquetado y aprovisionamiento

[← Índice de instalador-y-iso](../instalador-y-iso.md) · [Anterior: estado, alcance y estructura](01-estado-alcance-estructura.md) · [Siguiente: instalador →](03-instalador.md)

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
   `/dev/shm` con `mode=1777` y `/run` con `mode=0755`. El servicio neutral
   `tmpfs` usa por defecto `mode=0755`; el perfil Linux inyecta `mode=1777`
   desde `abi-linux/src/dispatch/fs/mount.rs` cuando falta `mode=`, y `init`
   pasa ambos modos explícitos para que `/run` no quede sticky world-writable
   ni systemd marque sus ficheros generados como world-writable.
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

El stub UEFI (`repos/kernel/src/bin/uefi.rs`) acepta las opciones de arranque
que entrega `systemd-boot`/`LoadImage` (UTF-16LE de UEFI o bytes ASCII) y las
pasa en `BootInfo.cmdline`; `repos/kernel/src/init.rs` las registra en el
backend de procesos y se publican en `/proc/cmdline`.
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
directamente `kernel.efi`, `initramfs.cpio`, metadatos, política, scripts
(incluidos `tools/hyprland-install.sh` y `assets/`), instalador y binarios
herramientas, y crea `current`.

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
En la validación histórica, NetworkManager gestionó `lo` y `eth0` como connected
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

Payload Hyprland/equisdots desplegado por `x setup --user`
(`scripts/install/user-seed.sh`) y `scripts/tools/hyprland-install.sh`:

- No hay snapshot vendorizado de equisdots en el repositorio: `tests/run.sh`
  falla si existe `scripts/config` o `scripts/config/equisdots`.
  `hyprland-install.sh` clona `equisdots/dots` upstream
  (`UPSTREAM_URL="https://github.com/equisdots/dots.git"`, `X_HYPR_REF=main`
  por defecto, `X_APP_REF=main`, `X_LOGIN_REF=$X_HYPR_REF`), hace prefetch en
  paralelo de los clones gestionados (`prefetch_equisdots_repos`, incluido
  `timex`) y ejecuta el instalador oficial `dots install` (payload, plugins,
  SDK, registro de plugins y ajustes); después exige `Shell.qml` y
  `hyprland.lua` antes de continuar.
- Si `X_HYPR_SKIP_PACKAGES` no es `1`, instala la lista oficial (Hyprland,
  portals, Quickshell, kitty, fuentes, etc.) y AUR con `xpm-aur`/helper
  según memoria; el instalador llama a este script con
  `X_HYPR_SKIP_PACKAGES=1` porque los paquetes ya los puso `xpm`.
- `scripts/install/user-seed.sh` siembra el home desde `/etc/skel`/config,
  escribe `environment.d/10-kavrion-locale.conf` (`LANG`, `XKB_DEFAULT_*` y
  `QT_QUICK_BACKEND=software`; no fuerza `LIBGL_ALWAYS_SOFTWARE`) y
  `hypr/config/user-input.lua` (cargado al final por upstream): teclado,
  `GBM_BACKEND=dri`, XWayland activado, blur/sombras/animaciones desactivados
  para llvmpipe y autostart diferido de Quickshell; también genera configs
  mínimas de teclado para Sway y Niri.
- `hyprland-install.sh` aplica helpers X adicionales: `ensure_default_wallpaper`
  copia `kavrion-default.png` a `~/Pictures/Wallpapers`,
  `~/.config/hypr/wallpapers` y cachea
  `~/.cache/quickshell/wallpaper_picker/current_wallpaper.png`; instala
  `xwww`/`xwww-daemon` con versión fijada (`XWWW_VERSION=v0.13.2`) o desde
  `X_HYPR_XWWW_BIN_DIR`; sincroniza configs de apps de `xscriptor-colors`
  (kitty/starship/nvim) y `theme-sync`; añade fuentes Hack Nerd con
  `X_HYPR_FONT_SHA256` opcional; instala el tema SDDM de `equisdots/login`,
  `pam.d/quickshell`, habilita NetworkManager/SDDM/power-profiles-daemon/
  bluetooth y PipeWire/WirePlumber/easyeffects de usuario, y enmascara
  `swayosd-libinput-backend.service` (falla en bucle por seat/D-Bus; el shell
  dibuja su propio OSD).
- Variables soportadas por `hyprland-install.sh`: `X_HYPR_REF`,
  `X_APP_REF`, `X_LOGIN_REF`, `XWWW_VERSION`, `X_HYPR_FONT_URL`,
  `X_HYPR_FONT_SHA256`, `X_HYPR_XWWW_BIN_DIR`, `X_HYPR_BASE`,
  `X_HYPR_DRYRUN`, `X_HYPR_PREFETCH`, `X_HYPR_KEEP_SRC`,
  `X_HYPR_SKIP_PACKAGES`, `X_HYPR_SKIP_SYSTEM`, `X_HYPR_SKIP_NVIDIA` y
  `X_HYPR_ENABLE_SDDM`.
