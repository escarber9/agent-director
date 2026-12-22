$ErrorActionPreference = 'Stop'
$env:AUDIT_IDIOMA = 'es'   # los textos que se comparan son los en espanol (la PC de pruebas puede estar en otro idioma)
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$plug = Join-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'plugins') 'agent-director'
$hook = Join-Path $plug 'hooks\auditoria.ps1'
$base = Join-Path ([IO.Path]::GetTempPath()) 'probar-auditoria'
$env:AUDIT_ESPERA_MS = '0'   # sin esperas por last_assistant_message salvo en las pruebas que lo piden
if (Test-Path $base) { Remove-Item $base -Recurse -Force }
New-Item -ItemType Directory $base | Out-Null
$env:AUDIT_NO_TOAST = '1'
$env:AUDIT_REGISTRO = Join-Path $base 'reg-general.jsonl'

function J($o) { $o | ConvertTo-Json -Depth 12 -Compress }
function U($txt, $ts) { $o = @{ type='user'; isSidechain=$false; message=@{ role='user'; content=$txt } }; if ($ts) { $o.timestamp = $ts }; J $o }
function UR($txt) { J @{ type='user'; isSidechain=$false; message=@{ role='user'; content=@(@{ tool_use_id='x'; type='tool_result'; content=$txt }) } } }
function A($name, $inp) { J @{ type='assistant'; isSidechain=$false; message=@{ role='assistant'; content=@(@{ type='tool_use'; id='t'; name=$name; input=$inp }) } } }
function Ag($s) { A 'Agent' @{ subagent_type=$s; prompt='x' } }

$env:AUDIT_LIMITE = Join-Path $base 'limite.json'   # aislado del limite real
function Run($lineas, $cwd, $extra, $subs) {
    $p = Join-Path $base ([guid]::NewGuid().ToString('N') + '.jsonl')
    [IO.File]::WriteAllLines($p, [string[]]$lineas)
    if ($subs) {
        $sd = Join-Path ($p -replace '\.jsonl$', '') 'subagents'
        New-Item -ItemType Directory $sd -Force | Out-Null
        foreach ($k in $subs.Keys) {
            [IO.File]::WriteAllText((Join-Path $sd "agent-$k.meta.json"), (J @{ agentType='x'; toolUseId=$k }))
            [IO.File]::WriteAllLines((Join-Path $sd "agent-$k.jsonl"), [string[]]@($subs[$k]))
        }
    }
    $o = @{ transcript_path=$p; cwd=$cwd; stop_hook_active=$false; session_id=[guid]::NewGuid().ToString('N') }
    if ($extra) { foreach ($k in $extra.Keys) { $o[$k] = $extra[$k] } }
    $out = (J $o) | powershell -NoProfile -ExecutionPolicy Bypass -File $hook
    return @{ out = ($out -join "`n"); code = $LASTEXITCODE }
}

# repos temporales
$limpio = Join-Path $base 'limpio'; $sucio = Join-Path $base 'sucio'
foreach ($d in $limpio, $sucio) { New-Item -ItemType Directory $d | Out-Null; git -C $d init -q; Set-Content (Join-Path $d 'a.txt') 'a'; git -C $d add -A; git -C $d -c user.name=t -c user.email=t@t commit -q -m init }
Set-Content (Join-Path $sucio 'b.txt') 'b'; Set-Content (Join-Path $sucio 'c.txt') 'c'

$res = @()
function Check($n, $ok) { $script:res += [pscustomobject]@{ caso=$n; ok=[bool]$ok }; "{0}: {1}" -f $n, $(if ($ok) { 'OK' } else { 'FALLA' }) }

$r = Run @((U 'hola'), (Ag 'Explore')) $limpio
Check 'a sin trabajo' (($r.out -eq '') -and $r.code -eq 0)

$r = Run @((U 'haz algo'), (Ag 'Explore'), (Ag 'implementer'), (Ag 'tester'), (Ag 'reviewer')) $limpio
$ok = ($r.out -match 'Explore usado') -and ($r.out -match 'implementer usado') -and ($r.out -match 'tester usado') -and ($r.out -match 'reviewer usado') -and ($r.out -match 'Sin cambios pendientes') -and ($r.out -notmatch 'NO usado')
Check 'b todo usado' $ok

$r = Run @((U 'haz algo'), (Ag 'implementer')) $limpio
# CAMBIADO (c): antes esperaba "reviewer NO usado"; con la nueva logica solo se avisa si cambio codigo (limpio no tiene cambios) y los no usados no se listan.
Check 'c sin reviewer, sin codigo' (($r.out -notmatch 'NO usado') -and ($r.out -match 'implementer usado'))

$r = Run @((U 'edita'), (A 'Edit' @{ file_path='b.txt' }), (A 'Edit' @{ file_path='c.txt' })) $sucio
Check 'd git sucio' ($r.out -match '2 archivos sin commit')

function URE($txt) { J @{ type='user'; isSidechain=$false; message=@{ role='user'; content=@(@{ tool_use_id='x'; type='tool_result'; is_error=$true; content=$txt }) } } }
$env:AUDIT_REPO_RESPALDO = $limpio
$r = Run @((U 'edita'), (A 'Write' @{ file_path='a.txt' }), (URE '[HOOK-BLOQUEO] Bloqueado por la regla del CLAUDE.md: pesa 500 KB')) $limpio
Check 'e bloqueo' ($r.out -match '1 acción\(es\) bloqueada\(s\) por hooks')
$r = Run @((U 'edita'), (A 'Write' @{ file_path='a.txt' }), (UR 'texto que menciona [HOOK-BLOQUEO] sin ser error')) $limpio
Check 'e2 marcador sin is_error no cuenta' ($r.out -notmatch 'bloqueada')

$r = Run @((U 'edita'), (A 'Edit' @{})) $limpio @{ agent_id='abc' }
Check 'f agent_id' (($r.out -eq '') -and $r.code -eq 0)

$o = (J @{ transcript_path='D:\no\existe.jsonl'; cwd=$limpio }) | powershell -NoProfile -ExecutionPolicy Bypass -File $hook
Check 'g inexistente' ((-not $o) -and $LASTEXITCODE -eq 0)

$r = Run @((U 'turno viejo'), (Ag 'Explore'), (Ag 'reviewer'), (A 'Edit' @{}), (U 'turno nuevo'), (Ag 'implementer')) $limpio
# CAMBIADO (h): antes esperaba "Explore NO usado" y "reviewer NO usado"; ahora los no usados no se listan: se verifica que Explore/reviewer del turno viejo no aparezcan.
Check 'h turno anterior no cuenta' (($r.out -notmatch 'Explore') -and ($r.out -notmatch 'reviewer') -and ($r.out -match 'implementer usado'))

