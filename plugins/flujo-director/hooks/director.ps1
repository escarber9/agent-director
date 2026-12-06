# Director (SessionStart, sin matcher: tambien al reanudar y tras compactar): da al modelo principal la regla de director.
# Lee director.md del plugin y lo emite como additionalContext. Si falta o hay error, no emite nada y sale 0.
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

# Activo por defecto: userConfig (CLAUDE_PLUGIN_OPTION_*), luego DIRECTOR_AUTO. 0 = desactivado.
function Test-DirectorActivo {
  $opt = [Environment]::GetEnvironmentVariable('CLAUDE_PLUGIN_OPTION_DIRECTOR_AUTO')
  if ($opt -notmatch '^\d+$') { $opt = [Environment]::GetEnvironmentVariable('DIRECTOR_AUTO') }
  if ($opt -match '^\d+$') { return ([int]$opt -ne 0) }
  return $true
}

# Archivo del texto segun el idioma: director.md (es) o director.en.md (en); si falta el del idioma, el otro
# (DIRECTOR_ARCHIVO fija la ruta, solo para pruebas)
function Get-RutaDirector {
  if ($env:DIRECTOR_ARCHIVO) { return $env:DIRECTOR_ARCHIVO }
  $raiz = Split-Path $PSScriptRoot -Parent
  $nombres = @('director.md', 'director.en.md')
  if ((Get-IdiomaPlugin) -eq 'en') { $nombres = @('director.en.md', 'director.md') }
  foreach ($n in $nombres) {
    $r = Join-Path $raiz $n
    if (Test-Path -LiteralPath $r) { return $r }
  }
  return (Join-Path $raiz $nombres[0])
}

function Get-TextoDirector {
  $ruta = Get-RutaDirector
  if (-not (Test-Path -LiteralPath $ruta)) { return '' }
  return ([string](Get-Content -LiteralPath $ruta -Raw -Encoding UTF8)).Trim()
}

function Write-Director([string]$texto) {
  @{
    hookSpecificOutput = @{
      hookEventName = 'SessionStart'
      additionalContext = $texto
    }
  } | ConvertTo-Json -Compress
}

function Invoke-Director {
  if (-not (Test-DirectorActivo)) { return }
  $t = Get-TextoDirector
  if ($t) { Write-Director $t }
}

try {
  . (Join-Path $PSScriptRoot 'comun.ps1')
  Invoke-Director
  exit 0
}
catch { exit 0 }
