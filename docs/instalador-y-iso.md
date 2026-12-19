# Instalador, scripts y medio live

> **Modo online del ISO (Kavrion kernel / X Linux):** el medio live de
> producción no incluye repositorio local ni paquetes `.xp`. El ISO lleva el
> kernel Kavrion (`kernel.efi` + `initramfs.cpio`), los scripts de
> aprovisionamiento/instalador y los binarios `xpm`/`xpkg`/`xpm-aur` como
> archivos directos. `xinstall` instala el userland Arch desde mirrors
> oficiales online, instala los extras AUR con `xpm-aur`, copia esos activos
> directos al target y deja `/etc/xpm.conf` apuntando solo a repos oficiales
> (sin `[[repo]] kavrion` ni `/var/lib/kavrion/repo`). El ISO se construye con
> `scripts/build-iso-online.sh` del workspace. El modo con repo local firmado
> queda como compatibilidad histórica para pruebas.

Este documento describe el port a Kavrion de los scripts de instalación y
aprovisionamiento de X Linux/equislinux, el empaquetado con `xpkg` y la
construcción del medio live con `xinstall`.

## 1. Alcance

El objetivo es instalar un sistema X/Arch completo usando **xpm** como gestor
de paquetes y **xpkg** como constructor, con el kernel Kavrion como proveedor
de `linux`:

- `kavrion-kernel` aporta `kernel.efi` e `initramfs.cpio` y provee `linux`.
- `kavrion-kernel-policy` aporta la política opt-in que xpm aplica en el
  sistema instalado.
- `kavrion-scripts` aporta `x` (`x setup`, `x kernel sync`, `x kernel list`,
  `x info`, `x update`) y los scripts de `xinstall`.
- `xpm`, `xpkg` y `xpm-aur` se empaquetan en el repositorio local para que el
  sistema instalado conserve las herramientas nativas; `xpm-aur` es
  obligatorio (helper AUR que tramita las transacciones por `xpm`).

Restricciones actuales del kernel Kavrion que el instalador respeta:

- **Solo UEFI.** El kernel es una aplicación PE/EFI; no hay arranque BIOS.
- **Raíz ext4.** El VFS solo monta ext4 (RW/RO), tmpfs, proc, sysfs,
  cgroup2, devtmpfs, devpts, 9p, cpio/initramfs y overlay. El instalador crea
  una raíz ext4 y no ofrece btrfs.
- **Sin LUKS/dm-crypt.** LUKS se rechaza en la validación del instalador.
- **Sin módulos Linux/DKMS.** Los drivers son los del kernel/KMA; las fases de
  hardware no instalan módulos Linux ni NVIDIA DKMS. El escritorio Wayland y
  los paquetes de usuario se instalan con xpm.
- **Arranque:** `systemd-boot` + Kavrion Boot Image (KBI) en
  `/boot/EFI/Linux/kavrion-<version>.efi`, con entrada
  `/boot/loader/entries/kavrion.conf` y `root=UUID=<root> rw`.

La capa equisdots/escritorio personalizado no se instala por defecto: queda
como capa opcional de paquetes/perfil/sesión.

## 2. Estructura

```text
kernel-packaging/
├── initramfs/              # /init genérico (ELF freestanding + cpio)
├── scripts/                # CLI x y fases de aprovisionamiento (XBUILD)
├── installer/              # xinstall, configurador, autoinstalación, validate.sh y listas
├── tools/build-packages.sh # xpkg + repositorio local kavrion.db
└── iso/                    # perfil mkarchiso LEGADO y build-iso.sh (oficial: mkxiso)
```

## 3. Initramfs oficial

`initramfs/init.c` es un `/init` freestanding (sin libc) enlazado con
`initramfs/init.ld` a `0x400000`. Lo compila `initramfs/build.sh`, que genera
`init` y un `initramfs.cpio` newc reproducible de ~13 KiB.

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
   binario. La captura de logs del kernel (`journalctl -k`) depende de que el
   kernel exponga `/dev/kmsg` o `syslog(2)`.

