# agent-director

[![CI](https://github.com/escarber9/agent-director/actions/workflows/ci.yml/badge.svg)](https://github.com/escarber9/agent-director/actions/workflows/ci.yml)

**Español** | [English](README.md)

## Qué trae y qué no

Un plugin de Claude Code (marketplace incluido) para trabajar con un flujo de "director": un modelo capaz planea y decide, y delega en agentes.

**Trae:**

- **5 agentes con modelo fijo**: `agent-director:Explore` (lee) y `agent-director:tester` (prueba) en Haiku; `agent-director:implementer` (escribe código), `agent-director:operator` (navegador, control de pantalla y apps externas) y `agent-director:reviewer` (revisa) en Sonnet. Para cambiarlos, edita `model:` en `agents\*.md`.
- **Regla de director** al iniciar cada chat (`director.md`; opción `director_auto`); incluye pedirle a Claude que haga commit al terminar una tarea que cambie archivos, nunca push sin que se pida. El auditor avisa si quedan archivos editados sin commit.
- **Guardia** (`guardia.ps1`; opción `audit_guardia`): bloquea las escrituras excesivas del líder; pantalla y navegador se delegan a `operator`, y los archivos temporales (carpeta temporal, `CLAUDE_CODE_TMPDIR`) escritos con Edit/Write, no por terminal, no cuentan para el límite de líneas. **No reanudar** (`no-reanudar.ps1`): bloquea `SendMessage` dirigido al identificador de un agente ya lanzado; no bloquea mensajes a otras sesiones ni a agentes con nombre propio. El **bloqueo de lecturas grandes** del líder (`alarma-lectura.ps1`) no depende de `audit_guardia`: se ajusta con `AUDIT_LECTURA_KB`.
- **Aprobación de `git push`** (`guardia.ps1`): siempre pide permiso antes de subir a un remoto, también a los agentes, aunque el push vaya en otra línea, en un bloque o lanzado por `bash -c`, `powershell -Command` o `cmd /c`. Evita descuidos, no es una barrera de seguridad (ver Limitaciones).
- **Protección contra búsquedas pesadas** (`busqueda-pesada.ps1`, `busquedas-colgadas.ps1`; opción `audit_busqueda`): bloquea búsquedas recursivas (`find`, `grep -r`, `rg`, `Get-ChildItem -Recurse`...) sobre un disco entero, la carpeta de usuario o carpetas del sistema, y avisa al final del turno si una búsqueda lanzada desde Claude lleva más de 10 minutos.
- **Auditor** (`auditoria.ps1`, hook `Stop`): al terminar cada turno revisa que se hicieron los pasos esperados y avisa una vez si falta alguno.
- **Pausa por límite de 5 h** (`limite.ps1`) y **panel** lateral: requieren la app de escritorio de Claude. Mientras dura la pausa solo se permite: guardar `PLAN.md`, `PROGRESO.md` e `HISTORIAL.md`; `git add`, `git commit`, `git status` y `git diff` (también con `git -C` o tras `cd`); `git remote -v`; la skill `guardar-progreso`; que un agente entregue su informe; preguntarte; y proponer una tarea programada para retomar.
- **Skill `/agent-director:guardar-progreso`**: guarda el avance en `PLAN.md` y `PROGRESO.md`.

**No trae** (ponlo en tu propio CLAUDE.md si lo quieres; ver "Reglas sugeridas para tu CLAUDE.md"): configurar linter y hooks por proyecto, respaldos de archivos pesados, revisión periódica del consumo y reglas de idioma.

## Requisitos

- Windows con PowerShell 5.1 (`powershell`).
- El líder es el modelo que elijas en la app; se recomienda el más capaz.
- Claude Code (CLI) o la app de escritorio. El panel necesita una versión con soporte de mods.
- `git` en el PATH (el auditor comprueba cambios sin commit).
- `operator` necesita que tu Claude tenga herramientas de navegador o de control de pantalla (por ejemplo, las de la app de escritorio o la extensión de Chrome); sin ellas el resto funciona igual.
- Los hooks ejecutan scripts de PowerShell con los permisos de tu usuario y leen los transcripts de tus sesiones para auditar; puedes revisarlos en `plugins/agent-director/hooks/` antes de instalar (ver [SECURITY.md](SECURITY.md)).

## Instalación

```
claude plugin marketplace add escarber9/agent-director
claude plugin install agent-director@agent-director
```

Dentro de una sesión de Claude Code:

```
/plugin marketplace add escarber9/agent-director
/plugin install agent-director@agent-director
```

Después abre un chat nuevo o ejecuta `/reload-plugins`.

Al instalar, la CLI puede mostrar `8 userConfig options not yet set`. No es un error: todas tienen valor por defecto y no hace falta configurarlas; si no las tocas, valen: caché 60 min, aviso de chat largo 80 %, cambio de chat 90 %, pausa por límite 90 %, guardia activada, protección contra búsquedas pesadas activada, idioma según Windows, regla de director activada. Se ajustan con `/config` o con `/plugin configure agent-director@agent-director`.

En la app de escritorio, ejecuta los dos comandos `claude plugin ...` en una terminal y abre un chat nuevo.

## Idioma

Los mensajes, el panel, la regla de director y la documentación están en español e inglés. Las instrucciones internas de los agentes y de la skill están solo en inglés (Claude responde igual en tu idioma). Los nombres de las opciones en `/config` son bilingües. Se elige con la opción `audit_idioma` (variable `AUDIT_IDIOMA`, valores `es`/`en`). Si no se fija, se elige automáticamente según el idioma de Windows.

## Variables AUDIT_*

Se definen como variables de entorno (por ejemplo en `env` de `settings.json`). Valores por defecto:

| Variable | Defecto | Efecto |
| --- | --- | --- |
| `AUDIT_LECTURA_KB` | 15 | Tamaño (KB) desde el que una lectura directa del líder se bloquea |
| `AUDIT_LECTURA_LINEAS` | 200 | Máximo de líneas de una lectura parcial (`limit`) que siempre se permite; no bloquea por líneas (el bloqueo es por tamaño) |
| `AUDIT_MAX_LECTURAS` | 5 | Lecturas directas por turno a partir de las cuales el auditor avisa (no bloquea) |
| `AUDIT_MAX_LINEAS` | 10 | Líneas máximas escritas por el líder en una escritura |
| `AUDIT_MAX_EDIT` | 4 | Ediciones directas de código por turno a partir de las cuales el auditor avisa (no bloquea) |
| `AUDIT_MAX_CMD` | 6 | Comandos directos por turno a partir de los cuales el auditor avisa (no bloquea) |
| `AUDIT_ESPERA_MS` | 3000 | Espera (ms) del auditor a que el transcript esté completo |
| `AUDIT_SUB_MS` | 5000 | Tiempo máximo (ms) que el auditor dedica a leer el trabajo de los agentes; si se corta, lo dice en el informe |
| `AUDIT_CACHE_MIN` | 60 | Minutos de vida de la caché de prompts (aviso del panel) |
| `AUDIT_CTX_AVISO` | 80 | % de contexto para el aviso (amarillo) |
| `AUDIT_CTX_CAMBIO` | 90 | % de contexto para el cambio de sesión (rojo) |
| `AUDIT_LIMITE_PAUSA` | 90 | % del límite de 5 h desde el que se pausa el trabajo (0 = apagado) |
| `AUDIT_LIMITE_VIGENCIA_MIN` | 15 | Minutos de vigencia del estado del límite; si es más viejo, no se bloquea |
| `AUDIT_BUSQUEDA_MIN` | 10 | Minutos desde los que se avisa de una búsqueda que sigue corriendo |
| `AUDIT_IDIOMA` | auto | Idioma del plugin: `es` o `en` (automático según el idioma de Windows si no se fija) |

Las tres del panel (`AUDIT_CACHE_MIN`, `AUDIT_CTX_AVISO`, `AUDIT_CTX_CAMBIO`) se ajustan sin variables de entorno, como opciones del plugin (`userConfig` de `plugin.json`): ábrelas en `/config` o en `settings.json` bajo `pluginConfigs["agent-director"].options`, con las claves `audit_cache_min`, `audit_ctx_aviso` y `audit_ctx_cambio`. También está `audit_limite_pausa`, que manda sobre la variable `AUDIT_LIMITE_PAUSA`. Si una opción se deja vacía, se usa la variable de entorno y, si tampoco está, el valor por defecto. El aviso debe ser menor que el cambio; si no, se usan los dos por defecto (80/90). Si el panel no refleja el cambio, abre un chat nuevo.

Cómo apagar o ajustar los bloqueos:

- `audit_guardia` (opción del plugin en `/config`; variable `AUDIT_GUARDIA`): 1 = activa (defecto), 0 = apagada. Apagada, el líder puede usar pantalla/navegador y escribir código sin límite de líneas, y se permite reanudar subagentes; `git push` sigue pidiendo aprobación. Para solo subir el límite de líneas, `AUDIT_MAX_LINEAS`.
- `audit_busqueda` (opción del plugin en `/config`; variable `AUDIT_BUSQUEDA`): 1 = activa (defecto), 0 = apagada (ni bloquea ni avisa); para cambiar solo los minutos, `AUDIT_BUSQUEDA_MIN`.
- Bloqueo de lecturas grandes (`alarma-lectura.ps1`): `AUDIT_LECTURA_KB=0` lo apaga; `AUDIT_LECTURA_KB` fija el tamaño y `AUDIT_LECTURA_LINEAS` la mayor lectura parcial que siempre se permite.
- Pausa por límite de 5 h: `audit_limite_pausa` = 0.
- Cada mensaje de bloqueo indica cuál es su opción.

Opcionales:

- `GUARDIA_MAX_LINEAS`: alias de `AUDIT_MAX_LINEAS` (defecto 10); si ambas existen, manda `AUDIT_MAX_LINEAS`.
- `AUDIT_REGISTRO`: ruta del archivo de registro (defecto `<carpeta de configuración>\auditoria\registro.jsonl`). El log de lecturas `lectura-log.txt` se guarda en la misma carpeta.
- `AUDIT_LIMITE`: ruta del estado del límite (defecto `<carpeta de configuración>\auditoria\limite.json`); lo escribe el panel y lo lee `limite.ps1`.
- `AUDIT_NO_TOAST`: con cualquier valor no vacío apaga la notificación toast de Windows del auditor (defecto: la muestra). Equivale a crear el archivo vacío `auditoria\sin-notificacion` en la carpeta de configuración del usuario (`%CLAUDE_CONFIG_DIR%` o `%USERPROFILE%\.claude`).
- `AUDIT_RESPALDO`: carpeta de respaldo de la configuración; sin ella el aviso de respaldo queda apagado (defecto: apagado).
- `AUDIT_REPO_RESPALDO`: carpeta del repositorio git donde se comprueba que el respaldo no tenga cambios sin commit (defecto: el valor de `AUDIT_RESPALDO`).

El registro del auditor se guarda en `%CLAUDE_CONFIG_DIR%\auditoria\registro.jsonl` (o `%USERPROFILE%\.claude\auditoria\registro.jsonl`); el panel lo lee de la misma ruta.

## Nombres con espacio de nombres

Al ser un plugin, los agentes se invocan como `agent-director:Explore`, `agent-director:implementer`, `agent-director:operator`, `agent-director:tester` y `agent-director:reviewer`, y la skill como `/agent-director:guardar-progreso`. El auditor y el panel aceptan estos nombres (y los sin prefijo).

## Regla de director automática

Al empezar cada chat (y tras compactar), el hook `director.ps1` (SessionStart) le entrega al modelo principal la regla de director (`director.md` del plugin: delegar en los cinco agentes, cambios pequeños directo, pedidos cortos). No tienes que copiar nada a tu CLAUDE.md. Para desactivarla, pon la opción `director_auto` en 0 en `/config` o en `settings.json` bajo `pluginConfigs["agent-director"].options`, o define la variable `DIRECTOR_AUTO=0`. Si quieres más reglas propias, la siguiente sección es una sugerencia opcional.

## Reglas sugeridas para tu CLAUDE.md (opcional)

Solo si quieres ajustarlas o ampliarlas; lo básico del director ya lo pone el plugin solo.

```markdown
# Flujo de trabajo
- El director (modelo grande) planea, decide y aprueba. Delegar: `agent-director:Explore` lee, `agent-director:implementer` escribe, `agent-director:operator` maneja navegador, pantalla y apps, `agent-director:tester` prueba, `agent-director:reviewer` revisa. Intervenir directo solo en cambios mínimos.
- Lanzar siempre un agente nuevo con un pedido corto (qué archivos, qué cambiar, informe breve); no reanudar uno anterior con SendMessage.
- Si se cambió código y no se usó `tester` o `reviewer` (los agentes `agent-director:tester` y `agent-director:reviewer`), escribir una línea `Sin tester: <razón>` / `Sin reviewer: <razón>`.
- Pedir informes cortos a los agentes; no leer código ni salidas largas en el contexto del director.
- Leer código existente o archivos largos: con `agent-director:Explore`, no directo (salvo archivos de pocas líneas).
- Investigar en internet o revisar páginas web: delegarlo a un agente con informe corto y fuentes; las páginas que necesiten navegador van con `agent-director:operator`.
- Archivos pesados que no están en git: copiarlos a `respaldos/` con fecha y hora antes de modificarlos; `respaldos/` va en `.gitignore`.
- Trabajos largos: `PLAN.md` (fases) + `PROGRESO.md` (fase actual). Seguir en el mismo chat entre fases y abrir uno nuevo solo si la memoria del chat pasa del ~80 % del límite de compactación.
- Git: si el proyecto no tiene git, `git init` con un `.gitignore` adecuado. Al terminar cada tarea que cambie archivos, commit con mensaje claro. No hacer push sin que se pida.
- Calidad: linter con límite de complejidad y un hook que lo corra al editar; un hook Stop que corra pruebas y linter y falle si no pasan.
- Al proponer una solución: comparar la opción fácil y la sólida, y recomendar una. Lo que debe cumplirse siempre va en un hook o una prueba.
- Reglas nuevas del usuario ("a partir de ahora...") se guardan en el proyecto: como hook/prueba o en el CLAUDE.md del proyecto.
- Responder corto y directo.
```

## Desinstalar

```
claude plugin uninstall agent-director@agent-director
claude plugin marketplace remove agent-director
```

En `auditoria\` de tu carpeta de configuración quedan `registro.jsonl`, `lectura-log.txt`, `limite.json` y `bloqueos.txt`; puedes borrarlos a mano. Claude Code también puede dejar una copia del plugin en `plugins\cache\agent-director` dentro de la carpeta de configuración; también puedes borrarla a mano.

## Limitaciones

- Los mensajes, el panel, la regla de director y la documentación están en español e inglés; las instrucciones internas de los agentes y de la skill están solo en inglés (Claude responde igual en tu idioma). Los nombres de las opciones en `/config` son bilingües. El idioma se elige con la opción `audit_idioma` (variable `AUDIT_IDIOMA`, valores `es`/`en`); si no se fija, es automático según el idioma de Windows.
- Solo Windows (hooks en PowerShell 5.1). Los hooks se lanzan con `-ExecutionPolicy Bypass`, así que la política de ejecución de PowerShell no los impide.
- El panel y la pausa por el límite de 5 h dependen del panel/mods de la app de escritorio de Claude, que es quien escribe `limite.json`. En la CLI sin eso, esa función queda inactiva (no bloquea nada); el resto de hooks funciona igual.
- El panel usa APIs de mods de Claude Code que pueden cambiar entre versiones.
- El respaldo automático de la configuración (copia a otra carpeta) no está incluido; `AUDIT_RESPALDO` solo activa el aviso si una carpeta de respaldo propia está desactualizada.
- La aprobación de `git push` revisa el texto del comando; no detecta un push escondido en un alias de git, una variable, `-EncodedCommand`, `python -c`/`node -e` o un script en archivo, y a veces pregunta de más (`echo git push`).

## Desarrollo

- Pruebas de los hooks: `powershell -NoProfile -ExecutionPolicy Bypass -File pruebas\probar-<x>.ps1` (una por cada `probar-*.ps1`).
- Pruebas del panel: `cd plugins\agent-director; claude plugin test .`
- Validación: `claude plugin validate .` y `claude plugin validate plugins\agent-director`.
- Lint de los .ps1: `powershell -NoProfile -ExecutionPolicy Bypass -File herramientas\lint.ps1` (PSScriptAnalyzer + complejidad; requiere `Install-Module PSScriptAnalyzer -Scope CurrentUser`).

## Licencia

MIT, ver `LICENSE`. Historial de cambios en [CHANGELOG.md](CHANGELOG.md); cómo reportar vulnerabilidades en [SECURITY.md](SECURITY.md).

## Reportar un problema

¿Encontraste un problema? **[Reportar un problema](https://github.com/escarber9/agent-director/issues/new/choose)**

No incluyas rutas personales (por ejemplo `C:\Users\<tu usuario>`), tokens, claves ni trozos de conversaciones; recórtalos o reemplázalos. Si es de seguridad, usa un aviso privado (ver [SECURITY.md](SECURITY.md)).
