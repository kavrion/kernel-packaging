# kernel-packaging — documentación técnica

**Versión:** 0.2 · **Estado:** esqueleto (F3); artefacto F0.1 disponible, PKGBUILD sin cablear

## 1. Propósito

Empaquetar kernel como un kernel Arch de primera clase, instalable y reversible,
sin reemplazar a `linux`.

## 2. Paquete

| Campo | Valor |
|---|---|
| `pkgbase` | `kernel` |
| `pkgname` | `kernel`, `kernel-headers` |
| `arch` | `x86_64` |
| `license` | GPL-3.0-or-later |
| `depends` | `coreutils`, `initramfs`, `kmod` |
| `optdepends` | `linux-firmware` |

## 3. Ruta de build real (F0.1) y estado del PKGBUILD

La ruta que hoy produce un artefacto arrancable es `xtask`, no `makepkg`:

```bash
cargo xtask uefi [--release]
# -> ../../target/x86_64-unknown-uefi/{debug,release}/kernel-uefi.efi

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
  pero no instala `vmlinuz`.
- `_package-headers` crea directorios y el symlink `/usr/src/kernel`, pero no
  instala headers.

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

- Preset `kernel.preset` en `/etc/mkinitcpio.d/`.
- `HOOKS` estándar de Arch (`base systemd autodetect microcode modconf kms
  keyboard keymap consolefont block filesystems fsck`).
- Compresión zstd por defecto (kernel >= 5.9).
- UKI opcional: `default_uki` apuntando a `ESP/EFI/Linux/kernel-linux.efi`.

El preset actual apunta a `/usr/lib/modules/0.1.0-kernel/vmlinuz`, que el
PKGBUILD todavía no instala; es una plantilla para F3.

## 5. UKI y Secure Boot

- `uki.conf` define splash/cmdline.
- `sb-sign.sh` firma con `sbsign`; claves en `/etc/kernel/secure-boot/` (0700).
- Post-hook de mkinitcpio para firmar cada imagen generada.
- En Secure Boot, el `.cmdline` embebido manda.

## 6. Repositorio `[x]`

- `kernel` se publica firmado en `[x]` (`SigLevel = Required`).
- Versión de paquete independiente de la versión de kernel.
- Artefactos: paquete, headers, SBOM, `SHA256SUMS` y firma.
- Claves de firma separadas de las de X Linux; rotación documentada.

## 7. Versionado

| Artefacto | Esquema |
|---|---|
| kernel/ABI (`kernel`) | 0.x semver |
| paquete (`kernel`) | `<kernel>-<pkgrel>` |
| boot protocol | `BOOT_VERSION` |

Un cambio incompatible de ABI sube `kernel-abi`; nunca se cambia un struct o número
existente.

## 8. Integración con X

- Entrada de boot por generación; `x-rescue` intacto.
- Rollback: `x gen rollback` debe volver a Linux.
- La ISO incluye `kernel` y Linux; el menú elige.
- `xpm`/`pacman` instalan el paquete; `x update` conserva rollback.

## 9. Testing

### 9.1 F0.1 (hoy)

- `cargo test --workspace` (host).
- `kernel-tests/qemu/matrix-smoke.sh` (TCG y KVM si `/dev/kvm` existe y es
  accesible).
- `cargo xtask screenshot` (bandas RGB/W).
- `cargo xtask uefi --release` y comprobar
  `../../target/x86_64-unknown-uefi/release/kernel-uefi.efi`.

### 9.2 Empaquetado (F3, futuro)

- `makepkg` en limpio (chroot/CI).
- Instalación en QEMU/OVMF y `mkinitcpio -P`.
- Boot con y sin Secure Boot.
- Rollback a la generación anterior.
- `pacman -Qkk kernel`.

## 10. Próximos pasos

1. Cablear `source=()` y `build()` con el PE de `cargo xtask uefi`.
2. Instalar `vmlinuz` y headers; validar `mkinitcpio`.
3. Artefactos firmados y SBOM.
4. Hook de pacman y post-hook de firma.
5. Publicación en `[x]` y prueba e2e.
