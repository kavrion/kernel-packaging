# packaging — estructura

## Árbol

```text
repos/packaging/
├── PKGBUILD                  # receta Arch de kavrion-kernel
├── kavrion-kernel.install    # fallback de instalación (sin mkinitcpio/depmod)
├── kavrion-kernel-sync       # sync con x kernel sync (idempotente)
├── initramfs/
│   ├── init.c                # /init freestanding: cmdline/UUID/ext4, resolv.conf, exec argv con NULL
│   ├── init.ld               # linker script freestanding a 0x400000
│   └── build.sh              # compila init y genera initramfs.cpio
├── policy/
│   ├── PKGBUILD              # receta de kavrion-kernel-policy (datos)
│   ├── XBUILD                # receta xpkg de la política
│   └── policy.toml           # política, perfiles y acciones
├── scripts/
│   ├── XBUILD                # receta xpkg de kavrion-scripts
│   ├── bin/                  # x y subcomandos (setup, kernel sync/list/rollback, info, update)
│   ├── install/              # fases root/user y helpers
│   ├── skel/                 # semillas de /etc/skel
│   ├── etc/                  # overlay /etc documentado
│   ├── tools/hyprland-install.sh # despliegue upstream de equisdots/dots y helpers X (wallpaper, xwww, SDDM, PAM, servicios)
│   └── assets/               # wallpaper por defecto de X (kavrion-default.png)
├── installer/
│   ├── xinstall              # entrada live: autoinstall o installer.sh
│   ├── installer.sh          # flujo interactivo (red -> configurador -> install.sh)
│   ├── autoinstall.sh        # autoinstalación por cidata y KAVRION_AUTO/kavrion.auto=1/xauto=1
│   ├── configurator.sh       # configuración guiada de texto/gum; escribe JSON (incl. NetworkManager)
│   ├── install.sh            # partición, keyrings, xpm/AUR, branding/config, aprovisionamiento, boot, validación
│   ├── xpm_conf.sh           # generador testeable de /etc/xpm.conf (online sin repo Kavrion; legado con repo firmado)
│   ├── desktop.sh            # SDDM Wayland, sesiones Wayland y XKB desde KEYMAP
│   ├── validate.sh           # validación post-instalación (sourced por install.sh)
│   ├── guard.sh              # rechaza xinstall sobre un sistema ya instalado
│   ├── network.sh            # red Ethernet/WiFi del live (DHCP/DNS por NetworkManager) y persistencia WiFi
│   ├── ui.sh                 # gum o fallback de texto
│   ├── 70-kavrion-input.rules # regla udev de entrada para el target
│   ├── packages/             # listas *.x86_64 oficiales (incl. virtualization) y desktop-hyprland.aur (AUR)
│   └── kavrion-autoinstall.service
├── tools/
│   └── build-packages.sh     # LEGADO offline (KAVRION_ONLINE=0): xpkg + repositorio local firmado kavrion.db
├── iso/                      # LEGADO mkarchiso (oficial: mkxiso en el workspace)
│   ├── profiledef.sh         # perfil mkarchiso legado y permisos del live
│   ├── packages.x86_64       # paquetes del live
│   ├── pacman.conf           # repos Arch del build
│   ├── grub/grub.cfg         # menú normal y autoinstall
│   ├── airootfs/             # .bash_profile, autologin getty@tty1, zlogin, script, motd
│   └── build-iso.sh          # staging, verificación del repo + mkarchiso
├── tests/
│   ├── check-policy.py       # TOML, acciones, globs, perfiles y sha256
│   ├── sb-sign-test.sh       # pruebas de sb-sign.sh
│   ├── kernel-sync-test.sh   # KBI, entrada systemd-boot e idempotencia
│   ├── installer-test.sh     # plan X_DRY=1, NetworkManager, validación, listas, configurador y guards
│   └── run.sh                # comprobaciones locales completas (incluye guardas upstream-only de Hyprland)
├── kernel.preset             # LEGADO/NO SOPORTADO (mkinitcpio), solo referencia
├── uki.conf                  # LEGADO/NO SOPORTADO (UKI); el flujo actual es KBI
├── sb-sign.sh                # keygen/sign/verify Secure Boot manual
├── rust-toolchain.toml       # pin compartido con el workspace; makepkg no lo usa
├── LICENSE, NOTICE, COMMERCIAL.md, README.md
└── docs/
    ├── README.md
    ├── proposito-y-estado.md # propósito, estado, validación y pendientes
    ├── paquetes.md           # metadatos y contenido de los paquetes
    ├── build-e-instalacion.md # build, tarball, instalación e ISO
    ├── tecnica.md
    ├── instalador-y-iso.md   # índice: xinstall, scripts, online/legado e ISO mkxiso/legado
    ├── instalador-y-iso/     # subpáginas por bloques (estado/alcance/estructura, initramfs/empaquetado/aprovisionamiento, instalador, medio live/pruebas)
    ├── kbi-y-secure-boot.md  # KBI, claves, OVMF y smokes SB/TPM
    ├── tpm2-diseno.md        # TPM2 en kernel (actualizado) y límites
    ├── licencia.md
    └── estructura.md
```

