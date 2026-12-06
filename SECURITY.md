# Seguridad

## Versiones con soporte

Solo se corrigen vulnerabilidades en la última versión publicada (la `version` actual de `plugins/flujo-director/.claude-plugin/plugin.json`).

## Cómo reportar una vulnerabilidad

Usa los avisos de seguridad privados de GitHub del repositorio (pestaña Security, "Report a vulnerability"). No abras una incidencia pública ni envíes el detalle por otros medios.

Al reportar, no incluyas rutas personales, tokens, claves ni trozos de conversaciones; reemplázalos por marcadores como `<ruta>` o `<token>`.

## Advertencia

Los hooks de este plugin ejecutan scripts de PowerShell con los permisos de tu usuario de Windows, y leen los transcripts de tus sesiones de Claude Code. Revisa el código en `plugins/flujo-director/hooks/` antes de instalarlo.