El stub UEFI (`kernel/src/bin/uefi.rs`) acepta las opciones de arranque que
entrega `systemd-boot`/`LoadImage` (UTF-16LE de UEFI o bytes ASCII) y las pasa
en `BootInfo.cmdline`; `kernel/src/init.rs` las publica en `/proc/cmdline`.
El `PKGBUILD` usa este initramfs oficial al construir desde el workspace.

`systemd-boot` con `efi` + `options root=UUID=...` está validado en
QEMU/OVMF: el kernel arranca desde el KBI con initramfs embebido, `init`
encuentra la raíz por UUID y systemd llega al login prompt. La identidad
instalada es `uname -a` -> `Linux kavrion 0.1.0-kavrion #1 Kavrion 0.1.0
x86_64 GNU/Linux`; `hostnamectl` muestra `Operating System: Kavrion` y
`Kernel: Linux 0.1.0-kavrion`; `/proc/sys/kernel/osrelease` es
`0.1.0-kavrion` y el sysname sigue siendo `Linux`.

## 4. Empaquetado con xpkg

`tools/build-packages.sh [OUT_DIR]` (por defecto
`cache/kavrion-repo` en el workspace) realiza:

1. `cargo xtask uefi --release --offline` y `initramfs/build.sh`.
2. Prepara `artifacts/` (`kernel.efi`, `initramfs.cpio`, `version`, `abi`,
   `arch`, `module-abi`, `pkgbase`).
3. `xpkg kavrion kernel --artifacts ... --outdir ... --release <pkgrel>`.
4. `xpkg build -f policy/XBUILD` (`kavrion-kernel-policy`).
5. `xpkg build -f scripts/XBUILD` (`kavrion-scripts`, que incluye `installer/`).
6. Empaqueta los binarios `xpm` y `xpkg` construidos desde `repos/` y
   `xpm-aur` (`XPM_AUR_BIN`, `repos/xpm-aur` o el fixture de `cache/`) como
   paquetes `.xp` para el repositorio local. `xpm-aur` declara
   `xpm>=0.1.0-30`, `git`, `xz`, `gcc-libs` y `arch-install-scripts`, con
   `base-devel`/`pacman` opcionales.
6b. Importa como `.xp` los extras AUR del escritorio Hyprland
   (`quickshell-git`, `swayosd-git`, `bibata-cursor-theme`, `mpvpaper`,
   `networkmanager-dmenu-git`) desde paquetes Arch prebuilt
   (`KAVRION_AUR_PREBUILT_DIR`, `cache/aur-packages`,
   `~/.cache/xpm-aur/packages` o `/var/cache/pacman/pkg`). La receta temporal
   conserva dependencias, `provides` y `conflicts` del `.PKGINFO` y extrae el
   contenido con `bsdtar`. Sin paquetes prebuilt avisa y continúa con los 6
   paquetes base; `KAVRION_REQUIRE_AUR_EXTRAS=1` falla si falta alguno. La
   lista oficial `desktop-hyprland.x86_64` no incluye estos nombres: viven en
   `desktop-hyprland.aur` y se instalan con `xpm-aur` en instalaciones online;
   los `.xp` prebuilt firmados del repo local son el fallback offline.
   `xpkg` emite extensiones GNU long-name para rutas largas de Quickshell.
7. Crea el repositorio local en `OUT_DIR/repo/`:
   - copia los `.xp` (y `.xp.sig` si hay firma) al directorio;
   - ejecuta `xpkg repo-add [--sign] "$repo/kavrion.db" <pkg>` por paquete.
   - Firma: con `KAVRION_REPO_SIGN_KEY` (clave secreta OpenPGP fuera del
     repo) `xpkg.conf` usa `sign = true` + `sign_key`; `repo-add --sign` firma
     `kavrion.db`, `kavrion.files` e `history.json`, y se publica
     `kavrion.pub` (desde `KAVRION_REPO_PUBLIC_KEY` o exportada con `gpg`).
     `KAVRION_REQUIRE_SIGNED_REPO=1` hace fatal la falta de firma. Sin clave el
     script avisa y genera un repo sin firmar que el instalador rechaza por
     defecto. Las claves de release son decisión del propietario.