No hay `Cargo.toml`, `src/` ni `tests/` de Cargo. El repo está excluido del
workspace de Cargo de la raíz.

## Responsabilidad de cada archivo

| Archivo | Responsabilidad |
|---|---|
| `PKGBUILD` | Metadatos, dependencias, `build()` y `package()` de `kavrion-kernel`; usa `cargo xtask uefi` (perfil Arch-compat: `--features uefi,abi-linux`, compila `kernel-services` + `abi-linux` + `kernel`) + `initramfs/build.sh` o artefactos locales |
| `initramfs/init.c` | PID 1 freestanding: cmdline, root/UUID/LABEL/escaneo ext4, montajes (`/run` `mode=0755`, `/dev/shm` `mode=1777`), copia de `/etc/resolv.conf` si existe y exec de systemd con `argv` terminado en `NULL` y `SYSTEMD_LOG_LEVEL=info` sin forzar target console |
| `initramfs/init.ld` | Layout estático W^X a `0x400000` |
| `initramfs/build.sh` | Compila `init` y empaqueta `initramfs.cpio` reproducible |
| `kavrion-kernel.install` | `post_install`/`post_upgrade` llaman al sync; nunca a `mkinitcpio`/`depmod` |
| `kavrion-kernel-sync` | Ejecuta `x kernel sync` si existe; no falla si `x` falta |
| `policy/PKGBUILD` | Paquete de datos `arch=(any)` para makepkg |
| `policy/XBUILD` | Receta xpkg equivalente de `kavrion-kernel-policy` |
| `policy/policy.toml` | Esquema TOML: perfiles, reglas, hooks, acciones y módulos |
| `scripts/XBUILD` | Paquete xpkg `kavrion-scripts` (CLI, fases e instalador) |
| `scripts/bin/x` | Dispatcher de subcomandos por fichero `x-*.sh` |
| `scripts/bin/x-kernel-sync.sh` | Construye KBI, staging del initramfs y entrada `systemd-boot` |
| `scripts/install/system.sh` | Orquesta `config -> hardware -> login -> post-install` |
| `scripts/install/helpers/pkg.sh` | Backend xpm (con fallback pacman opcional) |
| `installer/install.sh` | Flujo real (con `parallel_downloads = 32` y extracción regular `BufWriter` de 1 MiB en `xpm`): exige UEFI y crea GPT (ESP FAT32 2 GiB auto o 4/6/8/10 manual + raíz ext4 **sin journal** con `mkfs.ext4 -F -L kavrion-root -E revision=1 -O sparse_super,large_file,filetype,resize_inode,dir_index,ext_attr,extent,huge_file,flex_bg,64bit,dir_nlink,extra_isize,^has_journal` (sin `metadata_csum`) y comprobación con `dumpe2fs`; dualboot reutiliza ESP, valida hueco libre y conserva `BOOTX64.EFI`). Modo online por defecto (`KAVRION_ONLINE=auto`): xpm solo contra repos oficiales Arch `core`/`extra`/`multilib`, sin repo local ni `[[repo]] kavrion`, y copia directa de `kernel.efi`/`initramfs.cpio`, política, scripts, instalador y binarios `xpm`/`xpkg`/`xpm-aur`; modo legado `KAVRION_ONLINE=0` con repo local firmado y copia a `/var/lib/kavrion/repo` (<=512 MiB). Prepara keyrings xpm/Arch con `gpgconf --kill all`, escribe `/etc/xpm.conf` con `alpm_hooks=false`/allowlist, instala listas `core`/`full`/`desktop-*` (incl. `gnome`)/`virtualization`/paquetes extra y AUR con `xpm-aur` (`--jobs 1` bajo 12 GiB; `xpm-makepkg` jobs según RAM con `XPM_BUILD_JOBS` override: 1 bajo 10 GiB, `min(CPU,4)` bajo 16 GiB, `min(CPU,8)` resto, exportando `MAKEFLAGS`, `CARGO_BUILD_JOBS` y `CMAKE_BUILD_PARALLEL_LEVEL`; 8 GiB antes de AUR de escritorio y 4 GiB antes de AUR tools; herramientas AUR opcionales en modo `auto` con rutas prebuilt/offline y online). Aplica branding X + Kavrion (`os-release` `NAME/PRETTY_NAME="X"`, `ID=x`, `ID_LIKE=arch`; `/etc/issue` `X (Kavrion) (\l)`; `bootctl` con descripción `X`; systemd/`systemd-udevd`/`libsystemd-shared-*`/`libsystemd-core-*` `<num>-arch` -> `<num>-kavr`; `Detected machine type`; `10-arch` eliminado; `hwdb.bin` pregenerado y `systemd-hwdb-update.service`/`archlinux-keyring-wkd-sync.timer` enmascarados; NetworkManager por defecto con drop-in DNS y opt-out; SDDM Wayland/sesiones/XKB/GDM; virtualización con sockets libvirt y red `default` en autostart), aprovisiona, instala boot `X (Kavrion <version>)` + KBI, sella `.updated`, desmonta limpio y valida antes de `KAVRION_INSTALL_DONE` |
| `installer/xpm_conf.sh` | Genera `/etc/xpm.conf` de instalación/target con `sig_level=required`, mirrors oficiales Arch `core`/`extra`/`multilib`, `alpm_hooks=false`, `scriptlet_allowlist`, `arch_keyring_dir`; el parámetro `repo_url` vacío omite `[[repo]] kavrion` (online) y con valor añade el repo Kavrion firmado (legado); helper de lectura de listas |
| `installer/desktop.sh` | Escribe XKB (`/etc/X11/xorg.conf.d/00-keyboard.conf`), entradas `wayland-sessions` y `/etc/sddm.conf.d/10-kavrion-wayland.conf` (weston/kwin_wayland) para Hyprland/Sway/Niri/KDE; GNOME usa GDM; mapea `KEYMAP` a layout/variant |
| `installer/validate.sh` | `validate_target`: valida montajes (ext4/vfat), paquetes (online: base/userland y listas; legado: además kernel/política/scripts/herramientas locales), ejecutables, layout del kernel, política, `/etc/xpm.conf` (online sin repo local; legado repo firmado), keyrings xpm/pacman, branding X (`os-release`/`issue`), systemd `-kavr` en systemd/udevd/libsystemd, teclado XKB/usuario, usuario/grupos/sudoers, servicios, red, SDDM Wayland/sesiones/GDM, virtualización y red libvirt, bootloader/KBI, título de entrada sin Linux/Arch, initramfs de fallback, sellos `.updated`, extras y tools AUR, y con `desktop=hyprland` binarios/config, clones upstream `equisdots/hyprland` y `equisdots/dots`, SDK/plugin `timex`/registro/wallpaper/caché/`xwww`, override `user-input.lua` con XWayland y blur software desactivado, wrapper `davinci`, swayosd enmascarado, Bibata, mpvpaper, networkmanager-dmenu, portales y unidades de sesión; cualquier fallo incrementa `VALIDATION_FAILURES` y aborta antes de `KAVRION_INSTALL_DONE` |
| `installer/guard.sh` | `kavrion_require_live_environment`: rechaza `xinstall`/`install.sh` sobre una raíz ya instalada (label `kavrion-root` o `/etc/kavrion/profile` sin `/run/archiso`), salvo `KAVRION_ALLOW_INSTALL_FROM_INSTALLED=1` |
| `installer/70-kavrion-input.rules` | Regla udev de entrada instalada en `/etc/udev/rules.d/70-kavrion-input.rules` y validada en el target |
| `installer/configurator.sh` | Recoge opciones en texto/gum: disco excluyendo el medio live, wipe/dualboot con validación de hueco libre, ESP auto 2 GiB o manual 4/6/8/10 GiB, idioma/locale, teclado, timezone, hostname por defecto `x`, usuario/contraseña, perfil `full`/`core`, escritorio `none`/`sway`/`hyprland`/`niri`/`kde`/`gnome`, paquetes extra, virtualización y NetworkManager (por defecto `yes`); exige raíz mínima 10 GiB base (+5 `full`, +15 escritorio, +6 virtualización), aborta sin JSON en cancelación/EOF y escribe JSON `0600` |
| `installer/autoinstall.sh` | Autoinstalación desde `cidata` con `KAVRION_AUTO=1` o `kavrion.auto=1`/`xauto=1`; falla si falta `cidata`/JSON, carga `x-install.env`, lee `wifi_ssid`/`wifi_password` del JSON, carga `ui.sh`, exporta `X_AUTO=1` antes de `network_setup`, sanea la cmdline en debug (`sanitize_cmdline`), registra en `/tmp/kavrion-install.log` y comprueba el desmontaje de `cidata` |
| `installer/network.sh` | Red Ethernet/WiFi del live (DHCP/DNS por NetworkManager, sondeo HTTPS de mirrors oficiales), WiFi por variables o JSON sin prompt en modo unattended, y persistencia de conexiones WiFi al target limpiando `/etc/resolv.conf` |
| `installer/ui.sh` | Interfaz `gum` solo con terminal interactivo (`X_INSTALL_PLAIN=1` fuerza texto), fallback de texto y cancelación/EOF segura |
| `installer/packages/*.x86_64` | Listas oficiales `core`, `full`, `desktop-{sway,hyprland,niri,kde,gnome}` y `virtualization` (incluye `qemu-desktop`, `qemu-system-aarch64`, `edk2-ovmf`, `edk2-aarch64`, `virt-manager`, `swtpm`, `dmidecode`, etc.) |
| `installer/packages/desktop-hyprland.aur` | Extras AUR de Hyprland instalados con `xpm-aur` (prebuilt `.xp` firmados como fallback offline/legado) |
| `scripts/tools/hyprland-install.sh` | Despliegue upstream de equisdots/Quickshell: clona `equisdots/dots` (`main` por defecto), prefetch en paralelo de clones gestionados, ejecuta `dots install` y aplica helpers X (wallpaper, xwww, configs de apps, tema SDDM, PAM, fuentes, servicios); sin snapshot vendorizado en el repo |
| `scripts/install/user-seed.sh` | Siembra home desde `/etc/skel`/config, escribe `environment.d/10-kavrion-locale.conf` (LANG/XKB/`QT_QUICK_BACKEND=software`), `hypr/config/user-input.lua` (teclado, XWayland, blur/sombras/animaciones off en llvmpipe y autostart seguro de Quickshell) y configs mínimas de Sway/Niri |
| `tools/build-packages.sh` | LEGADO offline (`KAVRION_ONLINE=0`): construye PE+initramfs, `.xp` con xpkg (y firmas/`kavrion.pub` con `KAVRION_REPO_SIGN_KEY`), importa extras AUR prebuilt como `.xp`, crea el repo local `kavrion.db`/`.files` y respeta `CARGO_TARGET_DIR`; el ISO online no lo usa |
| `iso/airootfs/root/.bash_profile` | Ejecuta `.automated_script.sh` y lanza `xinstall` en `tty1` (salvo `auto`/`no_tui` en cmdline) |
| `iso/airootfs/etc/systemd/system/getty@tty1.service.d/autologin.conf` | Autologin root en `tty1` (`agetty --autologin root --noclear`); enlace en `getty.target.wants` |
| `iso/airootfs/root/.automated_script.sh` | Automatización del live; espera hasta 120 s por red y avisa si falla |
| `iso/build-iso.sh` | LEGADO: avisa de que el generador oficial es `mkxiso`, prepara el perfil, verifica `kavrion.db`/`.files` y >=6 `.xp`, ejecuta `mkarchiso` y falla si no hay ISO no vacía |
| `tests/kernel-sync-test.sh` | Prueba KBI verificado, `current`, backup/fallback, staging `--stage`, fallo sin cambiar default, segunda versión y `x kernel rollback` con ESP falsa |
| `tests/installer-test.sh` | Prueba plan `X_DRY=1`, NetworkManager (defecto/opt-out/JSON), JSON con `jq`, listas oficiales/AUR (incl. GNOME y virtualización), TOML de xpm firmado (instalación/target/offline), helpers SDDM/sesiones/XKB, provisioning usuario, configurador interactivo en texto (opciones, EOF/cancelación, wipe, dualboot, disco pequeño, extras inválidos), brand X, systemd branding, ext4 sin journal, desmontaje limpio, título de arranque sin Linux/Arch, keyrings, AUR/online, kernel/rollback y guardas de ISO legado |
| `tests/sb-sign-test.sh` | Prueba `sb-sign.sh` con un PE mínimo y herramientas locales |
| `tests/run.sh` | Ejecuta todas las comprobaciones locales: sintaxis, initramfs con doble build reproducible, guardas upstream-only de Hyprland, KBI, instalador, política, firma, metadatos, `shellcheck` y guardas de layout |
| `kernel.preset`, `uki.conf` | Plantillas históricas marcadas LEGADO/NO SOPORTADO; el flujo actual no las usa |
| `sb-sign.sh` | Helper manual `keygen`/`sign`/`verify` con `sbsign`/`sbverify` |
| `rust-toolchain.toml` | Pin de toolchain compartido con el workspace |
| `README.md`, `docs/*` | Documentación del repo; `instalador-y-iso.md` es el índice y `instalador-y-iso/` cubre el flujo X/Kavrion por bloques |

