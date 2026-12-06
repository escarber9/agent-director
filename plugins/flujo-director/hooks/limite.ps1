# Limite de 5 h (PreToolUse): con el limite casi agotado solo deja guardar progreso (PLAN.md/PROGRESO.md, git add/commit/status/diff).
# Lee limite.json que escribe el panel; si falta, esta viejo o ya se reinicio, no bloquea nunca.
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

# Umbral en %: userConfig (CLAUDE_PLUGIN_OPTION_*), luego AUDIT_LIMITE_PAUSA, luego 90. 0 = desactivado.
function Get-UmbralPausa {
  $opt = [Environment]::GetEnvironmentVariable('CLAUDE_PLUGIN_OPTION_AUDIT_LIMITE_PAUSA')
  if ($opt -match '^\d+$') { return [int]$opt }
  return (Get-IntEnv 'AUDIT_LIMITE_PAUSA' 90)
}

function Get-RutaLimite {
  if ($env:AUDIT_LIMITE) { return $env:AUDIT_LIMITE }
  return (Join-Path (Join-Path (Get-ConfigDir) 'auditoria') 'limite.json')
}

# Hora de reinicio (DateTimeOffset) o $null
function ConvertTo-Reinicio($s) {
  if (-not $s) { return $null }
  $r = [DateTimeOffset]::MinValue
  if ([DateTimeOffset]::TryParse("$s", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$r)) { return $r }
  return $null
}

# Estado vigente del limite (pct + reinicio) o $null si no hay datos fiables
function Get-EstadoLimite {
  $ruta = Get-RutaLimite
  if (-not (Test-Path -LiteralPath $ruta)) { return $null }
  $j = Get-Content -LiteralPath $ruta -Raw -Encoding UTF8 | ConvertFrom-Json
  if ($null -eq $j -or $null -eq $j.pct -or $null -eq $j.ts) { return $null }
  $ahora = [DateTimeOffset]::UtcNow
  $vigMs = (Get-IntEnv 'AUDIT_LIMITE_VIGENCIA_MIN' 15) * 60000
  if (($ahora.ToUnixTimeMilliseconds() - [double]$j.ts) -gt $vigMs) { return $null }
  $rei = ConvertTo-Reinicio $j.reinicio
  if ($rei -and $rei -le $ahora) { return $null }
  return @{ pct = [double]$j.pct; reinicio = $rei }
}

function Test-ArchivoProgreso($ti) {
  $fp = "$($ti.file_path)"
  if (-not $fp) { return $false }
  return ([IO.Path]::GetFileName($fp) -in @('PLAN.md', 'PROGRESO.md'))
}

