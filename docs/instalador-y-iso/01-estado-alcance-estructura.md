# 01 — Estado, alcance y estructura

[← Índice de instalador-y-iso](../instalador-y-iso.md) · [Siguiente: initramfs, empaquetado y aprovisionamiento →](02-initramfs-empaquetado-aprovisionamiento.md)

> **Estado 2026-12-30 (cierre A–E y extracción Linux completada):** cambios
> commiteados, pusheados a `dev` y mergeados a `main` mediante PR en `abi-linux`, `core`, `drivers`, `fs`, `gfx`, `net`,
> `services` y `tests`, además de la documentación actualizada. Validación
> vigente: workspace con 3251 tests (0 failed, 7 ignored), `fmt`/`clippy`
> (workspace all-targets, bare-metal default/`abi-linux` y UEFI
> `--features uefi,abi-linux`) OK, builds native-only y UEFI release OK,
> `cargo tree -p kernel` default sin `abi-linux`, `repos/packaging/tests/run.sh`
> OK y `repos/tests/userland/build.sh` gateado (default rc=2; explícito
> `KAVRION_ABI=linux` OK). En el cierre 2026-12-30 se ejecutaron QEMU/libvirt/E2E, builds de ISO `final5`/`final6` reproducibles, `xtask image`, `mkxiso` vía `build-iso-online.sh` y `xpm`/`xpkg`/`xpm-aur`; `mkxiso/tests/test.sh` mantiene su última pasada histórica 785/786 (caso 629 preexistente).

> **Actualización 2026-12-30 (última ISO construida):** están integradas las
> correcciones de teclado PS/2/VGA, SMP con 10-16 vCPU, `O_NONBLOCK` de consola
> (systemd 263), branding de systemd sin punto de versión y la consola GOP
> monocroma a pantalla completa (sin franjas de color, con ANSI/cursor/UTF-8
> para el TUI). La última ISO construida es
> `out/kavrion-online-final5/kavrion-2026.12.20-x86_64.iso` (821.641.216 bytes,
> SHA-256
> `d25cac3d31d7b29eb6ba766e00b23d1861d13e0cab42234bc4e821c9ecd56fd5`,
> `SOURCE_DATE_EPOCH=1797724800`, systemd 263-1), reproducible bit a bit en
> `out/kavrion-online-final6/`; `libvirt-live-smoke.py --phase all` pasa
> `live`, `auto` core e `installed`, y `ps2-tui-smoke.py` recorre el
> configurador completo con teclado PS/2/VGA. Evidencia en
> `.local/tmp/final5-live/`. La validación interactiva full/Hyprland con
> `final65` queda como histórica.

> **Histórico 2026-12-22 (live Kavrion real):** la ISO final vigente es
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
> `SOURCE_DATE_EPOCH` fijo (ver `../../../../docs/build-y-pruebas.md`). El modo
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

## Estado vigente (2026-12-30)

- Cambios commiteados, pusheados a `dev` y mergeados a `main` mediante PR en `abi-linux`, `core`, `drivers`, `fs`, `gfx`,
  `net`, `services` y `tests` (corte de extracción/neutralización), además de
  la documentación actualizada.
- Validación: workspace con 3251 tests (0 failed, 7 ignored), `fmt`/`clippy`
  host, bare-metal default/`abi-linux` y UEFI OK, builds native-only/UEFI
  release OK, `cargo tree -p kernel` default sin `abi-linux`,
  `repos/packaging/tests/run.sh` OK y `repos/tests/userland/build.sh` gateado
  (default rc=2; explícito `KAVRION_ABI=linux` OK); se ejecutaron QEMU/libvirt/E2E y el doble build ISO reproducible `final5`/`final6` en el cierre 2026-12-30. Última pasada histórica de
  `mkxiso`: 785/786 (fallo preexistente del caso 629).
- Última ISO construida (2026-12-30): ver bloque histórico
  `final5`; validación libvirt/PS2-TUI con evidencia en
  `.local/tmp/final5-live/`.

## Estado histórico (2026-12-22)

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
- **Validación local (2026-12-22, histórica):** `repos/packaging/tests/run.sh`
  OK (252 checks `ok -`, shellcheck y guards), `mkxiso/tests/test.sh` 786/786
  (última pasada histórica posterior: 785/786 por el caso 629 preexistente),
  `xpm` 564, `xpkg` 335, `xpm-aur` 83; libvirt real
  `libvirt-live-smoke.py --phase all` (`live`, `auto` core con
  `X_AUR_TOOLS=0`, `installed`) verde en 13 min 25 s, con
  `KAVRION_INSTALL_DONE`, `post-install validation passed`, sin `target is
  busy` ni `warning: target filesystems busy`; el arranque instalado muestra
  `kavrion-init: root mounted /dev/vda2 init=/usr/lib/systemd/systemd`,
  login `x`/`kavrion`, `/proc/version` Kavrion y `os-release` X. El E2E
  interactivo full/Hyprland se validó históricamente con `final65` (wrapper de
  3 h agotado en `x setup --user`, finalización manual y login SDDM con
  contraseña/autologin); el ciclo de 1257 s sobre live Arch y la repetición con
  el live actual quedan como referencia histórica/pendiente.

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
- **Raíz ext4 sin journal.** El VFS monta ext4 (RW/RO), tmpfs, proc, sysfs,
  cgroup2, devtmpfs, devpts, 9p, cpio/initramfs, overlay, ISO9660 y SquashFS
  (gzip/LZ4), además de devices loop para el live. El kernel no reproduce el
  journal (`INCOMPAT_RECOVER`), así que el instalador crea la raíz con
  `mkfs.ext4 -F -L kavrion-root -O ^has_journal` y comprueba con `dumpe2fs` que
  no tenga `has_journal`; no ofrece btrfs.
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
repos/packaging/
├── initramfs/              # /init genérico (ELF freestanding + cpio reproducible)
├── scripts/                # CLI x, fases de aprovisionamiento, tools/hyprland-install.sh (equisdots/dots upstream) y assets
├── installer/              # xinstall, configurador, autoinstalación, helpers, validate.sh y listas
├── tools/build-packages.sh # LEGADO offline: xpkg + repositorio local kavrion.db
└── iso/                    # perfil mkarchiso LEGADO y build-iso.sh (oficial: scripts/build-iso-online.sh + mkxiso)
```
