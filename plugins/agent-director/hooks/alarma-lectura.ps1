# Bloqueo: impide que el lider (agente principal) lea completo un archivo grande.
# Corre ANTES de Read, Bash y PowerShell (PreToolUse). Los subagentes traen agent_id; el lider no.
# AUDIT_LECTURA_KB=0 apaga el bloqueo. Permitido: lecturas parciales, busquedas filtradas, imagenes, archivos chicos, subagentes.
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$limiteKB = 15; $limiteLineas = 200
$extLibres = @('.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp')

[Console]::InputEncoding = [Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'comun.ps1')
$limiteKB = Get-IntEnv 'AUDIT_LECTURA_KB' $limiteKB
$limiteLineas = Get-IntEnv 'AUDIT_LECTURA_LINEAS' $limiteLineas

function Get-KB($ruta, $cwd) {
  if (-not $ruta -or $ruta.IndexOfAny([IO.Path]::GetInvalidPathChars()) -ge 0) { return 0 }   # un texto citado no es ruta
  if (-not [IO.Path]::IsPathRooted($ruta)) { $ruta = Join-Path $cwd $ruta }
  if (Test-Path -LiteralPath $ruta -PathType Leaf) { return [math]::Round((Get-Item -LiteralPath $ruta).Length / 1KB, 1) }
  return 0
}

# Lectura con la herramienta Read: @{ archivo; kb } (kb 0 si es parcial o imagen)
function Get-LecturaRead($d, $cwd) {
  $archivo = $d.tool_input.file_path
  $parcial = (($d.tool_input.limit -and [int]$d.tool_input.limit -le $limiteLineas) -or $d.tool_input.pages)
  $esImagen = $extLibres -contains ([IO.Path]::GetExtension("$archivo").ToLower())
  $kb = 0
  if (-not $parcial -and -not $esImagen) { $kb = Get-KB $archivo $cwd }
  return @{ archivo = $archivo; kb = $kb }
}

# Limpieza previa para que las expresiones de abajo no se confundan: quita comentarios y desactiva lo que
# esta entre comillas o escapado y parece sintaxis (<<, @', la otra comilla). Los cuerpos de heredoc y
# here-string quedan intactos (los quita Split-Cuerpos). Las comillas literales pasan a \x02 (') y \x03 (").
function New-Limpieza([string]$t, [bool]$ps) {
  return @{ t = $t; ps = $ps; i = 0; q = [char]0; ini = 0; marcas = (New-Object System.Collections.ArrayList)
    sb = (New-Object System.Text.StringBuilder) }
}

function Get-Aqui($l, [string]$rx) {
  return ([regex]('\G(?:' + $rx + ')')).Match($l.t, $l.i)
}

function Add-Tramo($l, [string]$x, [int]$avance) {
  [void]$l.sb.Append($x)
  $l.i += $avance
}

function Get-ComillaLiteral([char]$c) {
  if ($c -eq [char]39) { return "$([char]2)" }
  if ($c -eq [char]34) { return "$([char]3)" }
  return "$c"
}

# Tras un salto de linea, copia tal cual los cuerpos de los heredoc abiertos en la linea anterior
function Copy-Cuerpos($l) {
  Add-Tramo $l "`n" 1
  foreach ($marca in $l.marcas) {
    $fin = ([regex]('(?m)^[ \t]*' + $marca + '[ \t]*\r?$')).Match($l.t, $l.i)
    if ($fin.Success) { $n = $fin.Index + $fin.Length - $l.i; Add-Tramo $l $l.t.Substring($l.i, $n) $n }
  }
  $l.marcas.Clear()
}

# <<MARCA: real fuera de comillas o dentro de "$( ... "; en otro texto entre comillas se desactiva
function Step-Heredoc($l) {
  $m = Get-Aqui $l '(<<<)|<<-?[ \t]*([''"]?)(\w+)\2'
  if (-not $m.Success) { return $false }
  $real = ($l.q -eq [char]0)
  if ($l.q -eq [char]34) { $real = $l.t.Substring($l.ini, $l.i - $l.ini).Contains('$(') }
  if ($m.Groups[1].Success -or -not $real) {
    if ($l.q -eq [char]0) { Add-Tramo $l $m.Value $m.Length } else { Add-Tramo $l ('_' * 2) 2 }
    return $true
  }
  [void]$l.marcas.Add($m.Groups[3].Value)
  Add-Tramo $l $m.Value $m.Length
  return $true
}