## Flujos

```text
workspace
  cargo xtask uefi --release   # Arch-compat: --features uefi,abi-linux
  initramfs/build.sh
        │
        ├── makepkg/PKGBUILD  -> kavrion-kernel (.pkg.tar.zst)
        ├── scripts/build-iso-online.sh + mkxiso (perfiles profile / profile-full)
        │       -> ISO online (activos directos; sin .xp ni repo local)
        └── tools/build-packages.sh (LEGADO offline, KAVRION_ONLINE=0)
                ├── kavrion-kernel .xp
                ├── kavrion-kernel-policy .xp
                ├── kavrion-scripts .xp
                ├── xpm .xp / xpkg .xp / xpm-aur .xp
                ├── extras AUR .xp (quickshell, swayosd, bibata, mpvpaper, nm-dmenu)
                └── repo/{kavrion.db,.sig,kavrion.files,.sig,kavrion.pub,*.xp,.sig}

xinstall (installer/install.sh)
        │
        ├── preflight: online (activos directos Kavrion) o legado (repo local firmado + clave)
        ├── GPT: ESP FAT32 (2 GiB auto o 4/6/8/10 manual) + raíz ext4 sin journal
        ├── keyrings xpm/Arch + /etc/xpm.conf (online solo repos Arch; legado repo Kavrion firmado; sig_level=required, alpm_hooks=false)
        ├── xpm sync/install (Arch oficial online; + repo local en legado) + copia directa o paquetes Kavrion
        ├── listas core/full/desktop-* (incl. gnome)/virtualización + paquetes extra
        ├── branding X + Kavrion, hwdb.bin, systemd <version>-kavr, getty, red (NM), SDDM/sesiones/XKB/GDM
        ├── xpm-aur para desktop-*.aur + tools AUR opcionales (prebuilt/offline/online; jobs por RAM; 8/4 GiB libres)
        ├── x setup / x setup --user (fallos fatales; teclado/locale/desktop)
        ├── bootctl install (descripción X; dualboot conserva BOOTX64.EFI) + x kernel sync (KBI X (Kavrion ...))
        ├── validate.sh (validate_target; aborta antes de KAVRION_INSTALL_DONE)
        └── desmontaje limpio (rprivate, pseudo-fs frescos, gpgconf --kill all, stop_target_processes, unmount_target con reintentos; umount -Rl solo último recurso)
```