Nota de contrato: `xpm sync` busca exactamente `<repo>.db` y `<repo>.files`.
Por eso el `repo-add` debe usar `kavrion.db` (no `kavrion.db.tar.zst`) y los
`.xp` deben estar copiados en el mismo directorio que la base.

El paquete `.xp` de `kavrion-kernel` generado por `xpkg kavrion kernel` sigue
el layout documentado en `repos/xpkg/docs/kavrion.md` (kernel, initramfs y
metadatos bajo `usr/lib/kavrion/kernel/<ver>-kavrion/`). El instalador crea el
symlink `current` y `x kernel sync` acepta un único directorio `<ver>-kavrion`
aunque `current` falte.

## 5. Aprovisionamiento (`scripts/`)

El paquete `kavrion-scripts` instala `/usr/share/kavrion/scripts` y el enlace
`/usr/bin/x`.

| Comando | Efecto |
|---|---|
| `x setup` | Fases root `config` -> `hardware` -> `login` -> `post-install`. |
| `x setup --user` | Siembra el home desde `/etc/skel` y sincroniza `config/` con backups. |
| `x kernel sync [--cmdline TEXT] [--dry-run] [--stage]` | Construye el KBI con `objcopy`, lo verifica (PE/EFI/subsistema/initramfs embebido) antes de cambiar el default, publica entrada `systemd-boot`, initramfs de fallback, `kavrion-previous.conf` y backups; `--stage` escribe en `/var/lib/kavrion/boot-stage` con marca `PENDING`. |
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
- escribe `<ESP>/loader/entries/kavrion.conf` con `efi` y `options`, y crea
  `loader.conf` si falta con `default kavrion.conf` y `timeout 0` (normaliza
  `default`/`timeout` de imágenes anteriores y conserva el resto de claves);
- obtiene la cmdline de `--cmdline`, `X_KERNEL_CMDLINE`,
  `/etc/kernel/cmdline` o `/proc/cmdline` (derivando `root=UUID=... rw` si
  falta).

Payload equisdots desplegado por `x setup --user` / `hyprland-install.sh`:

- el snapshot vendorizado incluye `equisdots/shell/core/sdk/` copiado de
  `equisdots/plugin-sdk/qml` (Apache-2.0; ver `core/sdk/LICENSE` y `NOTICE`);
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
   fallback de texto (`ui.sh`, `X_INSTALL_PLAIN=1` fuerza texto); disco, modo
   wipe/dualboot, ESP (2 GiB por defecto o manual 4/6/8/10 GiB), idioma,
   locale, teclado, timezone, hostname/usuario/contraseña, perfil
   `full`/`core`, escritorio opcional (`none`/`sway`/`hyprland`/`niri`/`kde`),
   virtualización opcional y la pregunta "Enable NetworkManager on first boot?"
   (por defecto `yes`). No ofrece LUKS ni btrfs; fija `backend=xpm`,
   `bootloader=systemd-boot`, `kernel=kavrion-kernel` y `encryption=no`.
   Escribe JSON en `/tmp/x-install.json` (permisos `0600`) con
   `"networkmanager":"yes|no"`.
2. **Disco** (`install.sh`): exige UEFI; en `wipe` espera a que aparezcan los
   dispositivos de bloque y crea GPT con ESP FAT32 + raíz ext4; en `dualboot`
   exige GPT, registra las particiones existentes, reutiliza el ESP y crea la
   raíz ext4 en el espacio libre (mínimo `min_size`, 8 GiB por defecto), y
   tras `sgdisk` selecciona la única partición nueva (sin `tail -1` a ciegas);
   monta raíz y ESP en `/mnt` y `/mnt/boot`. Al final reintenta el unbind y
   hace fallback lazy antes de un `umount` estricto; si falla, muere.
