# Los README deben nombrar lo que trae el plugin (opciones, agentes, skills, hooks y variables),
# coincidir entre idiomas y no tener enlaces rotos. Este archivo es solo ASCII.
$ErrorActionPreference = 'Stop'
$raiz = Split-Path $PSScriptRoot -Parent
$plugin = Join-Path $raiz 'plugins\agent-director'
$script:n = 0; $script:tot = 0
function Comprobar($nombre, $fallos) {
  $script:tot++
  $f = @($fallos | Where-Object { $_ })
  if ($f.Count -eq 0) { $script:n++; "${nombre}: OK" }
  else { "${nombre}: FALLA"; $f | ForEach-Object { "  - $_" } }
}
function Get-Texto($ruta) { [IO.File]::ReadAllText($ruta, [Text.Encoding]::UTF8) }

# Variables internas, solo para que las pruebas redirijan o simulen el entorno: no se documentan.
$internas = @(
  'AUDIT_CLAUDE_DIR',  # carpeta de configuracion falsa (comun.ps1)
  'AUDIT_CULTURA',     # fuerza el idioma del sistema (comun.ps1)
  'AUDIT_TOAST_LOG',   # escribe el toast en un archivo en vez de mostrarlo (auditoria.ps1)
  'DIRECTOR_ARCHIVO'   # ruta de la regla de director (director.ps1)
)
$rxVar = '\b(?:AUDIT|GUARDIA|DIRECTOR)_[A-Z0-9_]*[A-Z0-9]\b'

# ---- Reglas puras ----
# Palabra completa: AUDIT_BUSQUEDA no vale por AUDIT_BUSQUEDA_MIN
function Test-Nombra([string]$texto, [string]$palabra) {
  $texto -cmatch ('(?<![\w-])' + [regex]::Escape($palabra) + '(?![\w-])')
}
function Get-Variables([string]$texto) {
  @([regex]::Matches($texto, $rxVar) | ForEach-Object { $_.Value } | Sort-Object -Unique)
}
function Get-Estructura([string]$texto) {
  $sinCodigo = [regex]::Replace($texto, '(?ms)^```.*?^```', '')
  $r = [ordered]@{}
  foreach ($nivel in 1..4) { $r["titulos de nivel $nivel"] = [regex]::Matches($sinCodigo, "(?m)^#{$nivel} ").Count }
  $r['filas de tabla'] = [regex]::Matches($sinCodigo, '(?m)^\s*\|').Count
  $r['puntos de lista'] = [regex]::Matches($sinCodigo, '(?m)^\s*(?:[-*+]|\d+\.) ').Count
  return $r
}
function Get-UrlPegadas([string]$texto) {
  @([regex]::Matches($texto, 'https?://[^\s()<>\[\]"''`]*?https?://[^\s)]*') | ForEach-Object { $_.Value })
}
function Get-EnlacesRelativos([string]$texto) {
  @([regex]::Matches($texto, '\]\(([^)\s]+)\)') | ForEach-Object { $_.Groups[1].Value } |
    Where-Object { $_ -notmatch '^([a-z]+:|#)' })
}

Comprobar 'palabra completa' @(
  if (Test-Nombra 'usa AUDIT_BUSQUEDA_MIN' 'AUDIT_BUSQUEDA') { 'AUDIT_BUSQUEDA_MIN vale por AUDIT_BUSQUEDA' }
  if (-not (Test-Nombra 'usa `AUDIT_BUSQUEDA=0`' 'AUDIT_BUSQUEDA')) { 'no ve AUDIT_BUSQUEDA=0' }
)
Comprobar 'detecta URL pegadas y no la insignia' @(
  if (@(Get-UrlPegadas 'https://a.test/xhttps://a.test/x').Count -ne 1) { 'no ve dos URL pegadas' }
  if (@(Get-UrlPegadas '[![CI](https://a.test/b.svg)](https://a.test/c)').Count -ne 0) { 'marca una insignia' }
)

