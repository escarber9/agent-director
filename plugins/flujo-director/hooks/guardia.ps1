# Guardia (PreToolUse): git push siempre pide aprobacion; el lider no usa pantalla/navegador
# ni escribe mas de 10 lineas de codigo de una vez (eso lo hace implementer).
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Write-Deny([int]$n, [string]$nombre, [int]$max) {
  @{
    systemMessage = "⛔ Bloqueado: el líder intentó escribir $n líneas de código en $nombre. Se delega a implementer."
    hookSpecificOutput = @{
      hookEventName = 'PreToolUse'
      permissionDecision = 'deny'
      permissionDecisionReason = "[HOOK-BLOQUEO] Regla del plugin flujo-director: el líder solo hace cambios mínimos de código (hasta $max líneas). Este cambio ($n líneas) delégalo al agente implementer con instrucciones claras y pide un informe corto. Para desactivar o ajustar: opción audit_guardia = 0 (o variable AUDIT_GUARDIA=0); para subir el límite, AUDIT_MAX_LINEAS."
    }
  } | ConvertTo-Json -Compress
}

# push solo si es el subcomando de git (tras opciones globales: -C ruta, -c x=y, --algo)
function Test-GitPush([string]$cmd) {
  $rePush = '(?i)(^|[|;&(])\s*git(\.exe)?(\s+((?-i:-C)\s+("[^"]*"|''[^'']*''|\S+)|(?-i:-c)\s+("[^"]*"|''[^'']*''|\S+)|--\S+))*\s+push(\s|$)'
  return ($cmd -match $rePush)
}

function Write-AskPush {
  @{ hookSpecificOutput = @{
      hookEventName = 'PreToolUse'
      permissionDecision = 'ask'
      permissionDecisionReason = 'Subir a remoto (git push) requiere tu aprobación.'
  } } | ConvertTo-Json -Compress
}

function Invoke-GuardiaShell($d, [int]$max, [bool]$activa) {
  $cmd = "$($d.tool_input.command)"
  if (Test-GitPush $cmd) { Write-AskPush; return }
  # El lider tampoco escribe codigo grande por shell (Set-Content, >, tee, heredoc...): se miden las lineas escritas
  if ($d.agent_id -or -not $activa) { return }
  $w = Get-EscrituraShell $cmd
  # Solo cuentan destinos de escritura de texto (copiar/mover no escribe texto nuevo), con las lineas de su propia sentencia
  $cod = @($w.escrituras | Where-Object { (Test-EsCodigo $_.ruta) -and $_.lineas -gt $max } | Sort-Object { $_.lineas } -Descending)
  if ($cod.Count -gt 0) { Write-Deny $cod[0].lineas ([IO.Path]::GetFileName($cod[0].ruta)) $max }
}

# Lineas que escribe una herramienta de edicion
function Get-LineasEdicion([string]$t, $ti) {
  if ($t -eq 'Write') { return (Get-LineasTexto "$($ti.content)") }
  if ($t -eq 'NotebookEdit') { return (Get-LineasTexto "$($ti.new_source)") }
  if ($t -eq 'MultiEdit') {
    $n = 0
    foreach ($e in @($ti.edits)) { $n += [Math]::Max((Get-LineasTexto "$($e.old_string)"), (Get-LineasTexto "$($e.new_string)")) }
    return $n
  }
  return [Math]::Max((Get-LineasTexto "$($ti.old_string)"), (Get-LineasTexto "$($ti.new_string)"))
}

# El lider puede hacer cambios minimos de codigo; los grandes los hace implementer. Los .md y demas no se limitan.
function Invoke-GuardiaEdicion($d, [string]$t, [int]$max) {
  if ($d.agent_id) { return }
  $ti = $d.tool_input
  $fp = "$($ti.file_path)"; if (-not $fp) { $fp = "$($ti.notebook_path)" }
  if (-not ($fp -and (Test-EsCodigo $fp))) { return }
  $n = Get-LineasEdicion $t $ti
  if ($n -gt $max) { Write-Deny $n ([IO.Path]::GetFileName($fp)) $max }
}

function Invoke-GuardiaPantalla($d, [string]$t) {
  if ($d.agent_id) { return }
  $tipo = $null
  if ($t.StartsWith('mcp__computer-use__')) { $tipo = 'pantalla' }
  elseif ($t.StartsWith('mcp__Claude_Browser__') -or $t.StartsWith('mcp__claude-in-chrome__')) { $tipo = 'navegador' }
  if (-not $tipo) { return }
  @{
    systemMessage = "⛔ Bloqueado: el líder intentó usar $tipo ($t). Se delega a implementer."
    hookSpecificOutput = @{
      hookEventName = 'PreToolUse'
      permissionDecision = 'deny'
      permissionDecisionReason = '[HOOK-BLOQUEO] Regla del plugin flujo-director: control de pantalla y navegador solo los usa el agente implementer. Delégale la tarea con un informe corto. Para desactivar este bloqueo: opción audit_guardia = 0 (o variable AUDIT_GUARDIA=0).'
    }
  } | ConvertTo-Json -Compress
}

function Invoke-Guardia($d) {
  $t = "$($d.tool_name)"
  # guardia = 0 apaga el bloqueo de pantalla/navegador y los limites de escritura del lider (git push sigue pidiendo aprobacion)
  $activa = (Get-OpcionPlugin 'AUDIT_GUARDIA' 1) -ne 0
  $max = Get-IntEnv 'AUDIT_MAX_LINEAS' (Get-IntEnv 'GUARDIA_MAX_LINEAS' 10)
  if ($t -in @('Bash', 'PowerShell')) { Invoke-GuardiaShell $d $max $activa }
  elseif (-not $activa) { return }
  elseif ($t -in @('Edit', 'Write', 'MultiEdit', 'NotebookEdit')) { Invoke-GuardiaEdicion $d $t $max }
  else { Invoke-GuardiaPantalla $d $t }
}

try {
  [Console]::InputEncoding = [Text.Encoding]::UTF8
  $raw = [Console]::In.ReadToEnd()
  if (-not $raw) { exit 0 }
  $d = $raw | ConvertFrom-Json
  . (Join-Path $PSScriptRoot 'comun.ps1')
  Invoke-Guardia $d
  exit 0
}
catch { exit 0 }