3. **Paquetes con xpm**: configura repos Arch `core`/`extra` (o
   `KAVRION_ARCH_REPO_URL`) y el repositorio local `kavrion`
   (`file://$KAVRION_REPO_DIR`), prepara el keyring en `/mnt/etc/xpm/gnupg`, y
   ejecuta:
   - `sync`;
   - `filesystem`, `bash` y `archlinux-keyring` con `--scriptlets=skip`;
   - `base` con `--scriptlets=auto`;
   - `kavrion-kernel-policy` (datos), escribe `/etc/kavrion/profile=kavrion`;
   - `xpm`, `xpkg` y `xpm-aur` si están en el repo local;
   - `kavrion-kernel` y `kavrion-scripts`;
   - listas `core.x86_64` + `full.x86_64` (solo perfil `full`) +
     `desktop-<escritorio>.x86_64` (incluye `gnome`) + `virtualization.x86_64`
     según elección; los `desktop-*.aur` se reservan para `xpm-aur`.
   Que falten las listas, `xpm`, `xpkg`, `xpm-aur` o el repo local es fatal.
   Los paquetes se instalan con la configuración temporal de xpm:
   mirrors oficiales de Arch (o `KAVRION_ARCH_REPO_URL` en offline/tests) y
   repo `kavrion` con `sig_level="required"` y `database_sig_level="required"`;
   Arch usa `sig_level="required"` y `database_sig_level="optional"`.
   `alpm_hooks=false` y `scriptlet_allowlist` limitan la ejecución de hooks y
   scriptlets; la política además deniega comandos de `pacman`/`depmod`/
   `mkinitcpio`/`systemd-hook`/`dkms`/`dracut`. Como los hooks están
   desactivados, el instalador ejecuta finalizers seguros e idempotentes
   (`glib-compile-schemas`, `gtk-update-icon-cache`, `update-desktop-database`,
   `update-mime-database`, `gdk-pixbuf-query-loaders`, `fc-cache`) y la
   validación exige `gschemas.compiled` cuando hay escritorio o perfil `full`.
   Copia el
   repositorio local al target (`/var/lib/kavrion/repo`) si ocupa <=512 MiB,
   salvo `KAVRION_COPY_REPO=0` explícito (avisa si no se copia). Crea el
   symlink `current` en `/usr/lib/kavrion/kernel/` si hay un directorio
   `<version>-kavrion`. Durante la instalación se usa `XPM_KAVRION=0` para no
   depender del `x` del live al instalar el kernel; la política queda activa en
   el sistema final. Después ejecuta de forma estricta `ldconfig`,
   `systemd-sysusers`, `systemd-tmpfiles`, `systemd-machine-id-setup`,
   `systemd-hwdb update`, copia `/usr/lib/udev/hwdb.bin` a
   `/etc/udev/hwdb.bin` (se comprueba allí), enmascara
   `systemd-hwdb-update.service`, actualiza el catálogo de journal y ejecuta
   `update-ca-trust` si existe.
4. **Sistema**: escribe `/etc/kernel/cmdline` (`root=UUID=<root> rw` más
   `kernel_params`), `/etc/fstab` (solo `/tmp`), locale, teclado, timezone,
   hostname, identidad Kavrion en `/etc/os-release`, `/usr/lib/os-release` e
   `/etc/issue`, usuario, grupos, sudoers y servicios. En concreto:
   - comprueba que exista la zona horaria, exige que `locale.gen` habilite el
     locale y que `locale-gen` termine bien;
   - elimina el generador
     `/usr/lib/systemd/system-environment-generators/10-arch`;
   - enmascara `archlinux-keyring-wkd-sync.timer`;
   - marca la versión de `/usr/lib/systemd/systemd` de forma independiente de
     la versión: detecta el token `<num>-arch` del binario y lo sustituye por
     `<num>-kavr`, sustituye `Detected architecture ` por
     `Detected machine type ` y verifica ambos cambios;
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
   - en KDE deshabilita `plasmalogin` y habilita `sddm`; con virtualización
     habilita `libvirtd.socket` y `virtlogd.socket`;
   - persiste las conexiones WiFi usadas si las hubo.
   El usuario recibe shell y grupos `wheel`, `video`, `render`, `input` y
   `audio` (y `kvm`/`libvirt` con virtualización); si el usuario ya existía se
   corrigen shell y `wheel` con `usermod`. Los fallos al añadir grupos son
   fatales (grupos inexistentes avisan).    `sudoers` se valida con `visudo`, con
   drop-in de respaldo si falla. El skel se siembra en el home. No hay
   instrumentación de debug en `install.sh`.
   Antes de los AUR opcionales, `install_desktop_aur_packages` instala los
   paquetes de los `desktop-*.aur` con `xpm-aur -S --aur --needed --noconfirm`
   como usuario normal (con `HOME`/`USER` y `XPM_ALPM_HOOKS_DIRS`), mediante
   un drop-in temporal `x-aur-install` (`%wheel ALL=(ALL) NOPASSWD: ALL`,
   `Defaults env_keep += "XPM_ALPM_HOOKS_DIRS"`) que se valida con `visudo` y
   se elimina siempre; limpia `transaction.lock` antes/después para evitar
   bloqueos root-owned. En offline (`KAVRION_OFFLINE=1`/repo `file://`) o si
   AUR no responde, usa los `.xp` prebuilt firmados presentes en el repo
   Kavrion; si falta alguno o falla `xpm-aur`, el fallo es fatal (la
   validación posterior también falla). Después, `install_aur_tools` intenta
   instalar `xfetch-core-bin` y `xtop-bin` (`X_AUR_XFETCH`/`X_AUR_XTOP`) vía
   `xpm-aur` si la red/AUR está disponible, salvo `X_AUR_TOOLS=0`,
   `KAVRION_OFFLINE=1` o repo Arch `file://`; un fallo se reporta con aviso
   claro y no aborta por defecto (`KAVRION_AUR_TOOLS_STRICT=1` lo hace
   fatal). `xpm-aur` en sí es obligatorio y su ausencia en el target es fatal.
