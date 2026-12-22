# Logica pura de los hooks de busquedas pesadas (busqueda-pesada.ps1 y busquedas-colgadas.ps1).
# Se carga con dot-source DESPUES de comun.ps1 (usa Split-Cuerpos). Solo ASCII en este archivo.

# Rutas que no se deben recorrer enteras: raiz de disco, home, Users, Windows, Program Files, ProgramData, AppData
$script:RutasPesadas = @(
    '^[\\/]+\*?$',
    '^[\\/][a-z][\\/]*\*?$',
    '^[a-z]:[\\/]*\*?$',
    '^~[\\/]*\*?$',
    '^(\$HOME|\$\{HOME\}|\$env:(USERPROFILE|HOMEPATH|HOMEDRIVE|SystemDrive|SystemRoot|ProgramFiles|ProgramData|windir)|%(USERPROFILE|SystemDrive|SystemRoot|ProgramFiles|ProgramData|windir)%)[\\/]*\*?$',
    '^(([a-z]:)|([\\/][a-z]))?[\\/]+(users|windows|program files( \(x86\))?|programdata)[\\/]*\*?$',
    '^(([a-z]:)|([\\/][a-z]))[\\/]+users[\\/]+[^\\/]+([\\/]+appdata([\\/]+(local|roaming))?)?[\\/]*\*?$'
)
# grep y rg: opciones que llevan valor (letras cortas, sensibles a mayusculas, y nombres largos)
$script:OpcValor = @{
    grep = @{ cortas = 'efABCmdD'; largas = @('regexp', 'file', 'after-context', 'before-context', 'context', 'max-count', 'include', 'exclude', 'exclude-dir', 'exclude-from', 'label', 'directories', 'devices', 'binary-files') }
    rg   = @{ cortas = 'efABCgtTmMrjEd'; largas = @('regexp', 'file', 'after-context', 'before-context', 'context', 'max-count', 'glob', 'iglob', 'type', 'type-not', 'type-add', 'replace', 'max-columns', 'threads', 'encoding', 'max-depth', 'max-filesize', 'sort', 'sortr', 'color', 'engine', 'ignore-file', 'pre') }
}
$script:CmdsPrefijo = @('sudo', 'time', 'nice', 'nohup', 'command', 'env', 'xargs', 'exec', 'call', 'builtin')
$script:CmdsShell = @('powershell', 'pwsh', 'cmd', 'bash', 'sh')
$script:RxGrupoCmd = '^(/[a-zA-Z](:[^/\s]*)?)+$'   # /s  /s/b  /a:h/s  (interruptores de dir, findstr, tree)

function Test-RutaPesadaExacta([string]$t) {
    foreach ($rx in $script:RutasPesadas) { if ($t -match $rx) { return $true } }
    return $false
}

# Pesada si es una de las rutas de arriba, tambien como /mnt/c o /cygdrive/c, o un comodin dentro de una de ellas (C:\*.txt)
function Test-RutaPesada([string]$p) {
    $t = $p.Trim().Trim('"', "'")
    if (-not $t) { return $false }
    $t = $t -replace '^[\\/](mnt|cygdrive)[\\/]([a-zA-Z])(?=[\\/]|$)', '/$2'
    if (Test-RutaPesadaExacta $t) { return $true }
    if ($t -match '^(.*[\\/])[^\\/]*[*?][^\\/]*$') { return (Test-RutaPesadaExacta $Matches[1]) }
    return $false
}

function Test-RutaRelativa([string]$p) {
    return ($p -and -not ($p -match '^([\\/]|[a-z]:|~|\$|%)'))
}

