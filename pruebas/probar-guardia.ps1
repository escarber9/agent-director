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
# --- git push en otras formas (debe preguntar) ---
function P($nombre, $cmd, $tool = 'Bash', $esperado = 'ask') { T $nombre $tool @{ command = $cmd } $false $esperado }
function N($nombre, $cmd, $tool = 'Bash') { P $nombre $cmd $tool 'none' }
$git = 'C:\Program Files\Git\cmd\git.exe'
P 'push en otra linea' "git add .`ngit push"
P 'push en otra linea CRLF' "git add .`r`ngit push" 'PowerShell'
P 'push en if PowerShell' 'if ($?) { git push }' 'PowerShell'
P 'push en subshell' '(cd x && git push)'
P 'push con punto y coma' 'git push;'
P 'push a tee' 'git push|tee log'
P 'push redirigido' 'git push>log'
P 'git.exe entrecomillado' "& `"$git`" push" 'PowerShell'
P '/usr/bin/git' '/usr/bin/git push'
P 'variable delante' 'X=1 git push'
P 'if then' 'if true; then git push; fi'
P '--git-dir d' 'git --git-dir d push'
P '--work-tree d' 'git --work-tree d push'
P '-C $(pwd)' 'git -C $(pwd) push'
P '-C ${DIR}' 'git -C ${DIR} push'
P 'bash -c' 'bash -c "git push"'
P 'sh -c' "sh -c 'git push'"
P 'powershell -Command' 'powershell -Command "git push"' 'PowerShell'
P 'pwsh -c' 'pwsh -c "git push"'
P 'cmd /c' 'cmd /c git push' 'PowerShell'
P 'cmd /c entrecomillado' 'cmd /c "git push"' 'PowerShell'
P 'eval' 'eval "git push"'
P 'continuacion bash' "git \`n  push"
P 'continuacion PowerShell' "git ```r`n  push" 'PowerShell'
P 'sustitucion entre comillas' 'echo "$(git push)"'
P 'heredoc a bash' "bash <<'EOF'`ngit push`nEOF"
P 'here-string a iex' "@'`ngit push`n'@ | iex" 'PowerShell'
P 'echo a sh' 'echo "git push" | sh'
P 'comilla en comentario' "# don't`ngit push"
P 'comilla escapada' 'echo \"; git push'
P 'ruta PowerShell terminada en barra' 'cd "C:\x\"; git push' 'PowerShell'
P 'comilla sin cerrar' 'echo "a; git push'
P 'redireccion 2>&1 antes de push' 'git 2>&1 push'
P 'Start-Process con lista' "Start-Process git -ArgumentList 'push','origin'" 'PowerShell'
P 'asignacion pegada' '$r=git push' 'PowerShell'
P 'asignacion con espacios' '$r = git push' 'PowerShell'
P 'Start-Process con texto' "Start-Process git -ArgumentList 'push origin'" 'PowerShell'
P 'Start-Process con @()' "Start-Process git -ArgumentList @('push')" 'PowerShell'
P 'acento grave entre comillas' 'echo "`git push`"'
N 'acento grave escapado' 'echo "\`git push\`"'
N 'Start-Process git status' "Start-Process git -ArgumentList 'status'" 'PowerShell'
N 'commit con ; git push en mensaje' 'git commit -m "x; git push ahora"'
N 'commit multilinea entrecomillado' "git commit -m `"titulo`ngit push`n`""
N 'commit multilinea comillas simples' "git commit -m 'titulo`ngit push'" 'PowerShell'
N 'commit heredoc' "git commit -m `"`$(cat <<'EOF'`ngit push`nEOF`n)`""
N 'commit -F heredoc' "git commit -F - <<'EOF'`ngit push`nEOF"
N 'commit here-string' "git commit -m @'`ngit push`n'@" 'PowerShell'
N 'stash push' 'git stash push'
N 'config push.default' 'git config push.default simple'
N 'comentario con git push' "ls # luego git push"
T 'subagente push en otra linea' 'Bash' @{ command = "git add .`ngit push" } $true 'ask'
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
# --- archivos temporales: no cuentan para el limite ---
# carpetas temporales ficticias (las hereda el proceso del hook), para no depender de las de esta PC
$prevTemp = $env:TEMP; $prevTmp = $env:TMP; $prevClaude = $env:CLAUDE_CODE_TMPDIR
$tmp = Join-Path $PSScriptRoot 'zz-tmp\Temp'; $tmpClaude = Join-Path $PSScriptRoot 'zz-tmp\claude-tmp'
[void](New-Item -ItemType Directory -Force $tmp)
$env:TEMP = $tmp; $env:TMP = $tmp; $env:CLAUDE_CODE_TMPDIR = $tmpClaude
function W($nombre, $ruta, $esperado) { T $nombre 'Write' @{ file_path = $ruta; content = $l12 } $false $esperado }
function S($nombre, $cmd, $esperado) { T $nombre 'PowerShell' @{ command = $cmd } $false $esperado }
W 'Write en temporal' "$tmp\x.py" 'none'
W 'Write en temporal con mayusculas' "$($tmp.ToUpper())\x.py" 'none'
W 'Write en CLAUDE_CODE_TMPDIR' "$tmpClaude\x.py" 'none'
W 'Write en claude\scratchpad fuera de temporal' 'D:\z\claude\s\123\scratchpad\x.py' 'deny'
W 'Write en codigo normal' 'D:\j\x.py' 'deny'
W 'Write scratchpad sin claude' 'D:\j\scratchpad\x.py' 'deny'
W 'Write con .. que sale de temporal' "$tmp\..\..\x.py" 'deny'
W 'Write en carpeta hermana Temp2' "$($tmp)2\x.py" 'deny'
W 'Write relativo fuera de temporal' 'x.py' 'deny'
S 'shell largo a temporal sigue bloqueado' "Set-Content -Path '$tmp\x.py' -Value @'`n$l12`n'@" 'deny'
$o = @{ tool_name = 'Write'; tool_input = @{ file_path = 'x.py'; content = $l12 }; cwd = $tmp }
$out = ((($o | ConvertTo-Json -Depth 5 -Compress) | powershell -NoProfile -ExecutionPolicy Bypass -File $hook) -join '')
$script:tot++; if ($out -notmatch 'permissionDecision') { $script:n++; 'relativo con cwd temporal: OK' } else { 'relativo con cwd temporal: FALLA' }
W 'Write con $ % y acento en temporal' "$tmp\app\`$id%x``y.tsx" 'none'
W 'Write con comodin en temporal' "$tmp\a*.py" 'deny'
W 'Write con ~ no se expande' '~\x.py' 'deny'
T 'NotebookEdit en temporal' 'NotebookEdit' @{ notebook_path = "$tmp\x.ipynb"; new_source = $l12 } $false 'none'
# union dentro de temporal que apunta fuera (como un enlace al proyecto): no exime
$destino = Join-Path $PSScriptRoot 'zz-tmp\proyecto'; $union = Join-Path $tmp 'union'
[void](New-Item -ItemType Directory -Force $destino)
Set-Content (Join-Path $destino 'x.py') 'a'
[void](New-Item -ItemType Junction -Path $union -Target $destino)
W 'Write a traves de union' "$union\x.py" 'deny'
W 'Write archivo nuevo tras union' "$union\sub\y.py" 'deny'
# borrar solo la union (sin -Recurse no toca el destino)
[IO.Directory]::Delete($union)
$script:tot++; if (Test-Path (Join-Path $destino 'x.py')) { $script:n++; 'destino de la union intacto: OK' } else { 'destino de la union intacto: FALLA' }
$env:TEMP = 'D:\'; $env:TMP = 'D:\'
W 'temporal en raiz de disco no exime' 'D:\j\x.py' 'deny'
$env:TEMP = $prevTemp; $env:TMP = $prevTmp; $env:CLAUDE_CODE_TMPDIR = $prevClaude
Remove-Item -Recurse -Force (Join-Path $PSScriptRoot 'zz-tmp')
# entradas raras: el hook no se rompe ni bloquea
function Raro($nombre, $json) {
  $out = (($json | powershell -NoProfile -ExecutionPolicy Bypass -File $hook) -join '')
  $script:tot++; $ok = ($LASTEXITCODE -eq 0 -and -not $out)
  if ($ok) { $script:n++ }
  "{0}: {1}" -f $nombre, $(if ($ok) { 'OK' } else { 'FALLA' })
}
Raro 'JSON invalido' '{no es json'
Raro 'Bash sin tool_input' '{"tool_name":"Bash"}'
Raro 'Write sin tool_input' '{"tool_name":"Write"}'
# si las librerias no cargan (falta o error de sintaxis), git push sigue preguntando
$copia = Join-Path ([IO.Path]::GetTempPath()) ('guardia-' + [Guid]::NewGuid().ToString('N'))
$original = $hook
foreach ($caso in @(@('sin git-push.ps1', 'git-push.ps1', $false), @('git-push.ps1 con error de sintaxis', 'git-push.ps1', $true), @('sin comun.ps1', 'comun.ps1', $false))) {
  Copy-Item -Recurse (Join-Path $plug 'hooks') $copia
  $roto = Join-Path $copia $caso[1]
  if ($caso[2]) { Set-Content $roto 'function {' } else { Remove-Item $roto }
  $hook = Join-Path $copia 'guardia.ps1'
  T "$($caso[0]): git push" 'Bash' @{ command = 'git push' } $false 'ask'
  T "$($caso[0]): git push PowerShell" 'PowerShell' @{ command = 'git push' } $false 'ask'
  T "$($caso[0]): git status" 'Bash' @{ command = 'git status' } $false 'none'
  Raro "$($caso[0]): JSON invalido" '{git push'
  Remove-Item -Recurse -Force $copia
}
$hook = $original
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