5. **Aprovisionamiento**: `arch-chroot /mnt /usr/bin/x setup` (con
   `X_ENABLE_NETWORKMANAGER` propagado) y `runuser -u <user> -- x setup
   --user`; los fallos de aprovisionamiento de sistema y usuario son fatales.
   `post-install.sh` no registra éxito de identidad si no hay
   `x-release-apply`: conserva el branding del instalador y trata el fallo
   como fatal. `config.sh` copia los subdirectorios y ficheros de nivel
   superior de `/etc` salvo `README.md`; `jget` usa `jq` si está disponible
   con fallback `sed` mejorado.
6. **Arranque**: `bootctl --esp-path=/boot install`; si falla, avisa y usa el
   fallback EFI explícito. Copia `systemd-boot` en `EFI/BOOT/BOOTX64.EFI` si
   falta y valida tanto `EFI/BOOT/BOOTX64.EFI` como
   `EFI/systemd/systemd-bootx64.efi` (cabeceras PE); ejecuta
   `x kernel sync --cmdline ...`, que exige una ESP vfat montada (salvo
   `X_KERNEL_ESP_DIR` o `X_KERNEL_ESP_IS_DIR=1`; falla claro en un sistema
   instalado con `/boot` ext4), corrige `loader.conf` (`default kavrion.conf`,
   `timeout 0`) y exige el KBI `kavrion-*.efi` en `/boot/EFI/Linux`.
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
   - consulta de xpm (`--format tsv` con fallback plano), todos los paquetes
     obligatorios (`filesystem`, `bash`, `base`, `archlinux-keyring`,
     `kavrion-kernel-policy`, `kavrion-kernel`, `kavrion-scripts`, `xpm`,
     `xpkg`, `xpm-aur` y listas `core`/`full`/`desktop`/`virtualization`,
     incluidas las listas `.aur`) y ausencia de kernels Arch;
   - ejecutables (systemd, `x`, `xinstall`, `xpm`, `xpkg`, `xpm-aur` con
     `xpm-aur --version`, bash, sudo, nmcli, ssh, objcopy, objdump, bootctl,
     shell del usuario, binarios de escritorio/virtualización), layout del
     kernel, `/etc/kavrion/profile`,
     política, `x info` y `x kernel list`; `/etc/xpm.conf` con
     `sig_level="required"`, `alpm_hooks=false`, `scriptlet_allowlist`,
     `arch_keyring_dir`, repo Kavrion firmado y keyrings con claves públicas;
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
     dbus de usuario. Con `sway`/`niri`/`kde` solo se exige su binario como
     antes; el perfil `core` no ejecuta ninguna comprobación de escritorio;
   - hostname/hosts, `os-release`/`issue`, locale/locale generado,
     `vconsole.conf`, timezone/localtime, `fstab`, cmdline, eliminación de
     `10-arch`, marcas `.updated` de `/etc` y `/var` relativas a `/usr`,
     `hwdb.bin` y marcas del parche de systemd;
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
     `efi` existente
     y `options` iguales a la cmdline, sección `.kavrion` en el KBI y sha256
     del initramfs de fallback igual al del paquete.
   Cada fallo incrementa `VALIDATION_FAILURES`; `install.sh` muere con
   `post-install validation failed` antes de `KAVRION_INSTALL_DONE`. La primera
   ejecución E2E detectó 3 bugs reales con esta validación.

