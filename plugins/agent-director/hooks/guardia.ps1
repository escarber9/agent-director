# Guardia (PreToolUse): git push siempre pide aprobacion; el lider no usa pantalla/navegador (eso lo hace operator)
# ni escribe mas de 10 lineas de codigo de una vez (eso lo hace implementer); Edit/Write en archivos temporales no cuenta.
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$script:Msg = @{
  es = @{
    deny = '⛔ Bloqueado: el líder intentó escribir {0} líneas de código en {1}. Se delega a implementer.'
    denyRazon = '[HOOK-BLOQUEO] Regla del plugin agent-director: el líder solo hace cambios mínimos de código (hasta {2} líneas). Este cambio ({0} líneas) delégalo al agente implementer con instrucciones claras y pide un informe corto. Para desactivar o ajustar: opción audit_guardia = 0 (o variable AUDIT_GUARDIA=0); para subir el límite, AUDIT_MAX_LINEAS.'
    push = 'Subir a remoto (git push) requiere tu aprobación.'
    pantalla = 'pantalla'
    navegador = 'navegador'
    deniegaUi = '⛔ Bloqueado: el líder intentó usar {0} ({1}). Se delega a operator.'
    deniegaUiRazon = '[HOOK-BLOQUEO] Regla del plugin agent-director: control de pantalla y navegador solo los usa el agente operator. Delégale la tarea con un informe corto. Para desactivar este bloqueo: opción audit_guardia = 0 (o variable AUDIT_GUARDIA=0).'
  }
  en = @{
    deny = '⛔ Blocked: the leader tried to write {0} lines of code in {1}. Delegated to implementer.'
    denyRazon = '[HOOK-BLOQUEO] agent-director plugin rule: the leader only makes minimal code changes (up to {2} lines). Delegate this change ({0} lines) to the implementer agent with clear instructions and ask for a short report. To turn off or adjust: option audit_guardia = 0 (or variable AUDIT_GUARDIA=0); to raise the limit, AUDIT_MAX_LINEAS.'
    push = 'Pushing to a remote (git push) requires your approval.'
    pantalla = 'screen control'
    navegador = 'the browser'
    deniegaUi = '⛔ Blocked: the leader tried to use {0} ({1}). Delegated to operator.'
    deniegaUiRazon = '[HOOK-BLOQUEO] agent-director plugin rule: screen and browser control are only used by the operator agent. Delegate the task with a short report. To turn off this block: option audit_guardia = 0 (or variable AUDIT_GUARDIA=0).'
  }
}

function Write-Deny([int]$n, [string]$nombre, [int]$max) {
  @{
    systemMessage = Get-Texto $script:Msg 'deny' @($n, $nombre)
    hookSpecificOutput = @{
      hookEventName = 'PreToolUse'
      permissionDecision = 'deny'
      permissionDecisionReason = Get-Texto $script:Msg 'denyRazon' @($n, $nombre, $max)
    }
  } | ConvertTo-Json -Compress
}

function Write-AskPush {
  @{ hookSpecificOutput = @{
      hookEventName = 'PreToolUse'
      permissionDecision = 'ask'
      permissionDecisionReason = Get-Texto $script:Msg 'push'
  } } | ConvertTo-Json -Compress
}

# Ruta completa (resuelve '..'; las relativas, contra $cwd); $null si no se puede saber cual es
function Resolve-RutaSegura([string]$ruta, [string]$cwd) {
  # comodines y ~ sin expandir: no se sabe a donde apuntan ($, % y ` son caracteres literales en Edit/Write)
  if (-not $ruta -or $ruta -match '[*?]' -or $ruta.StartsWith('~')) { return $null }
  try {
    if ($ruta -notmatch '^([A-Za-z]:[\\/]|\\\\)') {
      # '\x', '/tmp/x' y 'C:x' dependen de la unidad o carpeta actual del proceso: no se resuelven
      if (-not $cwd -or [IO.Path]::IsPathRooted($ruta)) { return $null }
      $ruta = [IO.Path]::Combine($cwd, $ruta)
    }
    return [IO.Path]::GetFullPath($ruta)
  }
  catch { return $null }
}

# $true si el archivo o alguna carpeta entre $base (sin incluirla) y el es una union o enlace (puede llevar fuera)
function Test-HayEnlace([string]$full, [string]$base) {
  $p = $full.TrimEnd('\')
  while ($p.Length -gt $base.Length) {
    try { if ([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint) { return $true } }
    catch [System.IO.FileNotFoundException] { Write-Verbose 'aun no existe' }
    catch [System.IO.DirectoryNotFoundException] { Write-Verbose 'aun no existe' }
    catch { return $true }
    $p = [IO.Path]::GetDirectoryName($p)
  }
  return $false
}

# Temporal (Edit/Write ahi no cuenta para el limite de lineas): dentro de TEMP o CLAUDE_CODE_TMPDIR
function Test-RutaTemporal([string]$ruta, [string]$cwd) {
  $full = Resolve-RutaSegura $ruta $cwd
  if (-not $full) { return $false }
  foreach ($c in @([IO.Path]::GetTempPath(), $env:CLAUDE_CODE_TMPDIR)) {
    $base = Resolve-RutaSegura $c ''
    if (-not $base) { continue }
    $base = $base.TrimEnd('\') + '\'
    # la raiz de una unidad como carpeta temporal eximiria todo el disco
    if ($base.Length -gt 3 -and $full.StartsWith($base, [StringComparison]::OrdinalIgnoreCase)) { return -not (Test-HayEnlace $full $base) }
  }
  return $false
}

function Invoke-GuardiaShell($d, [int]$max, [bool]$activa) {
  $cmd = "$($d.tool_input.command)"
  if (Test-GitPush $cmd "$($d.tool_name)") { Write-AskPush; return }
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
  if (Test-RutaTemporal $fp "$($d.cwd)") { return }
  $n = Get-LineasEdicion $t $ti
  if ($n -gt $max) { Write-Deny $n ([IO.Path]::GetFileName($fp)) $max }
}

function Invoke-GuardiaPantalla($d, [string]$t) {
  if ($d.agent_id) { return }
  $tipo = $null
  if ($t.StartsWith('mcp__computer-use__')) { $tipo = Get-Texto $script:Msg 'pantalla' }
  elseif ($t.StartsWith('mcp__Claude_Browser__') -or $t.StartsWith('mcp__claude-in-chrome__')) { $tipo = Get-Texto $script:Msg 'navegador' }
  if (-not $tipo) { return }
  @{
    systemMessage = Get-Texto $script:Msg 'deniegaUi' @($tipo, $t)
    hookSpecificOutput = @{
      hookEventName = 'PreToolUse'
      permissionDecision = 'deny'
      permissionDecisionReason = Get-Texto $script:Msg 'deniegaUiRazon'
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
  . (Join-Path $PSScriptRoot 'git-push.ps1')
  Invoke-Guardia $d
  exit 0
}
catch {
  # si comun.ps1 o git-push.ps1 no cargan, un git push no pasa sin aviso (JSON literal: no usa nada de esos archivos)
  $c = "$($d.tool_input.command)"
  if ("$($d.tool_name)" -in @('Bash', 'PowerShell') -and $c -match '\bgit\b' -and $c -match '\bpush\b') {
    '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"git push: requiere tu aprobacion / needs your approval"}}'
  }
  exit 0
}
