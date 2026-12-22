# agent-director

[![CI](https://github.com/escarber9/agent-director/actions/workflows/ci.yml/badge.svg)](https://github.com/escarber9/agent-director/actions/workflows/ci.yml)

**English** | [Español](README.es.md)

## What's included and what's not

A Claude Code plugin (marketplace included) for a "director" workflow: a capable model plans and decides, and delegates work to agents.

**Included:**

- **5 agents with a fixed model**: `agent-director:Explore` (reads) and `agent-director:tester` (runs tests) on Haiku; `agent-director:implementer` (writes code), `agent-director:operator` (browser, screen control and external apps) and `agent-director:reviewer` (reviews) on Sonnet. To change them, edit `model:` in `agents\*.md`.
- **Director rule** at the start of every chat (`director.md`; option `director_auto`); it includes asking Claude to commit when it finishes a task that changes files, never to push unless asked. The auditor warns if edited files are left uncommitted.
- **Guard** (`guardia.ps1`; option `audit_guardia`): blocks excessive writes by the lead; screen and browser are delegated to `operator`, and temporary files (temp folder, `CLAUDE_CODE_TMPDIR`) written with Edit/Write, not through the terminal, do not count toward the line limit. **No resume** (`no-reanudar.ps1`): blocks `SendMessage` addressed to the identifier of an already launched agent; it does not block messages to other sessions or to agents with their own name. The **large-read block** for the lead (`alarma-lectura.ps1`) does not depend on `audit_guardia`: tune it with `AUDIT_LECTURA_KB`.
- **`git push` approval** (`guardia.ps1`): always asks for permission before pushing to a remote, agents included, even if the push is on another line, inside a block or launched by `bash -c`, `powershell -Command` or `cmd /c`. It prevents slips; it is not a security barrier (see Limitations).
- **Heavy-search protection** (`busqueda-pesada.ps1`, `busquedas-colgadas.ps1`; option `audit_busqueda`): blocks recursive searches (`find`, `grep -r`, `rg`, `Get-ChildItem -Recurse`...) over a whole drive, the user folder or system folders, and warns at the end of the turn if a search started from Claude has been running for more than 10 minutes.
- **Auditor** (`auditoria.ps1`, `Stop` hook): at the end of each turn it checks that the expected steps were done and warns once if any is missing.
- **5-hour limit pause** (`limite.ps1`) and a side **panel**: both require the Claude desktop app. While the pause lasts, only this is allowed: saving `PLAN.md`, `PROGRESO.md` and `HISTORIAL.md`; `git add`, `git commit`, `git status` and `git diff` (also with `git -C` or after `cd`); `git remote -v`; the `guardar-progreso` skill; an agent delivering its report; asking you; and proposing a scheduled task to resume.
- **Skill `/agent-director:guardar-progreso`**: saves progress in `PLAN.md` and `PROGRESO.md`.

**Not included** (put it in your own CLAUDE.md if you want it; see "Suggested rules for your CLAUDE.md"): per-project linter and hook setup, backups of heavy files, periodic usage checks and language rules.

## Requirements

- Windows with PowerShell 5.1 (`powershell`).
- The lead is the model you choose in the app; the most capable one is recommended.
- Claude Code (CLI) or the desktop app. The panel needs a version with mod support.
- `git` in the PATH (the auditor checks for uncommitted changes).
- `operator` needs your Claude to have browser or screen control tools (for example, those of the desktop app or the Chrome extension); without them everything else works the same.
- The hooks run PowerShell scripts with your user's permissions and read your session transcripts to audit them; you can review them in `plugins/agent-director/hooks/` before installing (see [SECURITY.md](SECURITY.md)).

## Installation

```
claude plugin marketplace add escarber9/agent-director
claude plugin install agent-director@agent-director
```

Inside a Claude Code session:

```
/plugin marketplace add escarber9/agent-director
/plugin install agent-director@agent-director
```

Then open a new chat or run `/reload-plugins`.

On install, the CLI may show `8 userConfig options not yet set`. This is not an error: all of them have a default value and need no configuration; if you leave them alone they are: cache 60 min, long-chat warning 80%, chat switch 90%, limit pause 90%, guard on, heavy-search protection on, language from Windows, director rule on. Adjust them with `/config` or `/plugin configure agent-director@agent-director`.

In the desktop app, run the two `claude plugin ...` commands in a terminal and open a new chat.

## Language

Messages, panel, director rule and documentation are available in Spanish and English. The internal instructions of the agents and the skill are in English only (Claude still answers in your language). Option names in `/config` are bilingual. Pick the language with the `audit_idioma` option (variable `AUDIT_IDIOMA`, values `es`/`en`). If it is not set, it is chosen automatically from the Windows display language.

## AUDIT_* variables

Defined as environment variables (for example in `env` in `settings.json`). Defaults:

| Variable | Default | Effect |
| --- | --- | --- |
| `AUDIT_LECTURA_KB` | 15 | Size (KB) from which a direct read by the lead is blocked |
| `AUDIT_LECTURA_LINEAS` | 200 | Maximum lines of a partial read (`limit`) that is always allowed; it does not block by line count (the block is by size) |
| `AUDIT_MAX_LECTURAS` | 5 | Direct reads per turn from which the auditor warns (does not block) |
| `AUDIT_MAX_LINEAS` | 10 | Maximum lines written by the lead in one write |
| `AUDIT_MAX_EDIT` | 4 | Direct code edits per turn from which the auditor warns (does not block) |
| `AUDIT_MAX_CMD` | 6 | Direct commands per turn from which the auditor warns (does not block) |
| `AUDIT_ESPERA_MS` | 3000 | Time (ms) the auditor waits for the transcript to be complete |
| `AUDIT_SUB_MS` | 5000 | Maximum time (ms) the auditor spends reading the agents' work; if it is cut short, the report says so |
| `AUDIT_CACHE_MIN` | 60 | Minutes of prompt cache lifetime (panel warning) |
| `AUDIT_CTX_AVISO` | 80 | Context % for the warning (yellow) |
| `AUDIT_CTX_CAMBIO` | 90 | Context % for the session switch (red) |
| `AUDIT_LIMITE_PAUSA` | 90 | % of the 5 h limit from which work is paused (0 = off) |
| `AUDIT_LIMITE_VIGENCIA_MIN` | 15 | Minutes the limit state stays valid; if older, nothing is blocked |
| `AUDIT_BUSQUEDA_MIN` | 10 | Minutes from which a search that is still running is reported |
| `AUDIT_IDIOMA` | auto | Plugin language: `es` or `en` (automatic from the Windows language if not set) |

The three panel ones (`AUDIT_CACHE_MIN`, `AUDIT_CTX_AVISO`, `AUDIT_CTX_CAMBIO`) can be adjusted without environment variables, as plugin options (`userConfig` in `plugin.json`): open them in `/config` or in `settings.json` under `pluginConfigs["agent-director"].options`, with the keys `audit_cache_min`, `audit_ctx_aviso` and `audit_ctx_cambio`. There is also `audit_limite_pausa`, which takes precedence over the `AUDIT_LIMITE_PAUSA` variable. If an option is left empty, the environment variable is used, and if that is missing too, the default. The warning must be lower than the switch; otherwise both defaults (80/90) are used. If the panel does not reflect the change, open a new chat.

How to turn the blocks off or tune them:

- `audit_guardia` (plugin option in `/config`; variable `AUDIT_GUARDIA`): 1 = on (default), 0 = off. When off, the lead can use screen/browser and write code with no line limit, and resuming subagents is allowed; `git push` still asks for approval. To only raise the line limit, use `AUDIT_MAX_LINEAS`.
- `audit_busqueda` (plugin option in `/config`; variable `AUDIT_BUSQUEDA`): 1 = on (default), 0 = off (neither blocks nor warns); to change only the minutes, `AUDIT_BUSQUEDA_MIN`.
- Large-read block (`alarma-lectura.ps1`): `AUDIT_LECTURA_KB=0` turns it off; `AUDIT_LECTURA_KB` sets the size, and `AUDIT_LECTURA_LINEAS` the largest partial read always allowed.
- 5 h limit pause: `audit_limite_pausa` = 0.
- Each block message says which option controls it.

Optional:

- `GUARDIA_MAX_LINEAS`: alias of `AUDIT_MAX_LINEAS` (default 10); if both exist, `AUDIT_MAX_LINEAS` wins.
- `AUDIT_REGISTRO`: path of the log file (default `<config folder>\auditoria\registro.jsonl`). The read log `lectura-log.txt` is stored in the same folder.
- `AUDIT_LIMITE`: path of the limit state (default `<config folder>\auditoria\limite.json`); written by the panel and read by `limite.ps1`.
- `AUDIT_NO_TOAST`: any non-empty value turns off the auditor's Windows toast notification (default: shown). Equivalent to creating the empty file `auditoria\sin-notificacion` in the user's config folder (`%CLAUDE_CONFIG_DIR%` or `%USERPROFILE%\.claude`).
- `AUDIT_RESPALDO`: configuration backup folder; without it the backup warning is off (default: off).
- `AUDIT_REPO_RESPALDO`: folder of the git repository where the backup is checked for uncommitted changes (default: the value of `AUDIT_RESPALDO`).

The auditor log is stored in `%CLAUDE_CONFIG_DIR%\auditoria\registro.jsonl` (or `%USERPROFILE%\.claude\auditoria\registro.jsonl`); the panel reads it from the same path.

## Namespaced names

Being a plugin, the agents are invoked as `agent-director:Explore`, `agent-director:implementer`, `agent-director:operator`, `agent-director:tester` and `agent-director:reviewer`, and the skill as `/agent-director:guardar-progreso`. The auditor and the panel accept these names (and the unprefixed ones).

## Automatic director rule

At the start of every chat (and after compaction), the `director.ps1` hook (SessionStart) hands the main model the director rule (`director.md` in the plugin: delegate to the five agents, small changes directly, short requests). You do not need to copy anything into your CLAUDE.md. To turn it off, set the `director_auto` option to 0 in `/config` or in `settings.json` under `pluginConfigs["agent-director"].options`, or define the variable `DIRECTOR_AUTO=0`. If you want more rules of your own, the next section is an optional suggestion.

## Suggested rules for your CLAUDE.md (optional)

Only if you want to adjust or extend them; the basics of the director are already provided by the plugin.

```markdown
# Workflow
- The director (large model) plans, decides and approves. Delegate: `agent-director:Explore` reads, `agent-director:implementer` writes, `agent-director:operator` handles browser, screen and apps, `agent-director:tester` tests, `agent-director:reviewer` reviews. Act directly only on minimal changes.
- Always launch a new agent with a short request (which files, what to change, short report); do not resume an earlier one with SendMessage.
- If code changed and `tester` or `reviewer` (the agents `agent-director:tester` and `agent-director:reviewer`) was not used, write a line `Without tester: <reason>` / `Without reviewer: <reason>`.
- Ask agents for short reports; do not read code or long outputs in the director's context.
- Reading existing code or long files: use `agent-director:Explore`, not directly (except very short files).
- Researching the internet or reviewing web pages: delegate to an agent with a short report and sources; pages that need a browser go to `agent-director:operator`.
- Heavy files not in git: copy them to `respaldos/` with date and time before modifying them; `respaldos/` goes in `.gitignore`.
- Long jobs: `PLAN.md` (phases) + `PROGRESO.md` (current phase). Stay in the same chat between phases and open a new one only if the chat memory passes ~80% of the compaction limit.
- Git: if the project has no git, `git init` with a suitable `.gitignore`. At the end of each task that changes files, commit with a clear message. Do not push unless asked.
- Quality: linter with a complexity limit and a hook that runs it on edit; a Stop hook that runs tests and linter and fails if they do not pass.
- When proposing a solution: compare the easy option and the solid one, and recommend one. What must always hold goes in a hook or a test.
- New user rules ("from now on...") are saved in the project: as a hook/test or in the project's CLAUDE.md.
- Answer short and direct.
```

## Uninstall

```
claude plugin uninstall agent-director@agent-director
claude plugin marketplace remove agent-director
```

`registro.jsonl`, `lectura-log.txt`, `limite.json` and `bloqueos.txt` stay in `auditoria\` in your config folder; you can delete them by hand. Claude Code may also leave a copy of the plugin in `plugins\cache\agent-director` inside the config folder; you can delete it by hand too.

## Limitations

- Messages, panel, director rule and documentation are in Spanish and English; the internal instructions of the agents and the skill are in English only (Claude still answers in your language). Option names in `/config` are bilingual. The language is chosen with the `audit_idioma` option (variable `AUDIT_IDIOMA`, values `es`/`en`); if not set, it is automatic from the Windows language.
- Windows only (hooks in PowerShell 5.1). Hooks are launched with `-ExecutionPolicy Bypass`, so the PowerShell execution policy does not stop them.
- The panel and the 5 h limit pause depend on the Claude desktop app's panel/mods, which writes `limite.json`. In the CLI without that, this feature stays inactive (it blocks nothing); the rest of the hooks work the same.
- The panel uses Claude Code mod APIs that may change between versions.
- Automatic backup of the configuration (copy to another folder) is not included; `AUDIT_RESPALDO` only enables the warning if your own backup folder is out of date.
- The `git push` approval checks the command text; it does not detect a push hidden in a git alias, a variable, `-EncodedCommand`, `python -c`/`node -e` or a script file, and sometimes asks when it is not needed (`echo git push`).

## Development

- Hook tests: `powershell -NoProfile -ExecutionPolicy Bypass -File pruebas\probar-<x>.ps1` (one for each `probar-*.ps1`).
- Panel tests: `cd plugins\agent-director; claude plugin test .`
- Validation: `claude plugin validate .` and `claude plugin validate plugins\agent-director`.
- Lint of the .ps1 files: `powershell -NoProfile -ExecutionPolicy Bypass -File herramientas\lint.ps1` (PSScriptAnalyzer + complexity; requires `Install-Module PSScriptAnalyzer -Scope CurrentUser`).

## License

MIT, see `LICENSE`. Change history in [CHANGELOG.md](CHANGELOG.md); how to report vulnerabilities in [SECURITY.md](SECURITY.md).

## Report a problem

Found a problem? **[Report a problem](https://github.com/escarber9/agent-director/issues/new/choose)**

Do not include personal paths (for example `C:\Users\<your user>`), tokens, keys or pieces of conversations; trim or replace them. For security issues, use a private advisory (see [SECURITY.md](SECURITY.md)).
