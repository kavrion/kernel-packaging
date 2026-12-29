# Instalador, scripts y medio live

Este documento describe el port a Kavrion de los scripts de instalación y
aprovisionamiento de X/equislinux, el empaquetado online directo y el legado
con `xpkg`, y la construcción del medio live con `xinstall`. El estado
detallado, el alcance, la estructura y las pruebas están divididos por bloques
en [`instalador-y-iso/`](instalador-y-iso/); este archivo es el índice y fija
el orden de lectura. La numeración original de secciones (`§1`–`§8`) se
conserva para que las referencias sigan siendo localizables.

## Archivos

| Archivo | Contenido | Secciones |
|---|---|---|
| [`instalador-y-iso/01-estado-alcance-estructura.md`](instalador-y-iso/01-estado-alcance-estructura.md) | Estado vigente e histórico (ISO online y actualizaciones), alcance, restricciones del kernel/instalador y estructura del repositorio. | Estado y §1–§2 |
| [`instalador-y-iso/02-initramfs-empaquetado-aprovisionamiento.md`](instalador-y-iso/02-initramfs-empaquetado-aprovisionamiento.md) | Initramfs oficial y flujo de `/init`; empaquetado con `xpkg` (modo legado offline); CLI `x`, fases de aprovisionamiento y payload equisdots. | §3–§5 |
| [`instalador-y-iso/03-instalador.md`](instalador-y-iso/03-instalador.md) | `installer/`: configurador, disco, paquetes con `xpm`, sistema y branding, aprovisionamiento, arranque, validación post-instalación, desmontaje limpio, autoinstalación y variables. | §6 |
| [`instalador-y-iso/04-medio-live-y-pruebas.md`](instalador-y-iso/04-medio-live-y-pruebas.md) | Medio live (`iso/` legado) y `mkxiso` oficial; pruebas, validación local, limitaciones y pendientes. | §7–§8 |

## Orden de lectura

1. `01`: estado, alcance, restricciones y estructura.
2. `02`: initramfs oficial, empaquetado legado y aprovisionamiento.
3. `03`: flujo detallado del instalador `xinstall`.
4. `04`: construcción del medio live, pruebas y pendientes.

## Convenciones

- El estado vigente y la validación local se mantienen también en
  [`../README.md`](../README.md) y [`README.md`](README.md); las secciones
  históricas están etiquetadas como tales.
- Las secciones conservan la numeración original `§1`–`§8`; si se añade o mueve
  contenido, actualiza la tabla anterior y los enlaces entrantes.
- Enlaces relativos a este repositorio; no se enlazan rutas locales de la
  máquina.