# --- respaldo y proyecto ---
$cd = Join-Path $base 'cfg'; $rd = Join-Path $base 'resp'
foreach ($x in $cd, $rd) { foreach ($sub in 'agents','hooks','skills\s1') { New-Item -ItemType Directory (Join-Path $x $sub) -Force | Out-Null } 
  Set-Content (Join-Path $x 'CLAUDE.md') 'c'; Set-Content (Join-Path $x 'settings.json') 's'; Set-Content (Join-Path $x 'agents\a.md') 'a'; Set-Content (Join-Path $x 'hooks\h.ps1') 'h'; Set-Content (Join-Path $x 'skills\s1\SKILL.md') 'k' }
$env:AUDIT_CLAUDE_DIR = $cd; $env:AUDIT_RESPALDO = $rd
$trab = @((U 'x'), (Ag 'implementer'))
$r = Run $trab $limpio
Check 'i respaldo igual' ($r.out -match 'Respaldo de configuración al día')
Set-Content (Join-Path $cd 'agents\a.md') 'cambiado'
$r = Run $trab $limpio
Check 'j respaldo distinto' ($r.out -match 'Respaldo desactualizado: a\.md')
$cod = Join-Path $base 'cod'; New-Item -ItemType Directory $cod | Out-Null; Set-Content (Join-Path $cod 'x.py') 'print(1)'
$r = Run $trab $cod
Check 'k proyecto sin linter' ($r.out -match 'Proyecto sin linter/hook de pruebas')
New-Item -ItemType Directory (Join-Path $cod '.claude') | Out-Null
Set-Content (Join-Path $cod '.claude\settings.json') '{"hooks":{"PostToolUse":[],"Stop":[]}}'
$r = Run $trab $cod
Check 'l proyecto con linter' ($r.out -match 'Linter y hook de pruebas configurados')
$r = Run $trab $limpio
Check 'm sin codigo sin linea' (($r.out -notmatch 'Proyecto sin linter') -and ($r.out -notmatch 'Linter y hook'))
# respaldo sin commit
$sinc = Join-Path $base 'respsucio'; New-Item -ItemType Directory $sinc | Out-Null; git -C $sinc init -q; Set-Content (Join-Path $sinc 'a.txt') 'a'; git -C $sinc add -A; git -C $sinc -c user.name=t -c user.email=t@t commit -q -m init
Set-Content (Join-Path $sinc 'n.txt') 'n'
$env:AUDIT_REPO_RESPALDO = $sinc
$r = Run $trab $limpio
Check 'm2 respaldo sin commit' ($r.out -match 'Respaldo sin commit en ')
$env:AUDIT_REPO_RESPALDO = $limpio
$r = Run $trab $limpio
Check 'm3 respaldo con commit sin aviso' ($r.out -notmatch 'Respaldo sin commit')
# cwd con barras y barra final
$rep = Split-Path $PSScriptRoot -Parent; $raiz = Split-Path $rep -Parent
$respPrev = $env:AUDIT_RESPALDO; $env:AUDIT_RESPALDO = $rep
$r = Run $trab ($raiz + '/')
$env:AUDIT_RESPALDO = $respPrev
Check 'm4 cwd con barra final no evalua proyecto' (($r.out -notmatch 'Proyecto sin linter') -and ($r.out -notmatch 'Linter y hook'))
# solo .venv\x.py
$vd = Join-Path $base 'venvsolo'; New-Item -ItemType Directory (Join-Path $vd '.venv') -Force | Out-Null; Set-Content (Join-Path $vd '.venv\x.py') 'print(1)'
$r = Run $trab $vd
Check 'm5 solo .venv sin aviso de proyecto' (($r.out -notmatch 'Proyecto sin linter') -and ($r.out -notmatch 'Linter y hook'))
# carpeta de usuario no se evalua
$r = Run $trab $env:USERPROFILE
Check 'm6 carpeta de usuario no evalua' (($r.out -notmatch 'Proyecto sin linter') -and ($r.out -notmatch 'Linter y hook'))
Remove-Item Env:AUDIT_CLAUDE_DIR, Env:AUDIT_RESPALDO
function AU($tok) { J @{ type='assistant'; isSidechain=$false; message=@{ role='assistant'; content=@(@{ type='text'; text='ok' }); usage=@{ input_tokens=10; cache_read_input_tokens=($tok-20); cache_creation_input_tokens=10; output_tokens=5 } } } }
$r = Run @((U 'hola'), (Ag 'Explore'), (AU 250000)) $limpio
Check 'n sin trabajo ctx grande: sin aviso (lo da el panel)' ($r.out -eq '')
$r = Run @((U 'hola'), (Ag 'Explore'), (AU 50000)) $limpio
Check 'o sin trabajo ctx chico' ($r.out -eq '')
$r = Run @((U 'x'), (Ag 'implementer'), (AU 250000)) $limpio
Check 'p trabajo + ctx grande sin aviso de memoria' (($r.out -match 'implementer usado') -and ($r.out -notmatch 'Conversación larga'))
$r = Run @((U 'x'), (A 'Edit' @{file_path='a.gd'}), (A 'Edit' @{file_path='b.gd'}), (A 'Edit' @{file_path='c.gd'}), (A 'Edit' @{file_path='d.gd'}), (A 'Edit' @{file_path='e.gd'})) $limpio
Check 'q lider 5 Edit' ($r.out -match 'líder hizo 5 ediciones de código y 0 comandos')
$r = Run @((U 'x'), (A 'Edit' @{file_path='PLAN.md'}), (A 'Edit' @{file_path='DISENO.md'}), (A 'Write' @{file_path='PROGRESO.md'}), (A 'Edit' @{file_path='x.md'}), (A 'Edit' @{file_path='y.md'})) $limpio
Check 'q2 lider 5 Edit .md sin aviso' ($r.out -notmatch 'líder hizo')
$r = Run @((U 'x'), (A 'Edit' @{}), (A 'Edit' @{}), (A 'Edit' @{}), (A 'Bash' @{command='git status'}), (A 'PowerShell' @{command='  git commit -m x'})) $limpio
Check 'r lider 3 Edit + git sin aviso' ($r.out -notmatch 'líder hizo')
$ps6 = @((U 'x')); 1..6 | ForEach-Object { $ps6 += (A 'PowerShell' @{command='dir'}) }
$r = Run $ps6 $limpio
Check 's lider 6 PowerShell' ($r.out -match 'líder hizo 0 ediciones de código y 6 comandos')
# --- nueva logica: avisar solo lo que debio usarse ---
Set-Content (Join-Path $cd 'agents\a.md') 'a'
$env:AUDIT_CLAUDE_DIR = $cd; $env:AUDIT_RESPALDO = $rd
function NuevoRepo($n) { $d = Join-Path $base $n; New-Item -ItemType Directory $d | Out-Null; git -C $d init -q; Set-Content (Join-Path $d 'a.txt') 'a'; git -C $d add -A; git -C $d -c user.name=t -c user.email=t@t commit -q -m init; $d }
$hace1h = (Get-Date).ToUniversalTime().AddHours(-1).ToString('o')
$en1h = (Get-Date).ToUniversalTime().AddHours(1).ToString('o')
$impl = @((U 'x' $hace1h), (Ag 'implementer'))
$WX = A 'Write' @{ file_path='x.py' }

