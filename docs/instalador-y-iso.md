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
4. `chroot /mnt`, `chdir("/")` y `execve` de `/usr/lib/systemd/systemd
   --log-target=console` (o del `init=` indicado).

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
NetworkManager como opt-in (`X_ENABLE_NETWORKMANAGER=1`): el kernel actual no
ha validado todavía el netlink route completo que NetworkManager necesita y
habilitarlo por defecto puede bloquear el primer arranque.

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

`installer/xinstall` ejecuta `installer.sh`; si `KAVRION_AUTO=1` ejecuta
`autoinstall.sh`. El flujo interactivo llama a `network.sh`, al configurador y
a `install.sh`:

1. **Configuración** (`configurator.sh`): disco, wipe/dualboot, ESP (1-10
   GiB), locale/teclado/timezone, hostname/usuario/contraseña, perfil
   `full`/`core`, escritorio opcional (`none`/`sway`/`hyprland`/`niri`/`kde`) y
   virtualización opcional. Escribe JSON en `/tmp/x-install.json`.
2. **Disco** (`install.sh`): exige UEFI, crea GPT con ESP FAT32 + raíz ext4
   (o reutiliza el ESP en dualboot), monta raíz y ESP en `/mnt` y `/mnt/boot`.
3. **Paquetes con xpm**: configura repos Arch `core`/`extra` y el repositorio
   local `kavrion` (`file://$KAVRION_REPO_DIR`), prepara el keyring en
   `/mnt/etc/xpm/gnupg`, y ejecuta:
   - `sync`;
   - `filesystem`, `bash`, `archlinux-keyring` con `--scriptlets=skip`;
   - `base` con `--scriptlets=auto`;
   - `kavrion-kernel-policy` (datos), escribe `/etc/kavrion/profile=kavrion`;
   - `xpm`, `xpkg` si están en el repo local;
   - `kavrion-kernel` y `kavrion-scripts`;
   - listas `core.x86_64` + `full.x86_64` + escritorio/virtualización.
   Durante la instalación se usa `XPM_KAVRION=0` para no depender del `x` del
   live al instalar el kernel; la política queda activa en el sistema final.
4. **Sistema**: `ldconfig`, `systemd-sysusers`, `systemd-tmpfiles`,
   `update-ca-trust`, `fstab`, locale, teclado, timezone, hostname, usuario,
   sudoers, grupos, servicios y red persistida.
5. **Aprovisionamiento**: `arch-chroot /mnt /usr/bin/x setup` y
   `runuser -u <user> -- x setup --user`.
6. **Arranque**: `bootctl --esp-path=/boot install`, copia de seguridad
   `systemd-boot` en `EFI/BOOT/BOOTX64.EFI` si falta, escritura de
   `/etc/kernel/cmdline` con `root=UUID=<root> rw` y ejecución de
   `x kernel sync --cmdline ...`.

`autoinstall.sh` se activa con `kavrion.auto=1` (o `xauto=1` en compatibilidad)
y un disco con etiqueta `cidata` que contenga `x-install.json` o
`kavrion-install.json`; opcionalmente admite `x-install.env`. El servicio
`kavrion-autoinstall.service` lo arranca en el live. `kavrion.poweroff=1` en
la cmdline apaga al terminar.

Variables útiles de `install.sh`: `KAVRION_REPO_DIR`, `KAVRION_COPY_REPO`,
`KAVRION_ARCH_REPO_URL` (repositorio Arch local/offline), `X_KAVRION_SIGLEVEL`,
`X_KAVRION_INSECURE=1`, `KAVRION_OFFLINE=1`, `X_KAVRION_ARCH_MIRROR`,
`KAVRION_ENABLE_NETWORKMANAGER=1`, `X_INSTALL_JSON`, `X_DRY=1`, `X_AUTO=1`.

Si `KAVRION_ENABLE_NETWORKMANAGER` no es `1`, el instalador instala el paquete
pero deja `NetworkManager.service`, `systemd-resolved.service` y
`systemd-networkd.service` enmascarados; escribe
`/etc/NetworkManager/conf.d/10-kavrion-dns.conf` (`dns=default`,
`rc-manager=file`) para cuando se active. La red puede gestionarse con
`systemctl unmask NetworkManager && systemctl enable --now NetworkManager`
cuando el soporte netlink esté validado.

El instalador escribe `/etc/fstab` solo con `/tmp`: `kavrion-init` monta la
raíz ext4 y `systemd-boot` lee la ESP; el kernel Kavrion no tiene driver vfat,
así que `/boot` no debe montarse en runtime. Por la misma razón la
actualización del KBI se hace desde el live/instalador, no desde el sistema
instalado con el kernel Kavrion.

## 7. Medio live (`iso/`)

`iso/` es un perfil `mkarchiso`:

- paquetes Arch del live (`base`, `linux`, `linux-firmware`,
  `archlinux-keyring`, `arch-install-scripts`, `mkinitcpio-archiso`,
  `dosfstools`, `e2fsprogs`, `gptfdisk`, `grub`, `systemd-boot`,
  `networkmanager`, `iwd`, `gum`, etc.);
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

Validación manual realizada en QEMU/OVMF/KVM con la imagen de laboratorio:

- `tools/build-packages.sh` genera los 5 `.xp` y `kavrion.db`/`kavrion.files`.
- `xpm` sincroniza el repo local y resuelve/instala `kavrion-kernel`,
  `kavrion-kernel-policy` y `kavrion-scripts`.
- El KBI cargado por `systemd-boot` con `root=UUID=...` arranca el kernel
  oficial, el `init` genérico monta la raíz ext4 y systemd alcanza
  `Reached target Multi-User System`.
- **Instalación completa limpia en VM (2026-12-16):** un live Arch con el
  instalador arrancó con UEFI/OVMF, ejecutó `install.sh` en modo no
  interactivo con el repo Arch offline (`KAVRION_ARCH_REPO_URL=file://...`) y
  el repo Kavrion local, creó GPT/ESP/raíz ext4 e instaló el perfil `core`
  (210 paquetes resueltos con xpm, más `kavrion-kernel`,
  `kavrion-kernel-policy`, `kavrion-scripts`, `xpm` y `xpkg`), aprovisionó y
  terminó en 46 s con `KAVRION_INSTALL_DONE` y poweroff.
- El disco instalado, arrancado solo con UEFI/OVMF (sin medio live), cargó
  `systemd-boot` -> KBI `kavrion-0.1.0.efi` -> kernel Kavrion -> initramfs
  oficial -> raíz ext4 por UUID -> systemd hasta `Reached target Multi-User
  System` (el primer arranque tarda ~1m45 por hwdb/tmpfiles con el ext4
  reescribiendo ficheros; el segundo ~20 s). Los logs de la validación quedan
  en el laboratorio local, fuera de git.

Pendiente:

- construir la ISO en un host con `mkarchiso`/root y validar el arranque
  interactivo desde el medio con `xinstall`/autoinstalación;
- validar la red tras el arranque (NetworkManager requiere netlink route
  completo; por ahora queda opt-in) y probar el perfil `full`/escritorios;
- integrar `xpm`/`xpkg` en su rama `feature/kavrion-kernel` con commit/push
  autorizados y publicar el repositorio `[x]`;
- probar hardware físico UEFI, Secure Boot/TPM reales y la capa opcional
  equisdots.
