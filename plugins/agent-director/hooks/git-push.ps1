# Detecta si un comando Bash/PowerShell ejecuta 'git push' (logica pura; se carga con dot-source tras comun.ps1).
# Ante la duda se pregunta: un aviso de mas es barato, un push sin aviso no. Solo ASCII en este archivo.

# Opciones globales de git cuyo valor va en la palabra siguiente
$script:GitOpcValor = '^(-c|--git-dir|--work-tree|--namespace|--config-env|--attr-source|--super-prefix)$'
# Programas que ejecutan como comando el texto que reciben
$script:Interpretes = '^(bash|sh|zsh|dash|wsl|ssh|eval|powershell|pwsh|cmd|iex|invoke-expression)(\.exe)?$'

# Comentario, separador, palabra (con sus comillas y escapes) o comilla sin cerrar; el escape depende del shell
function Get-PatronTokens([bool]$ps) {
    if ($ps) { $dobles = '"(?:`[\s\S]|""|[^"`])*"'; $escape = '`'; $fuera = '`' }
    else { $dobles = '"(?:\\[\s\S]|[^"\\])*"'; $escape = '\\'; $fuera = '\\`' }
    $palabra = '(?:' + $dobles + '|''[^'']*''|\$\{[^}\r\n]*\}|' + $escape + '[\s\S]|[^\s;&|(){}<>"''' + $fuera + '])+'
    return '(?<com>(?<![^\s;&|()])#[^\r\n]*)|(?<sep>&&|\|\||\r?\n|[;&|(){}<>`])|(?<pal>' + $palabra + ')|(?<mala>["''])'
}

# Bash: contenido de cada `...` sin escapar dentro de comillas dobles (tambien se ejecuta)
function Get-Acentos([string]$t) {
    foreach ($m in [regex]::Matches($t, '\\[\s\S]|`(?<c>(?:\\[\s\S]|[^`\\])*)`')) {
        if ($m.Groups['c'].Success) { $m.Groups['c'].Value }
    }
}