$d = NuevoRepo 'md'; Set-Content (Join-Path $d 'doc.md') 'x'; git -C $d add -A; git -C $d -c user.name=t -c user.email=t@t commit -q -m doc
$r = Run $impl $d
Check 't solo .md' (($r.out -notmatch 'NO usado') -and ($r.out -match '✅ Todo en orden'))

$d = NuevoRepo 'pysucio'; Set-Content (Join-Path $d 'x.py') 'print(1)'
$r = Run ($impl + $WX) $d
Check 'u .py sin commit sin tester/reviewer' (($r.out -match '❌ tester NO usado \(se cambió código\)') -and ($r.out -match '❌ reviewer NO usado \(se cambió código\)') -and ($r.out -notmatch 'Todo en orden'))
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), $WX, (Ag 'tester'), (Ag 'reviewer')) $d
Check 'v .py con tester y reviewer' (($r.out -notmatch 'NO usado') -and ($r.out -match 'tester usado') -and ($r.out -match 'reviewer usado'))

$d = NuevoRepo 'pycommit'; Set-Content (Join-Path $d 'x.py') 'print(1)'; git -C $d add -A; git -C $d -c user.name=t -c user.email=t@t commit -q -m py
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), $WX, (Ag 'tester')) $d
Check 'w .py commiteado en el turno sin reviewer' (($r.out -match '❌ reviewer NO usado') -and ($r.out -notmatch 'tester NO usado'))
$r = Run @((U 'x' $en1h), (Ag 'implementer')) $d
Check 'x commit anterior al turno no cuenta' ($r.out -notmatch 'NO usado')

$r = Run @((U 'x'), (Ag 'implementer'), (A 'Read' @{}), (A 'Read' @{}), (A 'Grep' @{}), (A 'Read' @{}), (A 'Glob' @{}), (A 'Read' @{})) $limpio
Check 'y lider 6 lecturas sin Explore' ($r.out -match '⚠️ El líder leyó/buscó 6 veces directamente')
$r = Run @((U 'x'), (Ag 'Explore'), (Ag 'implementer'), (A 'Read' @{}), (A 'Read' @{}), (A 'Grep' @{}), (A 'Read' @{}), (A 'Glob' @{}), (A 'Read' @{})) $limpio
Check 'z 6 lecturas con Explore sin aviso' (($r.out -notmatch 'leyó/buscó') -and ($r.out -match 'Explore usado'))
# --- agentes en curso, razones, registro, notificacion ---
function AI($id, $name, $inp) { J @{ type='assistant'; isSidechain=$false; message=@{ role='assistant'; content=@(@{ type='tool_use'; id=$id; name=$name; input=$inp }) } } }
function URI($id, $txt) { J @{ type='user'; isSidechain=$false; message=@{ role='user'; content=@(@{ tool_use_id=$id; type='tool_result'; content=$txt }) } } }
function AT($txt) { J @{ type='assistant'; isSidechain=$false; message=@{ role='assistant'; content=@(@{ type='text'; text=$txt }) } } }
function NT($id, $st) { J @{ type='queue-operation'; operation='enqueue'; content="<task-notification>`n<task-id>a1</task-id>`n<tool-use-id>$id</tool-use-id>`n<status>$st</status>`n</task-notification>" } }
$lanza = @((U 'x' $hace1h), (AI 'toolu_1' 'Agent' @{ subagent_type='implementer'; description='hace algo'; prompt='x' }), (URI 'toolu_1' 'Async agent launched successfully. agentId: a1'), $WX)
$d = NuevoRepo 'pyasync'; Set-Content (Join-Path $d 'x.py') 'print(1)'

$r = Run $lanza $d
Check 'aa async sin notificacion: en curso, sin tester' (($r.out -match '⏳ En curso: 1 agente\(s\) trabajando \(implementer\)') -and ($r.out -notmatch 'tester') -and ($r.out -notmatch 'sin commit') -and ($r.out -notmatch 'Todo en orden'))
$r = Run ($lanza + (NT 'toolu_1' 'completed')) $d
Check 'ab async con task-notification: sin en curso' (($r.out -notmatch 'En curso') -and ($r.out -match '❌ tester NO usado'))
$r = Run ($lanza + (NT 'toolu_1' 'failed')) $d
Check 'ab2 async con notificacion failed: sin en curso' ($r.out -notmatch 'En curso')
$r = Run ($lanza + (NT 'toolu_otro' 'completed')) $d
Check 'ab3 notificacion de otro id no cuenta' ($r.out -match 'En curso: 1')

$sess = @((U 'x' $hace1h), (AI 'toolu_2' 'Agent' @{ subagent_type='implementer'; description='d'; prompt='x' }), (URI 'toolu_2' 'ok'), $WX,
    (U 'Another Claude session sent a message from agent foo: listo'),
    (U "<system-reminder>ctx</system-reminder>`n<task-notification>`n<status>completed</status></task-notification>"))
$r = Run $sess $d
Check 'ac mensajes automaticos no reinician la tarea' (($r.out -match 'implementer usado') -and ($r.out -match '❌ tester NO usado'))
$r = Run ($sess + (U 'mensaje real nuevo' $hace1h)) $d
Check 'ac2 mensaje real si reinicia' ($r.out -notmatch 'implementer')

$r = Run @((U 'x' $hace1h), (Ag 'implementer'), $WX, (AT "Listo.`n- **Sin tester:** solo diseño`nSin reviewer: nada que revisar")) $d
Check 'ad razon Sin tester/reviewer' (($r.out -match '⚠️ No se usó tester \(se cambió código\) — según el director: solo diseño') -and ($r.out -match '⚠️ No se usó reviewer \(se cambió código\) — según el director: nada que revisar'))
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), $WX, (AT 'sin razon aqui')) $d
Check 'ad2 sin razon queda igual' ($r.out -match '❌ tester NO usado \(se cambió código\)')

