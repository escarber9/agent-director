$ErrorActionPreference = 'Continue'
$env:AUDIT_IDIOMA = 'es'   # los textos que se comparan son los en espanol (la PC de pruebas puede estar en otro idioma)
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$OutputEncoding = New-Object Text.UTF8Encoding $false
$plug = Join-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'plugins') 'flujo-director'
$hook = Join-Path $plug 'hooks\alarma-lectura.ps1'
$base = Join-Path ([IO.Path]::GetTempPath()) 'probar-alarma'
if (Test-Path $base) { Remove-Item $base -Recurse -Force }
New-Item -ItemType Directory $base | Out-Null
$acc = Join-Path $base 'carpeta áé'; New-Item -ItemType Directory $acc | Out-Null
$grande = Join-Path $base 'archivo_grande.py'; [IO.File]::WriteAllText($grande, ('x' * 30000))
$chico = Join-Path $base 'chico.py'; [IO.File]::WriteAllText($chico, 'x')
$grandeAcc = Join-Path $acc 'grande ñ.py'; [IO.File]::WriteAllText($grandeAcc, ('x' * 30000))
$env:AUDIT_REGISTRO = Join-Path $base 'aud/registro.jsonl'
$script:n = 0; $script:tot = 0
function T($nombre, $tool, $inp, $agent, $esperaBloqueo) {
  $o = @{ tool_name = $tool; tool_input = $inp; cwd = $base }
  if ($agent) { $o.agent_id = 'abc' }
  $json = $o | ConvertTo-Json -Depth 5 -Compress
  $tmp = Join-Path $base 'in.json'
  [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding $false))
  $out = ((Get-Content -LiteralPath $tmp -Raw -Encoding UTF8) | powershell -NoProfile -ExecutionPolicy Bypass -File $hook) -join ''
  $bloq = ($out -match '"permissionDecision":"deny"')
  $script:tot++; $ok = ($bloq -eq $esperaBloqueo); if ($ok) { $script:n++ }
  "{0}: {1} (bloqueo={2})" -f $nombre, $(if ($ok) { 'OK' } else { 'FALLA' }), $bloq
  if ($bloq -and $out -notmatch '\[HOOK-BLOQUEO\]') { 'FALTA marcador'; $script:n-- }
}
T 'Read grande completo' 'Read' @{ file_path = $grande } $false $true
T 'Read grande con limit 100' 'Read' @{ file_path = $grande; limit = 100 } $false $false
T 'Read grande con pages (PDF)' 'Read' @{ file_path = $grande; pages = '1-3' } $false $false
T 'Read chico' 'Read' @{ file_path = $chico } $false $false
T 'Read grande subagente' 'Read' @{ file_path = $grande } $true $false
T 'cat grande' 'Bash' @{ command = 'cat archivo_grande.py' } $false $true
T 'cat grande con head' 'Bash' @{ command = 'cat archivo_grande.py | head -20' } $false $false
T 'git commit -m "fix type" grande' 'Bash' @{ command = 'git commit -m "fix type" archivo_grande.py' } $false $false
T 'Get-Content "grande"' 'PowerShell' @{ command = 'Get-Content "archivo_grande.py"' } $false $true
T 'cat x | tee y' 'Bash' @{ command = 'cat archivo_grande.py | tee y.txt' } $false $true
T 'Read ruta con acentos' 'Read' @{ file_path = $grandeAcc } $false $true
T 'cat ruta con acentos' 'Bash' @{ command = 'cat "carpeta áé/grande ñ.py"' } $false $true
$env:AUDIT_LECTURA_KB = '40'
T 'AUDIT_LECTURA_KB=40: Read 30 KB permitido' 'Read' @{ file_path = $grande } $false $false
Remove-Item Env:AUDIT_LECTURA_KB
$env:AUDIT_LECTURA_LINEAS = '50'
T 'AUDIT_LECTURA_LINEAS=50: Read limit 100 bloqueado' 'Read' @{ file_path = $grande; limit = 100 } $false $true
Remove-Item Env:AUDIT_LECTURA_LINEAS
$env:AUDIT_LECTURA_KB = '0'
T 'AUDIT_LECTURA_KB=0 apaga el bloqueo' 'Read' @{ file_path = $grande } $false $false
Remove-Item Env:AUDIT_LECTURA_KB
$msg = ((@{ tool_name = 'Read'; tool_input = @{ file_path = $grande }; cwd = $base } | ConvertTo-Json -Compress) | powershell -NoProfile -ExecutionPolicy Bypass -File $hook) -join ''
$script:tot++; $okMsg = ($msg -match 'AUDIT_LECTURA_KB' -and $msg -match 'plugin flujo-director' -and $msg -notmatch 'CLAUDE\.md'); if ($okMsg) { $script:n++ }
"mensaje menciona la variable y no CLAUDE.md: $(if ($okMsg) { 'OK' } else { 'FALLA' })"
foreach ($mal in @('{no es json', '', '[1,2')) {
  $null = ($mal | powershell -NoProfile -ExecutionPolicy Bypass -File $hook); $code = $LASTEXITCODE
  $script:tot++; if ($code -eq 0) { $script:n++ }
  "JSON malformado '$mal': $(if ($code -eq 0) { 'OK' } else { 'FALLA' }) (exit $code)"
}
$script:tot++; $okLog = (Test-Path (Join-Path $base "aud/lectura-log.txt")) -and -not (Test-Path (Join-Path $plug "hooks/lectura-log.txt")); if ($okLog) { $script:n++ }
"log en carpeta auditoria (no en el plugin): $(if ($okLog) { 'OK' } else { 'FALLA' })"
"RESULTADO: $script:n/$script:tot"