# Segmentos de un comando: lista de arreglos de tokens (sin comillas), separados por | ; & y saltos de linea
function Get-SegmentosComando([string]$cmd) {
    $texto = (Split-Cuerpos $cmd).texto
    $segs = New-Object System.Collections.ArrayList
    $cur = New-Object System.Collections.ArrayList
    foreach ($m in [regex]::Matches($texto, '"[^"]*"|''[^'']*''|[|;&\r\n()]|[^\s|;&()"'']+')) {
        $v = $m.Value
        if ($v -match '^[|;&\r\n()]$') {
            if ($cur.Count -gt 0) { [void]$segs.Add(@($cur)); $cur = New-Object System.Collections.ArrayList }
        }
        elseif ($v -ne '$') { [void]$cur.Add($v.Trim('"', "'")) }
    }
    if ($cur.Count -gt 0) { [void]$segs.Add(@($cur)) }
    return ,$segs
}

function Get-NombreComando([string]$tok) {
    $n = ($tok -split '[\\/]')[-1].ToLower()
    return ($n -replace '\.exe$', '')
}

# Quita prefijos (sudo, time, xargs, VAR=x...) y devuelve @{ nombre; args }
function Get-ComandoSegmento($tokens) {
    $i = 0
    while ($i -lt $tokens.Count -and (($tokens[$i] -match '^\w+=') -or ($script:CmdsPrefijo -contains (Get-NombreComando $tokens[$i])))) { $i++ }
    if ($i -ge $tokens.Count) { return $null }
    return @{ nombre = (Get-NombreComando $tokens[$i]); args = @($tokens | Select-Object -Skip ($i + 1)) }
}

# find.exe de Windows (find /c /v "" f.txt, ... | find /i "x"): sin opciones con guion y con interruptores /c /i /v /n.
# Un find de Git Bash lleva al menos una ruta o un guion (find /c -name x, find /c/ ...).
# Las redirecciones (2>/dev/null, > x.txt) no son argumentos de find.
function Test-FindWindows($a) {
    $sw = 0; $otros = 0; $destino = $false
    foreach ($t in $a) {
        if ($destino) { $destino = $false; continue }
        if ($t -match '^\d*[<>]') { $destino = ($t -match '^\d*[<>]+$'); continue }
        if ($t -match '^[-!]') { return $false }
        if ($t -match '^/(c|i|v|n|off|offline)$') { $sw++ }
        if ($t -notmatch '^/[a-z]+$') { $otros++ }
    }
    return ($sw -gt 0 -and $otros -gt 0)
}

function Test-GrupoBarraS([string]$t) {
    if ($t -notmatch $script:RxGrupoCmd) { return $false }
    foreach ($p in ($t -split '/')) { if ($p -ieq 's') { return $true } }
    return $false
}

function Test-RecursivoGrep([string]$n, [string]$t) {
    if ($n -match '^(e|f)?grep$') { return (($t -cmatch '^-[a-zA-Z]*[rR][a-zA-Z]*$') -or $t -match '^--(dereference-)?recursive$') }
    return ($n -eq 'findstr' -and (Test-GrupoBarraS $t))
}

function Test-Recursivo([string]$n, $a, [bool]$esPS) {
    if ($n -eq 'find') { return -not (Test-FindWindows $a) }
    if ($n -match '^(rg|ag|ack|fd|fdfind|tree|du)$') { return $true }
    $r = $false
    foreach ($t in $a) {
        if (Test-RecursivoGrep $n $t) { $r = $true }
        if ($n -match '^(ls|dir|gci|get-childitem)$') { $r = $r -or (Test-FlagRecursivoLista $n $t $esPS) }
    }
    return $r
}

# ls/dir de Unix usan -R (o -lR); Get-ChildItem usa -Recurse y sus abreviaturas (-r, -re, ... -Recurse). -ReadOnly no cuenta.
function Test-FlagRecursivoLista([string]$n, [string]$t, [bool]$esPS) {
    $estiloPS = ($esPS -or $n -match '^(gci|get-childitem)$')
    if (-not $estiloPS -and ($t -cmatch '^-[a-zA-Z]*R[a-zA-Z]*$' -or $t -match '^--recursive$')) { return $true }
    if ($n -eq 'dir' -and (Test-GrupoBarraS $t)) { return $true }
    return (($estiloPS -or $n -eq 'dir') -and $t -match '^-r(e(c(u(r(s(e)?)?)?)?)?)?(:\$?true)?$')
}