# registro
$regp = Join-Path $base 'regdir\registro.jsonl'
$env:AUDIT_REGISTRO = $regp
$null = Run $lanza $d @{ session_id='sess1' }
$null = Run @((U 'x' $hace1h), (Ag 'implementer'), (Ag 'tester'), (URE '[HOOK-BLOQUEO] razon de prueba')) $d @{ session_id='sess2' }
$null = Run @((U 'hola'), (Ag 'Explore')) $d @{ session_id='sess3' }
$regl = @([IO.File]::ReadAllLines($regp) | ForEach-Object { $_ | ConvertFrom-Json })
Check 'ae registro: 3 lineas validas' ($regl.Count -eq 3)
Check 'ae2 registro en_curso' (($regl[0].estado -eq 'en_curso') -and ($regl[0].session_id -eq 'sess1') -and ($regl[0].proyecto -eq 'pyasync') -and ($regl[0].agentes[0].estado -eq 'en_curso') -and ($regl[0].agentes[0].tipo -eq 'implementer') -and ($regl[0].archivos -contains 'x.py'))
Check 'ae3 registro terminado con bloqueo' (($regl[1].estado -eq 'terminado') -and ($regl[1].bloqueos[0] -eq 'razon de prueba') -and ($regl[1].lineas.Count -gt 0) -and ($regl[1].lineas[0] -notmatch 'Auditoría'))
Check 'ae4 registro sin_trabajo' (($regl[2].estado -eq 'sin_trabajo') -and ($regl[2].cwd -eq $d))
$fz = Join-Path $d 'PROGRESO.md'; Set-Content $fz "`n# Fase 3: panel`notra" -Encoding UTF8
$null = Run $lanza $d
$ult = ([IO.File]::ReadAllLines($regp) | Select-Object -Last 1) | ConvertFrom-Json
Check 'ae5 registro fase' ($ult.fase -eq '# Fase 3: panel')
Remove-Item $fz
# recorte a 2000 al pasar de 3000
[IO.File]::WriteAllLines($regp, [string[]](1..3001 | ForEach-Object { '{"n":' + $_ + '}' }))
$null = Run $lanza $d
Check 'ae6 registro recorta a 2000' (@([IO.File]::ReadAllLines($regp)).Count -eq 2000)
$env:AUDIT_REGISTRO = Join-Path $base 'reg-general.jsonl'

# notificacion
$tlog = Join-Path $base 'toast.log'; $env:AUDIT_TOAST_LOG = $tlog
$upReal = $env:USERPROFILE; $fakeUp = Join-Path $base 'fakeuser'; New-Item -ItemType Directory (Join-Path $fakeUp '.claude\auditoria') -Force | Out-Null
$env:USERPROFILE = $fakeUp
Remove-Item Env:AUDIT_NO_TOAST
$null = Run $lanza $d
Check 'af toast se muestra por defecto' (Test-Path $tlog)
Remove-Item $tlog -ErrorAction SilentlyContinue
$env:AUDIT_NO_TOAST = '1'
$null = Run $lanza $d
Check 'af2 AUDIT_NO_TOAST evita toast' (-not (Test-Path $tlog))
Remove-Item Env:AUDIT_NO_TOAST
Set-Content (Join-Path $fakeUp '.claude\auditoria\sin-notificacion') ''
$null = Run $lanza $d
Check 'af3 archivo sin-notificacion evita toast' (-not (Test-Path $tlog))
$env:USERPROFILE = $upReal; $env:AUDIT_NO_TOAST = '1'; Remove-Item Env:AUDIT_TOAST_LOG
Remove-Item Env:AUDIT_CLAUDE_DIR, Env:AUDIT_RESPALDO
# --- pasos estructurados, aviso al lider ---
$regp2 = Join-Path $base 'regpasos\registro.jsonl'; $env:AUDIT_REGISTRO = $regp2
function UltReg() { ([IO.File]::ReadAllLines($regp2) | Select-Object -Last 1) | ConvertFrom-Json }
function Est($r, $n) { ($r.pasos | Where-Object { $_.paso -eq $n }).estado }
$dp = NuevoRepo 'pasos'; Set-Content (Join-Path $dp 'x.py') 'print(1)'
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), $WX) $dp
$u = UltReg
Check 'pa1 pasos: 5 en orden' ((($u.pasos | ForEach-Object { $_.paso }) -join ',') -eq 'Explore,implementer,tester,reviewer,commit')
Check 'pa2 pasos: implementer ok, tester/reviewer/commit falta, Explore na' ((Est $u 'implementer') -eq 'ok' -and (Est $u 'tester') -eq 'falta' -and (Est $u 'reviewer') -eq 'falta' -and (Est $u 'commit') -eq 'falta' -and (Est $u 'Explore') -eq 'na')
$oj = $r.out | ConvertFrom-Json
Check 'pa3 bloquea con falta' (($oj.decision -eq 'block') -and ($oj.reason -match 'falta tester, reviewer, commit') -and ($oj.reason -match "Sin <paso>: <razón>") -and ($oj.systemMessage) -and ($u.avisado -eq $true))
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), $WX) $dp @{ stop_hook_active=$true }
$u = UltReg
Check 'pa4 stop_hook_active no bloquea' (($r.out -notmatch '"decision"') -and ($u.avisado -eq $false) -and ((Est $u 'tester') -eq 'falta'))
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), $WX, (AT "Listo.`nSin tester: solo diseño`nSin reviewer: nada que revisar`nSin commit: lo hace el director")) $dp
$u = UltReg
Check 'pa5 solo omitidos no bloquea, con motivo' (($r.out -notmatch '"decision"') -and ($u.avisado -eq $false) -and ((Est $u 'tester') -eq 'omitido') -and (($u.pasos | Where-Object paso -eq 'tester').motivo -eq 'solo diseño') -and ((Est $u 'commit') -eq 'omitido'))
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), (Ag 'tester'), (Ag 'reviewer'), (A 'mcp__ccd_session_mgmt__get_usage' @{})) $limpio
$u = UltReg
Check 'pa6 todo ok sin commit en el turno: commit na' (($r.out -notmatch '"decision"') -and ((Est $u 'commit') -eq 'na') -and ((Est $u 'tester') -eq 'ok'))
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), (Ag 'tester'), (Ag 'reviewer'), (A 'mcp__ccd_session_mgmt__get_usage' @{}), (A 'Bash' @{command='cd /d/x && git add -A && git commit -qm "y"'})) $limpio
$u = UltReg
Check 'pa6b con git commit en el turno: commit ok' (((Est $u 'commit') -eq 'ok') -and ($r.out -match 'commit hecho'))
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), $WX, (Ag 'tester'), (Ag 'reviewer')) $dp
$u = UltReg
Check 'pa7 tester y reviewer usados: ok; solo commit falta' (((Est $u 'tester') -eq 'ok') -and ((Est $u 'reviewer') -eq 'ok') -and ($r.out -match 'falta commit'))
$r = Run @((U 'x'), (Ag 'implementer'), (A 'Read' @{}), (A 'Read' @{}), (A 'Read' @{}), (A 'Read' @{}), (A 'Read' @{})) $limpio
$u = UltReg
Check 'pa8 lider leyo 5 sin Explore: falta' (((Est $u 'Explore') -eq 'falta') -and ($r.out -match 'falta Explore'))
$env:AUDIT_REGISTRO = Join-Path $base 'reg-general.jsonl'
Remove-Item Env:AUDIT_CLAUDE_DIR, Env:AUDIT_RESPALDO -ErrorAction SilentlyContinue