```text
arranque instalado
  UEFI -> systemd-boot -> entrada X (Kavrion <version>) (KBI kernel.efi + .kavrion.initrd)
       -> fallback X (Kavrion previous <version>) y EFI/BOOT/initramfs.cpio
       -> initramfs/init: /proc/cmdline root=UUID=...
       -> monta ext4 raíz RW + pseudo-fs -> chroot -> systemd
```

## Dónde añadir piezas nuevas

### Un módulo Kavrion

- El paquete va en `kavrion-module-<nombre>` (repo aparte o split futuro); no
  se instala en este `PKGBUILD`.
- Debe instalar en `/usr/lib/kavrion/modules/<kernel-version>/` y declarar
  `provides=('kavrion-module(<nombre>=<version>)')`.
- La política `kavrion-kernel-policy` decide firma/clave permitida.

### Un perfil nuevo

- Añade `[profiles.<nombre>]` en `policy/policy.toml`, actualiza
  `[defaults]`/`validate` y el instalador.
- No dupliques reglas: usa `profiles = [...]` en las existentes.
- Actualiza `docs/tecnica.md`, `docs/instalador-y-iso.md` (índice y
  subpáginas de `docs/instalador-y-iso/` afectadas) y `tests/check-policy.py`
  si el conjunto de perfiles cambia.

### Un paquete del instalador o de scripts

- Añade un `XBUILD` (y `PKGBUILD` si se quiere compatibilidad makepkg) con el
  layout bajo `/usr/lib/kavrion` o `/usr/share/kavrion`.
- Si se instala en el target añade el nombre a `installer/packages/*.x86_64`
  o a la secuencia de `installer/install.sh`.
- Actualiza `docs/paquetes.md` y `docs/estructura.md`.

### Un hook de pacman/mkinitcpio

- No se usa para el kernel. Si algún día se necesita, debe ser un hook propio
  de Kavrion y la política debe permitirlo; los hooks de kernel Arch se
  bloquean.

### KBI y Secure Boot

- `x kernel sync` añade la sección `.kavrion` y escribe la entrada
  `systemd-boot`. No se usa systemd-stub/ukify.
- Firma el KBI final, no el PE suelto, si hay Secure Boot.
- Prueba el arranque con solo el KBI en la ESP (initramfs embebido) y con el
  fichero externo como fallback en `repos/tests/qemu/secureboot-smoke.py`.
- `repos/tests/qemu/tpm-smoke.py` cubre TPM2 con `swtpm`.
