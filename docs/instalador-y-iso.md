# Instalador, scripts y medio live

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
- `xpm` y `xpkg` se empaquetan en el repositorio local para que el sistema
  instalado conserve las herramientas nativas.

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
├── installer/              # xinstall, configurador, autoinstalación y listas
├── tools/build-packages.sh # xpkg + repositorio local kavrion.db
└── iso/                    # perfil mkarchiso y build-iso.sh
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
   proc, sysfs, cgroup2, devtmpfs, devpts, tmpfs en `/dev/shm` y `/run`.
4. Antes del chroot copia `/etc/resolv.conf` desde el initramfs a
   `/mnt/etc/resolv.conf`; si el archivo del initramfs no existe, no pisa el
   del sistema.
5. `chroot /mnt`, `chdir("/")` y `execve` de `/usr/lib/systemd/systemd
   --log-target=console` (o del `init=` indicado). El `argv` tiene 3 entradas
   con `NULL` final; la falta de terminador anterior provocaba `execve
   rc=-14` al crecer el binario.

El stub UEFI (`kernel/src/bin/uefi.rs`) acepta las opciones de arranque que
entrega `systemd-boot`/`LoadImage` (UTF-16LE de UEFI o bytes ASCII) y las pasa
en `BootInfo.cmdline`; `kernel/src/init.rs` las publica en `/proc/cmdline`.
El `PKGBUILD` usa este initramfs oficial al construir desde el workspace.

`systemd-boot` con `efi` + `options root=UUID=...` está validado en
QEMU/OVMF: el kernel arranca desde el KBI con initramfs embebido, `init`
encuentra la raíz por UUID y systemd llega a `Multi-User System`.

## 4. Empaquetado con xpkg

`tools/build-packages.sh [OUT_DIR]` (por defecto
`cache/kavrion-repo` en el workspace) realiza:

1. `cargo xtask uefi --release --offline` y `initramfs/build.sh`.
2. Prepara `artifacts/` (`kernel.efi`, `initramfs.cpio`, `version`, `abi`,
   `arch`, `module-abi`, `pkgbase`).
3. `xpkg kavrion kernel --artifacts ... --outdir ... --release <pkgrel>`.
4. `xpkg build -f policy/XBUILD` (`kavrion-kernel-policy`).
5. `xpkg build -f scripts/XBUILD` (`kavrion-scripts`, que incluye `installer/`).
6. Empaqueta los binarios `xpm` y `xpkg` construidos desde `repos/` como
   paquetes `.xp` para el repositorio local.
7. Crea el repositorio local en `OUT_DIR/repo/`:
   - copia los `.xp` al directorio;
   - ejecuta `xpkg repo-add "$repo/kavrion.db" <pkg>` por paquete.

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
| `x kernel sync [--cmdline TEXT] [--dry-run]` | Construye el KBI con `objcopy`, publica la entrada `systemd-boot` y el initramfs de fallback. |
| `x kernel list` | Muestra versión instalada y estado del KBI. |
| `x info` | Resumen de sistema, kernel/KBI y versión de xpm. |
| `x update` | `xpm upgrade` y, si hay kernel Kavrion, `x kernel sync`. |

Las fases root son idempotentes y no instalan módulos Linux ni DKMS. Los
helpers de paquetes usan xpm por defecto y conservan un fallback explícito a
pacman (`X_PKG_BACKEND=pacman`) solo para sistemas mixtos. `login.sh` deja
NetworkManager como opt-in (`X_ENABLE_NETWORKMANAGER=1`). En la validación
local con NetworkManager habilitado, el servicio gestionó `lo` y `eth0` como
connected (externally), con `ip a`/`route` operativos, `/etc/resolv.conf` con
`nameserver 10.0.2.3` y HTTP/TCP a `10.0.2.2` funcionando; el instalador lo
mantiene opt-in por defecto.

`x kernel sync`:

- lee `/usr/lib/kavrion/kernel/current` (o el único `<ver>-kavrion`);
- construye `<ESP>/EFI/Linux/kavrion-<version>.efi` añadiendo la sección
  `.kavrion.initrd` con `objcopy`, con VMA tras `SizeOfImage`;
