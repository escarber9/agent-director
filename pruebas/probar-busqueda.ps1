$ErrorActionPreference = 'Continue'
$env:AUDIT_IDIOMA = 'es'
$plug = Join-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'plugins') 'agent-director'
$hooks = Join-Path $plug 'hooks'
. (Join-Path $hooks 'comun.ps1')
. (Join-Path $hooks 'lib-busqueda.ps1')
$script:n = 0; $script:tot = 0
function Ok($nombre, [bool]$ok) {
  $script:tot++; if ($ok) { $script:n++ }
  "{0}: {1}" -f $nombre, $(if ($ok) { 'OK' } else { 'FALLA' })
}
function Bloquea($cmd, [bool]$ps = $false) { Ok "bloquea: $cmd" ($null -ne (Get-BusquedaPesada $cmd $ps)) }
function Permite($cmd, [bool]$ps = $false) { Ok "permite: $cmd" ($null -eq (Get-BusquedaPesada $cmd $ps)) }

# --- Debe bloquearse (nunca se ejecuta nada: solo se analiza el texto) ---
Bloquea 'find / -path "*disenar-juego*" -name "SKILL.md"'
Bloquea 'find /c -name x'
Bloquea 'find /d/ -name x'
Bloquea 'find C:/ -name x'
Bloquea 'find ~ -name x'
Bloquea 'find $HOME -name x'
Bloquea 'grep -r foo /'
Bloquea 'grep -rn foo /c/Users/usuario'
Bloquea 'rg foo /'
Bloquea 'ls -R /'
Bloquea 'cd x && find / -name a | head'
Bloquea 'sudo find / -name a'
Bloquea 'Get-ChildItem C:\ -Recurse' $true
Bloquea 'gci D:\ -r' $true
Bloquea 'Get-ChildItem -Path C:\Users\usuario -Recurse' $true
Bloquea 'Get-ChildItem -Path C:\Users\usuario\AppData -Recurse -Filter *.md' $true
Bloquea 'dir /s C:\'
Bloquea 'powershell -Command "Get-ChildItem C:\ -Recurse"'
Bloquea 'find /d/c/lab -name x; find / -name y'
Bloquea 'Get-ChildItem $env:USERPROFILE -Recurse' $true
# find de Git Bash con /c como ruta
Bloquea 'find /c/ -name x'
Bloquea 'find /c -name x'
# profundidad 3 o mas sigue bloqueada
Bloquea 'du -d 3 /'
Bloquea 'tree -L 3 /'
Bloquea 'fd --max-depth 5 x /'
# -Recurse y sus abreviaturas
Bloquea 'gci C:\ -re' $true
Bloquea 'gci C:\ -rec' $true
Bloquea 'Get-ChildItem C:\ -Recurse:$true' $true
# cambio de directorio previo
Bloquea 'cd / && find .'
Bloquea 'cd /c; find .'
Bloquea 'Set-Location C:\; gci -r' $true
Bloquea 'cd ~ && grep -r foo'
Bloquea 'cd && rg foo'
# interruptores de cmd pegados, cmd /c, powershell sin comillas, comodines, /mnt/c
Bloquea 'dir /s/b C:\'
Bloquea 'dir /b/s C:\'
Bloquea 'cmd /c dir /s C:\'
Bloquea 'powershell -Command gci -r C:\'
Bloquea 'powershell -NoProfile -Command Get-ChildItem C:\ -Recurse'
Bloquea 'findstr /s x C:\*.txt'
Bloquea 'findstr /s/i x C:\*.txt'
Bloquea 'find /mnt/c -name x'
Bloquea 'grep -r foo /mnt/c/Users'
Bloquea 'ls -R /cygdrive/c'

