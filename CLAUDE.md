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
- Lint: `powershell -NoProfile -ExecutionPolicy Bypass -File herramientas\lint.ps1 [-Ruta archivo]` (PSScriptAnalyzer con `PSScriptAnalyzerSettings.psd1` + complejidad; límite `LINT_MAX_COMPLEJIDAD`, por defecto 15; excluye `pruebas/probar-*.ps1` de la complejidad porque son scripts lineales largos de casos, pero sí pasan por PSScriptAnalyzer). Requiere `Install-Module PSScriptAnalyzer -Scope CurrentUser`; si falta, avisa y sigue con la complejidad (con `LINT_EXIGIR=1` falla; el CI lo pone).

## Reglas y descartes

- Cada cambio del plugin sube `version` en plugin.json y añade su entrada en CHANGELOG.md (lo comprueba `probar-version.ps1`); sin subir versión los usuarios no reciben la actualización.
- Nada fijo de una PC en el código (rutas, tamaños de contexto, TTL de caché): leerlo de ajustes, con valor por defecto.
- Los hooks son PowerShell 5.1: sin `??`, `?.`, `&&`; los .ps1 con caracteres no ASCII llevan BOM UTF-8.
- No hacer push ni crear tags sin permiso del usuario.
- Complejidad: todo el código (hooks, herramientas) está en 15 o menos; las pruebas `probar-*.ps1` quedan fuera del cálculo (scripts lineales largos de casos). No subir el límite: dividir en funciones. Deuda actual: ninguna (Get-SentenciaEn en comun.ps1 está justo en 15).
- Hooks de `.claude/settings.json` en forma exec (`command`+`args`): `${CLAUDE_PROJECT_DIR}` lo sustituye Claude Code sin depender del shell (Git Bash o PowerShell en Windows); ver code.claude.com/docs/en/hooks.