# Una opcion de grep/rg: si el siguiente token es su valor y si ella aporta el patron (-e, -f)
function Get-OpcionPatron([string]$t, $def) {
    if ($t -match '^--([\w-]+)(=.*)?$') {
        $largo = $Matches[1]
        $pegado = [bool]$Matches[2]
        return @{ salta = (-not $pegado -and $def.largas -ccontains $largo); patron = (@('regexp', 'file') -ccontains $largo) }
    }
    for ($i = 1; $i -lt $t.Length; $i++) {
        if ($def.cortas.IndexOf($t[$i]) -lt 0) { continue }
        return @{ salta = ($i -eq $t.Length - 1); patron = ('ef'.IndexOf($t[$i]) -ge 0) }
    }
    return @{ salta = $false; patron = $false }
}

# Rutas de grep/rg: los posicionales, sin valores de opciones ni el patron
function Get-RutasPatron($a, $def) {
    $pos = @()
    $dado = ($a -ccontains '--files')
    $fin = $false
    for ($i = 0; $i -lt $a.Count; $i++) {
        $t = [string]$a[$i]
        if ($fin -or $t -notmatch '^-.') { $pos += $t; continue }
        if ($t -eq '--') { $fin = $true; continue }
        $o = Get-OpcionPatron $t $def
        if ($o.patron) { $dado = $true }
        if ($o.salta) { $i++ }
    }
    if ($dado) { return $pos }
    return @($pos | Select-Object -Skip 1)
}

# Rutas candidatas de un comando de busqueda
function Get-RutasComando([string]$n, $a) {
    if ($n -eq 'find') {
        $r = @()
        foreach ($t in $a) {
            if ($t -match '^-(H|L|P|O\d)$') { continue }
            if ($t -match '^[-!]') { break }
            $r += $t
        }
        return $r
    }
    if ($n -match '^((e|f)?grep|rg)$') { return (Get-RutasPatron $a $script:OpcValor[$(if ($n -eq 'rg') { 'rg' } else { 'grep' })]) }
    $estiloCmd = ($n -match '^(dir|findstr|tree)$')
    $sinFlags = @($a | Where-Object { -not ($_ -match '^-' -or ($estiloCmd -and $_ -match $script:RxGrupoCmd)) })
    $conPatron = ($n -match '^(ag|ack|fd|fdfind|findstr)$') -and -not ($a -contains '--files' -or $a -contains '-e' -or $a -contains '--regexp')
    if ($conPatron -and $sinFlags.Count -gt 0) { return @($sinFlags | Select-Object -Skip 1) }
    return $sinFlags
}

# Busqueda limitada a 2 niveles o menos (--max-depth 1, du -d 1, fd -d 2, tree -L 1, Get-ChildItem -Depth 1...)
function Test-ProfundidadBaja([string]$n, [string]$linea) {
    if ($linea -match '(?i)(^|\s)--?(max-?depth|depth)[\s=:]+[0-2](\s|$)') { return $true }
    if ($n -match '^(du|fd|fdfind)$' -and $linea -cmatch '(^|\s)-d\s*[0-2](\s|$)') { return $true }
    return ($n -eq 'tree' -and $linea -cmatch '(^|\s)-L\s*[0-2](\s|$)')
}

# Directorio de trabajo pesado tras un cd / Set-Location (cd / && find .). '' = no pesado o desconocido.
function Get-CwdNuevo($tokens, [string]$cwd) {
    $c = Get-ComandoSegmento $tokens
    if (-not $c -or $c.nombre -notmatch '^(cd|chdir|pushd|sl|set-location|push-location)$') { return $cwd }
    if ($c.nombre -eq 'cd' -and $c.args.Count -eq 0) { return '~' }
    foreach ($t in $c.args) {
        if ($t -match '^-' -or $t -match '^/d$') { continue }
        if (Test-RutaPesada $t) { return $t }
        if (Test-RutaRelativa $t) { return $cwd }
        return ''
    }
    return $cwd
}

