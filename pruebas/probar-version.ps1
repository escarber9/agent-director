$ErrorActionPreference = 'Continue'
$raiz = Split-Path $PSScriptRoot -Parent
$pj = Join-Path $raiz 'plugins\agent-director\.claude-plugin\plugin.json'
$cl = Join-Path $raiz 'CHANGELOG.md'
$script:n = 0; $script:tot = 0
function Comprobar($nombre, $ok) {
  $script:tot++; if ($ok) { $script:n++ }
  "{0}: {1}" -f $nombre, $(if ($ok) { 'OK' } else { 'FALLA' })
}
# Un archivo "cuenta" (exige subir version) si el plugin lo usa instalado: todo lo de
# plugins/agent-director/ excepto README*.md.
function Test-ArchivoDelPlugin($ruta) {
  $r = $ruta -replace '[\\]', '/'
  $r -like 'plugins/agent-director/*' -and $r -notlike 'plugins/agent-director/README*.md'
}
function Test-CambioDelPlugin($archivos) {
  [bool]($archivos | Where-Object { $_ -and (Test-ArchivoDelPlugin $_) })
}
# Regla pura: si hay cambios del plugin, la version debe diferir de la de la ultima etiqueta.
function Test-VersionValida($archivos, $verActual, $verEtiqueta) {
  if (-not (Test-CambioDelPlugin $archivos)) { return $true }
  return ($verActual -ne $verEtiqueta)
}
# Regla pura: la version es la publicada o la que le sigue (x.y.z+1, x.y+1.0 o x+1.0.0), sin saltos.
function Test-VersionSiguiente($verActual, $verEtiqueta) {
  $v = [version]$verEtiqueta
  $validas = @("$v", "$($v.Major).$($v.Minor).$($v.Build + 1)", "$($v.Major).$($v.Minor + 1).0", "$($v.Major + 1).0.0")
  return ($validas -contains $verActual)
}
Comprobar 'siguiente a la publicada: pasa' ((Test-VersionSiguiente '0.3.1' '0.3.0') -and (Test-VersionSiguiente '0.4.0' '0.3.2') -and (Test-VersionSiguiente '1.0.0' '0.3.0'))
Comprobar 'salto de version: falla' (-not ((Test-VersionSiguiente '0.5.1' '0.3.0') -or (Test-VersionSiguiente '0.3.2' '0.3.0') -or (Test-VersionSiguiente '0.4.1' '0.3.0')))
Comprobar 'solo README/.github/pruebas: pasa sin subir version' (Test-VersionValida @('plugins/agent-director/README.md', 'plugins/agent-director/README.es.md', '.github/ISSUE_TEMPLATE/bug_report.yml', 'pruebas/x.ps1', 'CLAUDE.md') '0.3.0' '0.3.0')
Comprobar 'cambio en hooks sin subir version: falla' (-not (Test-VersionValida @('plugins/agent-director/hooks/a.ps1') '0.3.0' '0.3.0'))
Comprobar 'cambio en agents sin subir version: falla' (-not (Test-VersionValida @('plugins/agent-director/agents/implementer.md') '0.3.0' '0.3.0'))
Comprobar 'cambio en hooks con version nueva: pasa' (Test-VersionValida @('plugins/agent-director/hooks/a.ps1') '0.3.1' '0.3.0')
Comprobar 'sin cambios: pasa' (Test-VersionValida @() '0.3.0' '0.3.0')

$ver = $null
try { $ver = (Get-Content $pj -Raw -Encoding UTF8 | ConvertFrom-Json).version } catch { Write-Verbose "ignorado (best effort): $_" }
Comprobar 'plugin.json parsea' ($null -ne $ver)
Comprobar 'version con formato x.y.z' ([bool]($ver -match '^\d+\.\d+\.\d+$'))
$texto = ''
if (Test-Path $cl) { $texto = Get-Content $cl -Raw -Encoding UTF8 }
Comprobar 'CHANGELOG tiene la entrada de la version' ($ver -and $texto.Contains("## [$ver]"))
# Contra la ultima etiqueta (si no hay git o etiquetas, se omite).
$etiqueta = $null; $cambios = @()
try {
  Push-Location $raiz
  $etiqueta = (git describe --tags --abbrev=0 2>$null)
  if ($LASTEXITCODE -ne 0) { $etiqueta = $null }
  if ($etiqueta) { $cambios = @(git diff --name-only $etiqueta 2>$null) }
} catch { Write-Verbose "ignorado (best effort): $_" } finally { Pop-Location }
if ($etiqueta) {
  Comprobar "version subida si el plugin cambio desde $etiqueta" (Test-VersionValida $cambios $ver ($etiqueta -replace '^v', ''))
  Comprobar "version sin saltos desde $etiqueta" (Test-VersionSiguiente $ver ($etiqueta -replace '^v', ''))
}
$mp = $null
try { $mp = Get-Content (Join-Path $raiz '.claude-plugin\marketplace.json') -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Write-Verbose "ignorado (best effort): $_" }
Comprobar 'marketplace.json parsea' ($null -ne $mp)
"RESULTADO: $script:n/$script:tot"
if ($script:n -ne $script:tot) { exit 1 }
