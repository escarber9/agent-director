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
  if (-not $ruta) { return 0 }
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

# Lectura completa por shell (cat, type, Get-Content...): el archivo mas grande que menciona el comando
function Get-LecturaShell($d, $cwd) {
  $archivo = $null; $kb = 0
  $cmd = "$($d.tool_input.command)"
  # Texto entre comillas se vacia para que solo cuente el comando en posicion de comando
  $sinComillas = $cmd -replace '"[^"]*"', '""' -replace "'[^']*'", "''"
  $leeCompleto = $sinComillas -match '(?i)(^|[|;&(])\s*(cat|type|tac|nl|more|less|Get-Content|gc)(\s|$)'
  $filtrado = $cmd -match '(?i)(\b(head|tail|grep|rg|sed|awk|wc|findstr|Select-String|Select-Object|Measure-Object)\b|-TotalCount|-Tail\b|-First\b|-Head\b)'
  if ($leeCompleto -and -not $filtrado) {
    foreach ($m in [regex]::Matches($cmd, '"[^"]+"|''[^'']+''|[^\s|;&<>()]+')) {
      $t = $m.Value.Trim('"', "'")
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
    razon = '[HOOK-BLOQUEO] Bloqueado por la regla del plugin flujo-director: {0} pesa {1} KB. Pídele al agente Explore que lo lea y te dé un informe corto. Si solo necesitas unas líneas, usa Read con offset y limit (máximo {3}), o filtra con grep/head/Select-String. Para ajustar o desactivar este bloqueo: variables AUDIT_LECTURA_KB (0 = apagado) y AUDIT_LECTURA_LINEAS.'
  }
  en = @{
    deny = '⛔ Read blocked: the leader tried to read {0} ({1} KB) with {2}. Delegated to Explore.'
    razon = '[HOOK-BLOQUEO] Blocked by the flujo-director plugin rule: {0} is {1} KB. Ask the Explore agent to read it and give you a short report. If you only need a few lines, use Read with offset and limit (maximum {3}), or filter with grep/head/Select-String. To adjust or turn off this block: variables AUDIT_LECTURA_KB (0 = off) and AUDIT_LECTURA_LINEAS.'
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
