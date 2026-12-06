# Lint de los .ps1: PSScriptAnalyzer (con PSScriptAnalyzerSettings.psd1) + complejidad.
# Uso: lint.ps1 [-Ruta <archivo|carpeta>]   (sin Ruta: todo el repo). exit 1 si hay errores.
param([string]$Ruta = '')
$raiz = Split-Path $PSScriptRoot -Parent
if (-not $Ruta) { $Ruta = $raiz }
if (-not (Get-Module -ListAvailable PSScriptAnalyzer)) { 'LINT: falta PSScriptAnalyzer (Install-Module PSScriptAnalyzer -Scope CurrentUser)'; exit 1 }
Import-Module PSScriptAnalyzer
$ajustes = Join-Path $raiz 'PSScriptAnalyzerSettings.psd1'
$esDir = Test-Path $Ruta -PathType Container
$avisos = @()
if ($esDir) {
  $avisos = @(Invoke-ScriptAnalyzer -Path $Ruta -Recurse -Settings $ajustes)
} else {
  $avisos = @(Invoke-ScriptAnalyzer -Path $Ruta -Settings $ajustes)
}
$avisos = @($avisos | Where-Object { $_.ScriptPath -notmatch '[\/](node_modules|\.git)[\/]' })
foreach ($a in $avisos) { '{0}:{1} [{2}] {3}' -f $a.ScriptName, $a.Line, $a.RuleName, $a.Message }
$cx = @(& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'complejidad.ps1') -Ruta $Ruta)
foreach ($l in $cx) { "COMPLEJIDAD $l" }
$n = $avisos.Count + $cx.Count
if ($n -gt 0) { "LINT: $n problema(s)"; exit 1 }
'LINT: OK'
