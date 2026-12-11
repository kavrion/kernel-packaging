# kernel-packaging — documentación técnica

**Versión:** 0.3 · **Estado:** esqueleto (F3); artefacto F0.1 disponible fuera del repo

## 1. Propósito

Empaquetar el kernel Kavrion de forma instalable y reversible, sustituyendo al
kernel Linux pero sin romper las dependencias Arch: el paquete objetivo
`kavrion-kernel` provee `linux` y `kavrion-kernel-policy` aplica la política de
kernels y hooks. Este repo contiene la receta y las plantillas de arranque, no
el código del kernel ni un crate Rust.

## 2. Paquete

Valores actuales del `PKGBUILD`:

| Campo | Valor |
|---|---|
| `pkgbase` | `kernel` |
| `pkgname` | `kernel`, `kernel-headers` |
| `pkgver` / `pkgrel` | `0.1.0` / `1` |
| `arch` | `x86_64` |
| `license` | `GPL-3.0-or-later OR LicenseRef-Kavrion-Commercial` |
| `depends` | `coreutils`, `initramfs`, `kmod` |
| `optdepends` | `linux-firmware` |
| `makedepends` | `rust`, `cargo`, `binutils`, `cpio`, `zstd` |
| `options` | `!strip` |

`depends` usa `initramfs` (el proveedor de mkinitcpio), no un nombre de paquete
concreto. `pkgname=(kernel kernel-headers)` está al final del fichero y las
funciones son `package_kernel` y `package_kernel-headers`.

## 3. Ruta de build real (F0.1) y estado del PKGBUILD

La ruta que hoy produce un artefacto arrancable es `xtask`, no `makepkg`, y se
ejecuta desde la raíz del workspace:

```bash
cargo xtask uefi [--release]
# -> target/x86_64-unknown-uefi/{debug,release}/kernel-uefi.efi

cargo xtask image [--release]
# -> esp/EFI/BOOT/BOOTX64.EFI
```

`uefi` compila `kernel` con `--target x86_64-unknown-uefi --features uefi
--bin kernel-uefi`; `image` copia el PE a la ESP de staging. `run` y
`screenshot` también llaman a `image`.

El `PKGBUILD` sigue siendo un esqueleto y **no construye** un paquete:

- `source=()` y `sha256sums=()` están vacíos.
- `build()` solo imprime `kernel: build is not wired yet...`.
- `_package` crea `/usr/lib/modules/${pkgver}-kernel/` y escribe `pkgbase`,
  pero no instala `vmlinuz` ni módulos.
- `_package-headers` crea directorios y el symlink `/usr/src/kernel`, pero no
  instala headers.
- No hay fichero `kernel.install` ni hook de pacman.

Por eso `makepkg` no es todavía una prueba válida del paquete.

### 3.1 Cableado previsto (F3)

1. **prepare**: fuente real (tarball/tag), parches y `localversion`.
2. **build**: `cargo xtask uefi --release` (o el build que produzca el
   artefacto instalable) y userland/initramfs si aplica.
3. **_package**: instalar el PE del kernel como `vmlinuz`, `pkgbase` y módulos
   comprimidos zstd; `depmod` lo ejecuta el hook de pacman.
4. **_package-headers**: `/usr/lib/modules/$(ver)/build` y `/usr/src/kernel`.
5. **install**: hook de pacman para `mkinitcpio -P` y `depmod`.

Regla: el kernel instalado debe aparecer en
`/usr/lib/modules/$(uname -r)/` con el fichero `pkgbase`.

## 4. mkinitcpio

`kernel.preset` es una plantilla para `/etc/mkinitcpio.d/`:

```text
ALL_config="/etc/mkinitcpio.conf"
ALL_kver="/usr/lib/modules/0.1.0-kernel/vmlinuz"
PRESETS=('default')
default_image="/boot/initramfs-kernel.img"
#default_uki="/efi/EFI/Linux/kernel-linux.efi"
default_options="--splash=/usr/share/systemd/bootctl/splash-arch.bmp"
```

- `ALL_kver` apunta a una ruta que el `PKGBUILD` todavía no instala.
- Solo hay preset `default`; no hay `fallback`.
- La línea `default_uki` está comentada: el preset genera una initramfs, no una
  UKI, por defecto.
- `HOOKS` no se fija aquí; se toman de `/etc/mkinitcpio.conf`. El diseño de
  proyecto asume una base Arch (`base systemd autodetect microcode modconf kms
  keyboard keymap consolefont block filesystems fsck`) y compresión zstd, pero
  este repo no la configura.
- `uki.conf` no está referenciado por el preset actual.

## 5. UKI y Secure Boot

### UKI

`uki.conf` es una plantilla de configuración de UKI:

```ini
[UKI]
Splash=/usr/share/systemd/bootctl/splash-arch.bmp
#Cmdline=@/etc/kernel/cmdline
#SecureBootSigningTool=systemd-sbsign
#SecureBootPrivateKey=/etc/kernel/secure-boot/db.key
#SecureBootCertificate=/etc/kernel/secure-boot/db.crt
```