# Texto que sigue a -Command / /c en powershell y cmd sin comillas (cmd /c dir /s C:\), si son 2 o mas palabras
function Get-RestoComando($c) {
    $rx = ''
    if ($c.nombre -eq 'cmd') { $rx = '(?i)^/[ck]$' }
    elseif ($c.nombre -match '^(powershell|pwsh)$') { $rx = '(?i)^-c(o(m(m(a(n(d)?)?)?)?)?)?$' }
    for ($i = 0; $rx -and $i -lt $c.args.Count - 2; $i++) {
        if ($c.args[$i] -notmatch $rx) { continue }
        $resto = @($c.args | Select-Object -Skip ($i + 1) | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } })
        return ($resto -join ' ')
    }
    return ''
}

function Get-BusquedaShell($c, [int]$nivel) {
    if ($nivel -ge 2) { return $null }
    $esPS = ($c.nombre -match '^(powershell|pwsh)$')
    $textos = @($c.args | Where-Object { $_ -match '\s' })
    $resto = Get-RestoComando $c
    if ($resto) { $textos += $resto }
    foreach ($t in $textos) {
        $r = Get-BusquedaPesada $t $esPS ($nivel + 1)
        if ($r) { return $r }
    }
    return $null
}

function Get-BusquedaSegmento($tokens, [bool]$esPS, [int]$nivel, [string]$cwd = '') {
    $c = Get-ComandoSegmento $tokens
    if (-not $c) { return $null }
    if ($script:CmdsShell -contains $c.nombre) { return (Get-BusquedaShell $c $nivel) }
    if (Test-ProfundidadBaja $c.nombre ($tokens -join ' ')) { return $null }
    if (-not (Test-Recursivo $c.nombre $c.args $esPS)) { return $null }
    $rutas = @(Get-RutasComando $c.nombre $c.args)
    foreach ($p in $rutas) {
        if (Test-RutaPesada $p) { return @{ ruta = $p; comando = $c.nombre } }
    }
    if ($cwd -and ($rutas.Count -eq 0 -or @($rutas | Where-Object { Test-RutaRelativa $_ }).Count -gt 0)) {
        return @{ ruta = $cwd; comando = $c.nombre }
    }
    return $null
}

# $null si el comando esta bien; si busca recursivamente en una ruta pesada, @{ ruta; comando }
function Get-BusquedaPesada([string]$cmd, [bool]$esPS, [int]$nivel = 0) {
    $cwd = ''
    foreach ($seg in (Get-SegmentosComando $cmd)) {
        $r = Get-BusquedaSegmento $seg $esPS $nivel $cwd
        if ($r) { return $r }
        $cwd = Get-CwdNuevo $seg $cwd
    }
    return $null
}

# ---- Stop: busquedas colgadas ----

function Test-EsProcesoClaude($p) {
    $n = ([string]$p.Name).ToLower()
    if ($n -match '^claude(\.exe)?$|^claude-code') { return $true }
    return ($n -match '^node(\.exe)?$' -and [string]$p.CommandLine -match '(?i)claude-code|@anthropic-ai')
}

# Cadena de padres de un proceso (el mas cercano primero). Se corta si el padre murio o su PID se reuso.
function Get-Ancestros($p, $mapa) {
    $res = @()
    $actual = $p
    for ($i = 0; $i -lt 40; $i++) {
        $pp = $mapa[[int]$actual.ParentProcessId]
        if (-not $pp -or $pp.ProcessId -eq $actual.ProcessId) { break }
        if ($pp.CreationDate -and $actual.CreationDate -and $pp.CreationDate -gt $actual.CreationDate) { break }
        $res += $pp
        $actual = $pp
    }
    return $res
}

