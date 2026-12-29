# packaging


> **Estado 2026-12-29 (corte de extracción/neutralización):** cambios
> commiteados y pusheados a `dev` (sin merge a `main`) en `abi-linux`, `core`, `drivers`, `fs`, `gfx`, `net`,
> `services` y `tests`, además de la documentación actualizada. Validación
> vigente: workspace con 3067 tests (0 failed, 1 ignored), `fmt`/`clippy`
> (workspace all-targets, bare-metal default/`abi-linux` y UEFI
> `--features uefi,abi-linux`) OK, builds native-only y UEFI release OK,
> `cargo tree -p kernel` default sin `abi-linux`, `repos/packaging/tests/run.sh`
> OK y `repos/tests/userland/build.sh` gateado (default rc=2; explícito
> `KAVRION_ABI=linux` OK). En esta oleada no se re-ejecutaron
> QEMU/libvirt/E2E, builds de ISO, `xtask image`, `mkxiso`, `xpm`/`xpkg`/
> `xpm-aur`; la última pasada histórica de `mkxiso` dio 785/786 (fallo
> preexistente del caso 629).

> **Histórico 2026-12-25 (última ISO construida):** están integradas las
> correcciones de teclado PS/2/VGA, SMP con 10-16 vCPU, `O_NONBLOCK` de consola
> (systemd 263), branding de systemd sin punto de versión y la consola GOP
> monocroma a pantalla completa (sin franjas de color, con ANSI/cursor/UTF-8
> para el TUI). La última ISO construida es
> `out/kavrion-live-final69/kavrion-2026.12.20-x86_64.iso` (871.362.560 bytes,
> SHA-256
> `bb7c9166efcc76690623df12dda4ddad0a54dc50f8584d3664b7c623cb87e038`,
> `SOURCE_DATE_EPOCH=1797724800`, systemd 263-1), reproducible bit a bit en
> `out/kavrion-live-final70/`; `libvirt-live-smoke.py --phase all` pasa
> `live`, `auto` core e `installed`, y `ps2-tui-smoke.py` recorre el
> configurador completo con teclado PS/2/VGA. Evidencia en
> `.local/tmp/final69-all/`. La validación interactiva full/Hyprland con
> `final65` queda como histórica.

Empaquetado del kernel Kavrion para X: recetas `kavrion-kernel` y
`kavrion-kernel-policy`, initramfs oficial, CLI de aprovisionamiento
`kavrion-scripts`, instalador `xinstall` y perfiles ISO. No es un crate: no
tiene `Cargo.toml` y no se compila con `cargo`. Tras el refactor ABI
(2026-12-28), `cargo xtask uefi` compila el perfil Arch-compat con
`--features uefi,abi-linux` (`kernel-services` + `abi-linux` + `kernel`); el
paquete opcional `kavrion-abi-linux` (manifiesto `abi-linux.toml` + `PKGBUILD`)
vive en `repos/abi-linux` y el `kernel` por defecto es native-only.

Estado: `kavrion-kernel` y `kavrion-kernel-policy` se empaquetan con `makepkg`
y con `xpkg`; `tools/build-packages.sh` mantiene el modo **legado offline** con
repositorio local firmado (`kavrion.db`, `kavrion.pub`, `xpm`/`xpkg`/`xpm-aur`
como `.xp`), usado por `iso/` (perfil `mkarchiso` legado) y por pruebas con
`KAVRION_ONLINE=0`. El flujo por defecto de `xinstall` y del ISO online de
producción es **online**: xpm usa solo los repositorios oficiales Arch
`core`/`extra`/`multilib` (sin repositorio local Kavrion ni `[[repo]] kavrion`)
y el medio copia directamente `kernel.efi`/`initramfs.cpio`, la política, los
scripts, el instalador y los binarios `xpm`/`xpkg`/`xpm-aur`. El instalador crea
raíz ext4 **sin journal** `mkfs.ext4 -F -L kavrion-root -E revision=1 -O sparse_super,large_file,filetype,resize_inode,dir_index,ext_attr,extent,huge_file,flex_bg,64bit,dir_nlink,extra_isize,^has_journal` (sin `metadata_csum`),
verificado con `dumpe2fs`), GPT con ESP FAT32 (2 GiB automática o 4/6/8/10 GiB
manual; wipe o dualboot con hueco libre validado y `BOOTX64.EFI` preservado) y
arranque `systemd-boot` + KBI (UEFI only). El instalador usa
`parallel_downloads = 32` en `xpm` y la extracción regular de `xpm` amortigua
con `BufWriter` de 1 MiB y bins por tamaño en el heap del kernel (`free-list-alloc`) (`XPM_EXTRACT_WORKERS=1`), lo que redujo la
autoinstalación `core` de ~24 min a ~12 min 20 s en la VM de 14 GiB/4 vCPU.