# --- turno: solo lo editado cuenta, pregunta, un bloqueo por turno, texto automatico ---
$du = NuevoRepo 'previo'; Set-Content (Join-Path $du 'previo.py') 'x'; Set-Content (Join-Path $du 'doc.md') 'x'; git -C $du add doc.md; git -C $du -c user.name=t -c user.email=t@t commit -q -m doc
$fuera = Join-Path $base 'fuera.py'; Set-Content $fuera 'x'
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), (A 'Edit' @{ file_path='a.txt' })) $du
Check 'n1 sucio previo del usuario no cuenta para commit' (($r.out -notmatch '"decision"') -and ($r.out -notmatch 'sin commit'))
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), (A 'Edit' @{ file_path=$fuera })) $du
Check 'n2 archivo fuera del repo no cuenta' (($r.out -notmatch '"decision"') -and ($r.out -notmatch 'NO usado'))
Set-Content (Join-Path $du 'doc.md') 'cambiado'
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), (A 'Edit' @{ file_path='doc.md' })) $du
$o1 = $r.out | ConvertFrom-Json
Check 'n3 .md sin commit: falta solo commit, sin tester/reviewer' (($o1.reason -match 'falta commit\.') -and ($o1.reason -notmatch "falta tester"))
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), (A 'Edit' @{ file_path='previo.py' })) $du
Check 'n4 editar .py sucio: falta tester, reviewer, commit' ($r.out -match 'falta tester, reviewer, commit')
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), (A 'Edit' @{ file_path='previo.py' }), (AT 'Listo, ¿quieres que lo commitee?')) $du
Check 'n5 termina en ? no bloquea' (($r.out -notmatch '"decision"') -and ($r.out -match 'sin commit'))
Set-Content $env:AUDIT_LIMITE (J @{ pct=95; ts=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() })
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), (A 'Edit' @{ file_path='previo.py' })) $du
Check 'n5b en pausa por limite informa sin bloquear' (($r.out -notmatch '"decision"') -and ($r.out -match 'sin commit'))
Remove-Item $env:AUDIT_LIMITE
$sid = 'sesion-unica'; $tsT = (Get-Date).ToUniversalTime().AddMinutes(-5).ToString('o')
$tr = @((U 'x' $tsT), (Ag 'implementer'), (A 'Edit' @{ file_path='previo.py' }))
$r1 = Run $tr $du @{ session_id=$sid }
$r2 = Run $tr $du @{ session_id=$sid }
Check 'n6 un solo bloqueo por turno' (($r1.out -match '"decision":"block"') -and ($r2.out -notmatch '"decision"'))
$tr2 = @((U 'x' (Get-Date).ToUniversalTime().AddMinutes(-1).ToString('o')), (Ag 'implementer'), (A 'Edit' @{ file_path='previo.py' }))
$r3 = Run $tr2 $du @{ session_id=$sid }
Check 'n7 turno nuevo vuelve a bloquear' ($r3.out -match '"decision":"block"')
$r = Run (@((U 'x' $hace1h), (Ag 'implementer'), (A 'Edit' @{ file_path='previo.py' }), (U "Stop hook feedback:`nAuditor: falta tester"), (U 'Auditor: falta commit'))) $du
Check 'n8 texto de bloqueo no parte el turno' (($r.out -match 'implementer usado') -and ($r.out -match 'falta tester'))
Check 'n9 reason con sintaxis exacta' (($r1.out | ConvertFrom-Json).reason -match [regex]::Escape('una línea `Sin <paso>: <razón>`'))

# --- last_assistant_message, razon valida, rutas invalidas, sin mensaje de usuario ---
$trc = @((U 'x' $hace1h), (Ag 'implementer'), (A 'Edit' @{ file_path='previo.py' }))
$r = Run $trc $du @{ last_assistant_message="Hecho.`nSin tester: cambio minimo`nSin reviewer: cambio minimo`nSin commit: lo hace el usuario" }
Check 'p1a last_assistant_message aporta razones Sin tester' (($r.out -match 'según el director: cambio minimo') -and ($r.out -notmatch '"decision"'))
$r = Run $trc $du @{ last_assistant_message='Listo, ¿lo commiteo?' }
Check 'p1b last_assistant_message terminado en ? no bloquea' (($r.out -notmatch '"decision"') -and ($r.out -match 'sin commit'))
$r = Run $trc $du @{ last_assistant_message='Terminado.' }
Check 'p1c last_assistant_message sin ? sigue bloqueando' ($r.out -match '"decision":"block"')
$r = Run $trc $du @{ last_assistant_message="Sin tester: <razón>`nSin reviewer: <razón>`nSin commit: <razón>" }
Check 'p2a razon literal <razón> no cuenta' (($r.out -match '"decision":"block"') -and ($r.out -match 'falta tester, reviewer, commit'))
$r = Run $trc $du @{ last_assistant_message="Sin tester:   `nSin reviewer:" }
Check 'p2b razon en blanco no cuenta' ($r.out -match 'falta tester, reviewer, commit')
$r = Run $trc $du @{ last_assistant_message="Sin tester: **cambio minimo**`nSin reviewer: cambio minimo`nSin commit: x" }
Check 'p2c razon real con negritas sigue valida' ($r.out -notmatch '"decision"')
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), (A 'Edit' @{ file_path='C:\x|y<z>.py' }), (A 'Write' @{ file_path="a`0b.ps1" })) $du
Check 'p3 rutas invalidas no rompen el hook' (($r.code -eq 0) -and ($r.out -match 'implementer usado'))
$r = Run @((A 'Edit' @{ file_path='previo.py' }), (AT 'respuesta sin usuario')) $du
Check 'p4 sin mensaje de usuario: exit 0 sin auditar' (($r.out -eq '') -and ($r.code -eq 0))
$r = Run @((U 'Another Claude session sent a message'), (Ag 'implementer')) $du
Check 'p4b solo mensajes automaticos: exit 0 sin auditar' (($r.out -eq '') -and ($r.code -eq 0))
$r = Run @((U 'x' $hace1h), (Ag 'implementer')) 'C:\'
Check 'p5 cwd C:\ no revienta' (($r.code -eq 0) -and ($r.out -match 'implementer usado'))
# el aviso de memoria es del panel: el auditor no avisa ni con ventana chica
$r = Run @((U 'hola'), (Ag 'Explore'), (AU 600000)) $limpio @{ context_window = @{ context_window_size = 100000 } }
Check 'r ctx sobre la ventana: sin aviso en el auditor' ($r.out -eq '')

