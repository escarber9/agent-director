# Limite de 5 h (PreToolUse): con el limite casi agotado solo deja guardar progreso (PLAN.md/PROGRESO.md, HISTORIAL.md, git add/commit/status/diff).
# Lee limite.json que escribe el panel; si falta, esta viejo o ya se reinicio, no bloquea nunca.
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Test-ArchivoProgreso($ti) {
  $fp = "$($ti.file_path)"
  if (-not $fp) { return $false }
  return ([IO.Path]::GetFileName($fp) -in @('PLAN.md', 'PROGRESO.md', 'HISTORIAL.md'))
}

# Analisis del comando segun el shell (no se ejecuta nada). Cada sentencia: crudo (texto), fuera (lo que no
# va entre comillas), expande (fuera + comillas dobles) y palabras (sin comillas). Ante la duda, ok = $false.
function New-Analisis([string]$t, [bool]$ps) {
  return @{ t = $t; ps = $ps; i = 0; ini = 0; ok = $true; hay = $false
    fuera = (New-Object System.Text.StringBuilder); expande = (New-Object System.Text.StringBuilder)
    palabra = (New-Object System.Text.StringBuilder); palabras = (New-Object System.Collections.ArrayList)
    sents = (New-Object System.Collections.ArrayList) }
}

# Coincidencia del patron justo en la posicion actual
function Get-Aqui($a, [string]$rx) {
  return ([regex]('\G(?:' + $rx + ')')).Match($a.t, $a.i)
}

function Add-Palabra($a, [string]$x) {
  [void]$a.palabra.Append($x)
  $a.hay = $true
}

function Close-Palabra($a) {
  if ($a.hay) { [void]$a.palabras.Add($a.palabra.ToString()) }
  [void]$a.palabra.Clear()
  $a.hay = $false
}

# Cierra la sentencia que termina en $fin
function Close-Sentencia($a, [int]$fin) {
  Close-Palabra $a
  $crudo = $a.t.Substring($a.ini, $fin - $a.ini).Trim()
  if ($crudo) { [void]$a.sents.Add(@{ crudo = $crudo; fuera = $a.fuera.ToString(); expande = $a.expande.ToString(); palabras = @($a.palabras) }) }
  [void]$a.fuera.Clear(); [void]$a.expande.Clear(); $a.palabras.Clear()
}

# Bash, dentro de comillas dobles: "$(cat <<'MARCA' + salto, cuerpo, linea MARCA y )" es un texto literal
function Read-HeredocCat($a) {
  $m = Get-Aqui $a '\$\(\s*cat\s+<<''(\w+)''[ \t]*\n'
  if (-not $m.Success) { return $false }
  $marca = '(?m)^' + [regex]::Escape($m.Groups[1].Value)
  $c = ([regex]$marca).Match($a.t, $m.Index + $m.Length)
  if (-not $c.Success) { return $false }
  $a.i = $c.Index + $c.Length
  $cola = Get-Aqui $a '\n\s*\)(?=")'
  if (-not $cola.Success) { $a.ok = $false }
  $a.i += $cola.Length
  Add-Palabra $a 'x'
  return $true
}

# Un caracter (o escape) dentro de comillas
function Read-EnComillas($a, [char]$q) {
  $c = $a.t[$a.i]
  $doble = ($q -eq [char]34)
  $esc = $(if ($a.ps) { [char]96 } else { [char]92 })
  if ($doble -and $c -eq $esc -and $a.i + 1 -lt $a.t.Length) { Add-Palabra $a $a.t[$a.i + 1]; $a.i += 2; return }
  if ($doble -and -not $a.ps -and $a.t[$a.i - 1] -eq $q -and (Read-HeredocCat $a)) { return }
  Add-Palabra $a $c
  if ($doble) { [void]$a.expande.Append($c) }
  $a.i++
}

function Read-Comillas($a) {
  $q = $a.t[$a.i]
  $a.i++
  $a.hay = $true
  while ($a.i -lt $a.t.Length -and $a.t[$a.i] -ne $q) { Read-EnComillas $a $q }
  if ($a.i -ge $a.t.Length) { $a.ok = $false }
  $a.i++
}

# PowerShell: @' o @" + salto ... linea que empieza por '@ o "@
function Read-AquiCadena($a) {
  $m = Get-Aqui $a '@([''"])[ \t]*\n'
  if (-not $m.Success) { return $false }
  $q = $m.Groups[1].Value
  $desde = $m.Index + $m.Length
  $c = ([regex]('(?m)^' + $q + '@')).Match($a.t, $desde)
  if (-not $c.Success) { $a.ok = $false; $a.i = $a.t.Length; return $true }
  $cuerpo = $a.t.Substring($desde, $c.Index - $desde)
  Add-Palabra $a $cuerpo
  if ($q -eq '"') { [void]$a.expande.Append($cuerpo) }
  $a.i = $c.Index + $c.Length
  return $true
}

# Bash: git commit -F - <<'MARCA' (nada mas en esa linea salvo 2>&1), cuerpo y linea MARCA
function Read-HeredocEntrada($a) {
  if ($a.fuera.ToString() -notmatch '\s-F\s+-\s+$') { return $false }
  $m = Get-Aqui $a '<<''(\w+)''[ \t]*(2>&1)?[ \t]*\n'
  if (-not $m.Success) { return $false }
  $marca = '(?m)^' + [regex]::Escape($m.Groups[1].Value) + '(?=\n|\z)'
  $c = ([regex]$marca).Match($a.t, $m.Index + $m.Length)
  if (-not $c.Success) { return $false }
  $a.i = $c.Index + $c.Length
  Close-Sentencia $a $a.i
  $a.ini = $a.i
  return $true
}

