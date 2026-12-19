# kernel-packaging — estructura

## Árbol

```text
kernel-packaging/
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
│   ├── bin/                  # x y subcomandos (setup, kernel, info, update)
│   ├── install/              # fases root/user y helpers
│   ├── skel/                 # semillas de /etc/skel
│   └── etc/                  # overlay /etc documentado
├── installer/
│   ├── xinstall              # entrada live: autoinstall o installer.sh
│   ├── installer.sh          # flujo interactivo (red -> configurador -> install.sh)
│   ├── autoinstall.sh        # autoinstalación por cidata y KAVRION_AUTO/kavrion.auto=1/xauto=1
│   ├── configurator.sh       # configuración guiada de texto/gum; escribe JSON (incl. NetworkManager)
│   ├── install.sh            # partición, xpm, branding/config, aprovisionamiento, boot, validación
│   ├── validate.sh           # validación post-instalación (sourced por install.sh)
│   ├── guard.sh              # rechaza xinstall sobre un sistema ya instalado
│   ├── network.sh            # red Ethernet/WiFi del live y persistencia WiFi
│   ├── ui.sh                 # gum o fallback de texto
│   ├── packages/             # listas core/full/desktop-{sway,hyprland,niri,kde}/virtualización
│   └── kavrion-autoinstall.service
├── tools/
│   ├── build-packages.sh     # xpkg + repositorio local kavrion.db
│   └── hyprland-install.sh   # despliegue offline/online del payload equisdots (SDK, registry, wallpaper, servicios)
├── iso/
│   ├── profiledef.sh         # perfil mkarchiso y permisos del live
│   ├── packages.x86_64       # paquetes del live
│   ├── pacman.conf           # repos Arch del build
│   ├── grub/grub.cfg         # menú normal y autoinstall
│   ├── airootfs/             # .bash_profile, autologin getty@tty1, zlogin, script, motd
│   └── build-iso.sh          # staging, verificación del repo + mkarchiso
├── tests/
│   ├── check-policy.py       # TOML, acciones, globs, perfiles y sha256
│   ├── sb-sign-test.sh       # pruebas de sb-sign.sh
│   ├── kernel-sync-test.sh   # KBI, entrada systemd-boot e idempotencia
│   ├── installer-test.sh     # plan X_DRY=1, NetworkManager, validación, listas y hooks ISO
│   └── run.sh                # comprobaciones locales completas
├── kernel.preset             # legado (mkinitcpio), solo referencia
├── uki.conf                  # plantilla UKI legada; el flujo actual es KBI
├── sb-sign.sh                # keygen/sign/verify Secure Boot manual
├── rust-toolchain.toml       # pin compartido con el workspace; makepkg no lo usa
├── LICENSE, NOTICE, COMMERCIAL.md, README.md
└── docs/
    ├── README.md
    ├── proposito-y-estado.md # propósito, estado, validación y pendientes
    ├── paquetes.md           # metadatos y contenido de los paquetes
    ├── build-e-instalacion.md # build, tarball, instalación e ISO
    ├── tecnica.md
    ├── instalador-y-iso.md   # xinstall, scripts, xpkg/repo local e ISO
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
| `PKGBUILD` | Metadatos, dependencias, `build()` y `package()` de `kavrion-kernel`; usa `cargo xtask uefi` + `initramfs/build.sh` o artefactos locales |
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
| `installer/install.sh` | Flujo real: GPT/ESP/ext4, xpm, branding y configuración (os-release, 10-arch, hwdb, systemd patch, getty, NetworkManager habilitado por defecto con opt-out), aprovisionamiento, boot, `systemd-update-done` con `touch /usr` para sellar `/etc/.updated` y `/var/.updated`, y validación post-instalación |
| `installer/validate.sh` | `validate_target`: valida montajes, paquetes, ejecutables, kernel, branding, usuario/grupos/sudoers, servicios, red, bootloader (`loader.conf` con `timeout 0`), KBI, initramfs, sellos `.updated` y, con `desktop=hyprland`, binarios/config/SDK de plugin/registro/wallpaper/caché/backend software de Quickshell, XWayland, swayosd (unidad de sistema enmascarada), Bibata, mpvpaper, networkmanager-dmenu, portales y unidades de sesión; cualquier fallo incrementa `VALIDATION_FAILURES` y aborta antes de `KAVRION_INSTALL_DONE` |
| `installer/guard.sh` | `kavrion_require_live_environment`: rechaza `xinstall`/`install.sh` sobre una raíz ya instalada (label `kavrion-root` o `/etc/kavrion/profile` sin `/run/archiso`), salvo `KAVRION_ALLOW_INSTALL_FROM_INSTALLED=1` |
| `installer/configurator.sh` | Recoge opciones en texto/gum y escribe el JSON de instalación, incluido `"networkmanager":"yes|no"` |
| `installer/autoinstall.sh` | Autoinstalación desde `cidata` con `KAVRION_AUTO=1` o `kavrion.auto=1`/`xauto=1`; falla si falta `cidata`/JSON, carga `x-install.env` antes de `network_setup` |
| `installer/network.sh` | Red Ethernet/WiFi del live y copia de conexiones WiFi al target |
| `installer/ui.sh` | Interfaz gum con fallback de texto |
| `installer/packages/*.x86_64` | Listas `core`, `full`, `desktop-{sway,hyprland,niri,kde}` y `virtualization` |
| `tools/build-packages.sh` | Construye PE+initramfs, `.xp` con xpkg, importa extras AUR prebuilt de escritorio como `.xp` y crea el repo local `kavrion.db` |
| `iso/airootfs/root/.bash_profile` | Ejecuta `.automated_script.sh` y lanza `xinstall` en `tty1` (salvo `auto`/`no_tui` en cmdline) |
| `iso/airootfs/etc/systemd/system/getty@tty1.service.d/autologin.conf` | Autologin root en `tty1` (`agetty --autologin root --noclear`); enlace en `getty.target.wants` |
| `iso/airootfs/root/.automated_script.sh` | Automatización del live; espera hasta 120 s por red y avisa si falla |
| `iso/build-iso.sh` | Prepara el perfil, verifica `kavrion.db`/`.files` y >=6 `.xp`, ejecuta `mkarchiso` y falla si no hay ISO no vacía |
| `tests/kernel-sync-test.sh` | Prueba KBI y entrada de arranque con ESP falsa |
| `tests/installer-test.sh` | Prueba plan `X_DRY=1`, NetworkManager (defecto/opt-out/JSON), JSON con `jq`, listas, guardas de validación y hooks ISO |
| `tests/sb-sign-test.sh` | Prueba `sb-sign.sh` con un PE mínimo y herramientas locales |
| `tests/run.sh` | Ejecuta todas las comprobaciones locales |
| `kernel.preset`, `uki.conf` | Plantillas históricas; el flujo actual no las usa |
| `sb-sign.sh` | Helper manual `keygen`/`sign`/`verify` con `sbsign`/`sbverify` |
| `rust-toolchain.toml` | Pin de toolchain compartido con el workspace |
| `README.md`, `docs/*` | Documentación del repo; `instalador-y-iso.md` cubre el flujo X/Kavrion |

## Flujos

```text
workspace
  cargo xtask uefi --release
  initramfs/build.sh
        │
        ├── makepkg/PKGBUILD  -> kavrion-kernel (.pkg.tar.zst)
        └── tools/build-packages.sh (xpkg)
                ├── kavrion-kernel .xp
                ├── kavrion-kernel-policy .xp
                ├── kavrion-scripts .xp
                ├── xpm .xp / xpkg .xp / xpm-aur .xp
                ├── extras AUR .xp (quickshell, swayosd, bibata, mpvpaper, nm-dmenu)
                └── repo/{kavrion.db,kavrion.files,*.xp}

xinstall (installer/install.sh)
        │
        ├── GPT: ESP FAT32 + raíz ext4
        ├── xpm sync (Arch core/extra + file://repo local)
        ├── xpm install base + política + kavrion-kernel + scripts + perfil
        ├── branding Kavrion, hwdb.bin, systemd patch, getty y red (NM por defecto)
        ├── xpm-aur (obligatorio) + AUR tools opcionales (xfetch/xtop)
        ├── x setup / x setup --user (fallos fatales)
        ├── bootctl install (systemd-boot en ESP) + x kernel sync (KBI)
        └── validate.sh (validate_target; aborta antes de KAVRION_INSTALL_DONE)
```

```text
arranque instalado
  UEFI -> systemd-boot -> KBI (kernel.efi + .kavrion.initrd)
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
- Actualiza `docs/tecnica.md`, `docs/instalador-y-iso.md` y
  `tests/check-policy.py` si el conjunto de perfiles cambia.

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
  fichero externo como fallback en `repos/kernel-tests/qemu/secureboot-smoke.py`.
- `repos/kernel-tests/qemu/tpm-smoke.py` cubre TPM2 con `swtpm`.