# Divide un comando en sentencias por ; / salto de linea / && fuera de comillas
function Split-Sentencias([string]$t) {
  $mask = Get-MascaraComillas $t
  $sal = New-Object System.Collections.ArrayList
  $ini = 0
  for ($i = 0; $i -lt $t.Length; $i++) {
    if ($mask[$i]) { continue }
    $c = $t[$i]
    $dob = ($c -eq '&' -and $i + 1 -lt $t.Length -and $t[$i + 1] -eq '&')
    if ($c -ne ';' -and $c -ne "`n" -and -not $dob) { continue }
    [void]$sal.Add($t.Substring($ini, $i - $ini))
    if ($dob) { $i++ }
    $ini = $i + 1
  }
  [void]$sal.Add($t.Substring($ini))
  return @($sal | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

# Sentencia sin el contenido de las comillas (para buscar operadores peligrosos)
function Get-SinComillas([string]$s) {
  $mask = Get-MascaraComillas $s
  $sb = New-Object System.Text.StringBuilder
  for ($i = 0; $i -lt $s.Length; $i++) { if (-not $mask[$i]) { [void]$sb.Append($s[$i]) } }
  return $sb.ToString()
}

# Sentencia sin lo que esta entre comillas simples (lo de comillas dobles si se expande en el shell)
function Get-SinSimples([string]$s) {
  $sb = New-Object System.Text.StringBuilder
  $q = [char]0
  foreach ($c in $s.ToCharArray()) {
    if ($q -eq [char]39) { if ($c -eq [char]39) { $q = [char]0 }; continue }
    if ($c -eq [char]39 -and $q -eq [char]0) { $q = $c; continue }
    if ($c -eq [char]34) { $q = $(if ($q -eq [char]34) { [char]0 } else { $c }) }
    [void]$sb.Append($c)
  }
  return $sb.ToString()
}

# git add/commit/status/diff sin tuberias, redirecciones, sustitucion de comandos ni --output (escribe archivo)
function Test-SentenciaGit([string]$s) {
  if ($s -notmatch '(?i)^git(\.exe)?\s+(add|commit|status|diff)(\s|$)') { return $false }
  if ($s -match '(?i)\s--o[a-z-]*(=|\s|$)') { return $false }
  if ((Get-SinComillas $s) -match '[|<>&`]') { return $false }
  return ((Get-SinSimples $s) -notmatch '`|\$\(')
}

# Mensaje de commit por heredoc: $(cat <<'MARCA' + salto, cuerpo, linea MARCA, y solo )" hasta el final.
# Si cumple, se sustituye por un texto inerte; si no, se devuelve igual (y lo rechaza Test-SentenciaGit).
function Remove-HeredocCommit([string]$cmd) {
  $m = [regex]::Match($cmd, '\$\(\s*cat\s+<<''(\w+)''[ \t]*\r?\n')
  if (-not $m.Success) { return $cmd }
  $resto = $cmd.Substring($m.Index + $m.Length)
  $c = [regex]::Match($resto, '(?m)^' + [regex]::Escape($m.Groups[1].Value) + '\r?$')
  if (-not $c.Success) { return $cmd }
  if ($resto.Substring($c.Index + $c.Length) -notmatch '^\s*\)"\s*$') { return $cmd }
  return $cmd.Substring(0, $m.Index) + 'x"'
}

function Test-ComandoPermitido([string]$cmd) {
  $t = Remove-HeredocCommit $cmd
  $sents = @(Split-Sentencias $t)
  if ($sents.Count -eq 0) { return $false }
  foreach ($s in $sents) { if (-not (Test-SentenciaGit $s)) { return $false } }
  return $true
}

function Test-PermitidoEnPausa($d) {
  $t = "$($d.tool_name)"
  $ti = $d.tool_input
  if ($t -in @('Read', 'Write', 'Edit', 'MultiEdit')) { return (Test-ArchivoProgreso $ti) }
  if ($t -in @('Bash', 'PowerShell')) { return (Test-ComandoPermitido "$($ti.command)") }
  if ($t -eq 'Skill') { return ("$($ti.skill)" -match '(^|:)guardar-progreso$') }
  return $false
}

$script:Msg = @{
  es = @{
    pausa = 'Límite de 5 h al {0}% (umbral {1}%). Guarda el progreso en PLAN.md/PROGRESO.md, haz commit y para.'
    reinicio = ' Se reinicia a las {0}.'
    retomar = " Si quieres retomar solo, propón al usuario una tarea programada a esa hora que diga 'continúa' (no la crees sin su permiso)."
  }
  en = @{
    pausa = '5-hour limit at {0}% (threshold {1}%). Save progress in PLAN.md/PROGRESO.md, commit and stop.'
    reinicio = ' It resets at {0}.'
    retomar = " If you want to resume on your own, propose to the user a scheduled task at that time that says 'continue' (do not create it without their permission)."
  }
}

function Get-MensajePausa([double]$pct, [int]$umbral, $rei) {
  $m = Get-Texto $script:Msg 'pausa' @([Math]::Round($pct), $umbral)
  if ($rei) { $m += Get-Texto $script:Msg 'reinicio' @($rei.LocalDateTime.ToString('HH:mm')) }
  return $m + (Get-Texto $script:Msg 'retomar')
}

function Write-DenyPausa([string]$msg) {
  @{
    systemMessage = "⛔ $msg"
    hookSpecificOutput = @{
      hookEventName = 'PreToolUse'
      permissionDecision = 'deny'
      permissionDecisionReason = "[HOOK-BLOQUEO] $msg"
    }
  } | ConvertTo-Json -Compress
}

function Invoke-Limite($d) {
  $umbral = Get-UmbralPausa
  if ($umbral -le 0) { return }
  $e = Get-EstadoLimite
  if (-not $e -or $e.pct -lt $umbral) { return }
  if (Test-PermitidoEnPausa $d) { return }
  Write-DenyPausa (Get-MensajePausa $e.pct $umbral $e.reinicio)
}

try {
  [Console]::InputEncoding = [Text.Encoding]::UTF8
  $raw = [Console]::In.ReadToEnd()
  if (-not $raw) { exit 0 }
  $d = $raw | ConvertFrom-Json
  . (Join-Path $PSScriptRoot 'comun.ps1')
  Invoke-Limite $d
  exit 0
}
catch { exit 0 }