# --- Fase A: escritura por shell, MultiEdit, transcript atrasado, lectura del turno ---
$r = Run @((U 'x'), (A 'PowerShell' @{ command="Set-Content x.py 'a'" })) $limpio
Check 'sh1 Set-Content a .py cuenta como trabajo' (($r.out -ne '') -and ($r.out -match 'falta|NO usado|sin commit|Sin cambios'))
$r = Run @((U 'x'), (A 'Bash' @{ command='dir' })) $limpio
Check 'sh2 comando sin escritura no es trabajo' ($r.out -eq '')
$r = Run @((U 'x'), (A 'Bash' @{ command='echo a > y.py' })) $limpio
Check 'sh3 redireccion > a .py cuenta como trabajo' ($r.out -ne '')
$r = Run @((U 'x'), (A 'Bash' @{ command='echo a 2>&1 | Out-Null' })) $limpio
Check 'sh4 2>&1 no cuenta como escritura' ($r.out -eq '')
$r = Run @((U 'x'), (A 'Bash' @{ command="cat > z.js <<'EOF'`nx`nEOF" })) $limpio
Check 'sh5 heredoc a .js cuenta' ($r.out -ne '')
$r = Run @((U 'x'), (A 'Bash' @{ command='cp a.txt b.txt' })) $limpio
Check 'sh6 cp a archivo cuenta' ($r.out -ne '')
$r = Run @((U 'x'), (A 'PowerShell' @{ command='py -m unittest > res.txt' })) $limpio
Check 'sh7 unittest con redireccion no cuenta' ($r.out -eq '')
$w5 = @((U 'x')); 1..5 | ForEach-Object { $w5 += (A 'PowerShell' @{ command="Add-Content -Path f$_.py -Value 'a'" }) }
$r = Run $w5 $limpio
Check 'sh8 5 escrituras de codigo por shell = 5 ediciones' ($r.out -match 'líder hizo 5 ediciones de código y 0 comandos')
$r = Run @((U 'x'), (A 'MultiEdit' @{ file_path='a.gd' }), (A 'MultiEdit' @{ file_path='b.gd' }), (A 'MultiEdit' @{ file_path='c.gd' }), (A 'MultiEdit' @{ file_path='d.gd' })) $limpio
Check 'me1 MultiEdit cuenta como edicion de codigo' ($r.out -match 'líder hizo 4 ediciones de código')
# transcript atrasado: el ultimo texto aun no esta; se completa tras ~400 ms
$lag = Join-Path $base 'lag.jsonl'
[IO.File]::WriteAllLines($lag, [string[]]@((U 'x' $hace1h), (Ag 'implementer'), (AT 'texto viejo')))
$env:AUDIT_ESPERA_MS = '3000'
$job = Start-Job { param($p, $l) Start-Sleep -Milliseconds 500; [IO.File]::AppendAllText($p, $l + "`n") } -ArgumentList $lag, (AT "Final.`nSin tester: razon-tardia")
$sw = [Diagnostics.Stopwatch]::StartNew()
$o = (J @{ transcript_path=$lag; cwd=$limpio; session_id='lag1'; last_assistant_message="Final.`nSin tester: razon-tardia" }) | powershell -NoProfile -ExecutionPolicy Bypass -File $hook
$ms = $sw.ElapsedMilliseconds; $null = Wait-Job $job; Remove-Job $job
Check 'lag1 espera y relee el transcript atrasado' (($LASTEXITCODE -eq 0) -and ($ms -ge 450) -and ($ms -lt 8000) -and ($o -match 'implementer usado'))
$env:AUDIT_ESPERA_MS = '600'
$sw = [Diagnostics.Stopwatch]::StartNew()
$o = (J @{ transcript_path=$lag; cwd=$limpio; session_id='lag2'; last_assistant_message='nunca llega al transcript' }) | powershell -NoProfile -ExecutionPolicy Bypass -File $hook
Check 'lag2 si nunca llega, audita con lo que hay y no falla' (($LASTEXITCODE -eq 0) -and ($o -match 'implementer usado'))
$env:AUDIT_ESPERA_MS = '0'
# lectura solo del turno actual: 200 KB de turnos viejos (incluido uno con Explore y un JSON roto) no cuentan
$big = Join-Path $base 'big.jsonl'
$viejo = @((U 'turno viejo'), (Ag 'Explore'), (Ag 'reviewer'), 'no es json {{{')
1..1500 | ForEach-Object { $viejo += (AT ('relleno ' * 12)) }
[IO.File]::WriteAllLines($big, [string[]]($viejo + @((U 'turno nuevo' $hace1h), (Ag 'implementer'))))
$o = (J @{ transcript_path=$big; cwd=$limpio; session_id='big1' }) | powershell -NoProfile -ExecutionPolicy Bypass -File $hook
Check 'tu1 transcript grande: solo el turno actual' ((Get-Item $big).Length -gt 150000 -and ($o -match 'implementer usado') -and ($o -notmatch 'Explore') -and ($o -notmatch 'reviewer'))

# Agentes de plugin con espacio de nombres (agent-director:tester)
$r = Run @((U 'haz algo'), (Ag 'agent-director:implementer'), (Ag 'agent-director:tester'), (Ag 'agent-director:reviewer')) $limpio
Check 'ns1 plugin tester/reviewer dados por hechos' (($r.out -match 'implementer usado') -and ($r.out -match 'tester usado') -and ($r.out -match 'reviewer usado') -and ($r.out -notmatch 'NO usado'))
$r = Run @((U 'x'), (Ag 'agent-director:Explore'), (Ag 'agent-director:implementer'), (A 'Read' @{}), (A 'Read' @{}), (A 'Grep' @{}), (A 'Read' @{}), (A 'Glob' @{}), (A 'Read' @{})) $limpio
Check 'ns2 plugin Explore evita aviso de lecturas' (($r.out -notmatch 'leyó/buscó') -and ($r.out -match 'Explore usado'))

