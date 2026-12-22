$ErrorActionPreference = 'Continue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
# Idioma de los mensajes: la opcion (audit_idioma / AUDIT_IDIOMA) manda; sin ella, el idioma del sistema (AUDIT_CULTURA lo fuerza en pruebas).
$plug = Join-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'plugins') 'agent-director'
$hooks = Join-Path $plug 'hooks'
$base = Join-Path ([IO.Path]::GetTempPath()) ('probar-idioma-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $base | Out-Null
$script:n = 0; $script:tot = 0
function Check($nombre, $ok) {
  $script:tot++; if ($ok) { $script:n++ }
  "{0}: {1}" -f $nombre, $(if ($ok) { 'OK' } else { 'FALLA' })
}
# Fija el entorno de idioma: $opt = AUDIT_IDIOMA, $cult = AUDIT_CULTURA, $ui = CLAUDE_PLUGIN_OPTION_AUDIT_IDIOMA ('' = sin definir)
function Set-Idioma($opt, $cult, $ui) {
  foreach ($par in @(@('AUDIT_IDIOMA', $opt), @('AUDIT_CULTURA', $cult), @('CLAUDE_PLUGIN_OPTION_AUDIT_IDIOMA', $ui))) {
    if ($par[1]) { Set-Item -Path ('Env:' + $par[0]) -Value $par[1] } else { Remove-Item -Path ('Env:' + $par[0]) -ErrorAction SilentlyContinue }
  }
}
function Invoke-Hook($nombre, $json) {
  $o = ($json | powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $hooks $nombre) 2>&1) -join "`n"
  return $o
}
$wGrande = @{ tool_name = 'Write'; tool_input = @{ file_path = 'D:\j\x.gd'; content = ((1..12 | ForEach-Object { "linea $_" }) -join "`n") } } | ConvertTo-Json -Depth 5 -Compress
function Test-Guardia($opt, $cult, $ui) {
  Set-Idioma $opt $cult $ui
  return (Invoke-Hook 'guardia.ps1' $wGrande)
}
$en = 'Delegated to implementer'; $es = 'Se delega a implementer'
$o = Test-Guardia 'en' '' ''; Check 'guardia: AUDIT_IDIOMA=en da ingles' ($o.Contains($en) -and -not $o.Contains($es))
$o = Test-Guardia 'es' '' ''; Check 'guardia: AUDIT_IDIOMA=es da espanol' ($o.Contains($es) -and -not $o.Contains($en))
$o = Test-Guardia '' 'en' ''; Check 'guardia: sin opcion y cultura en -> ingles' ($o.Contains($en))
$o = Test-Guardia '' 'es' ''; Check 'guardia: sin opcion y cultura es -> espanol' ($o.Contains($es))
$o = Test-Guardia '' 'fr' ''; Check 'guardia: sin opcion y cultura fr -> ingles' ($o.Contains($en))
$o = Test-Guardia 'es' 'en' ''; Check 'guardia: la opcion gana a la cultura (es)' ($o.Contains($es))
$o = Test-Guardia 'auto' 'en' ''; Check 'guardia: valor auto usa la cultura' ($o.Contains($en))
$o = Test-Guardia 'es' '' 'en'; Check 'guardia: userConfig gana a la variable' ($o.Contains($en))
$o = Test-Guardia 'xx' 'es' ''; Check 'guardia: valor invalido usa la cultura' ($o.Contains($es))
$o = Test-Guardia 'en' '' ''; Check 'guardia en: razon en ingles y conserva marcador' ($o.Contains('[HOOK-BLOQUEO]') -and $o.Contains('agent-director plugin rule') -and $o.Contains('AUDIT_MAX_LINEAS'))

$push = @{ tool_name = 'Bash'; tool_input = @{ command = 'git push' } } | ConvertTo-Json -Compress
Set-Idioma 'en' '' ''; $o = Invoke-Hook 'guardia.ps1' $push; Check 'guardia en: git push pide aprobacion en ingles' ($o.Contains('requires your approval'))
Set-Idioma 'es' '' ''; $o = Invoke-Hook 'guardia.ps1' $push; Check 'guardia es: git push en espanol' ($o.Contains('requiere tu aprobaci'))
$pant = @{ tool_name = 'mcp__computer-use__screenshot'; tool_input = @{} } | ConvertTo-Json -Compress
Set-Idioma 'en' '' ''; $o = Invoke-Hook 'guardia.ps1' $pant; Check 'guardia en: pantalla bloqueada en ingles' ($o.Contains('screen control') -and $o.Contains('only used by the operator'))
Set-Idioma 'es' '' ''; $o = Invoke-Hook 'guardia.ps1' $pant; Check 'guardia es: pantalla bloqueada en espanol' ($o.Contains('pantalla') -and $o.Contains('solo los usa el agente operator'))