# ---- Lo que trae el plugin ----
$opciones = @((Get-Texto (Join-Path $plugin '.claude-plugin\plugin.json') | ConvertFrom-Json).userConfig.PSObject.Properties.Name)
$agentes = @(Get-ChildItem (Join-Path $plugin 'agents') -Filter *.md | ForEach-Object {
    if ((Get-Texto $_.FullName) -match '(?m)^name:\s*(\S+)') { "agent-director:$($Matches[1])" }
  })
$skills = @(Get-ChildItem (Join-Path $plugin 'skills') -Directory | ForEach-Object { "agent-director:$($_.Name)" })
$scripts = @([regex]::Matches((Get-Texto (Join-Path $plugin 'hooks\hooks.json')), '[\w-]+\.ps1') | ForEach-Object { $_.Value } | Sort-Object -Unique)
$fuentes = @(Get-ChildItem (Join-Path $plugin 'hooks') -Filter *.ps1) + @(Get-Item (Join-Path $plugin 'hooks\register.tsx'))
$variables = Get-Variables (($fuentes | ForEach-Object { Get-Texto $_.FullName }) -join "`n")
$publicas = @($variables | Where-Object { $internas -notcontains $_ })
Comprobar 'se leyo el contenido del plugin' @(
  if (-not ($opciones -and $agentes -and $skills -and $scripts -and $publicas)) { 'alguna lista del plugin salio vacia' }
)

$pares = @('', 'plugins\agent-director\')
$nombres = @($pares | ForEach-Object { "${_}README.md"; "${_}README.es.md" })

foreach ($readme in @('README.md', 'README.es.md')) {
  $t = Get-Texto (Join-Path $raiz $readme)
  $grupos = [ordered]@{ 'opcion de userConfig' = $opciones; 'agente' = $agentes; 'skill' = $skills; 'script de hooks.json' = $scripts; 'variable' = $publicas }
  foreach ($g in $grupos.Keys) {
    Comprobar "$readme nombra cada $g" @($grupos[$g] | Where-Object { -not (Test-Nombra $t $_) } | ForEach-Object { "falta $g '$_' en $readme" })
  }
  Comprobar "$readme no nombra variables inexistentes" @(Get-Variables $t | Where-Object { $variables -cnotcontains $_ } |
      ForEach-Object { "$readme nombra '$_', que no existe en el codigo" })
}

foreach ($readme in $nombres) {
  $ruta = Join-Path $raiz $readme
  $t = Get-Texto $ruta
  $dichas = @([regex]::Matches($t, '(\d+) userConfig options') | ForEach-Object { [int]$_.Groups[1].Value })
  Comprobar "$readme dice el numero de opciones" @(
    if (-not $dichas) { "falta 'N userConfig options' en $readme" }
    $dichas | Where-Object { $_ -ne $opciones.Count } | ForEach-Object { "$readme dice $_ userConfig options y son $($opciones.Count)" }
  )
  Comprobar "$readme sin URL pegadas" @(Get-UrlPegadas $t | ForEach-Object { "URL pegadas en ${readme}: $_" })
  Comprobar "$readme sin enlaces relativos rotos" @(Get-EnlacesRelativos $t |
      Where-Object { -not (Test-Path (Join-Path (Split-Path $ruta -Parent) ($_ -replace '#.*$', ''))) } |
      ForEach-Object { "enlace roto en ${readme}: $_" })
}

foreach ($dir in $pares) {
  $en = Get-Estructura (Get-Texto (Join-Path $raiz "${dir}README.md"))
  $es = Get-Estructura (Get-Texto (Join-Path $raiz "${dir}README.es.md"))
  Comprobar "${dir}README.md y ${dir}README.es.md con la misma estructura" @($en.Keys | Where-Object { $en[$_] -ne $es[$_] } |
      ForEach-Object { "${_}: $($en[$_]) en ${dir}README.md y $($es[$_]) en ${dir}README.es.md" })
}

"RESULTADO: $script:n/$script:tot"
if ($script:n -ne $script:tot) { exit 1 }
