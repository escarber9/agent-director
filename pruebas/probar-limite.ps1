$ErrorActionPreference = 'Continue'
$env:AUDIT_IDIOMA = 'es'   # los textos que se comparan son los en espanol (la PC de pruebas puede estar en otro idioma)
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$plug = Join-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'plugins') 'agent-director'
$hook = Join-Path $plug 'hooks\limite.ps1'
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('limite-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null
$arch = Join-Path $tmp 'limite.json'
$env:AUDIT_LIMITE = $arch
$env:AUDIT_CLAUDE_DIR = $tmp
Remove-Item Env:AUDIT_LIMITE_PAUSA, Env:AUDIT_LIMITE_VIGENCIA_MIN, Env:CLAUDE_PLUGIN_OPTION_AUDIT_LIMITE_PAUSA -ErrorAction SilentlyContinue
$script:n = 0; $script:tot = 0
$nowMs = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
$futuro = [DateTimeOffset]::UtcNow.AddHours(2).ToString('o')
function Set-Limite($pct, $ts, $rei) {
  @{ pct = $pct; ts = $ts; reinicio = $rei } | ConvertTo-Json -Compress | Set-Content -LiteralPath $arch -Encoding UTF8
}
function T($nombre, $tool, $inp, $esperado, $contiene) {
  $o = @{ tool_name = $tool; tool_input = $inp; cwd = $PSScriptRoot }
  $out = ((($o | ConvertTo-Json -Depth 5 -Compress) | powershell -NoProfile -ExecutionPolicy Bypass -File $hook) -join '')
  $dec = if ($out -match '"permissionDecision":"(\w+)"') { $Matches[1] } else { 'none' }
  $script:tot++; $ok = ($dec -eq $esperado)
  if ($ok -and $contiene) { $ok = $out.Contains($contiene) }
  if ($ok) { $script:n++ }
  "{0}: {1} (obtuvo {2})" -f $nombre, $(if ($ok) { 'OK' } else { 'FALLA' }), $dec
}
$ls = @{ command = 'ls' }
Set-Limite 95 $nowMs $futuro
T 'bloquea Bash ls al 95%' 'Bash' $ls 'deny' '95%'
T 'bloquea Read otro archivo' 'Read' @{ file_path = 'D:\x\main.py' } 'deny'
T 'bloquea Agent' 'Agent' @{ prompt = 'x' } 'deny'
$hora = ([DateTimeOffset]::Parse($futuro)).LocalDateTime.ToString('HH:mm')
T 'mensaje incluye hora de reinicio' 'Bash' $ls 'deny' "Se reinicia a las $hora"
T 'mensaje sugiere tarea programada' 'Bash' $ls 'deny' 'tarea programada'
T 'permite Write PLAN.md' 'Write' @{ file_path = 'D:\p\PLAN.md'; content = 'x' } 'none'
T 'permite Edit PROGRESO.md' 'Edit' @{ file_path = 'D:\p\PROGRESO.md'; old_string = 'a'; new_string = 'b' } 'none'
T 'bloquea Write otro .md' 'Write' @{ file_path = 'D:\p\README.md'; content = 'x' } 'deny'
T 'permite git add; git commit' 'Bash' @{ command = 'git add -A; git commit -m x' } 'none'
T 'permite git status && git diff' 'PowerShell' @{ command = 'git status && git diff' } 'none'
T 'permite commit con heredoc' 'Bash' @{ command = "git commit -m `"`$(cat <<'EOF'`nmensaje`nEOF`n)`"" } 'none'
T 'permite commit con comillas simples y $(x)' 'Bash' @{ command = "git commit -m 'texto con `$(x)'" } 'none'
T 'bloquea $() dentro de comillas dobles' 'Bash' @{ command = 'git commit -m "$(rm -rf x)"' } 'deny'
T 'bloquea acento grave dentro de comillas dobles' 'Bash' @{ command = 'git commit -m "`cmd`"' } 'deny'
T 'bloquea heredoc con comando tras la marca' 'Bash' @{ command = "git commit -m `"`$(cat <<'EOF'; rm -rf x`ncuerpo`nEOF`n)`"" } 'deny'
T 'bloquea heredoc sin comillas' 'Bash' @{ command = "git commit -m `"`$(cat <<EOF`n`$(rm -rf x)`nEOF`n)`"" } 'deny'
T 'bloquea heredoc con cola tras el cierre' 'Bash' @{ command = "git commit -m `"`$(cat <<'EOF'`ncuerpo`nEOF`n; rm -rf x`nEOF`n)`"" } 'deny'
T 'bloquea git diff --output' 'Bash' @{ command = 'git diff --output=x.txt' } 'deny'
T 'bloquea git -c' 'Bash' @{ command = 'git -c core.pager=x status' } 'deny'
T 'bloquea commit; rm -rf' 'Bash' @{ command = 'git commit -m x; rm -rf y' } 'deny'
T 'bloquea git commit con tuberia' 'Bash' @{ command = 'git status | sh' } 'deny'
T 'bloquea git push' 'Bash' @{ command = 'git push' } 'deny'
T 'permite Skill guardar-progreso' 'Skill' @{ skill = 'agent-director:guardar-progreso' } 'none'
T 'bloquea otra Skill' 'Skill' @{ skill = 'simplify' } 'deny'
Set-Limite 80 $nowMs $futuro
T 'por debajo (80%) no bloquea' 'Bash' $ls 'none'
Set-Limite 70 $nowMs $futuro
$env:AUDIT_LIMITE_PAUSA = '60'
T 'umbral 60 con 70% bloquea' 'Bash' $ls 'deny'
$env:AUDIT_LIMITE_PAUSA = '0'
Set-Limite 99 $nowMs $futuro
T 'AUDIT_LIMITE_PAUSA=0 no bloquea' 'Bash' $ls 'none'
Remove-Item Env:AUDIT_LIMITE_PAUSA
$env:CLAUDE_PLUGIN_OPTION_AUDIT_LIMITE_PAUSA = '99'
Set-Limite 95 $nowMs $futuro
T 'userConfig 99 con 95% no bloquea' 'Bash' $ls 'none'
Remove-Item Env:CLAUDE_PLUGIN_OPTION_AUDIT_LIMITE_PAUSA
Set-Limite 95 ($nowMs - 20 * 60000) $futuro
T 'ts viejo no bloquea' 'Bash' $ls 'none'
Set-Limite 95 $nowMs ([DateTimeOffset]::UtcNow.AddMinutes(-5).ToString('o'))
T 'reinicio pasado no bloquea' 'Bash' $ls 'none'
Set-Limite 95 $nowMs $null
T 'sin reinicio bloquea sin hora' 'Bash' $ls 'deny'
'{ esto no es json' | Set-Content -LiteralPath $arch
T 'JSON malo no bloquea' 'Bash' $ls 'none'
Remove-Item -LiteralPath $arch
T 'archivo ausente no bloquea' 'Bash' $ls 'none'
Remove-Item Env:AUDIT_LIMITE, Env:AUDIT_CLAUDE_DIR
Remove-Item -Recurse -Force $tmp
"RESULTADO: $script:n/$script:tot"