# --- No debe bloquearse ---
Permite 'find . -name x'
Permite 'find docs -name x'
Permite 'find /d/c/lab -name x'
Permite 'find /tmp -name x'
Permite 'find / -maxdepth 1 -name x'
Permite 'grep -rn x src'
Permite 'grep -r / src'
Permite 'rg foo src'
Permite 'rg foo'
Permite 'ls -R docs'
Permite 'ls /'
Permite 'Get-ChildItem D:\c -Recurse' $true
Permite 'gci D:\ ' $true
Permite 'Get-ChildItem C:\ -Depth 1' $true
Permite 'dir C:\'
Permite 'dir /s D:\c\docs'
Permite 'git commit -m "no usar find / en el disco"'
Permite "cat <<'EOF'`nfind / -name x`nEOF"
Permite 'echo find /'
Permite 'cd /d/agent-director && git status'
# find.exe de Windows (no es recursivo)
Permite 'find /c /v "" f.txt'
Permite 'type f.txt | find /i "x"'
Permite 'find /n "texto" f.txt'
Permite 'dir /b | find /v "x"'
# find /c con redireccion en Bash recorre todo C:
Bloquea 'find /c 2>/dev/null'
Bloquea 'find /c 2>/dev/null | grep x'
Bloquea 'find /c 2>&1 | grep x'
Bloquea 'find /c > lista.txt'
Permite 'find /c /v "" f.txt 2>nul'
Permite 'type f.txt | find /i "x" > y.txt'
# profundidad baja
Permite 'du -d 1 /'
Permite 'du -d1 /'
Permite 'du --max-depth=1 /'
Permite 'tree -L 1 /'
Permite 'tree -L 2 C:\'
Permite 'fd -d 2 x /'
Permite 'fd --max-depth 2 x /'
# parametros de Get-ChildItem que empiezan por R pero no son -Recurse
Permite 'gci C:\ -ReadOnly' $true
Permite 'Get-ChildItem C:\ -Recurse:$false' $true
Permite 'ls -r /' 
# cd a una carpeta normal, o a la raiz sin buscar
Permite 'cd /d/c && find . -name x'
Permite 'cd / && ls'
Permite 'cd / ; cd /d/c ; find .'
Permite 'cmd /c dir C:\'
Permite 'powershell -Command gci D:\c -r' 
Permite 'findstr /s x D:\c\*.txt'
Permite 'find /mnt/wsl -name x'
Permite 'grep -r foo /mnt/c/proyecto'

# el valor de una opcion o el patron no es una ruta
Permite 'grep -r -A 3 "/users/" src'
Permite 'grep -r -e "/users" src'
Permite 'grep -rne "/users" src'
Permite 'grep -r --regexp "/users" src'
Permite 'rg -g "*.ts" "/c/Users" src'
Permite 'rg -t py "/Users" src'
Permite 'rg -A3 "/Users" src'
Bloquea 'grep -r foo /'
Bloquea 'grep -r -e foo /'
Bloquea 'grep -r -A 3 foo /'
Bloquea 'grep -r -E foo /'
Bloquea 'grep -r --include "*.py" foo /'
Bloquea 'rg -t py foo /'
Bloquea 'rg foo C:\'

# --- Hook completo: JSON de entrada, salida, interruptor y fallos silenciosos ---
$hook = Join-Path $hooks 'busqueda-pesada.ps1'
function Correr($tool, $cmd) {
  (@{ tool_name = $tool; tool_input = @{ command = $cmd } } | ConvertTo-Json -Compress) | powershell -NoProfile -ExecutionPolicy Bypass -File $hook
}
$s = (Correr 'Bash' 'find / -name x') -join ''
Ok 'hook: deny con mensaje en espanol' ($s -match '"permissionDecision":"deny"' -and $s -match 'audit_busqueda' -and $s -match 'Glob')
Ok 'hook: PowerShell tambien' (((Correr 'PowerShell' 'Get-ChildItem C:\ -Recurse') -join '') -match 'deny')
Ok 'hook: busqueda normal sin salida' (-not ((Correr 'Bash' 'find docs -name x') -join ''))
Ok 'hook: otra herramienta sin salida' (-not ((Correr 'Read' 'find / -name x') -join ''))
$env:AUDIT_BUSQUEDA = '0'
Ok 'hook: AUDIT_BUSQUEDA=0 permite' (-not ((Correr 'Bash' 'find / -name x') -join ''))
Remove-Item Env:AUDIT_BUSQUEDA
$null = ('{no es json' | powershell -NoProfile -ExecutionPolicy Bypass -File $hook)
Ok 'hook: JSON invalido sale 0' ($LASTEXITCODE -eq 0)

