# Estado del limite de 5 h: lo usan limite.ps1 y busquedas-colgadas.ps1.
# Se carga con dot-source DESPUES de comun.ps1. Solo ASCII en este archivo.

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

# $true si hay una pausa vigente; $false si faltan datos, no se pueden leer o el umbral es 0
function Test-PausaActiva {
  try {
    $umbral = Get-UmbralPausa
    if ($umbral -le 0) { return $false }
    $e = Get-EstadoLimite
    return [bool]($e -and $e.pct -ge $umbral)
  }
  catch { return $false }
}