No está instalada por el `PKGBUILD`, no se referencia desde `kernel.preset` y
las opciones de cmdline/firma están comentadas. Es material de partida para F3.

### Firma

`sb-sign.sh` es un helper manual, no un hook:

```bash
./sb-sign.sh <image.efi>
```

- Variables: `KERNEL_SB_KEY` y `KERNEL_SB_CERT`.
- Valores por defecto: `/etc/kernel/secure-boot/db.key` y `.crt`.
- Comprueba que existen imagen, clave y certificado.
- Si `sbverify --cert` ya valida, no vuelve a firmar.
- Si no, ejecuta `sbsign --key ... --cert ... --output "$image" "$image"`.

No hay post-hook de mkinitcpio que firme cada imagen generada ni instalación de
claves desde el paquete. En Secure Boot, el `.cmdline` embebido en la UKI manda;
por eso la configuración de cmdline debe hacerse antes de firmar.

## 5.5 Integración con xpm y política de kernels (2026-12-11)

- xpm es el gestor oficial y consumirá repos Arch/pacman en formato ALPM,
  además del repo `[x]`.
- Paquete objetivo: `kavrion-kernel`, con `provides=('linux')` y
  `conflicts`/`replaces` contra `linux`, `linux-lts`, `linux-zen`,
  `linux-hardened` y variantes. Controla UKI, generaciones y rollback.
- Paquete de política: `kavrion-kernel-policy`, instalable por xpm, con
  kernels bloqueados, paquetes protegidos y hooks permitidos/prohibidos.
- xpm bloquea `linux`/`linux-lts`/etc. salvo `--force`.
- Perfil por defecto `kavrion`; `arch-compat` opcional para repos Arch.
- “Sin Linux” = sin kernel Linux. `linux-api-headers`, `linux-firmware` y
  `linux-headers`/DKMS son piezas modulares opcionales.
- Modularización: compilación opcional y ABI propia de módulos cargables en
  caliente; los módulos binarios de Linux/Arch no son compatibles.
- El `PKGBUILD` actual es un esqueleto con nombres antiguos; el renombrado y la
  política se implementan en el workstream de integración Arch.

## 6. Repositorio `[x]` (objetivo, no implementado)

Diseño previsto, sin automatización en este repo:

- `kernel` se publica firmado en `[x]` (`SigLevel = Required`).
- Versión de paquete independiente de la versión de kernel.
- Artefactos: paquete, headers, SBOM, `SHA256SUMS` y firma.
- Claves de firma separadas de las de X Linux; rotación documentada.

Hoy no existen scripts de publicación, SBOM ni firmas de release en este repo.

## 7. Versionado

| Artefacto | Esquema |
|---|---|
| kernel/ABI (`kernel`) | 0.x semver |
| paquete (`kernel`) | `<kernel>-<pkgrel>` |
| boot protocol | `BOOT_VERSION` |
| directorio de módulos | `${pkgver}-kernel` (hoy `0.1.0-kernel`) |

Un cambio incompatible de ABI sube `kernel-abi`; nunca se cambia un struct o
número existente. `pkgver` y `pkgrel` del `PKGBUILD` deben coincidir con el
directorio de módulos y con `ALL_kver` del preset.

## 8. Integración con X (diseño)

- Entrada de boot por generación; `x-rescue` intacto.
- Rollback: `x gen rollback` debe volver a Linux.
- La ISO incluye `kernel` y Linux; el menú elige.
- `xpm`/`pacman` instalan el paquete; `x update` conserva rollback.

Nada de esto está cableado en este repo; son requisitos de integración.

## 9. Testing

### 9.1 Hoy

- No hay tests automatizados en este repo.
- Comprobación sintáctica posible: `bash -n PKGBUILD sb-sign.sh`.
- `cargo test --workspace` (host), el smoke de QEMU/OVMF y
  `cargo xtask screenshot` validan el kernel/artefacto, no el paquete.
- `makepkg` no es una prueba válida porque el `PKGBUILD` no instala el kernel.

### 9.2 Empaquetado (F3, futuro)

- `makepkg` en limpio (chroot/CI).
- `makepkg --printsrcinfo` para validar metadatos.
- Instalación en QEMU/OVMF y `mkinitcpio -P`.
- Boot con y sin Secure Boot.
- Rollback a la generación anterior.
- `pacman -Qkk kernel`.

## 10. Próximos pasos

1. Cablear `source=()` y `build()` con el PE de `cargo xtask uefi`.
2. Instalar `vmlinuz`, módulos y headers; validar `mkinitcpio`.
3. Añadir `kernel.install`/hook de pacman y post-hook de firma.
4. Cablear `uki.conf` y la generación de UKI en el preset.
5. Artefactos firmados, SBOM y publicación en `[x]`.
6. Prueba e2e de instalación y rollback.