- normaliza `TimeDateStamp` y `CheckSum` del PE y usa un stamp SHA-256 para
  ser idempotente;
- deja `<ESP>/EFI/BOOT/initramfs.cpio` como fallback;
- escribe `<ESP>/loader/entries/kavrion.conf` con `efi` y `options`, y crea
  `loader.conf` si falta;
- obtiene la cmdline de `--cmdline`, `X_KERNEL_CMDLINE`,
  `/etc/kernel/cmdline` o `/proc/cmdline` (derivando `root=UUID=... rw` si
  falta).

## 6. Instalador (`installer/`)

`installer/xinstall` ejecuta `installer.sh`; si `KAVRION_AUTO=1` o la cmdline
lleva `kavrion.auto=1`/`xauto=1` ejecuta `autoinstall.sh` (que vuelve a exigir
la opción en `/proc/cmdline`). El flujo interactivo llama a `network.sh`, al
configurador y a `install.sh`:

1. **Configuración** (`configurator.sh`): interfaz de texto con `gum` o
   fallback de texto (`ui.sh`, `X_INSTALL_PLAIN=1` fuerza texto); disco, modo
   wipe/dualboot, ESP (2 GiB por defecto o manual 4/6/8/10 GiB), idioma,
   locale, teclado, timezone, hostname/usuario/contraseña, perfil
   `full`/`core`, escritorio opcional (`none`/`sway`/`hyprland`/`niri`/`kde`) y
   virtualización opcional. No ofrece LUKS ni btrfs; fija `backend=xpm`,
   `bootloader=systemd-boot`, `kernel=kavrion-kernel` y `encryption=no`.
   Escribe JSON en `/tmp/x-install.json` (permisos `0600`).
2. **Disco** (`install.sh`): exige UEFI; en `wipe` crea GPT con ESP FAT32 +
   raíz ext4; en `dualboot` exige GPT, reutiliza el ESP existente y crea la
   raíz ext4 en el espacio libre (mínimo `min_size`, 8 GiB por defecto); monta
   raíz y ESP en `/mnt` y `/mnt/boot`.
3. **Paquetes con xpm**: configura repos Arch `core`/`extra` (o
   `KAVRION_ARCH_REPO_URL`) y el repositorio local `kavrion`
   (`file://$KAVRION_REPO_DIR`), prepara el keyring en `/mnt/etc/xpm/gnupg`, y
   ejecuta:
   - `sync`;
   - `filesystem`, `bash` y `archlinux-keyring` con `--scriptlets=skip`;
   - `base` con `--scriptlets=auto`;
   - `kavrion-kernel-policy` (datos), escribe `/etc/kavrion/profile=kavrion`;
   - `xpm` y `xpkg` si están en el repo local;
   - `kavrion-kernel` y `kavrion-scripts`;
   - listas `core.x86_64` + `full.x86_64` (solo perfil `full`) +
     `desktop-<escritorio>.x86_64` + `virtualization.x86_64` según elección.
   Crea el symlink `current` en `/usr/lib/kavrion/kernel/` si hay un
   directorio `<version>-kavrion`. Durante la instalación se usa
   `XPM_KAVRION=0` para no depender del `x` del live al instalar el kernel; la
   política queda activa en el sistema final. Después ejecuta `ldconfig`,
   `systemd-sysusers`, `systemd-tmpfiles`, `systemd-machine-id-setup`,
   `systemd-hwdb update`, copia `/usr/lib/udev/hwdb.bin` a
   `/etc/udev/hwdb.bin` si falta y enmascara `systemd-hwdb-update.service`;
   actualiza el catálogo de journal y ejecuta `update-ca-trust` si existe.