# Escape de Bash fuera de comillas: el caracter siguiente es literal (\ + salto une lineas)
function Read-Escape($a) {
  if ($a.i + 1 -lt $a.t.Length -and $a.t[$a.i + 1] -ne "`n") { Add-Palabra $a $a.t[$a.i + 1] }
  $a.i += 2
}

# Construcciones que cambian como se lee el resto de la linea: no se intentan entender
function Test-Dudoso($a) {
  if ($a.t[$a.i] -eq '#') { return ($a.i -eq 0 -or "$($a.t[$a.i - 1])" -notmatch '\w') }
  if ($a.ps) { return (Get-Aqui $a '--%').Success }
  return (Get-Aqui $a "\$'").Success
}

# Separadores de sentencia y de palabra, y caracteres corrientes
function Read-Suelto($a) {
  $c = $a.t[$a.i]
  $sep = Get-Aqui $a ';|\n|&&'
  if ($sep.Success) {
    Close-Sentencia $a $a.i
    $a.i += $sep.Length
    $a.ini = $a.i
    return
  }
  if (Test-Dudoso $a) { $a.ok = $false }
  [void]$a.fuera.Append($c); [void]$a.expande.Append($c)
  if ([char]::IsWhiteSpace($c)) { Close-Palabra $a } else { Add-Palabra $a $c }
  $a.i++
}

function Read-Fuera($a) {
  $c = $a.t[$a.i]
  if ($c -eq [char]34 -or $c -eq [char]39) { Read-Comillas $a; return }
  if ($a.ps -and (Read-AquiCadena $a)) { return }
  if (-not $a.ps -and $c -eq [char]92) { Read-Escape $a; return }
  if (-not $a.ps -and (Read-HeredocEntrada $a)) { return }
  Read-Suelto $a
}

# Sentencias del comando, o $null si no se puede saber como lo leera el shell
function Get-Sentencias([string]$cmd, [bool]$ps) {
  $t = $cmd -replace '\r\n', "`n"
  if ($ps) {
    # PowerShell trata las comillas tipograficas como comillas y un \r suelto como salto
    $t = $t -replace '\r', "`n" -replace '[\u2018\u2019\u201A\u201B]', "'" -replace '[\u201C\u201D\u201E]', '"'
  }
  $a = New-Analisis $t $ps
  while ($a.ok -and $a.i -lt $t.Length) { Read-Fuera $a }
  if (-not $a.ok) { return $null }
  Close-Sentencia $a $t.Length
  return , @($a.sents)
}

# Sin tuberias, redirecciones, subexpresiones, bloques ni sustitucion de comandos; un 2>&1 final no escribe nada
function Test-SinOperadores($s) {
  if (($s.fuera -replace '\s2>&1\s*$', '') -match '[|<>&`(){}]') { return $false }
  return ($s.expande -notmatch '`|\$\(')
}

# cd <ruta>: las sentencias que le siguen se revisan igual que las demas
function Test-SentenciaCd($s) {
  if (($s.crudo -replace '\s+2>&1$', '') -notmatch '(?i)^(cd|Set-Location)\s+("[^"]*"|''[^'']*''|[^\s"''()]+)$') { return $false }
  return (Test-SinOperadores $s)
}

# git [-C ruta] add/commit/status/diff/remote -v, sin --output (escribe archivo). -C es sensible a mayusculas (-c no).
# --output se busca en las palabras ya sin comillas; fuera de comillas no se admiten variables.
function Test-SentenciaGit($s) {
  if (($s.crudo -replace '\s+2>&1$', '') -notmatch '(?i)^git(\.exe)?\s+((?-i:-C)\s+("[^"]*"|''[^'']*''|[^\s"'']+)\s+)?((add|commit|status|diff)(\s|$)|remote\s+(-v|--verbose)$)') { return $false }
  if (@($s.palabras | Where-Object { $_ -match '(?i)^--o[a-z-]*(=|$)' }).Count -gt 0) { return $false }
  if ($s.fuera.Contains('$')) { return $false }
  return (Test-SinOperadores $s)
}

function Test-ComandoPermitido([string]$cmd, [bool]$ps) {
  $sents = Get-Sentencias $cmd $ps
  if ($null -eq $sents -or $sents.Count -eq 0) { return $false }
  foreach ($s in $sents) { if (-not ((Test-SentenciaCd $s) -or (Test-SentenciaGit $s))) { return $false } }
  return $true
}

function Test-PermitidoEnPausa($d) {
  $t = "$($d.tool_name)"
  $ti = $d.tool_input
  # Informar, preguntar, cargar herramientas y programar el reinicio (la app pide permiso aparte)
  if ($t -in @('SubagentHandback', 'AskUserQuestion', 'ToolSearch', 'mcp__scheduled-tasks__create_scheduled_task')) { return $true }
  if ($t -in @('Read', 'Write', 'Edit', 'MultiEdit')) { return (Test-ArchivoProgreso $ti) }
  if ($t -in @('Bash', 'PowerShell')) { return (Test-ComandoPermitido "$($ti.command)" ($t -eq 'PowerShell')) }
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
  . (Join-Path $PSScriptRoot 'lib-limite.ps1')
  Invoke-Limite $d
  exit 0
}
catch { exit 0 }
