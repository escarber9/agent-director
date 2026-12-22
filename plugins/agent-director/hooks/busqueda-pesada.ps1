# Busqueda pesada (PreToolUse, Bash y PowerShell): bloquea busquedas recursivas sobre la raiz de un disco
# o carpetas enormes (home, Users, Windows, Program Files...). Vale para el lider y los subagentes.
# audit_busqueda = 0 (o AUDIT_BUSQUEDA=0) lo apaga.
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$script:Msg = @{
  es = @{
    deny = '⛔ Búsqueda bloqueada: {0} recorrería {1} entera y puede trabar el PC durante horas.'
    razon = '[HOOK-BLOQUEO] Bloqueado por el plugin agent-director: «{0}» busca recursivamente en {1} (raíz de disco o carpeta enorme del sistema). Busca dentro de la carpeta del proyecto (por ejemplo find . o find docs) o usa las herramientas Glob y Grep. Si de verdad hace falta, pide al usuario la ruta concreta. Para desactivar este bloqueo: opción audit_busqueda = 0 (o variable AUDIT_BUSQUEDA=0).'
  }
  en = @{
    deny = '⛔ Search blocked: {0} would walk all of {1} and can freeze the PC for hours.'
    razon = '[HOOK-BLOQUEO] Blocked by the agent-director plugin: "{0}" searches recursively in {1} (a drive root or a huge system folder). Search inside the project folder (for example find . or find docs) or use the Glob and Grep tools. If it is really needed, ask the user for the exact path. To turn off this block: option audit_busqueda = 0 (or variable AUDIT_BUSQUEDA=0).'
  }
}

function Write-DenyBusqueda($b) {
  @{
    systemMessage = Get-Texto $script:Msg 'deny' @($b.comando, $b.ruta)
    hookSpecificOutput = @{
      hookEventName = 'PreToolUse'
      permissionDecision = 'deny'
      permissionDecisionReason = Get-Texto $script:Msg 'razon' @($b.comando, $b.ruta)
    }
  } | ConvertTo-Json -Compress
}

try {
  [Console]::InputEncoding = [Text.Encoding]::UTF8
  . (Join-Path $PSScriptRoot 'comun.ps1')
  . (Join-Path $PSScriptRoot 'lib-busqueda.ps1')
  $raw = [Console]::In.ReadToEnd()
  if (-not $raw) { exit 0 }
  $d = $raw | ConvertFrom-Json
  if ((Get-OpcionPlugin 'AUDIT_BUSQUEDA' 1) -eq 0) { exit 0 }
  if ("$($d.tool_name)" -notin @('Bash', 'PowerShell')) { exit 0 }
  $b = Get-BusquedaPesada "$($d.tool_input.command)" ("$($d.tool_name)" -eq 'PowerShell')
  if ($b) { Write-DenyBusqueda $b }
  exit 0
}
catch { exit 0 }