# alarma-lectura
$grande = Join-Path $base 'grande.py'; [IO.File]::WriteAllText($grande, ('x' * 30000))
$env:AUDIT_REGISTRO = Join-Path $base 'aud\registro.jsonl'
$rd = @{ tool_name = 'Read'; tool_input = @{ file_path = $grande }; cwd = $base } | ConvertTo-Json -Compress
Set-Idioma 'en' '' ''; $o = Invoke-Hook 'alarma-lectura.ps1' $rd; Check 'lectura en: bloqueo en ingles' ($o.Contains('Read blocked') -and $o.Contains('Ask the Explore agent'))
Set-Idioma 'es' '' ''; $o = Invoke-Hook 'alarma-lectura.ps1' $rd; Check 'lectura es: bloqueo en espanol' ($o.Contains('Lectura bloqueada') -and $o.Contains('Pídele al agente Explore'))

# no-reanudar (stderr)
$nr = @{ tool_name = 'SendMessage'; tool_input = @{ to = 'a851f4fcc431fc248'; message = 'x' } } | ConvertTo-Json -Compress
Set-Idioma 'en' '' ''; $o = Invoke-Hook 'no-reanudar.ps1' $nr; Check 'no-reanudar en: ingles' ($o.Contains('do not resume agents') -and $o.Contains('audit_guardia'))
Set-Idioma 'es' '' ''; $o = Invoke-Hook 'no-reanudar.ps1' $nr; Check 'no-reanudar es: espanol' ($o.Contains('no reanudar agentes'))

# limite
$lim = Join-Path $base 'limite.json'
$env:AUDIT_LIMITE = $lim; $env:AUDIT_CLAUDE_DIR = $base
@{ pct = 95; ts = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds(); reinicio = [DateTimeOffset]::UtcNow.AddHours(2).ToString('o') } | ConvertTo-Json -Compress | Set-Content -LiteralPath $lim -Encoding UTF8
$ls = @{ tool_name = 'Bash'; tool_input = @{ command = 'ls' } } | ConvertTo-Json -Compress
Set-Idioma 'en' '' ''; $o = Invoke-Hook 'limite.ps1' $ls; Check 'limite en: ingles' ($o.Contains('5-hour limit at 95%') -and $o.Contains('It resets at') -and $o.Contains('scheduled task'))
Set-Idioma 'es' '' ''; $o = Invoke-Hook 'limite.ps1' $ls; Check 'limite es: espanol' ($o.Contains('mite de 5 h al 95%') -and $o.Contains('Se reinicia a las') -and $o.Contains('tarea programada'))
Remove-Item -LiteralPath $lim   # sin pausa para las pruebas del auditor

# director: archivo segun idioma y respaldo si falta uno
$dir = Join-Path $hooks 'director.ps1'
Remove-Item Env:DIRECTOR_ARCHIVO -ErrorAction SilentlyContinue
Set-Idioma 'en' '' ''; $o = (powershell -NoProfile -ExecutionPolicy Bypass -File $dir) -join "`n"; Check 'director en: director.en.md' ($o.Contains('Director workflow'))
Set-Idioma 'es' '' ''; $o = (powershell -NoProfile -ExecutionPolicy Bypass -File $dir) -join "`n"; Check 'director es: director.md' ($o.Contains('Flujo director'))
Set-Idioma '' 'en' ''; $o = (powershell -NoProfile -ExecutionPolicy Bypass -File $dir) -join "`n"; Check 'director: cultura en sin opcion' ($o.Contains('Director workflow'))
$copia = Join-Path $base 'plug'; New-Item -ItemType Directory (Join-Path $copia 'hooks') | Out-Null
Copy-Item (Join-Path $hooks '*.ps1') (Join-Path $copia 'hooks')
Copy-Item (Join-Path $plug 'director.md') $copia
Set-Idioma 'en' '' ''; $o = (powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $copia 'hooks\director.ps1')) -join "`n"
Check 'director en sin director.en.md usa director.md' ($o.Contains('Flujo director'))
$e = [IO.File]::ReadAllText((Join-Path $plug 'director.en.md')); $s = [IO.File]::ReadAllText((Join-Path $plug 'director.md'))
Check 'director.en.md y director.md tienen las mismas lineas' ((@($e -split "`n" | Where-Object { $_.Trim() }).Count) -eq (@($s -split "`n" | Where-Object { $_.Trim() }).Count))

