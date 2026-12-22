# agent-director (plugin)

**Español** | [English](README.md)

Plugin de Claude Code (Windows + PowerShell 5.1): director que delega en los agentes Explore, implementer, operator, tester y reviewer; auditor de fin de turno que exige pasos, guardia de lecturas y escrituras, bloqueo de reanudar subagentes, skill `guardar-progreso` y panel de auditoría. Ver el README de la raíz del repositorio para instalación, variables `AUDIT_*` y límites. Las tres del panel (`AUDIT_CACHE_MIN`, `AUDIT_CTX_AVISO`, `AUDIT_CTX_CAMBIO`) se ajustan en `/config` como opciones del plugin (`audit_cache_min`, `audit_ctx_aviso`, `audit_ctx_cambio`; defectos 60/80/90); la variable de entorno queda de respaldo. La pausa por límite de 5 h (`audit_limite_pausa`, defecto 90, 0 = apagado) bloquea el trabajo al pasar el umbral salvo guardar el avance y unas pocas acciones relacionadas (ver el README de la raíz). La regla de director se entrega sola al empezar cada chat (hook `director.ps1`); se desactiva con la opción `director_auto` = 0 (o `DIRECTOR_AUTO=0`).

**Qué trae y qué no.** Trae 5 agentes con modelo fijo (Explore y tester en Haiku, implementer, operator y reviewer en Sonnet; se cambian en `model:` de `agents\*.md`), regla de director al iniciar cada chat (incluye pedirle a Claude que haga commit al terminar una tarea que cambie archivos, nunca push sin que se pida; el auditor avisa si quedan archivos editados sin commit), guardia, no-reanudar, auditor de fin de turno, pausa por límite de 5 h y panel (estos dos requieren la app de escritorio) y la skill `guardar-progreso`. No trae linter/hooks por proyecto, respaldos de archivos pesados, revisión del consumo ni reglas de idioma: ponlos en tu CLAUDE.md (ver "Reglas sugeridas" en el README de la raíz). Requiere Windows con PowerShell 5.1; el líder es el modelo que elijas en la app (se recomienda el más capaz).

## Instalación

```
/plugin marketplace add escarber9/agent-director
/plugin install agent-director@agent-director
```

Al instalar, la CLI puede mostrar `8 userConfig options not yet set`. No es un error: todas tienen valor por defecto y se ajustan con `/config` o `/plugin configure agent-director@agent-director`.

Al reportar problemas, no incluyas rutas personales, tokens ni trozos de conversaciones.

Los mensajes, el panel, la regla de director y la documentación están en español e inglés; las instrucciones internas de los agentes y de la skill están solo en inglés (Claude responde igual en tu idioma), y los nombres de las opciones en `/config` son bilingües. El idioma se elige con la opción `audit_idioma` (variable `AUDIT_IDIOMA`, `es`/`en`; automático según el idioma de Windows si no se fija). El panel y la pausa por límite de 5 h dependen del panel/mods de la app de escritorio (que escribe `limite.json`); en la CLI sin eso quedan inactivos. Los hooks usan `-ExecutionPolicy Bypass`, que cubre la política de ejecución de PowerShell. Para apagar la guardia del líder (pantalla/navegador, límite de líneas, no reanudar) pon la opción `audit_guardia` en 0 (o `AUDIT_GUARDIA=0`); el bloqueo de lecturas grandes se apaga con `AUDIT_LECTURA_KB=0`. Cada mensaje de bloqueo dice cómo ajustarlo. La protección contra búsquedas pesadas se apaga con la opción `audit_busqueda` = 0 (o `AUDIT_BUSQUEDA=0`). `git push` siempre pide aprobación; sus límites están en el README de la raíz del repositorio.

¿Encontraste un problema? **[Reportar un problema](https://github.com/escarber9/agent-director/issues/new/choose)**
