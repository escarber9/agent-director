# Security / Seguridad

[English](#english) | [Español](#español)

## English

### Supported versions

Only vulnerabilities in the latest published version are fixed (the current `version` in `plugins/agent-director/.claude-plugin/plugin.json`).

### How to report a vulnerability

Use the repository's private GitHub security advisories (Security tab, "Report a vulnerability"). Do not open a public issue or send the details by other means.

When reporting, do not include personal paths, tokens, keys or pieces of conversations; replace them with placeholders such as `<path>` or `<token>`.

### Warning

This plugin's hooks run PowerShell scripts with the permissions of your Windows user, and read the transcripts of your Claude Code sessions. Review the code in `plugins/agent-director/hooks/` before installing it.

## Español

### Versiones con soporte

Solo se corrigen vulnerabilidades en la última versión publicada (la `version` actual de `plugins/agent-director/.claude-plugin/plugin.json`).

### Cómo reportar una vulnerabilidad

Usa los avisos de seguridad privados de GitHub del repositorio (pestaña Security, "Report a vulnerability"). No abras una incidencia pública ni envíes el detalle por otros medios.

Al reportar, no incluyas rutas personales, tokens, claves ni trozos de conversaciones; reemplázalos por marcadores como `<ruta>` o `<token>`.

### Advertencia

Los hooks de este plugin ejecutan scripts de PowerShell con los permisos de tu usuario de Windows, y leen los transcripts de tus sesiones de Claude Code. Revisa el código en `plugins/agent-director/hooks/` antes de instalarlo.