Marca visible X + Kavrion: `NAME="X"`, `PRETTY_NAME="X"`, `ID=x` e
`ID_LIKE=arch` en `/etc/os-release` y `/usr/lib/os-release`; `/etc/issue`
`X (Kavrion) (\l)`; títulos de arranque `X (Kavrion <version>)` y
`X (Kavrion previous <version>)`; `/proc/version` del sistema instalado
`Kavrion version 0.1.0-kavrion (Kavrion) #1 Kavrion 0.1.0`; `uname -s` sigue
siendo `Linux` por ABI. El live arranca con el kernel Kavrion real (KBI UEFI + initramfs live;
ISO9660 + SquashFS + loop + overlay, systemd-boot UEFI), sin kernel Arch ni
`quiet`.

Sistema y arranque: el instalador elimina `10-arch`, marca `systemd`,
`systemd-udevd`, `libsystemd-shared-*` y `libsystemd-core-*`
(`-arch` -> `-kavr`), pre-genera `hwdb.bin`, enmascara
`systemd-hwdb-update.service` y `archlinux-keyring-wkd-sync.timer`, usa
`bootctl` con descripción `X` y conserva `BOOTX64.EFI` en dualboot.

Perfiles y escritorios: `full`/`core` y escritorios
`none`/`sway`/`hyprland`/`niri`/`kde`/`gnome`, paquetes extra, virtualización
opcional (con red `default` de libvirt en autostart) y NetworkManager
habilitado por defecto con drop-in DNS y opt-out por JSON o
`KAVRION_ENABLE_NETWORKMANAGER=0`. El configurador excluye el medio live,
valida hueco libre y raíz mínima (10 GiB base, +5 `full`, +15 escritorio,
+6 virtualización; ESP auto 2 GiB o manual 4/6/8/10 GiB), pide hostname por
defecto `x` y aborta sin JSON en cancelación/EOF; el log queda en
`/tmp/kavrion-install.log` y exige 8 GiB libres antes de AUR de escritorio y
4 GiB antes de AUR tools. `xpm-aur` es obligatorio; los extras AUR de Hyprland
se instalan con `xpm-aur` como usuario normal (en modo online, o desde `.xp`
prebuilt firmados si es offline/legado), con `--jobs 1` bajo 12 GiB de RAM;
`xpm-makepkg` ajusta jobs según memoria (`XPM_BUILD_JOBS` como override; 1
bajo 10 GiB, `min(CPU,4)` bajo 16 GiB, `min(CPU,8)` resto; exporta
`MAKEFLAGS`, `CARGO_BUILD_JOBS` y `CMAKE_BUILD_PARALLEL_LEVEL`). La
autoinstalación usa `cidata` con `x-install.env`/JSON, WiFi del JSON, carga
`ui.sh`, exporta `X_AUTO=1` antes de la red y sanea la cmdline en debug.
`installer/validate.sh` valida el target antes de `KAVRION_INSTALL_DONE` y el
desmontaje usa propagación privada, montajes frescos, `gpgconf --kill all`,
escaneo de procesos/sockets bajo `/mnt` y reintentos de `umount`; `umount -Rl`
es solo último recurso tras 10 reintentos (no fue necesario en E2E).

`x kernel sync` verifica el KBI antes de cambiar el default, escribe títulos
`X (Kavrion ...)`, conserva `current`, entrada de fallback y backups, admite
staging offline y `x kernel rollback`; `x update` comprueba ESP/stage antes de
actualizar paquetes. El generador oficial de ISO es **`mkxiso`** con los
perfiles `mkxiso/profile` (online) y `mkxiso/profile-full` (Hyprland); el
perfil `iso/` basado en `mkarchiso` queda marcado como legado. La última ISO
construida (2026-12-25; no re-ejecutada en la oleada 2026-12-29) es
`out/kavrion-live-final69/kavrion-2026.12.20-x86_64.iso` (871.362.560 bytes,
SHA-256
`bb7c9166efcc76690623df12dda4ddad0a54dc50f8584d3664b7c623cb87e038`,
reproducible bit a bit con `SOURCE_DATE_EPOCH=1797724800` en
`out/kavrion-live-final70/`). El live arranca con KBI/initramfs live de Kavrion
(ISO9660 + SquashFS + loop + overlay, systemd-boot UEFI), sin kernel Arch ni
`quiet`.