# --- ediciones de subagentes, rutas de shell, sin git, rutina, mensaje enorme, async, razones, operator, commit ---
function SA($name, $inp, $cwdS) { J @{ type='assistant'; isSidechain=$true; cwd=$cwdS; message=@{ role='assistant'; content=@(@{ type='tool_use'; id=[guid]::NewGuid().ToString('N'); name=$name; input=$inp }) } } }
function Impl($id, $tipo) { AI $id 'Agent' @{ subagent_type=$tipo; description='d'; prompt='x' } }
$ds = NuevoRepo 'sub'; Set-Content (Join-Path $ds 'x.py') 'print(1)'; Set-Content (Join-Path $ds 'doc.md') 'x'
$px = Join-Path $ds 'x.py'
$t1 = @((U 'x' $hace1h), (Impl 'toolu_s1' 'agent-director:implementer'), (URI 'toolu_s1' 'listo'))
$r = Run $t1 $ds $null @{ toolu_s1 = @((SA 'Write' @{ file_path=$px } $ds)) }
Check 'su1 Write del implementer pide tester/reviewer/commit' ($r.out -match 'falta tester, reviewer, commit')
$r = Run @((U 'x' $hace1h), (Impl 'toolu_s1' 'implementer'), (URI 'toolu_s1' 'listo')) $ds $null @{ toolu_s1 = @((SA 'Bash' @{ command='echo a > x.py' } $ds)) }
Check 'su2 escritura por shell del subagente cuenta' ($r.out -match 'falta tester, reviewer, commit')
$r = Run $t1 $ds $null @{ toolu_s1 = @((SA 'Edit' @{ file_path=(Join-Path $ds 'doc.md') } $ds)) }
Check 'su3 implementer solo .md no pide tester/reviewer' (($r.out -notmatch 'NO usado') -and ($r.out -match 'falta commit\.'))
$r = Run $t1 $ds $null @{ toolu_otro = @((SA 'Write' @{ file_path=$px } $ds)) }
Check 'su4 sin transcript del subagente no inventa ni bloquea' (($r.out -match 'implementer usado') -and ($r.out -notmatch '"decision"') -and ($r.out -notmatch 'NO usado'))
$asy = @((U 'x' $hace1h), (Impl 'toolu_s2' 'implementer'), (URI 'toolu_s2' 'Async agent launched successfully. agentId: a2'))
$sub2 = @{ toolu_s2 = @((SA 'Write' @{ file_path=$px } $ds)) }
$env:AUDIT_REGISTRO = Join-Path $base 'regsub\registro.jsonl'
$r = Run $asy $ds $null $sub2
$ult = ([IO.File]::ReadAllLines($env:AUDIT_REGISTRO) | Select-Object -Last 1) | ConvertFrom-Json
Check 'su5 agente en curso no cuenta' ((@($ult.archivos).Count -eq 0) -and ($r.out -notmatch '"decision"'))
$env:AUDIT_REGISTRO = Join-Path $base 'reg-general.jsonl'
$r = Run ($asy + (NT 'toolu_s2' 'completed')) $ds $null $sub2
Check 'su6 agente async terminado si cuenta' ($r.out -match 'falta tester, reviewer, commit')
$r = Run @((U 'x' $hace1h), (NT 'toolu_s2' 'completed'), (AT 'ok')) $ds $null $sub2
Check 'su7 lanzado antes y terminado en el turno cuenta' ($r.out -match 'falta tester, reviewer, commit')
# rutas de shell fuera del repo
foreach ($c in 'echo x > /tmp/a.py', 'echo x > ~/a.py', 'echo x > "%TEMP%\a.py"', 'echo x > $HOME/a.py', 'echo x > "$env:TEMP\a.py"') {
    $r = Run @((U 'x' $hace1h), (A 'Bash' @{ command=$c })) $ds
    Check "rt1 $c no cuenta como codigo del repo" (($r.out -match 'Sin cambios pendientes') -and ($r.out -notmatch 'NO usado') -and ($r.out -notmatch 'falta tester'))
}
$unix = '/' + $px.Substring(0, 1).ToLower() + ($px.Substring(2) -replace '\\', '/')
$r = Run @((U 'x' $hace1h), (A 'Bash' @{ command="echo x > '$unix'" })) $ds
Check 'rt2 /d/... dentro del repo si cuenta' ($r.out -match 'falta tester, reviewer, commit')
# carpeta sin git
$ng = Join-Path $base 'singit'; New-Item -ItemType Directory $ng | Out-Null; Set-Content (Join-Path $ng 'x.py') 'print(1)'
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), (A 'Write' @{ file_path='x.py' })) $ng
Check 'ng1 sin git con codigo pide tester/reviewer' (($r.out -match 'falta tester, reviewer\.') -and ($r.out -match 'Sin git'))
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), (A 'Write' @{ file_path=$fuera })) $ng
Check 'ng2 sin git, archivo fuera de la carpeta no cuenta' ($r.out -notmatch '"decision"')
# comando de rutina con escritura
$r = Run @((U 'x' $hace1h), (A 'PowerShell' @{ command="git status; Set-Content x.py 'a'" })) $ds
Check 'ru1 git ...; Set-Content cuenta' ($r.out -match 'falta tester, reviewer, commit')
$r = Run @((U 'x' $hace1h), (A 'PowerShell' @{ command="powershell -File auditoria.ps1; Set-Content x.py 'a'" })) $ds
Check 'ru2 mencionar auditoria.ps1 no oculta escrituras' ($r.out -match 'falta tester, reviewer, commit')
# mensaje del usuario de mas de 2 MB (captura pegada)
$img = J @{ type='user'; isSidechain=$false; timestamp=$hace1h; message=@{ role='user'; content=@(@{ type='image'; source=@{ type='base64'; media_type='image/png'; data=('A' * 2500000) } }, @{ type='text'; text='mira' }) } }
$r = Run @((U 'viejo'), (Ag 'Explore'), $img, (Ag 'implementer')) $limpio
Check 'mb1 mensaje de mas de 2 MB inicia el turno' (($r.out -match 'implementer usado') -and ($r.out -notmatch 'Explore'))
$r = Run @((U 'x' $hace1h), (Impl 'toolu_s3' 'implementer'), (URI 'toolu_s3' 'Informe: el texto "Async agent launched" aparece citado')) $limpio
Check 'as1 cita de Async agent launched no es en curso' ($r.out -notmatch 'En curso')
# formas de la razon
$tbt = @((U 'x' $hace1h), (Ag 'implementer'), $WX)
$q = [string][char]96
foreach ($c in @(@('**Sin tester**: a1', '**Sin reviewer**: a2'), @("${q}Sin tester: a1$q", "- ${q}Sin reviewer: a2$q"), @('**Without tester**: a1', "${q}Without reviewer: a2$q"))) {
    $r = Run ($tbt + (AT "Listo.`n$($c[0])`n$($c[1])")) $ds
    Check "rz1 $($c[0])" (($r.out -match 'director: a1') -and ($r.out -match 'director: a2') -and ($r.out -notmatch 'director: a[12][\*\u0060]'))
}
$r = Run @((U 'x' $hace1h), (Ag 'agent-director:operator'), (Ag 'implementer')) $limpio
Check 'op1 operator usado sale en el informe' ($r.out -match 'operator usado')
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), (A 'Bash' @{ command='git -C "D:\R&D" commit -qm y' })) $limpio
Check 'gc1 git -C con & cuenta como commit' ($r.out -match 'commit hecho')
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), (A 'Bash' @{ command='git log --grep commit' })) $limpio
Check 'gc2 git log --grep commit no es commit' ($r.out -notmatch 'commit hecho')

