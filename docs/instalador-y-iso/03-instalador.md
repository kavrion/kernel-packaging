# 03 — Instalador (`installer/`)

[← Índice de instalador-y-iso](../instalador-y-iso.md) · [Anterior: initramfs, empaquetado y aprovisionamiento](02-initramfs-empaquetado-aprovisionamiento.md) · [Siguiente: medio live y pruebas →](04-medio-live-y-pruebas.md)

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
     `kernel.efi`/`initramfs.cpio`, metadatos, `policy.toml`, scripts
     (incluidos `tools/hyprland-install.sh` y `assets/`), instalador y binarios
     `xpm`/`xpkg`/`xpm-aur`, crea `current` y `/etc/kavrion/profile`), y las
     listas `core.x86_64` +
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
     `Shell.qml`, clones upstream `equisdots/hyprland` y `equisdots/dots`
     desplegados por `dots install`, SDK de plugin (`core/sdk/qmldir` y
     `PluginHost.qml`), `plugins-registry.json` como JSON válido, `xturing`,
     wallpaper por defecto y caché `current_wallpaper.png`, `xwww`/
     `xwww-daemon`, override `hypr/config/user-input.lua` con teclado, XWayland
     y blur software desactivado, `environment.d` del usuario, regla tmpfiles
     de `/tmp/.X11-unix`, `quickshell`/`qs`, `swayosd-server`/
     `swayosd-client`, tema `Bibata-Modern-Classic`, `mpvpaper`,
     `networkmanager_dmenu`, configuración y unidades de portales XDG
     (Hyprland y base) y unidades dbus de usuario. Con `sway`/`niri`/`kde` se
     exige su binario/sesión/SDDM; con `gnome` se exige `gnome-shell`, sesión
     `gnome.desktop` y `gdm` habilitado; el perfil `core` sin escritorio no
     ejecuta comprobaciones de escritorio;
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
     perfiles WiFi si `X_WIFI_USED=1`; teclado XKB y `user-input.lua`/
     `environment.d` del usuario, wrapper `davinci` y plugin `timex`
     desplegado con Hyprland;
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