# PID del proceso Claude mas cercano por encima del proceso $pidProc; 0 si no se puede saber
function Get-ClaudeDeProceso($procs, [int]$pidProc) {
    $mapa = @{}
    foreach ($p in $procs) { $mapa[[int]$p.ProcessId] = $p }
    if (-not $mapa.ContainsKey($pidProc)) { return 0 }
    foreach ($a in @(Get-Ancestros $mapa[$pidProc] $mapa)) {
        if (Test-EsProcesoClaude $a) { return [int]$a.ProcessId }
    }
    return 0
}

function Test-DescendeDe($p, $mapa, [int]$ancestro) {
    foreach ($a in @(Get-Ancestros $p $mapa)) { if ($a.ProcessId -eq $ancestro) { return $true } }
    return $false
}

# grep solo recorre carpetas si es recursivo (tail -f log | grep X puede durar horas sin ser una busqueda)
function Test-GrepRecursivo([string]$linea) {
    foreach ($seg in (Get-SegmentosComando $linea)) {
        foreach ($t in $seg) { if (Test-RecursivoGrep 'grep' $t) { return $true } }
    }
    return $false
}

# find/grep -r/... o un powershell con Get-ChildItem -Recurse sobre una ruta pesada (la misma regla que el bloqueo)
function Test-EsBusquedaLarga($p) {
    $n = (([string]$p.Name).ToLower() -replace '\.exe$', '')
    if ($n -match '^(find|rg|findstr|fd|ag)$') { return $true }
    if ($n -match '^(e|f)?grep$') { return (Test-GrepRecursivo ([string]$p.CommandLine)) }
    if ($n -match '^(powershell|pwsh)$') { return ($null -ne (Get-BusquedaPesada ([string]$p.CommandLine) $true)) }
    return $false
}

# Procesos de busqueda con mas de $minMin minutos de vida que descienden del proceso Claude $claudePid
# (el de este hook). Si $claudePid es 0 no se sabe de quien son: no se cuenta ninguno.
function Select-BusquedasColgadas($procs, [datetime]$ahora, [int]$minMin, [int]$claudePid) {
    $res = @()
    if ($claudePid -le 0) { return $res }
    $mapa = @{}
    foreach ($p in $procs) { $mapa[[int]$p.ProcessId] = $p }
    foreach ($p in $procs) {
        if (-not (Test-EsBusquedaLarga $p) -or -not $p.CreationDate) { continue }
        $vida = [int](($ahora - $p.CreationDate).TotalMinutes)
        if ($vida -ge $minMin -and (Test-DescendeDe $p $mapa $claudePid)) {
            $res += [pscustomobject]@{ pid = $p.ProcessId; nombre = $p.Name; minutos = $vida; comando = [string]$p.CommandLine }
        }
    }
    return $res
}

# ---- Marcas de aviso: una vez por busqueda y sesion (no depende de stop_hook_active) ----

function Get-RutaMarca([string]$dir, [string]$sesion, $pidBusq) {
    $s = ($sesion -replace '[^\w.-]', '_')
    if (-not $s) { $s = 'sin-sesion' }
    return (Join-Path $dir ('agent-director-busqueda-{0}-{1}.flag' -f $s, $pidBusq))
}

function Select-SinAviso($lista, [string]$dir, [string]$sesion) {
    return @($lista | Where-Object { -not (Test-Path -LiteralPath (Get-RutaMarca $dir $sesion $_.pid)) })
}

function Set-MarcasAviso($lista, [string]$dir, [string]$sesion) {
    foreach ($x in $lista) { Set-Content -LiteralPath (Get-RutaMarca $dir $sesion $x.pid) -Value (Get-Date).ToString('o') }
}

function Remove-MarcasViejas([string]$dir, [int]$dias = 3) {
    $limite = (Get-Date).AddDays(-$dias)
    Get-ChildItem -LiteralPath $dir -Filter 'agent-director-busqueda-*.flag' -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt $limite } | Remove-Item -ErrorAction SilentlyContinue
}