function Step-Comillas($l) {
  $c = $l.t[$l.i]
  if ($c -eq $l.q) { $l.q = [char]0; Add-Tramo $l "$c" 1; return }
  if ($c -eq [char]64 -and (Get-Aqui $l '@[''"]').Success) { Add-Tramo $l '_' 1; return }
  Add-Tramo $l (Get-ComillaLiteral $c) 1
}

# Comentarios y here-strings de PowerShell (solo fuera de comillas)
function Step-Bloque($l) {
  $com = '(?<![^\s;|&(])#[^\n]*'
  if ($l.ps) { $com = '<#[\s\S]*?#>|' + $com }
  $m = Get-Aqui $l $com
  if ($m.Success) { $l.i += $m.Length; return $true }
  if (-not $l.ps) { return $false }
  $h = Get-Aqui $l '@([''"])[ \t]*\r?\n[\s\S]*?\n\1@'
  if ($h.Success) { Add-Tramo $l $h.Value $h.Length }
  return $h.Success
}

function Step-Fuera($l) {
  if (Step-Bloque $l) { return }
  $c = $l.t[$l.i]
  if ($c -eq [char]34 -or $c -eq [char]39) { $l.q = $c; $l.ini = $l.i }
  if (-not $l.ps -and $c -eq [char]64 -and (Get-Aqui $l '@[''"]').Success) { $c = [char]95 }
  Add-Tramo $l "$c" 1
}

function Step-Limpieza($l) {
  $c = $l.t[$l.i]
  $esc = $(if ($l.ps) { [char]96 } else { [char]92 })
  if ($c -eq $esc -and $l.q -ne [char]39 -and $l.i + 1 -lt $l.t.Length) {
    $s = $l.t[$l.i + 1]
    if ($s -eq [char]34 -or $s -eq [char]39) { Add-Tramo $l (Get-ComillaLiteral $s) 2 } else { Add-Tramo $l "$c$s" 2 }
    return
  }
  if ($c -eq "`n") { Copy-Cuerpos $l; return }
  if (Step-Heredoc $l) { return }
  if ($l.q -ne [char]0) { Step-Comillas $l } else { Step-Fuera $l }
}

function Get-ComandoLimpio([string]$cmd, [bool]$ps) {
  $l = New-Limpieza $cmd $ps
  while ($l.i -lt $cmd.Length) { Step-Limpieza $l }
  return $l.sb.ToString()
}

# Parte del comando que puede volcar contenido en el contexto: sin cuerpos de heredoc/here-string
# y sin los tramos cuya salida normal va a un archivo (2> y >&2 no cuentan)
function Get-TextoLectura([string]$cmd) {
  $texto = (Split-Cuerpos $cmd).texto -replace '\x01\d+\x01', ' '
  $tramos = foreach ($m in [regex]::Matches($texto, '(?:"[^"]*"|''[^'']*''|>&|[^;|&\r\n"'']|["''])+')) {
    $limpio = $m.Value -replace '"[^"]*"', '""' -replace "'[^']*'", "''"
    if ($limpio -notmatch '(^|[^\d&>=\-])1?>>?(?![>&=])(?!\s*/dev/(std|tty|fd))') { $m.Value }
  }
  return (@($tramos) -join "`n")
}