4. **Sistema**: escribe `/etc/kernel/cmdline` (`root=UUID=<root> rw` más
   `kernel_params`), `/etc/fstab` (solo `/tmp`), locale, teclado, timezone,
   hostname, identidad Kavrion en `/etc/os-release`, `/usr/lib/os-release` e
   `/etc/issue`, usuario, grupos, sudoers y servicios. En concreto:
   - elimina el generador `/usr/lib/systemd/system-environment-generators/10-arch`;
   - enmascara `archlinux-keyring-wkd-sync.timer`;
   - parchea `/usr/lib/systemd/systemd` a `262.2-1-kavr` y sustituye
     `Detected architecture ` por `Detected machine type `;
   - escribe `/etc/NetworkManager/conf.d/10-kavrion-dns.conf` con
     `dns=default` y `rc-manager=file`;
   - con `KAVRION_ENABLE_NETWORKMANAGER=1` habilita
     `NetworkManager.service`; si no, enmascara `NetworkManager.service`,
     `systemd-resolved.service` y `systemd-networkd.service`;
   - habilita `getty@tty1.service` y deshabilita
     `serial-getty@ttyS0.service`;
   - habilita globalmente `pipewire`, `pipewire-pulse` y `wireplumber`;
   - en KDE deshabilita `plasmalogin` y habilita `sddm`; con virtualización
     habilita `libvirtd.socket` y `virtlogd.socket`;
   - persiste las conexiones WiFi usadas si las hubo.
   No hay instrumentación de debug en `install.sh`.
5. **Aprovisionamiento**: `arch-chroot /mnt /usr/bin/x setup` (con
   `X_ENABLE_NETWORKMANAGER` propagado) y `runuser -u <user> -- x setup
   --user`; los errores de aprovisionamiento se registran como advertencias.
6. **Arranque**: `bootctl --esp-path=/boot install`, copia de seguridad
   `systemd-boot` en `EFI/BOOT/BOOTX64.EFI` si falta, y ejecución de
   `x kernel sync --cmdline ...`; el script exige que se haya producido el KBI
   `kavrion-*.efi` en `/boot/EFI/Linux`.

`autoinstall.sh` requiere `kavrion.auto=1` (o `xauto=1` en compatibilidad) en
`/proc/cmdline`: `xinstall` entra en autoinstall si `KAVRION_AUTO=1` o si
aparece esa opción, pero `autoinstall.sh` vuelve a comprobar la cmdline y sale
sin instalar si no está. Con la opción presente, monta el disco con etiqueta
`cidata` en `/run/cidata`, busca `x-install.json` o `kavrion-install.json`,
carga `x-install.env` si existe, ejecuta `install.sh` con `X_AUTO=1` y deja el
log en `/tmp/kavrion-install.log` (mensajes también por `ttyS0`/consola). El
servicio `kavrion-autoinstall.service` lo arranca en el live. `install.sh`
apaga al terminar solo con `X_AUTO=1` y `X_POWEROFF=1` o con
`kavrion.poweroff=1`/`xfull.poweroff=1` en la cmdline.

Variables útiles de `install.sh`: `KAVRION_REPO_DIR`, `KAVRION_COPY_REPO`,
`KAVRION_ARCH_REPO_URL` (repositorio Arch local/offline), `X_KAVRION_SIGLEVEL`,
`X_KAVRION_INSECURE=1`, `KAVRION_OFFLINE=1`, `X_KAVRION_ARCH_MIRROR`,
`KAVRION_ENABLE_NETWORKMANAGER=1`, `X_INSTALL_JSON`, `X_DRY=1`, `X_AUTO=1`,
`X_POWEROFF=1`, `X_INSTALL_LOG`.

Si `KAVRION_ENABLE_NETWORKMANAGER` no es `1`, el instalador instala el paquete
pero deja `NetworkManager.service`, `systemd-resolved.service` y
`systemd-networkd.service` enmascarados; escribe
`/etc/NetworkManager/conf.d/10-kavrion-dns.conf` (`dns=default`,
`rc-manager=file`) para cuando se active. La red puede gestionarse con
`systemctl unmask NetworkManager && systemctl enable --now NetworkManager`.
En la validación local con NetworkManager habilitado, gestionó `lo`/`eth0`
como connected (externally), resolvió DNS vía `nameserver 10.0.2.3` y alcanzó
HTTP/TCP a `10.0.2.2`; el default del instalador sigue siendo opt-in.

El instalador escribe `/etc/fstab` solo con `/tmp`: `kavrion-init` monta la
raíz ext4 y `systemd-boot` lee la ESP; el kernel Kavrion no tiene driver vfat,
así que `/boot` no debe montarse en runtime. Por la misma razón la
actualización del KBI se hace desde el live/instalador, no desde el sistema
instalado con el kernel Kavrion.

## 7. Medio live (`iso/`)

