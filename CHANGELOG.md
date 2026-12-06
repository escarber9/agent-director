# Registro de cambios

Formato basado en [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/). Cada versión del plugin (`version` en `plugin.json`) debe tener su entrada aquí; lo comprueba `pruebas/probar-version.ps1`.

## [0.1.2] - 2026-12-05

### Cambiado
- `auditoria.ps1`: los `catch` vacíos ahora registran el error con `Write-Verbose` (sin cambio de comportamiento); así el lint no necesita excluir la regla.

## [0.1.1] - 2026-12-05

### Cambiado
- README: aviso de que `3 userConfig options not yet set` al instalar no es un error (opciones opcionales, 60/80/90).

## [0.1.0] - 2026-12-05

### Añadido
- Director que delega en cuatro agentes: `explore` (lee), `implementer` (escribe), `tester` (prueba) y `reviewer` (revisa).
- Auditor (`auditoria.ps1`, hook `Stop`) que exige los pasos esperados al terminar el turno y escribe un registro.
- Guardia de herramientas (`guardia.ps1`) y control de lecturas grandes (`alarma-lectura.ps1`).
- Bloqueo de reanudar agentes con `SendMessage` (`no-reanudar.ps1`).
- Panel lateral con el estado de la auditoría y opciones en `/config` (caché, avisos de contexto).
- Skill `guardar-progreso` para mantener `PLAN.md` y `PROGRESO.md`.
- Pruebas de los hooks (`pruebas/`), prueba del panel y comprobación de versión.