# auditoria (informe, razon del bloqueo y razones "Without")
$env:AUDIT_REGISTRO = Join-Path $base 'reg.jsonl'; $env:AUDIT_NO_TOAST = '1'; $env:AUDIT_ESPERA_MS = '0'
Remove-Item Env:AUDIT_RESPALDO, Env:AUDIT_REPO_RESPALDO -ErrorAction SilentlyContinue
$repo = Join-Path $base 'repo'; New-Item -ItemType Directory $repo | Out-Null
git -C $repo init -q; Set-Content (Join-Path $repo 'a.txt') 'a'; git -C $repo add -A; git -C $repo -c user.name=t -c user.email=t@t commit -q -m init
Set-Content (Join-Path $repo 'x.py') 'print(1)'
function J($o) { $o | ConvertTo-Json -Depth 12 -Compress }
$hace1h = (Get-Date).ToUniversalTime().AddHours(-1).ToString('o')
$tr = @(
  (J @{ type = 'user'; isSidechain = $false; timestamp = $hace1h; message = @{ role = 'user'; content = 'x' } }),
  (J @{ type = 'assistant'; isSidechain = $false; message = @{ role = 'assistant'; content = @(@{ type = 'tool_use'; id = 't'; name = 'Agent'; input = @{ subagent_type = 'implementer'; prompt = 'x' } }) } }),
  (J @{ type = 'assistant'; isSidechain = $false; message = @{ role = 'assistant'; content = @(@{ type = 'tool_use'; id = 't2'; name = 'Write'; input = @{ file_path = 'x.py' } }) } })
)
$tp = Join-Path $base 't.jsonl'; [IO.File]::WriteAllLines($tp, [string[]]$tr)
function Invoke-AuditoriaPrueba($extra) {
  $o = @{ transcript_path = $tp; cwd = $repo; stop_hook_active = $false; session_id = [guid]::NewGuid().ToString('N') }
  foreach ($k in $extra.Keys) { $o[$k] = $extra[$k] }
  return ((J $o) | powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $hooks 'auditoria.ps1')) -join "`n"
}
Set-Idioma 'en' '' ''; $o = Invoke-AuditoriaPrueba @{}
$j = $null; try { $j = $o | ConvertFrom-Json } catch { Write-Verbose "ignorado: $_" }
Check 'auditoria en: informe en ingles' ($j.systemMessage -match 'Audit \(hook, not AI\)' -and $j.systemMessage -match 'implementer used' -and $j.systemMessage -match 'tester NOT used \(code changed\)' -and $j.systemMessage -notmatch 'Auditor[ií]a')
Check 'auditoria en: razon del bloqueo en ingles' ($j.decision -eq 'block' -and $j.reason -match 'Auditor: missing tester, reviewer, commit' -and $j.reason -match 'Without <step>: <reason>')
$u = ([IO.File]::ReadAllLines($env:AUDIT_REGISTRO) | Select-Object -Last 1) | ConvertFrom-Json
Check 'auditoria en: el registro lleva el motivo en ingles' ((($u.pasos | Where-Object paso -eq 'tester').motivo) -eq 'unused' -and (($u.pasos | Where-Object paso -eq 'commit').motivo) -eq '1 files without commit')
Set-Idioma 'es' '' ''; $o = Invoke-AuditoriaPrueba @{}
$j = $null; try { $j = $o | ConvertFrom-Json } catch { Write-Verbose "ignorado: $_" }
Check 'auditoria es: informe y razon en espanol' ($j.systemMessage -match 'implementer usado' -and $j.systemMessage -match 'tester NO usado' -and $j.reason -match 'Auditor: falta tester, reviewer, commit')
Set-Idioma '' 'en' ''; $o = Invoke-AuditoriaPrueba @{}
Check 'auditoria: cultura en sin opcion -> ingles' ($o -match 'implementer used')
Set-Idioma 'en' '' ''
$o = Invoke-AuditoriaPrueba @{ last_assistant_message = "Done.`nWithout tester: minimal change`nWithout reviewer: minimal change`nSin commit: lo hace el usuario" }
Check 'auditoria en: acepta "Without <paso>:" y "Sin <paso>:" como razon' ($o -match 'per the director: minimal change' -and $o -notmatch '"decision"')
$o = Invoke-AuditoriaPrueba @{ last_assistant_message = "Without tester: <reason>`nWithout reviewer: <reason>`nWithout commit: <reason>" }
Check 'auditoria en: <reason> literal no cuenta como razon' ($o -match '"decision":"block"')

Set-Idioma '' '' ''
Remove-Item Env:AUDIT_REGISTRO, Env:AUDIT_LIMITE, Env:AUDIT_CLAUDE_DIR, Env:AUDIT_NO_TOAST, Env:AUDIT_ESPERA_MS -ErrorAction SilentlyContinue
Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
"RESULTADO: $script:n/$script:tot"
if ($script:n -ne $script:tot) { exit 1 }
