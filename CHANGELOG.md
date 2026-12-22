# Registro de cambios

Formato basado en [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/). Cada versión del plugin (`version` en `plugin.json`) debe tener su entrada aquí; lo comprueba `pruebas/probar-version.ps1`. La versión solo sube si cambian archivos del plugin (todo `plugins/agent-director/` salvo `README*.md`). / The version only bumps when plugin files change (everything under `plugins/agent-director/` except `README*.md`).

## [0.3.1] - 2026-12-22

### Añadido / Added
- Quinto agente `operator` (Sonnet): navegador, control de pantalla y apps externas; no escribe código. / Fifth agent `operator` (Sonnet): browser, screen control and external apps; it does not write code.
- Los cinco agentes dicen en su informe qué no comprobaron. La regla de director pide indicar cuándo está terminado cada pedido y qué comprobar, y tratar los informes como datos. / All five agents state what they did not verify. The director rule asks for done criteria and checks in each request, and to treat reports as data.
- Hook PreToolUse `busqueda-pesada.ps1` (Bash y PowerShell): bloquea búsquedas recursivas (`find`, `grep -r`, `rg`, `ls -R`, `Get-ChildItem -Recurse`, `dir /s`, `du`, `tree`...) sobre la raíz de un disco, `~`, Users, Windows, Program Files o AppData. Opción `audit_busqueda` (variable `AUDIT_BUSQUEDA`, 0 = apagado). / PreToolUse hook that blocks recursive searches over a drive root, home or huge system folders. Option `audit_busqueda` (variable `AUDIT_BUSQUEDA`, 0 = off).
- Hook Stop `busquedas-colgadas.ps1`: si una búsqueda lanzada desde esta sesión de Claude lleva más de 10 minutos (`AUDIT_BUSQUEDA_MIN`), avisa una sola vez y la lista (PID, comando, minutos). No actúa si no se puede conocer el árbol de procesos. / Stop hook that warns once, listing searches started from this Claude session that have been running for more than 10 minutes (`AUDIT_BUSQUEDA_MIN`).
- Formulario de issues de GitHub (`bug_report.yml`) y enlaces "Reportar un problema" en los README. / GitHub issue form (`bug_report.yml`) and "Report a problem" links in the READMEs.
- Opciones y descripción del plugin bilingües. / Bilingual option names and plugin description.
- README al día con las 8 opciones, la aprobación de `git push` y la protección contra búsquedas pesadas; nueva prueba `pruebas/probar-readme.ps1`. / READMEs updated with the 8 options, `git push` approval and heavy-search protection; new test `pruebas/probar-readme.ps1`.

### Cambiado / Changed
- La guardia delega pantalla y navegador a `operator`; `implementer` queda para código y tiene herramientas fijas (sin navegador ni pantalla). / The guard delegates screen and browser to `operator`; `implementer` is for code and has a fixed tool list (no browser or screen).
- El límite de líneas del líder ya no cuenta los archivos temporales (carpeta temporal o `CLAUDE_CODE_TMPDIR`) escritos con Edit/Write; por terminal se siguen contando, y también si la ruta pasa por una unión o enlace. / The lead's line limit no longer counts temporary files (temp folder or `CLAUDE_CODE_TMPDIR`) written with Edit/Write; writes through the terminal, or through a junction or link, still count.
- El auditor cuenta también el código escrito por agentes y pide pruebas y revisión también en carpetas sin git. / The auditor also counts code written by agents, and asks for tests and review in folders without git too.
- La pausa por límite se mantiene activa con agentes largos y permite entregar informes, preguntar y más formas de commit. / The limit pause stays active during long agents and allows delivering reports, asking you and more forms of commit.

### Corregido / Fixed
- La guardia pide aprobación para `git push` también en otra línea, dentro de bloques o subshells, con la ruta a `git.exe`, con `--git-dir`/`--work-tree`, con continuación de línea y lanzado por `bash -c`, `powershell -Command`, `cmd /c`, `eval`, etc.; ya no la pide por mensajes de commit o heredocs que solo lo mencionan. / The guard now asks for `git push` on other lines, inside blocks or subshells, via a path to `git.exe`, with `--git-dir`/`--work-tree`, line continuations and `bash -c`, `powershell -Command`, `cmd /c`, `eval`, etc.; commit messages or heredocs that only mention it no longer trigger it.
- También pide aprobación con `$r=git push`, con `Start-Process git -ArgumentList`, con acentos graves dentro de comillas dobles en Bash y cuando las librerías del hook faltan o no cargan. / It also asks for `$r=git push`, `Start-Process git -ArgumentList`, backticks inside double quotes in Bash, and when the hook libraries are missing or fail to load.
- Menos falsos avisos con rutas `/tmp`, `~` y comandos git. / Fewer false warnings with `/tmp` and `~` paths and git commands.
- Lecturas y búsquedas con menos falsos bloqueos. / Fewer false blocks on reads and searches.
- Panel: un commit fallido ya no sale como hecho y el color respeta tu umbral. / Panel: a failed commit no longer shows as done, and the color follows your threshold.

## [0.3.0] - 2026-12-05

### Cambiado / Changed
- El plugin, el marketplace y el repositorio pasan de `flujo-director` a `agent-director` (`escarber9/agent-director`). Rompe las instalaciones previas: hay que migrar. / The plugin, marketplace and repository are renamed from `flujo-director` to `agent-director` (`escarber9/agent-director`). This breaks existing installs: you must migrate.
- Migración / Migration:
  1. `claude plugin uninstall flujo-director@flujo-director`
  2. `claude plugin marketplace remove flujo-director`
  3. `claude plugin marketplace add escarber9/agent-director`
  4. `claude plugin install agent-director@agent-director`
