# Hook Stop: corre pruebas\probar-*.ps1 y el lint completo. exit 2 + resumen en stderr si algo falla.
$entrada = [Console]::In.ReadToEnd()
$activo = $false
try { $activo = [bool](($entrada | ConvertFrom-Json).stop_hook_active) } catch { Write-Verbose "ignorado (best effort): $_" }
if ($activo) { exit 0 }
$raiz = Split-Path $PSScriptRoot -Parent
$fallos = @()
foreach ($f in Get-ChildItem (Join-Path $raiz 'pruebas') -Filter 'probar-*.ps1') {
  $o = @(& powershell -NoProfile -ExecutionPolicy Bypass -File $f.FullName 2>&1)
  if ($LASTEXITCODE -ne 0) {
    $fallos += "PRUEBA $($f.Name): " + ((@($o | Select-Object -Last 3) | ForEach-Object { "$_" }) -join ' | ')
  }
}
$o = @(& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'lint.ps1'))
if ($LASTEXITCODE -ne 0) { $fallos += "LINT: " + ((@($o | Select-Object -First 8)) -join ' | ') }
if ($fallos.Count -gt 0) {
  [Console]::Error.WriteLine(($fallos -join "`n"))
  exit 2
}
exit 0