# Lectura completa por shell (cat, type, Get-Content...): el archivo mas grande que menciona el comando
function Get-LecturaShell($d, $cwd) {
  $archivo = $null; $kb = 0
  $original = Get-ComandoLimpio "$($d.tool_input.command)" ($d.tool_name -eq 'PowerShell')
  $cmd = Get-TextoLectura $original
  # Texto entre comillas se vacia para que solo cuente el comando en posicion de comando
  $sinComillas = $cmd -replace '"[^"]*"', '""' -replace "'[^']*'", "''"
  $leeCompleto = $sinComillas -match '(?i)(^|[|;&(\r\n])\s*(cat|type|tac|nl|more|less|Get-Content|gc)(\s|$)'
  $filtrado = (Split-Cuerpos $original).texto -match '(?i)(\b(head|tail|grep|rg|sed|awk|wc|findstr|Select-String|Select-Object|Measure-Object)\b|-TotalCount|-Tail\b|-First\b|-Head\b)'
  if ($leeCompleto -and -not $filtrado) {
    foreach ($m in [regex]::Matches($cmd, '"[^"]+"|''[^'']+''|[^\s|;&<>()]+')) {
      $t = $m.Value.Trim('"', "'").Replace([char]2, [char]39).Replace([char]3, [char]34)
      $k = Get-KB $t $cwd
      if ($k -gt $kb) { $kb = $k; $archivo = $t }
    }
  }
  return @{ archivo = $archivo; kb = $kb }
}

# Registro (sin el contenido del archivo)
function Write-RegistroLectura($via, $archivo, $kb, $bloquear) {
  $dirLog = if ($env:AUDIT_REGISTRO) { Split-Path $env:AUDIT_REGISTRO -Parent } else { Join-Path (Get-UserClaudeDir) 'auditoria' }
  $null = New-Item -ItemType Directory -Force -Path $dirLog -ErrorAction SilentlyContinue
  $log = Join-Path $dirLog 'lectura-log.txt'
  "{0} | LIDER | {1} | {2} | {3} KB | bloqueado={4}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $via, $archivo, $kb, $bloquear | Add-Content -LiteralPath $log -Encoding UTF8
}

$script:Msg = @{
  es = @{
    deny = '⛔ Lectura bloqueada: el líder intentó leer {0} ({1} KB) con {2}. Se delega a Explore.'
    razon = '[HOOK-BLOQUEO] Bloqueado por la regla del plugin agent-director: {0} pesa {1} KB. Pídele al agente Explore que lo lea y te dé un informe corto. Si solo necesitas unas líneas, usa Read con offset y limit (máximo {3}), o filtra con grep/head/Select-String. Para ajustar o desactivar este bloqueo: variables AUDIT_LECTURA_KB (0 = apagado) y AUDIT_LECTURA_LINEAS.'
  }
  en = @{
    deny = '⛔ Read blocked: the leader tried to read {0} ({1} KB) with {2}. Delegated to Explore.'
    razon = '[HOOK-BLOQUEO] Blocked by the agent-director plugin rule: {0} is {1} KB. Ask the Explore agent to read it and give you a short report. If you only need a few lines, use Read with offset and limit (maximum {3}), or filter with grep/head/Select-String. To adjust or turn off this block: variables AUDIT_LECTURA_KB (0 = off) and AUDIT_LECTURA_LINEAS.'
  }
}

function Write-DenyLectura($archivo, $kb, $via) {
  $nombre = Split-Path $archivo -Leaf
  @{
    systemMessage = Get-Texto $script:Msg 'deny' @($nombre, $kb, $via)
    hookSpecificOutput = @{
      hookEventName = 'PreToolUse'
      permissionDecision = 'deny'
      permissionDecisionReason = Get-Texto $script:Msg 'razon' @($nombre, $kb, $via, $limiteLineas)
    }
  } | ConvertTo-Json -Compress
}

function Invoke-AlarmaLectura($d) {
  $cwd = if ($d.cwd) { $d.cwd } else { (Get-Location).Path }
  $via = $d.tool_name
  $lec = @{ archivo = $null; kb = 0 }
  if ($via -eq 'Read') { $lec = Get-LecturaRead $d $cwd }
  elseif ($via -in @('Bash', 'PowerShell')) { $lec = Get-LecturaShell $d $cwd }
  $archivo = $lec.archivo; $kb = $lec.kb
  $bloquear = ($limiteKB -gt 0) -and ($kb -gt $limiteKB)
  if ($archivo) { Write-RegistroLectura $via $archivo $kb $bloquear }
  if ($bloquear) { Write-DenyLectura $archivo $kb $via }
}

try {
  $raw = [Console]::In.ReadToEnd()
  if (-not $raw) { exit 0 }
  $d = $raw | ConvertFrom-Json
  if ($d.agent_id) { exit 0 }   # subagente: siempre permitido
  Invoke-AlarmaLectura $d
  exit 0
}
catch { exit 0 }
