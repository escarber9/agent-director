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

# Ruta del texto (DIRECTOR_ARCHIVO solo para pruebas)
function Get-RutaDirector {
  if ($env:DIRECTOR_ARCHIVO) { return $env:DIRECTOR_ARCHIVO }
  return (Join-Path (Split-Path $PSScriptRoot -Parent) 'director.md')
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
  Invoke-Director
  exit 0
}
catch { exit 0 }