`autoinstall.sh` se activa con `KAVRION_AUTO=1` o
`kavrion.auto=1`/`xauto=1` en `/proc/cmdline`, y falla con código distinto de
cero si se pidió autoinstalación pero faltan `cidata` o el JSON. Monta el disco
con etiqueta `cidata` en `/run/cidata`, busca `x-install.json` o
`kavrion-install.json`, carga `x-install.env` antes de `network_setup`, llama a
`network_setup` (respeta `KAVRION_OFFLINE=1` y las variables WiFi), ejecuta
`install.sh` con `X_AUTO=1` y deja el log en `/tmp/kavrion-install.log`
(mensajes también por `ttyS0`/consola). Solo usa `bash -x` con
`X_AUTO_DEBUG=1` y comprueba el desmontaje de `cidata`. `installer.sh` unifica
`X_INSTALL_JSON` y `X_CONFIG_OUT`. El servicio `kavrion-autoinstall.service` lo
arranca en el live. `install.sh` apaga al terminar solo con `X_AUTO=1` y
`X_POWEROFF=1` o con `kavrion.poweroff=1`/`xfull.poweroff=1` en la cmdline.

Variables útiles de `install.sh`: `KAVRION_REPO_DIR`, `KAVRION_COPY_REPO`
(`0` evita copiar el repo local), `KAVRION_REPO_PUBLIC_KEY` (clave pública del
repo firmado si no está en `$KAVRION_REPO_DIR/kavrion.pub`),
`KAVRION_ARCH_REPO_URL` (repositorio Arch local/offline),
`KAVRION_OFFLINE=1`, `X_KAVRION_ARCH_MIRROR` (primer mirror Arch),
`KAVRION_ENABLE_NETWORKMANAGER` (`0` desactiva NetworkManager; por defecto
habilitado), `X_KERNEL_ESP_DIR`, `X_KERNEL_ESP_IS_DIR=1`, `X_KERNEL_STAGE_DIR`,
`X_INSTALL_JSON`, `X_CONFIG_OUT`, `X_DRY=1`, `X_AUTO=1`, `X_AUTO_DEBUG=1`,
`X_POWEROFF=1`, `X_INSTALL_LOG`. No hay variables para desactivar firmas:
la verificación es obligatoria.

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

El generador oficial de ISO de Kavrion / X Linux es **`mkxiso`**
(`<workspace>/mkxiso/mkxiso`, ver `mkxiso/README.md`). El perfil `iso/` de
este repo basado en `mkarchiso` queda **marcado como legado** (encabezados de
`build-iso.sh`/`profiledef.sh` y aviso al ejecutarse); se conserva para no
romper laboratorios existentes, pero no es la ruta de release. Su
`/etc/xpm.conf` live usa firmas requeridas y no contiene mirrors de prueba.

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

El live usa el kernel Arch `linux` (el kernel Kavrion no monta squashfs/ISO9660
todavía); el sistema instalado es el que arranca con Kavrion y su initramfs.

## 8. Pruebas

`tests/run.sh` ejecuta:

- sintaxis de `PKGBUILD`, `scripts/`, `installer/` (incluido `validate.sh`),
  `tools/` e `iso/`;
- compilación del initramfs oficial, cpio/ELF estático y datos de montaje
  (`/run` 0755, `/dev/shm` 1777) sin `SYSTEMD_LOG_TARGET=console` pero con
  `--show-status=yes`;
- `tests/kernel-sync-test.sh`: KBI, sección `.kavrion`, entrada `systemd-boot`,
  idempotencia y `x kernel list`;