# --- codigo inexistente: solo cuenta lo que existe, git da pendiente o se commiteo en el turno ---
$dx = NuevoRepo 'inex'
foreach ($c in @(@('Write rechazado o temporal borrado', (A 'Write' @{ file_path='tmp_borrado.py' })), @('cd a otra carpeta', (A 'Bash' @{ command='cd D:\otro && echo a > t.py' })))) {
    $r = Run @((U 'x' $hace1h), (Ag 'implementer'), $c[1]) $dx
    Check "cx1 $($c[0]) no pide tester/reviewer" (($r.out -match 'implementer usado') -and ($r.out -notmatch 'NO usado') -and ($r.out -notmatch 'falta tester'))
}
$r = Run @((U 'x' $hace1h), (Ag 'implementer'), (A 'Write' @{ file_path='no.py' })) $ng
Check 'cx2 sin git, archivo inexistente no cuenta' (($r.out -match 'implementer usado') -and ($r.out -notmatch 'NO usado'))
$db = NuevoRepo 'borrado'; Set-Content (Join-Path $db 'v.py') 'x'; git -C $db add -A; git -C $db -c user.name=t -c user.email=t@t commit -q -m v
Remove-Item (Join-Path $db 'v.py')
$rm = @((U 'x' $hace1h), (Ag 'implementer'), (A 'Edit' @{ file_path='v.py' }))
$r = Run $rm $db
Check 'cx3 borrado pendiente en git si cuenta' ($r.out -match 'falta tester, reviewer, commit')
git -C $db add -A; git -C $db -c user.name=t -c user.email=t@t commit -q -m borra
$r = Run $rm $db
Check 'cx4 borrado commiteado en el turno si cuenta' ($r.out -match 'falta tester, reviewer\.')
# --- destinos fuera del repo no son ediciones de codigo ---
foreach ($c in 'echo x > /tmp/a.py', 'echo x > ~/a.py', 'echo x > "$env:TEMP\a.py"') {
    $l4 = @((U 'x' $hace1h)); 1..4 | ForEach-Object { $l4 += (A 'Bash' @{ command=$c }) }
    $r = Run $l4 $dx
    Check "ne1 4 x $c no pide implementer" (($r.out -match 'Sin cambios pendientes') -and ($r.out -notmatch 'falta implementer') -and ($r.out -notmatch 'líder hizo'))
}
# --- git commit entre comillas no es un commit ---
foreach ($c in 'echo "git commit"', "Select-String 'git commit' notas.txt") {
    $r = Run @((U 'x' $hace1h), (Ag 'implementer'), (A 'Bash' @{ command=$c })) $limpio
    Check "gc3 $c no es commit" (($r.out -match 'Sin cambios pendientes') -and ($r.out -notmatch 'commit hecho'))
}
foreach ($c in "# it's listo`ngit commit -qm y", "cat <<'EOF' > n.txt`nit's`nEOF`ngit commit -qm y") {
    $r = Run @((U 'x' $hace1h), (Ag 'implementer'), (A 'Bash' @{ command=$c })) $limpio
    Check "gc4 apostrofo antes no oculta el commit: $($c.Substring(0, 6))" ($r.out -match 'commit hecho')
}
# --- subagente reanudado: lo anterior al turno no cuenta ---
$hace3h = (Get-Date).ToUniversalTime().AddHours(-3).ToString('o')
$hace2h = (Get-Date).ToUniversalTime().AddHours(-2).ToString('o')
$ahora = (Get-Date).ToUniversalTime().ToString('o')
function SU($txt, $ts, $meta) { J @{ type='user'; isSidechain=$true; isMeta=[bool]$meta; timestamp=$ts; message=@{ role='user'; content=$txt } } }
function ST($file, $ts) { J @{ type='assistant'; isSidechain=$true; cwd=$ds; timestamp=$ts; message=@{ role='assistant'; content=@(@{ type='tool_use'; id='s'; name='Write'; input=@{ file_path=$file } }) } } }
$fin = @((U 'x' $hace1h), (NT 'toolu_s4' 'completed'), (AT 'ok'))
$viejas = @((SU 'encargo' $hace3h), (ST $px $hace2h), (SU 'The coordinator sent a message while you were working: otra' $ahora $true))
$r = Run $fin $ds $null @{ toolu_s4 = ($viejas + (ST (Join-Path $ds 'doc.md') $ahora)) }
Check 're1 reanudado: ediciones viejas no cuentan' (($r.out -match 'falta commit\.') -and ($r.out -notmatch 'NO usado'))
$r = Run $fin $ds $null @{ toolu_s4 = ($viejas + (ST $px $ahora)) }
Check 're2 reanudado: ediciones del turno si cuentan' ($r.out -match 'falta tester, reviewer, commit')
$r = Run $fin $ds $null @{ toolu_s4 = @((SU 'encargo' $hace3h), (ST $px $hace2h)) }
Check 're3 lanzado antes sin reanudar: cuenta todo' ($r.out -match 'falta tester, reviewer, commit')
# --- tope de tiempo al leer subagentes ---
$env:AUDIT_SUB_MS = '0'
$r = Run $t1 $ds $null @{ toolu_s1 = @((SA 'Write' @{ file_path=$px } $ds)) }
Check 'tp1 lectura cortada lo dice en el informe' (($r.out -match 'Lectura de subagentes cortada') -and ($r.out -notmatch 'Todo en orden'))
$r = Run @((U 'x' $hace1h), (NT 'toolu_s1' 'completed'), (AT 'ok')) $ds $null @{ toolu_s1 = @((SA 'Write' @{ file_path=$px } $ds)) }
Check 'tp2 cortada sin trabajo propio: igual hay informe' ($r.out -match 'Lectura de subagentes cortada')
$env:AUDIT_IDIOMA = 'en'
$r = Run $t1 $ds $null @{ toolu_s1 = @((SA 'Write' @{ file_path=$px } $ds)) }
Check 'tp3 aviso de corte en ingles' ($r.out -match 'Subagent reading cut')
$env:AUDIT_IDIOMA = 'es'; Remove-Item Env:AUDIT_SUB_MS
$r = Run $t1 $ds $null @{ toolu_s1 = @((SA 'Write' @{ file_path=$px } $ds)) }
Check 'tp4 sin corte no hay aviso' (($r.out -match 'implementer usado') -and ($r.out -notmatch 'cortada'))

'--- real ---'
$real = $null
$cfgU = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $env:USERPROFILE ".claude" }
$real = Get-ChildItem -LiteralPath (Join-Path $cfgU "projects") -Recurse -Filter *.jsonl -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($real) { $o = (J @{ transcript_path=[string]$real.FullName; cwd=(Split-Path $PSScriptRoot -Parent) }) | powershell -NoProfile -ExecutionPolicy Bypass -File $hook }
if ($real) { "exit=$LASTEXITCODE"; $o }

$pas = ($res | Where-Object ok).Count
"RESULTADO: $pas/$($res.Count)"
