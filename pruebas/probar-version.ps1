$ErrorActionPreference = 'Continue'
$raiz = Split-Path $PSScriptRoot -Parent
$pj = Join-Path $raiz 'plugins\agent-director\.claude-plugin\plugin.json'
$cl = Join-Path $raiz 'CHANGELOG.md'
$script:n = 0; $script:tot = 0
function Comprobar($nombre, $ok) {
  $script:tot++; if ($ok) { $script:n++ }
  "{0}: {1}" -f $nombre, $(if ($ok) { 'OK' } else { 'FALLA' })
}
$ver = $null
try { $ver = (Get-Content $pj -Raw -Encoding UTF8 | ConvertFrom-Json).version } catch { Write-Verbose "ignorado (best effort): $_" }
Comprobar 'plugin.json parsea' ($null -ne $ver)
Comprobar 'version con formato x.y.z' ([bool]($ver -match '^\d+\.\d+\.\d+$'))
$texto = ''
if (Test-Path $cl) { $texto = Get-Content $cl -Raw -Encoding UTF8 }
Comprobar 'CHANGELOG tiene la entrada de la version' ($ver -and $texto.Contains("## [$ver]"))
$mp = $null
try { $mp = Get-Content (Join-Path $raiz '.claude-plugin\marketplace.json') -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Write-Verbose "ignorado (best effort): $_" }
Comprobar 'marketplace.json parsea' ($null -ne $mp)
"RESULTADO: $script:n/$script:tot"
if ($script:n -ne $script:tot) { exit 1 }