# --- Stop: filtro de procesos colgados (procesos sinteticos, no se lanza ninguna busqueda) ---
$ahora = Get-Date
function P($id, $padre, $nombre, $cmd, $minVida) {
  [pscustomobject]@{ ProcessId = $id; ParentProcessId = $padre; Name = $nombre; CommandLine = $cmd; CreationDate = $ahora.AddMinutes(-$minVida) }
}
function Colgadas($procs, [int]$cl = 100) { ,@(Select-BusquedasColgadas $procs $ahora 10 $cl) }
$claude = P 100 1 'claude.exe' 'claude' 300
$bash = P 200 100 'bash.exe' 'bash -c find' 200
Ok 'stop: find viejo bajo Claude se detecta' ((Colgadas @($claude, $bash, (P 300 200 'find.exe' 'find / -name x' 95))).Count -eq 1)
$r = Colgadas @($claude, $bash, (P 300 200 'find.exe' 'find / -name x' 95))
Ok 'stop: informa pid, minutos y comando' ($r[0].pid -eq 300 -and $r[0].minutos -eq 95 -and $r[0].comando -match 'find /')
Ok 'stop: find reciente no' ((Colgadas @($claude, $bash, (P 300 200 'find.exe' 'find x' 3))).Count -eq 0)
Ok 'stop: find ajeno (sin Claude) no' ((Colgadas @((P 50 1 'explorer.exe' 'explorer' 900), (P 300 50 'find.exe' 'find / -name x' 95))).Count -eq 0)
Ok 'stop: padre desaparecido no' ((Colgadas @((P 300 999 'find.exe' 'find / -name x' 95))).Count -eq 0)
Ok 'stop: lua, love y py no' ((Colgadas @($claude, $bash, (P 301 200 'lua.exe' 'lua lab/run.lua' 90), (P 302 200 'love.exe' 'love .' 90), (P 303 200 'py.exe' 'py x.py' 90))).Count -eq 0)
Ok 'stop: rg y grep colgados' ((Colgadas @($claude, $bash, (P 301 200 'rg.exe' 'rg x /' 40), (P 302 200 'grep.exe' 'grep -r x /' 40))).Count -eq 2)
$ps = P 400 100 'powershell.exe' 'powershell -Command Get-ChildItem C:\ -Recurse' 60
Ok 'stop: Get-ChildItem -Recurse colgado' ((Colgadas @($claude, $ps)).Count -eq 1)
Ok 'stop: powershell normal no' ((Colgadas @($claude, (P 401 100 'powershell.exe' 'powershell -File hook.ps1' 60))).Count -eq 0)
Ok 'stop: PID reusado (padre mas nuevo que el hijo) no' ((Colgadas @((P 200 100 'bash.exe' 'bash' 5), (P 300 200 'find.exe' 'find / -name x' 95), $claude)).Count -eq 0)
$node = P 110 1 'node.exe' 'node C:\x\@anthropic-ai\claude-code\cli.js' 300
Ok 'stop: Claude como node' ((Colgadas @($node, (P 310 110 'find.exe' 'find / -name x' 95)) 110).Count -eq 1)
# solo cuenta el Claude de este hook
$claude2 = P 120 1 'claude.exe' 'claude' 300
$otra = @($claude, $claude2, $bash, (P 300 200 'find.exe' 'find / -name x' 95), (P 121 120 'bash.exe' 'bash' 200), (P 320 121 'find.exe' 'find / -name y' 95))
Ok 'stop: busqueda de otra sesion Claude no' ((Colgadas $otra 100).Count -eq 1 -and (Colgadas $otra 100)[0].pid -eq 300)
Ok 'stop: busqueda de la otra sesion solo cuenta para ella' ((Colgadas $otra 120).Count -eq 1 -and (Colgadas $otra 120)[0].pid -eq 320)
Ok 'stop: sin saber el Claude del hook no se cuenta nada' ((Colgadas $otra 0).Count -eq 0)
Ok 'stop: ancestro Claude distinto de cualquier otro proceso no' ((Colgadas $otra 999).Count -eq 0)
$hook1 = P 900 200 'powershell.exe' 'powershell -File busquedas-colgadas.ps1' 0
Ok 'stop: Claude del hook por la cadena de padres' ((Get-ClaudeDeProceso @($claude, $claude2, $bash, $hook1) 900) -eq 100)
Ok 'stop: Claude del hook desconocido si el padre murio' ((Get-ClaudeDeProceso @((P 901 999 'powershell.exe' 'ps' 0)) 901) -eq 0)
Ok 'stop: Claude del hook desconocido si el hook no esta en la lista' ((Get-ClaudeDeProceso @($claude, $bash) 902) -eq 0)
$psDir = P 410 100 'powershell.exe' 'powershell -Command Get-ChildItem D:\c -Recurse' 60
Ok 'stop: Get-ChildItem -Recurse en carpeta normal no' ((Colgadas @($claude, $psDir)).Count -eq 0)
Ok 'stop: Get-ChildItem -Recurse en Users si' ((Colgadas @($claude, (P 411 100 'powershell.exe' 'powershell -Command Get-ChildItem C:\Users -Recurse' 60))).Count -eq 1)
Ok 'stop: Get-ChildItem -Recurse sin comillas en raiz si' ((Colgadas @($claude, (P 412 100 'powershell.exe' 'powershell.exe -Command gci -r C:\' 60))).Count -eq 1)

Ok 'stop: tail -f | grep largo no cuenta' ((Colgadas @($claude, $bash, (P 301 200 'grep.exe' 'grep X' 90), (P 302 200 'grep.exe' '"C:\Program Files\Git\usr\bin\grep.exe" --line-buffered -i X' 90))).Count -eq 0)
Ok 'stop: grep --recursive y findstr /s cuentan' ((Colgadas @($claude, $bash, (P 303 200 'grep.exe' 'grep --recursive x .' 90), (P 304 200 'findstr.exe' 'findstr /s x *' 90))).Count -eq 2)

# --- Marcas de aviso: una vez por busqueda y sesion ---
$tmpDir = Join-Path ([IO.Path]::GetTempPath()) ('ad-prueba-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmpDir | Out-Null
$lst = @([pscustomobject]@{ pid = 300 }, [pscustomobject]@{ pid = 301 })
Ok 'marca: sin marcas se avisan todas' ((Select-SinAviso $lst $tmpDir 's1').Count -eq 2)
Set-MarcasAviso @($lst[0]) $tmpDir 's1'
$sin = @(Select-SinAviso $lst $tmpDir 's1')
Ok 'marca: la ya avisada no se repite' ($sin.Count -eq 1 -and $sin[0].pid -eq 301)
Ok 'marca: otra sesion avisa de nuevo' ((Select-SinAviso $lst $tmpDir 's2').Count -eq 2)
Ok 'marca: sesion con caracteres raros da un nombre de archivo valido' ((Get-RutaMarca $tmpDir 'a/b:c*' 5) -match 'agent-director-busqueda-a_b_c_-5\.flag$')
Ok 'marca: sesion vacia usa nombre por defecto' ((Get-RutaMarca $tmpDir '' 5) -match 'sin-sesion-5')
(Get-Item (Get-RutaMarca $tmpDir 's1' 300)).LastWriteTime = (Get-Date).AddDays(-10)
Remove-MarcasViejas $tmpDir
Ok 'marca: las de mas de 3 dias se limpian' (-not (Test-Path (Get-RutaMarca $tmpDir 's1' 300)))
Remove-Item -LiteralPath $tmpDir -Recurse -Force

$stop = Join-Path $hooks 'busquedas-colgadas.ps1'
$null = ('{"stop_hook_active":true}' | powershell -NoProfile -ExecutionPolicy Bypass -File $stop)
Ok 'stop hook: con stop_hook_active y sin busquedas colgadas sale 0' ($LASTEXITCODE -eq 0)
$env:AUDIT_BUSQUEDA = '0'
$null = ('{}' | powershell -NoProfile -ExecutionPolicy Bypass -File $stop)
Ok 'stop hook: AUDIT_BUSQUEDA=0 sale 0' ($LASTEXITCODE -eq 0)
Remove-Item Env:AUDIT_BUSQUEDA

# --- Stop durante la pausa por limite: no bloquea (procesos falsos: Get-CimInstance sustituido) ---
$dirP = Join-Path ([IO.Path]::GetTempPath()) ('ad-pausa-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dirP | Out-Null
$env:AUDIT_LIMITE = Join-Path $dirP 'limite.json'
$falso = @'
function Get-CimInstance {
  $t = (Get-Date).AddMinutes(-60)
  [pscustomobject]@{ ProcessId = 100001; ParentProcessId = 1; Name = 'claude.exe'; CommandLine = 'claude'; CreationDate = $t.AddMinutes(-60) }
  [pscustomobject]@{ ProcessId = $PID; ParentProcessId = 100001; Name = 'powershell.exe'; CommandLine = 'hook'; CreationDate = (Get-Date) }
  [pscustomobject]@{ ProcessId = 100002; ParentProcessId = 100001; Name = 'find.exe'; CommandLine = 'find / -name x'; CreationDate = $t }
}
'@
function CorrerStop($pct) {
  @{ pct = $pct; ts = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() } | ConvertTo-Json | Set-Content -LiteralPath $env:AUDIT_LIMITE -Encoding UTF8
  $cod = "$falso`n& '$($stop -replace "'", "''")'; exit `$LASTEXITCODE"
  $b64 = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cod))
  $sesion = [guid]::NewGuid().ToString('N')
  $null = ("{`"session_id`":`"$sesion`"}" | powershell -NoProfile -ExecutionPolicy Bypass -EncodedCommand $b64 2>&1)
  $c = $LASTEXITCODE
  Remove-Item -LiteralPath (Get-RutaMarca ([IO.Path]::GetTempPath()) $sesion 100002) -ErrorAction SilentlyContinue
  return $c
}
Ok 'stop hook: sin pausa avisa (codigo 2)' ((CorrerStop 10) -eq 2)
Ok 'stop hook: con pausa por limite no bloquea' ((CorrerStop 99) -eq 0)
Remove-Item Env:AUDIT_LIMITE
Remove-Item -LiteralPath $dirP -Recurse -Force

# --- BOM: los .ps1 con caracteres no ASCII llevan BOM UTF-8 (PowerShell 5.1 los lee como ANSI si no) ---
foreach ($f in (Get-ChildItem -LiteralPath $hooks -Filter '*.ps1')) {
    $b = [IO.File]::ReadAllBytes($f.FullName)
    $noAscii = (@($b | Where-Object { $_ -gt 127 })).Count -gt 0
    $bom = ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)
    Ok "bom: $($f.Name)" ($bom -or -not $noAscii)
}
Ok 'bom: lib-busqueda.ps1 es solo ASCII' (@([IO.File]::ReadAllBytes((Join-Path $hooks 'lib-busqueda.ps1')) | Where-Object { $_ -gt 127 }).Count -eq 0)

"RESULTADO: $script:n/$script:tot"