Validación vigente (2026-12-29): `repos/packaging/tests/run.sh` OK; en el
workspace pasan los 3067 tests (0 failed, 1 ignored), `fmt`/`clippy` (workspace
all-targets, bare-metal default/`abi-linux` y UEFI `--features uefi,abi-linux`)
y builds native-only/UEFI release OK, `cargo tree -p kernel` default sin
`abi-linux`, y `repos/tests/userland/build.sh` está gateado (default rc=2;
explícito `KAVRION_ABI=linux` OK). No se re-ejecutaron QEMU/libvirt/E2E, builds
de ISO, `xtask image`, `mkxiso`, `xpm`/`xpkg`/`xpm-aur` en esta oleada; la
última pasada histórica de `mkxiso` dio 785/786 (fallo preexistente del caso
629). Histórico 2026-12-25: `tests/run.sh` OK (252 checks `ok -`,
shellcheck y guards), `mkxiso` 786/786, `xpm` 564, `xpkg` 335, `xpm-aur` 83;
libvirt `--phase all` (`live`, `auto` core con `X_AUR_TOOLS=0` e `installed`)
verde en 13 min 25 s, `KAVRION_INSTALL_DONE`, `post-install validation passed`,
login `x`/`kavrion`, `/proc/version` Kavrion y `os-release` X. Quedan
pendientes el release firmado de producción y el hardware físico
UEFI/Secure Boot/TPM; el E2E interactivo full/Hyprland con `final65` queda como
histórico (wrapper de 3 h agotado en `x setup --user`, finalización manual y
login SDDM con contraseña/autologin validados).

## Uso rápido

```bash
# En la raíz del workspace:
source scripts/env.sh
# ISO online oficial (mkxiso, perfil online; sin repo local ni .xp):
bash scripts/build-iso-online.sh
# Perfil full/Hyprland:
KAVRION_ISO_PROFILE=mkxiso/profile-full bash scripts/build-iso-online.sh

# Repositorio local firmado (modo legado offline, KAVRION_ONLINE=0):
# La clave OpenPGP de producción queda fuera del repo.
KAVRION_REPO_SIGN_KEY=ruta/clave-secreta.asc \
  bash repos/packaging/tools/build-packages.sh
# Sin KAVRION_REPO_SIGN_KEY el script avisa y genera un repo sin firmar, que
# el instalador legado rechaza por defecto (KAVRION_REQUIRE_SIGNED_REPO=1 lo hace fatal).
# xpm-aur se empaqueta desde XPM_AUR_BIN, repos/xpm-aur o
# cache/xpm/xpm-aur/bin/xpm-aur (por defecto 0.1.4-7).

# Kernel Arch package (makepkg):
cd repos/packaging
makepkg -f --nodeps --noconfirm

# Comprobaciones locales (sin root, sin red, sin QEMU):
bash tests/run.sh

# Instalador (en el live o con X_DRY=1 para ver el plan):
xinstall
X_DRY=1 X_INSTALL_JSON=/tmp/x-install.json bash repos/packaging/installer/install.sh

# ISO legado (mkarchiso, requiere root/archiso):
bash repos/packaging/iso/build-iso.sh
```

`dist` incluye `repos/packaging` y el resto de repositorios de componentes bajo
`repos/` (carpetas sin prefijo `kernel-`, con los packages `kernel-*`
conservando su nombre), además de `vendor/`, `libs/` y `.cargo/`, así que el
build puede hacerse offline. Ver
[`docs/build-e-instalacion.md`](docs/build-e-instalacion.md).

| Documento | Contenido |
|---|---|
| [`docs/proposito-y-estado.md`](docs/proposito-y-estado.md) | Propósito, estado actual y nota de workspace. |
| [`docs/paquetes.md`](docs/paquetes.md) | Metadatos, contenido instalado y política de los paquetes. |
| [`docs/build-e-instalacion.md`](docs/build-e-instalacion.md) | Build con makepkg/xpkg, repositorio local, tests, instalación e ISO. |
| [`docs/instalador-y-iso.md`](docs/instalador-y-iso.md) | Índice de initramfs oficial, CLI `x`, `xinstall`, autoinstalación, medio live y pruebas (detalle en [`docs/instalador-y-iso/`](docs/instalador-y-iso/)). |
| [`docs/kbi-y-secure-boot.md`](docs/kbi-y-secure-boot.md) | KBI, alcance de la firma, claves, inscripción OVMF y smokes Secure Boot/TPM. |
| [`docs/tpm2-diseno.md`](docs/tpm2-diseno.md) | TPM2 en Kavrion: implementación actual, evidencia QEMU y límites. |
| [`docs/licencia.md`](docs/licencia.md) | Licencia doble y archivos de licencia. |
| [`docs/tecnica.md`](docs/tecnica.md) | Paquete, política, initramfs, KBI, versionado, integración con xpm y testing. |
| [`docs/estructura.md`](docs/estructura.md) | Árbol, responsabilidades, flujos y dónde añadir piezas. |

Diseño interno: notas privadas del repo `kavrion/meta` (`docs/23`, `docs/24`
y `docs/25`), fuera de este repositorio.

Portal de documentación: [`docs/README.md`](docs/README.md) (índice y estado).

Licencia: doble GPL-3.0-or-later o comercial Kavrion - X - Xscriptor; ver [`LICENSE`](LICENSE), [`LICENSE-GPL-3.0`](LICENSE-GPL-3.0) y [`COMMERCIAL.md`](COMMERCIAL.md).
