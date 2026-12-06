# flujo-director

Plugin y marketplace de Claude Code (Windows, PowerShell 5.1).

- `.claude-plugin/marketplace.json`: marketplace.
- `plugins/flujo-director/`: el plugin (`agents/`, `hooks/` con scripts .ps1 y panel .tsx, `skills/`, `.claude-plugin/plugin.json`).
- `pruebas/`: pruebas de los hooks y de la versión.
- `herramientas/`: lint (`lint.ps1`, `complejidad.ps1`) y scripts de los hooks de proyecto de `.claude/settings.json`; el plugin NO los usa.
- `CHANGELOG.md`, `SECURITY.md`, `.github/workflows/ci.yml`.

## Comandos

- Pruebas: `powershell -NoProfile -ExecutionPolicy Bypass -File pruebas\probar-<x>.ps1` (cada una imprime `RESULTADO: n/n`).
- Panel: `cd plugins\flujo-director; claude plugin test .`
- Validación: `claude plugin validate .` y `claude plugin validate plugins\flujo-director`.
- Lint: `powershell -NoProfile -ExecutionPolicy Bypass -File herramientas\lint.ps1 [-Ruta archivo]` (PSScriptAnalyzer con `PSScriptAnalyzerSettings.psd1` + complejidad; límite `LINT_MAX_COMPLEJIDAD`, por defecto 32). Requiere `Install-Module PSScriptAnalyzer -Scope CurrentUser`.

## Reglas y descartes

- Cada cambio del plugin sube `version` en plugin.json y añade su entrada en CHANGELOG.md (lo comprueba `probar-version.ps1`); sin subir versión los usuarios no reciben la actualización.
- Nada fijo de una PC en el código (rutas, tamaños de contexto, TTL de caché): leerlo de ajustes, con valor por defecto.
- Los hooks son PowerShell 5.1: sin `??`, `?.`, `&&`; los .ps1 con caracteres no ASCII llevan BOM UTF-8.
- No hacer push ni crear tags sin permiso del usuario.
- Deuda: el límite de complejidad es 32 porque `Get-EscrituraShell` (comun.ps1) tiene 32 y `Get-TurnoActual` (auditoria.ps1) 16; objetivo bajar a 15 al refactorizarlas con pruebas.