# Valor de una palabra sin comillas ni escapes, y las subexpresiones $(...) que se ejecutan dentro de comillas dobles
function Expand-Palabra([string]$raw, [bool]$ps) {
    $subs = New-Object System.Collections.ArrayList
    if ($ps) { $rx = '"(?<d>(?:`[\s\S]|""|[^"`])*)"|''(?<s>(?:''''|[^''])*)''|`(?<e>[\s\S])' }
    else { $rx = '"(?<d>(?:\\[\s\S]|[^"\\])*)"|''(?<s>[^'']*)''|\\(?<e>[^A-Za-z0-9])' }
    $ev = [Text.RegularExpressions.MatchEvaluator] {
        param($m)
        if ($m.Groups['e'].Success) { return $m.Groups['e'].Value }
        if ($m.Groups['s'].Success) { return $m.Groups['s'].Value.Replace("''", "'") }
        $d = $m.Groups['d'].Value
        Get-Subexpresiones $d | ForEach-Object { [void]$subs.Add($_) }
        if ($ps) { return ($d -replace '`([\s\S])|"(")', '$1$2') }
        Get-Acentos $d | ForEach-Object { [void]$subs.Add($_) }
        return ($d -replace '\\(["\\$`])', '$1')
    }
    return @{ val = [regex]::Replace($raw, $rx, $ev); subs = $subs }
}

# Contenido de cada $(...) de un texto (parentesis balanceados)
function Get-Subexpresiones([string]$t) {
    foreach ($m in [regex]::Matches($t, '\$\((?<c>(?>[^()]+|\((?<n>)|\)(?<-n>))*)\)')) { $m.Groups['c'].Value }
}

# Tokens del comando: @{ sep = texto } o @{ raw; val; subs }. Lanza si hay una comilla sin cerrar
function Get-Tokens([string]$t, [bool]$ps) {
    foreach ($m in [regex]::Matches($t, (Get-PatronTokens $ps))) {
        if ($m.Groups['mala'].Success) { throw 'comilla sin cerrar' }
        if ($m.Groups['sep'].Success) { @{ sep = $m.Value } }
        elseif ($m.Groups['pal'].Success) {
            $p = Expand-Palabra $m.Value $ps
            @{ raw = $m.Value; val = $p.val; subs = $p.subs }
        }
    }
}

# Indice siguiente al valor de una opcion que empieza en $j; salta entero un grupo (...) o $(...)
function Skip-Valor($toks, [int]$j) {
    if ($j -lt $toks.Count -and $toks[$j].val -eq '$') { $j++ }
    if ($j -ge $toks.Count -or $toks[$j].sep -ne '(') { return ($j + 1) }
    $nivel = 0
    for (; $j -lt $toks.Count; $j++) {
        if ($toks[$j].sep -eq '(') { $nivel++ }
        elseif ($toks[$j].sep -eq ')') { $nivel-- }
        if ($nivel -eq 0) { break }
    }
    return ($j + 1)
}

# $true si tras el 'git' de la posicion $i (y sus opciones globales) el subcomando es push
function Test-SubcomandoPush($toks, [int]$i) {
    $j = $i + 1
    while ($j -lt $toks.Count -and -not $toks[$j].sep) {
        $v = $toks[$j].val
        if ($v -match $script:GitOpcValor) { $j = Skip-Valor $toks ($j + 1) }
        elseif ($v.StartsWith('-')) { $j++ }
        else { return (($v -split ',')[0] -eq 'push') }
    }
    return $false
}

# $true si la palabra ejecuta git; en PowerShell puede ir pegada a una asignacion ($r=git)
function Test-EsGit([string]$v, [bool]$ps) {
    if ($ps) { $v = $v -replace '^(\$(\{[^}]*\}|[\w:.]+))?[-+*/%]?=', '' }
    return (($v -split '[\\/]')[-1] -match '^git(\.exe|\.cmd)?$')
}

# Start-Process recibe los argumentos como texto o lista: basta que la sentencia nombre git y push
function Test-StartProcessPush($palabras) {
    $v = @($palabras | ForEach-Object { $_.val })
    if (-not ($v -match '^(start-process|saps|start)$')) { return $false }
    $p = @($v -split '[\s,"'']+|^-a\w*:')
    return [bool](($p -match '(^|[\\/])git(\.exe|\.cmd)?$') -and ($p -contains 'push'))
}

# Textos que un interprete de la sentencia ejecutaria: palabras con comillas y cuerpos de heredoc/here-string.
# Sin interprete, de los cuerpos solo se ejecutan las subexpresiones $(...)
function Get-TextosEjecutados($palabras, $cuerpos) {
    $interprete = ''
    foreach ($p in $palabras) {
        $nombre = ($p.val -split '[\\/]')[-1]
        if ($nombre -match $script:Interpretes) { $interprete = $nombre }
    }
    $ps = $interprete -match '^(powershell|pwsh|cmd|iex|invoke-expression)'
    foreach ($p in $palabras) {
        if ($p.val -match '^\x01(\d+)\x01$') {
            $b = $cuerpos[[int]$Matches[1]]
            if ($interprete) { @{ texto = $b; ps = $ps } }
            else { Get-Subexpresiones $b | ForEach-Object { @{ texto = $_; ps = $false } } }
        }
        elseif ($interprete -and $p.val -cne $p.raw) { @{ texto = $p.val; ps = $ps } }
    }
}

# Sentencias (separadas por ; && || & o salto de linea; las tuberias no separan) como listas de palabras
function Get-Sentencias($toks) {
    $act = New-Object System.Collections.ArrayList
    foreach ($k in $toks) {
        if (-not $k.sep) { [void]$act.Add($k) }
        elseif ($k.sep -match '^(;|&&|\|\||&|\r?\n)$') {
            , $act.ToArray()
            $act.Clear()
        }
    }
    , $act.ToArray()
}

function Test-ScriptPush([string]$cmd, [bool]$ps, [int]$nivel) {
    if ($nivel -gt 5) { throw 'demasiados niveles' }
    # continuacion de linea
    if ($ps) { $cmd = $cmd -replace '`\r?\n', ' ' } else { $cmd = $cmd -replace '\\\r?\n', '' }
    # 2>&1 y similares no separan sentencias
    $sp = Split-Cuerpos ($cmd -replace '\d?>&\d', ' ')
    $toks = @(Get-Tokens $sp.texto $ps)
    for ($i = 0; $i -lt $toks.Count; $i++) {
        $k = $toks[$i]
        if ($k.sep) { continue }
        if ((Test-EsGit $k.val $ps) -and (Test-SubcomandoPush $toks $i)) { return $true }
        foreach ($s in $k.subs) { if (Test-ScriptPush $s $ps ($nivel + 1)) { return $true } }
    }
    foreach ($sent in @(Get-Sentencias $toks)) {
        if (Test-StartProcessPush $sent) { return $true }
        foreach ($x in @(Get-TextosEjecutados $sent $sp.cuerpos)) {
            if (Test-ScriptPush $x.texto $x.ps ($nivel + 1)) { return $true }
        }
    }
    return $false
}

# $shell: nombre de la herramienta ('Bash' o 'PowerShell')
function Test-GitPush([string]$cmd, [string]$shell) {
    $plano = $cmd -replace '["''`\\]', ''
    if ($plano -notmatch 'push' -or $plano -notmatch 'git') { return $false }
    # si el analisis falla, se pregunta
    try { return (Test-ScriptPush $cmd ($shell -eq 'PowerShell') 0) }
    catch { return $true }
}
