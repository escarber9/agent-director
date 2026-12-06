$ErrorActionPreference = 'Continue'
$env:AUDIT_IDIOMA = 'es'   # los textos que se comparan son los en espanol (la PC de pruebas puede estar en otro idioma)
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$plug = Join-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'plugins') 'agent-director'
$hook = Join-Path $plug 'hooks\guardia.ps1'
$script:n = 0; $script:tot = 0
function T($nombre, $tool, $inp, $agent, $esperado) {
  $o = @{ tool_name = $tool; tool_input = $inp; cwd = $PSScriptRoot }
  if ($agent) { $o.agent_id = 'abc' }
  $out = ((($o | ConvertTo-Json -Depth 5 -Compress) | powershell -NoProfile -ExecutionPolicy Bypass -File $hook) -join '')
  $dec = if ($out -match '"permissionDecision":"(\w+)"') { $Matches[1] } else { 'none' }
  $script:tot++; $ok = ($dec -eq $esperado); if ($ok) { $script:n++ }
  "{0}: {1} (obtuvo {2})" -f $nombre, $(if ($ok) { 'OK' } else { 'FALLA' }), $dec
}
T 'git push' 'Bash' @{ command = 'git push' } $false 'ask'
T 'git -C push' 'Bash' @{ command = 'git -C C:\repo push origin main' } $false 'ask'
T 'PowerShell push' 'PowerShell' @{ command = 'git push origin main' } $false 'ask'
T 'git status' 'Bash' @{ command = 'git status' } $false 'none'
T 'commit con push en mensaje' 'Bash' @{ command = 'git commit -m "arreglo push"' } $false 'none'
T 'log --grep push' 'Bash' @{ command = 'git log --grep push' } $false 'none'
T 'git -C ruta con espacios push' 'Bash' @{ command = 'git -C "D:\x y" push' } $false 'ask'
T 'git -c x=y push' 'Bash' @{ command = 'git -c user.name=x push origin main' } $false 'ask'
T 'cd y push' 'Bash' @{ command = 'cd x && git push' } $false 'ask'
T 'lider computer-use' 'mcp__computer-use__screenshot' @{} $false 'deny'
T 'lider Claude_Browser' 'mcp__Claude_Browser__navigate' @{ url = 'x' } $false 'deny'
T 'lider claude-in-chrome' 'mcp__claude-in-chrome__navigate' @{ url = 'x' } $false 'deny'
T 'subagente computer-use' 'mcp__computer-use__screenshot' @{} $true 'none'
T 'lider Read' 'Read' @{ file_path = 'x' } $false 'none'
$l12 = (1..12 | ForEach-Object { "linea $_" }) -join "`n"
$l3 = "a`nb`nc"
T 'lider Write .gd 12 lineas' 'Write' @{ file_path = 'D:\j\x.gd'; content = $l12 } $false 'deny'
T 'lider Write .gd 3 lineas' 'Write' @{ file_path = 'D:\j\x.gd'; content = $l3 } $false 'none'
T 'lider Edit .py grande' 'Edit' @{ file_path = 'x.py'; old_string = 'a'; new_string = $l12 } $false 'deny'
T 'lider Edit .py chico' 'Edit' @{ file_path = 'x.py'; old_string = 'a'; new_string = $l3 } $false 'none'
T 'lider Edit borra 12 lineas' 'Edit' @{ file_path = 'x.js'; old_string = $l12; new_string = '' } $false 'deny'
T 'lider Write .md grande' 'Write' @{ file_path = 'PLAN.md'; content = $l12 } $false 'none'
T 'lider Edit json grande' 'Edit' @{ file_path = 'settings.json'; old_string = 'a'; new_string = $l12 } $false 'none'
T 'subagente Write .gd grande' 'Write' @{ file_path = 'x.gd'; content = $l12 } $true 'none'
T 'lider MultiEdit suma' 'MultiEdit' @{ file_path = 'x.ts'; edits = @(@{ old_string = 'a'; new_string = (1..6 -join "`n") }, @{ old_string = 'b'; new_string = (1..6 -join "`n") }) } $false 'deny'
T 'lider Write 10 lineas con salto final' 'Write' @{ file_path = 'x.gd'; content = ((1..10 -join "`n") + "`n") } $false 'none'
# --- escritura de codigo por shell ---
$h12 = "cat > x.py <<'EOF'`n" + $l12 + "`nEOF"
$h3 = "cat > x.py <<'EOF'`n" + $l3 + "`nEOF"
T 'lider Bash heredoc .py 12 lineas' 'Bash' @{ command = $h12 } $false 'deny'
T 'lider Bash heredoc .py 3 lineas' 'Bash' @{ command = $h3 } $false 'none'
T 'lider Bash heredoc .md 12 lineas' 'Bash' @{ command = ($h12 -replace 'x\.py', 'x.md') } $false 'none'
T 'subagente Bash heredoc .py 12 lineas' 'Bash' @{ command = $h12 } $true 'none'
T 'lider PowerShell here-string a .ps1' 'PowerShell' @{ command = "@'`n$l12`n'@ | Set-Content -Path x.ps1" } $false 'deny'
T 'lider PowerShell Set-Content inline multilinea' 'PowerShell' @{ command = "Set-Content x.py `"$l12`"" } $false 'deny'
T 'lider PowerShell Out-File .md grande' 'PowerShell' @{ command = "@'`n$l12`n'@ | Out-File x.md" } $false 'none'
T 'lider redireccion > .js chica' 'Bash' @{ command = "echo hola > x.js" } $false 'none'
T 'lider cp a .py' 'Bash' @{ command = 'cp a.py b.py' } $false 'none'
T 'lider MultiEdit chico' 'MultiEdit' @{ file_path = 'x.ts'; edits = @(@{ old_string = 'a'; new_string = 'b' }) } $false 'none'
# Copiar no cuenta lineas; el heredoc de un commit no es destino de escritura
$cm = "Copy-Item hooks\x.ps1 C:\repo\r\x.ps1; git commit -m `"`$(cat <<'EOF'`n$l12`nEOF`n)`""
T 'lider Copy-Item + commit heredoc largo' 'Bash' @{ command = $cm } $false 'none'
T 'lider git commit -m multilinea con > b.py' 'Bash' @{ command = "git commit -m `"a > b.py`n$l12`"" } $false 'none'
T 'lider Set-Content 12 lineas a .py' 'PowerShell' @{ command = "Set-Content x.py -Value @'`n$l12`n'@" } $false 'deny'
T 'lider Set-Content y commit heredoc largo (no se mezclan)' 'Bash' @{ command = "Set-Content x.py 'a'; git commit -m `"`$(cat <<'EOF'`n$l12`nEOF`n)`"" } $false 'none'
T 'lider tee-algo no es tee' 'Bash' @{ command = "tee-algo x.py <<'EOF'`n$l12`nEOF" } $false 'none'
# mensajes: mencionan la opcion y no CLAUDE.md
function M($nombre, $tool, $inp, $debe) {
  $o = @{ tool_name = $tool; tool_input = $inp; cwd = $PSScriptRoot }
  $out = ((($o | ConvertTo-Json -Depth 5 -Compress) | powershell -NoProfile -ExecutionPolicy Bypass -File $hook) -join '')
  $script:tot++; $ok = ($out -match 'audit_guardia' -and $out -match 'AUDIT_GUARDIA' -and $out -notmatch 'CLAUDE\.md' -and $out -match 'plugin agent-director')
  if ($ok) { $script:n++ }
  "{0}: {1}" -f $nombre, $(if ($ok) { 'OK' } else { 'FALLA' })
}
M 'mensaje pantalla' 'mcp__computer-use__screenshot' @{}
M 'mensaje escritura' 'Write' @{ file_path = 'x.gd'; content = $l12 }
$env:AUDIT_GUARDIA = '0'
T 'guardia=0 pantalla' 'mcp__computer-use__screenshot' @{} $false 'none'
T 'guardia=0 Write grande' 'Write' @{ file_path = 'x.gd'; content = $l12 } $false 'none'
T 'guardia=0 heredoc grande' 'Bash' @{ command = $h12 } $false 'none'
T 'guardia=0 git push sigue' 'Bash' @{ command = 'git push' } $false 'ask'
$env:AUDIT_GUARDIA = $null
$env:CLAUDE_PLUGIN_OPTION_AUDIT_GUARDIA = '0'
T 'opcion plugin 0 pantalla' 'mcp__computer-use__screenshot' @{} $false 'none'
$env:CLAUDE_PLUGIN_OPTION_AUDIT_GUARDIA = '1'
$env:AUDIT_GUARDIA = '0'
T 'opcion plugin 1 manda sobre variable' 'mcp__computer-use__screenshot' @{} $false 'deny'
$env:AUDIT_GUARDIA = $null
$env:CLAUDE_PLUGIN_OPTION_AUDIT_GUARDIA = $null
$env:AUDIT_MAX_LINEAS = '2'
T 'AUDIT_MAX_LINEAS=2 Write 3 lineas' 'Write' @{ file_path = 'x.gd'; content = $l3 } $false 'deny'
Remove-Item Env:AUDIT_MAX_LINEAS
"RESULTADO: $script:n/$script:tot"