# No reanudar (PreToolUse, SendMessage): bloquea SendMessage a ids de subagente (a + 16 hex);
# reanudar arrastra toda la historia del agente. Cualquier otro caso pasa en silencio.
$ErrorActionPreference = 'SilentlyContinue'
$script:Msg = @{
  es = @{ bloqueo = 'Bloqueado por el plugin agent-director: no reanudar agentes (arrastran toda su historia). Lanza uno nuevo con Agent y un pedido corto. Para desactivar este bloqueo: opción audit_guardia = 0 (o variable AUDIT_GUARDIA=0).' }
  en = @{ bloqueo = 'Blocked by the agent-director plugin: do not resume agents (they carry their whole history). Launch a new one with Agent and a short request. To turn off this block: option audit_guardia = 0 (or variable AUDIT_GUARDIA=0).' }
}
try {
  . (Join-Path $PSScriptRoot 'comun.ps1')
  [Console]::InputEncoding = [Text.Encoding]::UTF8
  $raw = [Console]::In.ReadToEnd()
  if (-not $raw) { exit 0 }
  $d = $raw | ConvertFrom-Json
  if ("$($d.tool_name)" -ne 'SendMessage') { exit 0 }
  $opt = [Environment]::GetEnvironmentVariable('CLAUDE_PLUGIN_OPTION_AUDIT_GUARDIA')
  if ($opt -notmatch '^\d+$') { $opt = [Environment]::GetEnvironmentVariable('AUDIT_GUARDIA') }
  if ($opt -match '^\d+$' -and [int]$opt -eq 0) { exit 0 }
  if ("$($d.tool_input.to)" -match '^a[0-9a-f]{16}$') {
    [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
    [Console]::Error.WriteLine((Get-Texto $script:Msg 'bloqueo'))
    exit 2
  }
  exit 0
}
catch { exit 0 }
