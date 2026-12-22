$ErrorActionPreference = 'Continue'
$env:AUDIT_IDIOMA = 'es'   # los textos que se comparan son los en espanol (la PC de pruebas puede estar en otro idioma)
$plug = Join-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'plugins') 'agent-director'
$hook = Join-Path $plug 'hooks\director.ps1'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$script:n = 0; $script:tot = 0
function Comprobar($nombre, $ok) {
  $script:tot++; if ($ok) { $script:n++ }
  "{0}: {1}" -f $nombre, $(if ($ok) { 'OK' } else { 'FALLA' })
}
function Ejecutar($opt, $archivo) {
  $env:CLAUDE_PLUGIN_OPTION_DIRECTOR_AUTO = $opt
  $env:DIRECTOR_ARCHIVO = $archivo
  $s = (powershell -NoProfile -ExecutionPolicy Bypass -File $hook) -join "`n"
  return @{ salida = $s; code = $LASTEXITCODE }
}
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('director-' + [guid]::NewGuid().ToString('N') + '.md')
[IO.File]::WriteAllText($tmp, "Regla de prueba: delegar en el tester. Acci$([char]0xF3)n.", (New-Object Text.UTF8Encoding $false))
try {
  $r = Ejecutar '' $tmp
  $j = $null
  try { $j = $r.salida | ConvertFrom-Json } catch { Write-Verbose "ignorado: $_" }
  Comprobar 'emite JSON valido' ($null -ne $j -and $r.code -eq 0)
  Comprobar 'evento SessionStart' ($j.hookSpecificOutput.hookEventName -eq 'SessionStart')
  Comprobar 'lleva el texto del archivo' ($j.hookSpecificOutput.additionalContext -like "Regla de prueba*Acci$([char]0xF3)n.")
  $r = Ejecutar '1' $tmp
  Comprobar 'opcion 1 emite' ($r.salida -ne '' -and $r.code -eq 0)
  $r = Ejecutar '0' $tmp
  Comprobar 'opcion 0 no emite' ($r.salida -eq '' -and $r.code -eq 0)
  $r = Ejecutar '' (Join-Path $tmp 'no-existe.md')
  Comprobar 'archivo ausente: sin salida y exit 0' ($r.salida -eq '' -and $r.code -eq 0)
  $r = Ejecutar '' ''
  $j = $null
  try { $j = $r.salida | ConvertFrom-Json } catch { Write-Verbose "ignorado: $_" }
  Comprobar 'director.md real del plugin menciona los 5 agentes' ($j.hookSpecificOutput.additionalContext -match 'implementer' -and $j.hookSpecificOutput.additionalContext -match 'reviewer' -and $j.hookSpecificOutput.additionalContext -match 'tester' -and $j.hookSpecificOutput.additionalContext -match 'Explore' -and $j.hookSpecificOutput.additionalContext -match 'agent-director:operator')
  $lineas = @(Get-Content -LiteralPath (Join-Path $plug 'director.md') -Encoding UTF8).Count
  Comprobar 'director.md tiene 15 lineas o menos' ($lineas -le 15)
}
finally {
  Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
  Remove-Item Env:CLAUDE_PLUGIN_OPTION_DIRECTOR_AUTO -ErrorAction SilentlyContinue
  Remove-Item Env:DIRECTOR_ARCHIVO -ErrorAction SilentlyContinue
}
"RESULTADO: $script:n/$script:tot"
