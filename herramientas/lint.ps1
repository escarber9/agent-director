# Lint de los .ps1: PSScriptAnalyzer (con PSScriptAnalyzerSettings.psd1) + complejidad.
# Uso: lint.ps1 [-Ruta <archivo|carpeta>]   (sin Ruta: todo el repo). exit 1 si hay errores.
# Si falta PSScriptAnalyzer: avisa por stderr y sigue con la complejidad; con LINT_EXIGIR=1 falla.
param([string]$Ruta = '')
$raiz = Split-Path $PSScriptRoot -Parent
if (-not $Ruta) { $Ruta = $raiz }
$avisos = @()
if (Get-Module -ListAvailable PSScriptAnalyzer) {
  Import-Module PSScriptAnalyzer
  $ajustes = Join-Path $raiz 'PSScriptAnalyzerSettings.psd1'
  $esDir = Test-Path -LiteralPath $Ruta -PathType Container
  # -Path interpreta comodines ([ ] * ?): se escapa la ruta para tratarla como literal.
  $rutaSegura = [WildcardPattern]::Escape($Ruta)
  if ($esDir) {
    $avisos = @(Invoke-ScriptAnalyzer -Path $rutaSegura -Recurse -Settings $ajustes)
  } else {
    $avisos = @(Invoke-ScriptAnalyzer -Path $rutaSegura -Settings $ajustes)
  }
} else {
  [Console]::Error.WriteLine('LINT: falta PSScriptAnalyzer (Install-Module PSScriptAnalyzer -Scope CurrentUser); se omite esa parte')
  if ($env:LINT_EXIGIR -eq '1') { exit 1 }
}
$avisos = @($avisos | Where-Object { $_.ScriptPath -notmatch '[\\/](node_modules|\.git)[\\/]' })
foreach ($a in $avisos) { '{0}:{1} [{2}] {3}' -f $a.ScriptName, $a.Line, $a.RuleName, $a.Message }
$cx = @(& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'complejidad.ps1') -Ruta $Ruta)
foreach ($l in $cx) { "COMPLEJIDAD $l" }
$n = $avisos.Count + $cx.Count
if ($n -gt 0) { "LINT: $n problema(s)"; exit 1 }
'LINT: OK'