`iso/` es un perfil `mkarchiso`:

- paquetes Arch del live (`base`, `linux`, `linux-firmware`,
  `archlinux-keyring`, `arch-install-scripts`, `mkinitcpio-archiso`,
  `dosfstools`, `e2fsprogs`, `gptfdisk`, `grub`, `systemd` (incluye
  systemd-boot), `efibootmgr`, `networkmanager`, `iwd`, `gum`, etc.);
- `grub/grub.cfg` con entrada interactiva y entrada de autoinstalación
  (`kavrion.auto=1 console=ttyS0 kavrion.poweroff=1`);
- `airootfs` con autologin root en `tty1`/`ttyS0`, `.zlogin`, script de
  automatización y `xinstall`;
- `iso/build-iso.sh` construye antes el repositorio local con
  `tools/build-packages.sh`, superpone `xpm`, `xpkg`, `scripts/`, `installer/`
  y el repo local en `airootfs`, y ejecuta `mkarchiso`.

El live usa el kernel Arch `linux` (el kernel Kavrion no monta squashfs/ISO9660
todavía); el sistema instalado es el que arranca con Kavrion y su initramfs.

## 8. Pruebas

`tests/run.sh` ejecuta:

- sintaxis de `PKGBUILD`, `scripts/`, `installer/`, `tools/`, `iso/`;
- compilación del initramfs oficial y comprobación de cpio/ELF estático;
- `tests/kernel-sync-test.sh`: KBI, sección `.kavrion`, entrada `systemd-boot`,
  idempotencia y `x kernel list`;
- `tests/installer-test.sh`: plan `X_DRY=1`, rechazo de pacman/LUKS y listas
  sin kernels Linux;
- validador de política y guardas de layout del kernel.

Validación local realizada en QEMU/OVMF/KVM con la imagen de laboratorio:

- `cargo test --workspace`, `cargo fmt --check` y `cargo clippy` (host y UEFI):
  OK; `tests/run.sh` de `kernel-packaging`: OK.
- `tools/build-packages.sh` genera los 5 `.xp` y `kavrion.db`/`kavrion.files`.
- `xpm` sincroniza el repo local y resuelve/instala `kavrion-kernel`,
  `kavrion-kernel-policy` y `kavrion-scripts`.
- **Instalación offline en VM:** un live Arch con el instalador arrancó con
  UEFI/OVMF, ejecutó `install.sh` en modo no interactivo con el repo Arch
  offline (`KAVRION_ARCH_REPO_URL=file://...`) y el repo Kavrion local, creó
  GPT/ESP/raíz ext4, instaló el perfil `core` y terminó con
  `KAVRION_INSTALL_DONE` y poweroff.
- El disco instalado, arrancado solo con UEFI/OVMF (sin medio live), cargó
  `systemd-boot` -> KBI `kavrion-0.1.0.efi` -> kernel Kavrion -> initramfs
  oficial -> raíz ext4 por UUID -> systemd hasta `Reached target Multi-User
  System` en ~41 s, con 0 unidades fallidas.
- Con NetworkManager habilitado, gestiona `lo`/`eth0` como connected
  (externally); `ip a`/`route` responden, `/etc/resolv.conf` contiene
  `nameserver 10.0.2.3` y HTTP/TCP a `10.0.2.2` funcionan. Solo aparece
  `enosys 467` benigno.
- Evidencia local (fuera de git): imagen `cache/live-test/target.qcow2` y log
  `cache/live-test/final3-serial.log`.

Limitaciones de la validación:

- `ping` falla porque el kernel no ofrece sockets ICMP.
- El DNS externo no es verificable.
- LUKS y btrfs están fuera del MVP (solo UEFI + raíz ext4).
- `systemd` marca taint `old-kernel` porque `uname` informa `0.1.0`.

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

- construir la ISO en un host con `mkarchiso`/root y validar el arranque
  interactivo desde el medio con `xinstall`/autoinstalación;
- probar el perfil `full` y los escritorios;
- integrar `xpm`/`xpkg` en su rama `feature/kavrion-kernel` con commit/push
  autorizados y publicar el repositorio `[x]`;
- probar hardware físico UEFI, Secure Boot/TPM reales y la capa opcional
  equisdots.
