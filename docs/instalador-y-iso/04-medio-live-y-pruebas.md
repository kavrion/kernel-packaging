# 04 — Medio live y pruebas

[← Índice de instalador-y-iso](../instalador-y-iso.md) · [Anterior: instalador](03-instalador.md)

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
lleva `.xp` ni repo Kavrion local. Última ISO construida (2026-12-25; no
re-ejecutada en la oleada 2026-12-29):
`out/kavrion-live-final69/kavrion-2026.12.20-x86_64.iso` (871.362.560 bytes),
SHA-256
`bb7c9166efcc76690623df12dda4ddad0a54dc50f8584d3664b7c623cb87e038`,
reproducible bit a bit con `SOURCE_DATE_EPOCH=1797724800` en
`out/kavrion-live-final70/` (`KAVRION_ALA_DATE=YYYY/MM/DD` congela paquetes
online si se necesita). Histórico 2026-12-22:
`out/kavrion-live-final65/kavrion-2026.12.20-x86_64.iso`, SHA-256
`616997ff3358909a37fbee90251b6f1ecc8ce667f5e96a9510e171d2924cb665`,
reproducible bit a bit en `out/kavrion-live-final65/` y
`out/kavrion-live-final66/`. El live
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
initramfs live y KBI UEFI). El E2E interactivo full/Hyprland con `final65` es
histórico; quedan pendientes repetirlo con el live actual, el release firmado y
el hardware físico.

## 8. Pruebas

`tests/run.sh` ejecuta:

- sintaxis de `PKGBUILD`, `scripts/`, `installer/` (incluidos `validate.sh`,
  `guard.sh`, `xpm_conf.sh`, `desktop.sh`, `network.sh`, `configurator.sh`,
  `autoinstall.sh` y `ui.sh`), `tools/` e `iso/`;
- compilación del initramfs oficial con doble build reproducible (`init` e
  `initramfs.cpio` idénticos, uid/gid/mtime 0, sin ruta fuente), ELF estático y
  datos de montaje (`/run` 0755, `/dev/shm` 1777) sin
  `SYSTEMD_LOG_TARGET=console` pero con `--show-status=yes`;
- guardas upstream-only de Hyprland (falla si existe `scripts/config` o
  `scripts/config/equisdots`; comprueba `equisdots/dots` upstream,
  `X_HYPR_REF=main`, `user-input.lua`, `QT_QUICK_BACKEND=software` y prefetch);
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
- validador de política (`tests/check-policy.py`), `sb-sign-test.sh`,
  `shellcheck` y guardas de layout del kernel.

Validación vigente (2026-12-29):

- Cambios commiteados y pusheados a `dev` (sin merge a `main`) en `abi-linux`, `core`, `drivers`, `fs`, `gfx`,
  `net`, `services` y `tests` (corte de extracción/neutralización), además de
  la documentación actualizada.
- `repos/packaging/tests/run.sh` OK; en el workspace pasan los 3067 tests
  (0 failed, 1 ignored), `fmt`/`clippy` host, bare-metal default/`abi-linux` y
  UEFI OK, builds native-only/UEFI release OK, `cargo tree -p kernel` default
  sin `abi-linux` y `repos/tests/userland/build.sh` gateado (default rc=2;
  explícito `KAVRION_ABI=linux` OK).
- No se re-ejecutaron QEMU/libvirt/E2E, builds de ISO, `xtask image`,
  `mkxiso`, `xpm`/`xpkg`/`xpm-aur` en esta oleada; la última pasada histórica
  de `mkxiso` dio 785/786 (fallo preexistente del caso 629).

Validación histórica en libvirt real (2026-12-25):

- `repos/packaging/tests/run.sh` OK (252 checks `ok -`, shellcheck y guards),
  `mkxiso/tests/test.sh` 786/786 (pasada histórica previa a la del caso 629),
  `xpm` 564, `xpkg` 335 y `xpm-aur` 83.
- Última ISO construida `out/kavrion-live-final69/kavrion-2026.12.20-x86_64.iso`
  (871.362.560 bytes, SHA-256
  `bb7c9166efcc76690623df12dda4ddad0a54dc50f8584d3664b7c623cb87e038`),
  reproducible bit a bit con `SOURCE_DATE_EPOCH=1797724800` en
  `out/kavrion-live-final70/`; `libvirt-live-smoke.py --phase all` (`live`,
  `auto` core e `installed`) y `ps2-tui-smoke.py` con evidencia en
  `.local/tmp/final69-all/`.
- **Histórico 2026-12-22:** ISO
  `out/kavrion-live-final65/kavrion-2026.12.20-x86_64.iso` (870.498.304 bytes,
  SHA-256
  `616997ff3358909a37fbee90251b6f1ecc8ce667f5e96a9510e171d2924cb665`),
  reproducible bit a bit en dos builds con workdirs limpios
  (`out/kavrion-live-final66/`).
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
- **E2E interactivo `full`/Hyprland:** validado históricamente con `final65`
  (wrapper de 3 h agotado en `x setup --user`, finalización manual y login
  SDDM con contraseña/autologin); el ciclo anterior con live de compatibilidad
  Arch (1257 s, AUR vía `xpm-aur`, SDDM/login `x`) queda como referencia
  histórica; repetirlo con el live actual está pendiente.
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
  Kavrion; quedan pendientes repetir el E2E interactivo full/Hyprland con el
  live actual, el release firmado y el hardware físico UEFI/Secure Boot/TPM.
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
- repetir el E2E interactivo full/Hyprland con el live actual (la validación
  con `final65` y el login gráfico SDDM es histórica);
- la capa equisdots ya no se vendoriza: se despliega desde `equisdots/dots`
  upstream; separarla como paquetes/perfil/sesión independiente queda como
  opción futura.
