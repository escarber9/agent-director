$ErrorActionPreference = 'Continue'
$env:AUDIT_IDIOMA = 'es'   # los textos que se comparan son los en espanol (la PC de pruebas puede estar en otro idioma)
$plug = Join-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'plugins') 'agent-director'
$hook = Join-Path $plug 'hooks\no-reanudar.ps1'
$script:n = 0; $script:tot = 0
function T($nombre, $json, $esperado) {
  $null = ($json | powershell -NoProfile -ExecutionPolicy Bypass -File $hook)
  $code = $LASTEXITCODE
  $script:tot++; $ok = ($code -eq $esperado); if ($ok) { $script:n++ }
  "{0}: {1} (exit {2})" -f $nombre, $(if ($ok) { 'OK' } else { 'FALLA' }), $code
}
function J($tool, $to) { @{ tool_name = $tool; tool_input = @{ to = $to; message = 'x' } } | ConvertTo-Json -Compress }
T 'id de agente' (J 'SendMessage' 'a851f4fcc431fc248') 2
T 'local_abc' (J 'SendMessage' 'local_abc') 0
T 'nombre normal' (J 'SendMessage' 'revisor') 0
T 'otra herramienta' (J 'Agent' 'a851f4fcc431fc248') 0
T 'JSON vacio' '' 0
T 'JSON invalido' '{no es json' 0
$env:AUDIT_GUARDIA = '0'
T 'AUDIT_GUARDIA=0 permite reanudar' (J 'SendMessage' 'a851f4fcc431fc248') 0
Remove-Item Env:AUDIT_GUARDIA
$err = ((J 'SendMessage' 'a851f4fcc431fc248') | powershell -NoProfile -ExecutionPolicy Bypass -File $hook 2>&1) -join ''
$script:tot++; $okM = ($err -match 'audit_guardia' -and $err -match 'AUDIT_GUARDIA' -and $err -notmatch 'CLAUDE\.md'); if ($okM) { $script:n++ }
"mensaje menciona la opcion: $(if ($okM) { 'OK' } else { 'FALLA' })"
# stderr en UTF-8: se miran los bytes crudos (o acentuada = C3 B3)
$psi = New-Object Diagnostics.ProcessStartInfo 'powershell', "-NoProfile -ExecutionPolicy Bypass -File `"$hook`""
$psi.UseShellExecute = $false; $psi.RedirectStandardInput = $true; $psi.RedirectStandardError = $true; $psi.CreateNoWindow = $true
$p = [Diagnostics.Process]::Start($psi)
$p.StandardInput.Write((J 'SendMessage' 'a851f4fcc431fc248')); $p.StandardInput.Close()
$ms = New-Object IO.MemoryStream; $p.StandardError.BaseStream.CopyTo($ms); $p.WaitForExit()
$hex = [BitConverter]::ToString($ms.ToArray())
$script:tot++; $okU = ($hex.Contains('6F-70-63-69-C3-B3-6E') -and -not $hex.StartsWith('EF-BB-BF')); if ($okU) { $script:n++ }
"stderr en UTF-8: $(if ($okU) { 'OK' } else { 'FALLA' })"
"RESULTADO: $script:n/$script:tot"
