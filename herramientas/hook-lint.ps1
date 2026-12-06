# Hook PostToolUse (Edit|Write|MultiEdit): lint del .ps1 editado. exit 2 + stderr si falla.
$entrada = [Console]::In.ReadToEnd()
$ruta = $null
try { $ruta = ($entrada | ConvertFrom-Json).tool_input.file_path } catch { Write-Verbose "ignorado (best effort): $_" }
if (-not $ruta -or $ruta -notmatch '\.ps1$' -or -not (Test-Path -LiteralPath $ruta)) { exit 0 }
$salida = @(& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'lint.ps1') -Ruta $ruta)
if ($LASTEXITCODE -ne 0) {
  [Console]::Error.WriteLine((@($salida | Select-Object -First 15) -join "`n"))
  exit 2
}
exit 0
