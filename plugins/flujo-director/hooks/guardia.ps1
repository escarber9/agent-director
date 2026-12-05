# Guardia (PreToolUse): git push siempre pide aprobacion; el lider no usa pantalla/navegador
# ni escribe mas de 10 lineas de codigo de una vez (eso lo hace implementer).
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
try {
  [Console]::InputEncoding = [Text.Encoding]::UTF8
  $raw = [Console]::In.ReadToEnd()
  if (-not $raw) { exit 0 }
  $d = $raw | ConvertFrom-Json
  $t = "$($d.tool_name)"
  . (Join-Path $PSScriptRoot 'comun.ps1')
  $max = Get-IntEnv 'AUDIT_MAX_LINEAS' (Get-IntEnv 'GUARDIA_MAX_LINEAS' 10)
  function Write-Deny([int]$n, [string]$nombre) {
    @{
      systemMessage = "⛔ Bloqueado: el líder intentó escribir $n líneas de código en $nombre. Se delega a implementer."
      hookSpecificOutput = @{
        hookEventName = 'PreToolUse'
        permissionDecision = 'deny'
        permissionDecisionReason = "[HOOK-BLOQUEO] Regla del CLAUDE.md: el líder solo hace cambios mínimos de código (hasta $max líneas). Este cambio ($n líneas) delégalo al agente implementer con instrucciones claras y pide un informe corto."
      }
    } | ConvertTo-Json -Compress
  }
  if ($t -in @('Bash', 'PowerShell')) {
    # push solo si es el subcomando de git (tras opciones globales: -C ruta, -c x=y, --algo)
    $rePush = '(?i)(^|[|;&(])\s*git(\.exe)?(\s+((?-i:-C)\s+("[^"]*"|''[^'']*''|\S+)|(?-i:-c)\s+("[^"]*"|''[^'']*''|\S+)|--\S+))*\s+push(\s|$)'
    $cmd = "$($d.tool_input.command)"
    if ($cmd -match $rePush) {
      @{ hookSpecificOutput = @{
          hookEventName = 'PreToolUse'
          permissionDecision = 'ask'
          permissionDecisionReason = 'Subir a remoto (git push) requiere tu aprobación.'
      } } | ConvertTo-Json -Compress
      exit 0
    }
    # El lider tampoco escribe codigo grande por shell (Set-Content, >, tee, heredoc...): se miden las lineas escritas
    if (-not $d.agent_id) {
      $w = Get-EscrituraShell $cmd
      # Solo cuentan destinos de escritura de texto (copiar/mover no escribe texto nuevo), con las lineas de su propia sentencia
      $cod = @($w.escrituras | Where-Object { (Test-EsCodigo $_.ruta) -and $_.lineas -gt $max } | Sort-Object { $_.lineas } -Descending)
      if ($cod.Count -gt 0) { Write-Deny $cod[0].lineas ([IO.Path]::GetFileName($cod[0].ruta)) }
    }
    exit 0
  }
  if ($t -in @('Edit', 'Write', 'MultiEdit', 'NotebookEdit')) {
    # El lider puede hacer cambios minimos de codigo; los grandes los hace implementer. Los .md y demas no se limitan.
    if ($d.agent_id) { exit 0 }
    $ti = $d.tool_input
    $fp = "$($ti.file_path)"; if (-not $fp) { $fp = "$($ti.notebook_path)" }
    if (-not ($fp -and (Test-EsCodigo $fp))) { exit 0 }
    $n = 0
    if ($t -eq 'Write') { $n = Get-LineasTexto "$($ti.content)" }
    elseif ($t -eq 'NotebookEdit') { $n = Get-LineasTexto "$($ti.new_source)" }
    elseif ($t -eq 'MultiEdit') { foreach ($e in @($ti.edits)) { $n += [Math]::Max((Get-LineasTexto "$($e.old_string)"), (Get-LineasTexto "$($e.new_string)")) } }
    else { $n = [Math]::Max((Get-LineasTexto "$($ti.old_string)"), (Get-LineasTexto "$($ti.new_string)")) }
    if ($n -gt $max) { Write-Deny $n ([IO.Path]::GetFileName($fp)) }
    exit 0
  }
  if ($d.agent_id) { exit 0 }
  $tipo = $null
  if ($t.StartsWith('mcp__computer-use__')) { $tipo = 'pantalla' }
  elseif ($t.StartsWith('mcp__Claude_Browser__') -or $t.StartsWith('mcp__claude-in-chrome__')) { $tipo = 'navegador' }
  if ($tipo) {
    @{
      systemMessage = "⛔ Bloqueado: el líder intentó usar $tipo ($t). Se delega a implementer."
      hookSpecificOutput = @{
        hookEventName = 'PreToolUse'
        permissionDecision = 'deny'
        permissionDecisionReason = '[HOOK-BLOQUEO] Regla del CLAUDE.md: control de pantalla y navegador solo los usa el agente implementer. Delégale la tarea con un informe corto.'
      }
    } | ConvertTo-Json -Compress
  }
  exit 0
}
catch { exit 0 }