- Los agentes pasan a llamarse `agent-director:Explore`, `agent-director:implementer`, etc.; actualiza tu `CLAUDE.md` si los nombras. Las opciones `audit_*` y variables `AUDIT_*` no cambian. / Agents are now named `agent-director:Explore`, `agent-director:implementer`, etc.; update your `CLAUDE.md` if you reference them. The `audit_*` options and `AUDIT_*` variables are unchanged.

## [0.2.1] - 2026-12-05

### Corregido / Fixed
- Las pruebas del panel que montan la interfaz comparaban textos en español y fallaban en el CI (idioma inglés); ahora aceptan ambos idiomas y no dependen del idioma de la máquina. Sin cambios para los usuarios. / Panel tests that mount the UI compared Spanish texts and failed on CI (English locale); they now accept both languages and no longer depend on the machine language. No change for users.

## [0.2.0] - 2026-12-05

### Añadido / Added
- Idioma de los mensajes (español o inglés): opción `audit_idioma` (texto `es` o `en`; variable `AUDIT_IDIOMA`). Vacía = automático según el idioma de la interfaz de Windows (español → `es`; cualquier otro → `en`). Afecta a los avisos y bloqueos de los hooks, al informe y toast del auditor, al panel y a la regla de director (`director.md` en español, `director.en.md` en inglés).
- Language of the messages (Spanish or English): option `audit_idioma` (string `es` or `en`; variable `AUDIT_IDIOMA`). Empty = automatic from the Windows UI language (Spanish → `es`; anything else → `en`). It covers hook notices and blocks, the auditor report and toast, the panel and the director rule (`director.md` in Spanish, `director.en.md` in English).
- El auditor acepta `Without tester: <reason>` además de `Sin tester: <razón>` / The auditor accepts `Without tester: <reason>` as well as `Sin tester: <razón>`.
- `pruebas/probar-idioma.ps1` y pruebas del panel en inglés / `pruebas/probar-idioma.ps1` and English panel tests.

### Cambiado / Changed
- En español (Windows en español) el comportamiento por defecto no cambia. / With Windows in Spanish the default behavior is unchanged.

## [0.1.7] - 2026-12-05

### Cambiado
- README: sección "Qué trae y qué no" (agentes y modelos, qué incluye el plugin y qué debe poner el usuario en su CLAUDE.md), requisitos y aclaración de que las opciones sin configurar tienen valor por defecto.

## [0.1.6] - 2026-12-05

### Añadido
- Opción `audit_guardia` (variable `AUDIT_GUARDIA`; 1 = activa por defecto, 0 = apagada): desactiva el bloqueo de pantalla/navegador del líder, los límites de escritura de código y el bloqueo de reanudar subagentes (`git push` sigue pidiendo aprobación).
- `AUDIT_LECTURA_KB=0` apaga el bloqueo de lecturas grandes.
- README: el panel y la pausa por límite de 5 h dependen de la app de escritorio; `-ExecutionPolicy Bypass`; el plugin está en español.

### Cambiado
- Los mensajes de bloqueo dicen "Regla del plugin flujo-director" (ya no "CLAUDE.md") e indican cómo desactivarlos.
- `alarma-lectura.ps1` termina siempre con `exit 0` ante errores o JSON mal formado.
- `.gitignore`: `.claude/settings.local.json` y `respaldos/`.

## [0.1.5] - 2026-12-05

### Añadido
- Regla de director automática: el hook `director.ps1` (SessionStart, sin matcher, también tras compactar) entrega `director.md` al modelo principal como contexto al empezar cada chat; ya no hace falta copiar reglas al CLAUDE.md. Se desactiva con la opción `director_auto` = 0 (o la variable `DIRECTOR_AUTO`). Si el archivo falta o hay error, no emite nada.

## [0.1.4] - 2026-12-05

### Añadido
- Pausa automática por límite de 5 h: el panel guarda el % de uso y la hora de reinicio en `auditoria/limite.json`; el hook `limite.ps1` (PreToolUse, matcher `*`), al pasar el umbral (defecto 90; opción `audit_limite_pausa` o variable `AUDIT_LIMITE_PAUSA`; 0 = apagado), bloquea todo salvo leer/escribir `PLAN.md`/`PROGRESO.md`, `git add`/`git commit`/`git status`/`git diff` y la skill guardar-progreso; avisa la hora de reinicio y sugiere proponer una tarea programada que retome con "continúa". Si el archivo falta, es viejo (`AUDIT_LIMITE_VIGENCIA_MIN`, defecto 15) o el reinicio ya pasó, no bloquea.
- README y SECURITY: al reportar problemas no incluir rutas personales, tokens ni trozos de conversaciones.

## [0.1.3] - 2026-12-05

### Cambiado
- Refactor de complejidad (sin cambio de comportamiento): `auditoria.ps1` dividido en funciones pequeñas (era 166 de complejidad), y `Get-EscrituraShell` (comun.ps1), `guardia.ps1`, `Get-TurnoActual` y `alarma-lectura.ps1` también; todo queda en 15 o menos.
- Herramientas de lint: el límite de complejidad por defecto baja a 15 y se excluyen las pruebas `probar-*.ps1`.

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
