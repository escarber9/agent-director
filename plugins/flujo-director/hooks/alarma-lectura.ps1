# Bloqueo: impide que el lider (agente principal) lea completo un archivo grande.
# Corre ANTES de Read, Bash y PowerShell (PreToolUse). Los subagentes traen agent_id; el lider no.
# Permitido: lecturas parciales, busquedas filtradas, imagenes, archivos chicos, subagentes.
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$limiteKB = 15; $limiteLineas = 200
$extLibres = @('.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp')

[Console]::InputEncoding = [Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'comun.ps1')
$limiteKB = Get-IntEnv 'AUDIT_LECTURA_KB' $limiteKB
$limiteLineas = Get-IntEnv 'AUDIT_LECTURA_LINEAS' $limiteLineas
$d = [Console]::In.ReadToEnd() | ConvertFrom-Json
if ($d.agent_id) { exit 0 }   # subagente: siempre permitido
$cwd = if ($d.cwd) { $d.cwd } else { (Get-Location).Path }

function Get-KB($ruta) {
  if (-not $ruta) { return 0 }
  if (-not [IO.Path]::IsPathRooted($ruta)) { $ruta = Join-Path $cwd $ruta }
  if (Test-Path -LiteralPath $ruta -PathType Leaf) { return [math]::Round((Get-Item -LiteralPath $ruta).Length / 1KB, 1) }
  return 0
}

$archivo = $null; $kb = 0; $via = $d.tool_name
if ($d.tool_name -eq 'Read') {
  $archivo = $d.tool_input.file_path
  $parcial = (($d.tool_input.limit -and [int]$d.tool_input.limit -le $limiteLineas) -or $d.tool_input.pages)
  $esImagen = $extLibres -contains ([IO.Path]::GetExtension("$archivo").ToLower())
  if (-not $parcial -and -not $esImagen) { $kb = Get-KB $archivo }
}
elseif ($d.tool_name -in @('Bash', 'PowerShell')) {
  $cmd = "$($d.tool_input.command)"
  # Texto entre comillas se vacia para que solo cuente el comando en posicion de comando
  $sinComillas = $cmd -replace '"[^"]*"', '""' -replace "'[^']*'", "''"
  $leeCompleto = $sinComillas -match '(?i)(^|[|;&(])\s*(cat|type|tac|nl|more|less|Get-Content|gc)(\s|$)'
  $filtrado = $cmd -match '(?i)(\b(head|tail|grep|rg|sed|awk|wc|findstr|Select-String|Select-Object|Measure-Object)\b|-TotalCount|-Tail\b|-First\b|-Head\b)'
  if ($leeCompleto -and -not $filtrado) {
    foreach ($m in [regex]::Matches($cmd, '"[^"]+"|''[^'']+''|[^\s|;&<>()]+')) {
      $t = $m.Value.Trim('"', "'")
      $k = Get-KB $t
      if ($k -gt $kb) { $kb = $k; $archivo = $t }
    }
  }
}

$bloquear = $kb -gt $limiteKB

# Registro (sin el contenido del archivo)
if ($archivo) {
  $dirLog = if ($env:AUDIT_REGISTRO) { Split-Path $env:AUDIT_REGISTRO -Parent } else { Join-Path (Get-UserClaudeDir) 'auditoria' }
  $null = New-Item -ItemType Directory -Force -Path $dirLog -ErrorAction SilentlyContinue
  $log = Join-Path $dirLog 'lectura-log.txt'
  "{0} | LIDER | {1} | {2} | {3} KB | bloqueado={4}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $via, $archivo, $kb, $bloquear | Add-Content -LiteralPath $log -Encoding UTF8
}

if ($bloquear) {
  $nombre = Split-Path $archivo -Leaf
  @{
    systemMessage = "⛔ Lectura bloqueada: el líder intentó leer $nombre ($kb KB) con $via. Se delega a Explore."
    hookSpecificOutput = @{
      hookEventName = 'PreToolUse'
      permissionDecision = 'deny'
      permissionDecisionReason = "[HOOK-BLOQUEO] Bloqueado por la regla del CLAUDE.md: $nombre pesa $kb KB. Pídele al agente Explore que lo lea y te dé un informe corto. Si solo necesitas unas líneas, usa Read con offset y limit (máximo $limiteLineas), o filtra con grep/head/Select-String."
    }
  } | ConvertTo-Json -Compress
}
exit 0
