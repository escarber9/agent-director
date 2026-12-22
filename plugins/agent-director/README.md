# agent-director (plugin)

**English** | [Español](README.es.md)

Claude Code plugin (Windows + PowerShell 5.1): a director that delegates to the Explore, implementer, operator, tester and reviewer agents; an end-of-turn auditor that requires steps, a guard for reads and writes, a block on resuming subagents, the `guardar-progreso` skill and an audit panel. See the repository root README for installation, `AUDIT_*` variables and limits. The three panel ones (`AUDIT_CACHE_MIN`, `AUDIT_CTX_AVISO`, `AUDIT_CTX_CAMBIO`) are adjusted in `/config` as plugin options (`audit_cache_min`, `audit_ctx_aviso`, `audit_ctx_cambio`; defaults 60/80/90); the environment variable is the fallback. The 5 h limit pause (`audit_limite_pausa`, default 90, 0 = off) blocks work once the threshold is passed, except for saving progress and a few related actions (listed in the root README). The director rule is delivered automatically at the start of every chat (`director.ps1` hook); turn it off with the `director_auto` option = 0 (or `DIRECTOR_AUTO=0`).

**What's included and what's not.** Included: 5 agents with a fixed model (Explore and tester on Haiku, implementer, operator and reviewer on Sonnet; change them in `model:` in `agents\*.md`), a director rule at the start of every chat (it includes asking Claude to commit when it finishes a task that changes files, never to push unless asked; the auditor warns if edited files are left uncommitted), the guard, no-resume, the end-of-turn auditor, the 5 h limit pause and the panel (these last two require the desktop app) and the `guardar-progreso` skill. Not included: per-project linter/hooks, backups of heavy files, usage checks or language rules: put them in your CLAUDE.md (see "Suggested rules" in the root README). Requires Windows with PowerShell 5.1; the lead is the model you choose in the app (the most capable one is recommended).

## Installation

```
/plugin marketplace add escarber9/agent-director
/plugin install agent-director@agent-director
```

On install, the CLI may show `8 userConfig options not yet set`. This is not an error: all of them have a default value and are adjusted with `/config` or `/plugin configure agent-director@agent-director`.

When reporting issues, do not include personal paths, tokens or pieces of conversations.

Messages, panel, director rule and documentation are in Spanish and English; the internal instructions of the agents and the skill are in English only (Claude still answers in your language), and option names in `/config` are bilingual. Pick the language with the `audit_idioma` option (variable `AUDIT_IDIOMA`, `es`/`en`; automatic from the Windows language if not set). The panel and the 5 h limit pause depend on the desktop app's panel/mods (which writes `limite.json`); in the CLI without that they stay inactive. Hooks use `-ExecutionPolicy Bypass`, which covers the PowerShell execution policy. To turn off the lead's guard (screen/browser, line limit, no resume) set the `audit_guardia` option to 0 (or `AUDIT_GUARDIA=0`); the large-read block is turned off with `AUDIT_LECTURA_KB=0`. Each block message says how to adjust it. The heavy-search protection is turned off with the `audit_busqueda` option = 0 (or `AUDIT_BUSQUEDA=0`). `git push` always asks for approval; its limits are described in the repository root README.

Found a problem? **[Report a problem](https://github.com/escarber9/agent-director/issues/new/choose)**