- `tests/installer-test.sh`: plan `X_DRY=1`, NetworkManager por defecto y
  opt-out (env y JSON), JSON con `jq`, rechazo de pacman/LUKS, listas sin
  kernels Linux, requisitos de `xpm-aur` y herramientas AUR opcionales,
  guardas de validación/aprovisionamiento y hooks de la ISO;
- validador de política y guardas de layout del kernel.

Validación local realizada en QEMU/OVMF/KVM con la imagen de laboratorio:

- `cargo test --workspace`, `cargo fmt --check` y `cargo clippy` (host y UEFI):
  OK; `tests/run.sh` de `kernel-packaging`: OK.
- `tools/build-packages.sh` genera los 6 `.xp` base (incluido `xpm-aur`) y,
  con paquetes prebuilt en caché, los 5 extras AUR de Hyprland como `.xp`
  (11 en total) más `kavrion.db`/`kavrion.files`.
- `xpm` sincroniza el repo local y resuelve/instala `kavrion-kernel`,
  `kavrion-kernel-policy` y `kavrion-scripts`.
- **Instalación offline E2E (2026-12-17):** perfil `core` en QEMU/OVMF con
  repo Arch offline y repo Kavrion local; la validación post-instalación pasó
  (210 paquetes consultables, 36 obligatorios), NetworkManager habilitado y
  conectado, `KAVRION_INSTALL_DONE` y poweroff.
- **Autoinstalación E2E:** disco `cidata` ext4 (`/dev/vdc`) con
  `x-install.env` y `x-install.json`; instalación y validación completas en
  58 s.
- El disco instalado, arrancado solo con UEFI/OVMF (sin medio live), cargó
  `systemd-boot` -> KBI `kavrion-0.1.0.efi` -> kernel Kavrion -> initramfs
  oficial -> raíz ext4 por UUID -> systemd hasta el login prompt. Arranque de
  ~28 s de pared desde el lanzamiento de QEMU; systemd `Startup finished in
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
- En la VM instalada: `nmcli` muestra `lo`/`eth0` connected (externally),
  `eth0` `10.0.2.15/24`, ruta por defecto `10.0.2.2` y el usuario `x` uid 1000
  en `wheel/video/render/input/audio`. `polkit.service` falla en el perfil
  `core` mínimo (falta `polkitd`); el resto de servicios core arrancan.
- Evidencia local (fuera de git, ignorada):
  `cache/live-test/install-test-serial.log`, `install-e2e.log`, `auto-e2e.log`,
  `install-target.qcow2`, `auto-target.qcow2` y `final4-serial.log`.

Limitaciones de la validación:

- `ping` falla porque el kernel no ofrece sockets ICMP.
- El DNS externo no es verificable.
- LUKS y btrfs están fuera del MVP (solo UEFI + raíz ext4).
- `systemd` marca taint `old-kernel` porque el número `0.1.0` es menor que el
  umbral base 5.14; el aviso es benigno.
- `polkit.service` falla en el perfil `core` mínimo por falta de `polkitd` y
  journal tiene limitaciones de ACL conocidas.

Pendientes obligatorios del propietario (cerrados el 2026-12-17):

1. Identidad del kernel corregida (`uname`/`hostnamectl` muestran Kavrion;
   sysname `Linux` se mantiene).
2. Tiempo de arranque reducido a ~28 s de pared (25.148 s de startup de
   systemd).
3. `xinstall` completado con validación (`validate.sh`), aprovisionamiento
   fatal y E2E de `core` y autoinstalación con `cidata`.

Otros pendientes:

- construir la ISO real con `mkxiso` (generador oficial) y validar el arranque
  interactivo/autoinstalación desde el medio; el perfil `mkarchiso` de `iso/`
  queda como legado;
- probar el perfil `full` y los escritorios (el repo offline solo tiene el
  conjunto `core`);
- integrar `xpm`/`xpkg` en su rama `feature/kavrion-kernel` con commit/push
  autorizados y publicar el repositorio `[x]`;
- probar hardware físico UEFI, Secure Boot/TPM reales y la capa opcional
  equisdots.
