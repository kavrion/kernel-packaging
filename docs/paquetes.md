# Paquetes

Detalle canónico: [tecnica.md](tecnica.md) §2 y §3. Instalador y medio live:
[instalador-y-iso.md](instalador-y-iso.md).

## Paquetes

### kavrion-kernel

| Campo | Valor |
|---|---|
| `pkgname` | `kavrion-kernel` |
| `provides` | `linux`, `kavrion-kernel-abi=1` (`.xp`: además `kavrion-kernel=<version>-kavrion`) |
| `conflicts`/`replaces` | `linux`, `linux-lts`, `linux-zen`, `linux-hardened`, `linux-rt`, `linux-rt-lts` |
| `license` | `GPL-3.0-or-later OR LicenseRef-Kavrion-Commercial` |
| `install` | `kavrion-kernel.install` (sin mkinitcpio/depmod) |

Contenido:

```text
/usr/lib/kavrion/kernel/<version>-kavrion/
  kernel.efi
  initramfs.cpio
  abi
  arch
  module-abi
  pkgbase
  version
/usr/lib/kavrion/kernel/current -> <version>-kavrion
/usr/lib/kavrion/kernel/kavrion-kernel-sync
/usr/share/licenses/kavrion-kernel/
```

`initramfs.cpio` es el initramfs oficial generado por `initramfs/build.sh`
(no el initramfs de fixtures de `kernel-tests`). Al construir con `xpkg
kavrion kernel`, el `.xp` contiene el mismo layout salvo el enlace `current`,
`kavrion-kernel-sync` y las licencias; `install.sh` crea `current` y `x kernel
sync` lo repara si falta, acepta un único directorio `<version>-kavrion` y
verifica el KBI antes de cambiar el default. El `.INSTALL` de makepkg/pacman
instala `kavrion-kernel-sync` ejecutable (0755) y propaga fallos de sync.

### kavrion-kernel-policy

Paquete `arch=(any)`, sin dependencias duras ni scriptlets. Instala:

```text
/usr/share/kavrion/kernel-policy/policy.toml
/usr/lib/kavrion/kernel-policy/schema.txt
/usr/lib/kavrion/kernel-policy/README
```

Se empaqueta con `policy/PKGBUILD` (makepkg) o `policy/XBUILD` (xpkg). La
política define perfiles `kavrion` y `arch-compat`, bloquea kernels Arch salvo
`--force`, protege los paquetes `kavrion-kernel*`, avisa sobre DKMS y declara
acciones integradas (`kernel-sync`, `policy-reload`, `module-index`,
`boot-sync`).

### kavrion-scripts

Paquete `arch=(any)` construido desde `scripts/XBUILD` (o empaquetado por el
ISO/instalador). Instala:

```text
/usr/share/kavrion/scripts/{bin,install,skel,etc}/
/usr/share/kavrion/installer/{xinstall,installer.sh,configurator.sh,validate.sh,...}/
/usr/bin/x -> /usr/share/kavrion/scripts/bin/x
/usr/bin/xinstall -> /usr/share/kavrion/installer/xinstall
/usr/share/licenses/kavrion-scripts/
```

Depende de `bash`, `coreutils`, `binutils` y `util-linux`; `xpm` es dependencia
opcional pero el instalador la incluye en el repositorio local. Contiene la
CLI de aprovisionamiento (`x setup`, `x kernel sync|list|rollback`, `x info`,
`x update`), las fases root/user y los scripts de `xinstall` (incluida la
validación post-instalación `validate.sh`) descritos en
[instalador-y-iso.md](instalador-y-iso.md). El payload equisdots/Quickshell
incluye el despliegue de plugins (`ui/plugins/<id>` y `hypr/plugins/<id>`),
wrappers `davinci`/`davincix` y configuración de teclado/locale por usuario.

### xpm, xpkg y xpm-aur (repositorio local)

`tools/build-packages.sh` empaqueta los binarios `xpm` y `xpkg` construidos
desde los checkouts de integración, y `xpm-aur` (`0.1.4-7`) desde
`XPM_AUR_BIN`, `repos/xpm-aur/target/release/xpm-aur` o
`cache/xpm/xpm-aur/bin/xpm-aur`. Respeta `CARGO_TARGET_DIR`. El repositorio
local se publica con los 6 `.xp` base y `kavrion.db`/`kavrion.files` (nombres
exactos que espera `xpm sync`). Con `KAVRION_REPO_SIGN_KEY` (clave secreta
OpenPGP fuera del repo) firma con `xpkg` (`sign=true`, `sign_key`) y
`repo-add --sign`, copia `*.xp.sig`, genera/exporta `kavrion.pub` y verifica
que existan `kavrion.db.sig`, `kavrion.files.sig` y todas las firmas de
paquete; `KAVRION_REQUIRE_SIGNED_REPO=1` hace fatal la ausencia de clave. Sin
clave avisa y el repo sin firmar es rechazado por el instalador. Si hay
paquetes Arch prebuilt de los extras AUR del escritorio Hyprland
(`quickshell-git`, `swayosd-git`, `bibata-cursor-theme`, `mpvpaper`,
`networkmanager-dmenu-git`), `build-packages.sh` los convierte a `.xp`
firmados y los añade al repositorio (11 `.xp` en total); se usan como fallback
offline, mientras que las instalaciones online instalan los `desktop-*.aur`
con `xpm-aur`. `KAVRION_AUR_PREBUILT_DIR` cambia la caché de entrada y
`KAVRION_REQUIRE_AUR_EXTRAS=1` hace fatal la falta de alguno.

`xpm-aur` declara dependencias `xpm>=0.1.0-30`, `git`, `xz`, `gcc-libs` y
`arch-install-scripts` (`arch-chroot` para builds en chroot); `base-devel` y
`pacman` quedan como dependencias opcionales porque `base-devel` es un grupo y
los builds en chroot instalan sus dependencias dentro de la raíz desechable.
El instalador lo incluye en las herramientas obligatorias (`xpm`, `xpkg`,
`xpm-aur`) y `validate.sh` comprueba el paquete, `/usr/bin/xpm-aur` y
`xpm-aur --version`. `xfetch-core-bin` y `xtop-bin` se instalan opcionalmente
vía `xpm-aur` como usuario normal si la red/AUR está disponible.
