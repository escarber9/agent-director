# Funciones y valores compartidos por los hooks (se carga con dot-source: . "$PSScriptRoot\comun.ps1").
# Solo ASCII en este archivo (PowerShell 5.1 lee sin BOM como ANSI).

# Una sola lista de extensiones de codigo para guardia, auditoria y la busqueda de proyectos.
$script:ExtCodigo = @(
    '.py', '.pyw', '.lua', '.luau', '.js', '.mjs', '.cjs', '.ts', '.tsx', '.jsx', '.vue', '.svelte',
    '.cs', '.gd', '.java', '.kt', '.kts', '.ps1', '.psm1', '.sh', '.html', '.css', '.scss',
    '.cpp', '.cc', '.c', '.h', '.hpp', '.rs', '.go', '.rb', '.php', '.swift', '.ipynb'
)

# Extension en minusculas sin lanzar con rutas invalidas ('' si no hay)
function Get-Ext($ruta) {
    if ([string]$ruta -match '\.(\w+)$') { return '.' + $Matches[1].ToLower() }
    return ''
}

function Test-EsCodigo($ruta) { return ($script:ExtCodigo -contains (Get-Ext $ruta)) }

# Entero de una variable de entorno, o el valor por defecto
function Get-IntEnv([string]$nombre, [int]$defecto) {
    $v = [Environment]::GetEnvironmentVariable($nombre)
    if ($v -match '^\d+$') { return [int]$v }
    return $defecto
}

# Opcion del plugin: userConfig (CLAUDE_PLUGIN_OPTION_<NOMBRE>), luego la variable <NOMBRE>, luego el valor por defecto
function Get-OpcionPlugin([string]$nombre, [int]$defecto) {
    $opt = [Environment]::GetEnvironmentVariable('CLAUDE_PLUGIN_OPTION_' + $nombre)
    if ($opt -match '^\d+$') { return [int]$opt }
    return (Get-IntEnv $nombre $defecto)
}

# Opcion de texto del plugin: userConfig (CLAUDE_PLUGIN_OPTION_<NOMBRE>), luego la variable <NOMBRE>; '' si no hay
function Get-OpcionTexto([string]$nombre) {
    foreach ($n in @(('CLAUDE_PLUGIN_OPTION_' + $nombre), $nombre)) {
        $v = ([string][Environment]::GetEnvironmentVariable($n)).Trim()
        if ($v) { return $v }
    }
    return ''
}

# Idioma del sistema (dos letras). AUDIT_CULTURA solo para pruebas; si falla la lectura, 'es'
function Get-IdiomaSistema {
    if ($env:AUDIT_CULTURA) { return $env:AUDIT_CULTURA.Trim().ToLower() }
    try { return (Get-UICulture).TwoLetterISOLanguageName.ToLower() }
    catch { return 'es' }
}

# Idioma de los mensajes del plugin: 'es' o 'en'.
# Opcion audit_idioma (CLAUDE_PLUGIN_OPTION_AUDIT_IDIOMA) o variable AUDIT_IDIOMA; si no hay o no es es/en,
# automatico: interfaz de Windows en espanol -> 'es'; cualquier otra -> 'en'.
function Get-IdiomaPlugin {
    $o = (Get-OpcionTexto 'AUDIT_IDIOMA').ToLower()
    if ($o -match '^(es|en)') { return $Matches[1] }
    if ((Get-IdiomaSistema) -eq 'es') { return 'es' }
    return 'en'
}

# Mensaje de una tabla @{ es = @{ clave = texto }; en = @{ ... } } en el idioma del plugin (si falta, el espanol).
# Los textos llevan marcadores {0}, {1}... que se rellenan con $valores.
function Get-Texto($tabla, [string]$clave, [object[]]$valores = @()) {
    $t = $tabla[(Get-IdiomaPlugin)][$clave]
    if ($null -eq $t) { $t = $tabla['es'][$clave] }
    if ($valores.Count -eq 0) { return [string]$t }
    return ([string]$t -f $valores)
}

# Carpeta .claude del usuario: CLAUDE_CONFIG_DIR o %USERPROFILE%\.claude
function Get-UserClaudeDir {
    if ($env:CLAUDE_CONFIG_DIR) { return $env:CLAUDE_CONFIG_DIR }
    return (Join-Path $env:USERPROFILE '.claude')
}

# Base de la configuracion (AUDIT_CLAUDE_DIR solo para pruebas)
function Get-ConfigDir {
    if ($env:AUDIT_CLAUDE_DIR) { return $env:AUDIT_CLAUDE_DIR }
    return (Get-UserClaudeDir)
}

# Destino del respaldo ($null = respaldo desactivado)
function Get-RespaldoDir {
    if ($env:AUDIT_RESPALDO) { return $env:AUDIT_RESPALDO }
    return $null
}

# Quita los cuerpos de heredoc (bash) y here-string (PowerShell). Devuelve texto sin cuerpos y los cuerpos.
function Split-Cuerpos([string]$cmd) {
    $cuerpos = New-Object System.Collections.ArrayList
    $rxs = @(
        @('<<-?[ \t]*([''"]?)(\w+)\1(?<resto>[^\r\n]*)\r?\n(?<b>.*?)\r?\n[ \t]*\2[ \t]*(?=\r?\n|$)', $true),
        @('@([''"])[ \t]*\r?\n(?<b>.*?)\r?\n\1@', $false)
    )
    $texto = $cmd
    foreach ($par in $rxs) {
        $conResto = $par[1]
        # En lugar de cada cuerpo queda una marca \x01N\x01 (N = indice en $cuerpos) para ligarlo a su comando
        $ev = [Text.RegularExpressions.MatchEvaluator]{
            param($m)
            [void]$cuerpos.Add($m.Groups['b'].Value)
            $r = ' ' + [char]1 + ($cuerpos.Count - 1) + [char]1 + ' '
            if ($conResto) { $r += $m.Groups['resto'].Value }
            return $r
        }
        $texto = [regex]::Replace($texto, $par[0], $ev, 'Singleline')
    }
    return @{ texto = $texto; cuerpos = @($cuerpos) }
}

# Mascara de comillas: $true en los caracteres que estan dentro de un literal entre comillas
function Get-MascaraComillas([string]$t) {
    $mask = New-Object 'bool[]' ($t.Length + 1)
    $q = [char]0
    for ($i = 0; $i -lt $t.Length; $i++) {
        $c = $t[$i]
        if ($q -ne [char]0) {
            if ($c -eq [char]96 -and $q -eq [char]34) { $mask[$i] = $true; $i++; if ($i -lt $t.Length) { $mask[$i] = $true }; continue }
            if ($c -eq $q) { $q = [char]0 } else { $mask[$i] = $true }
        }
        elseif ($c -eq [char]34 -or $c -eq [char]39) { $q = $c }
    }
    return , $mask
}

# Sentencia que contiene la posicion $idx: entre ; / salto de linea / && fuera de comillas
function Get-SentenciaEn([string]$t, [bool[]]$mask, [int]$idx) {
    $ini = 0
    for ($i = [Math]::Min($idx, $t.Length) - 1; $i -ge 0; $i--) {
        if ($mask[$i]) { continue }
        $c = $t[$i]
        if ($c -eq ';' -or $c -eq "`n" -or ($c -eq '&' -and $i -gt 0 -and $t[$i - 1] -eq '&')) { $ini = $i + 1; break }
    }
    $fin = $t.Length
    for ($i = [Math]::Min($idx, $t.Length); $i -lt $t.Length; $i++) {
        if ($mask[$i]) { continue }
        $c = $t[$i]
        if ($c -eq ';' -or $c -eq "`n" -or ($c -eq '&' -and $i + 1 -lt $t.Length -and $t[$i + 1] -eq '&')) { $fin = $i; break }
    }
    return $t.Substring($ini, $fin - $ini)
}

# Lineas que escribe una sentencia: sus cuerpos ligados (heredoc/here-string) mas su propio texto
function Get-LineasSentencia([string]$sent, $cuerpos) {
    $n = 0
    foreach ($mm in [regex]::Matches($sent, '\x01(\d+)\x01')) {
        $k = [int]$mm.Groups[1].Value
        if ($k -lt @($cuerpos).Count) { $n += Get-LineasTexto $cuerpos[$k] }
    }
    return ($n + (Get-LineasTexto ([regex]::Replace($sent, '\x01\d+\x01', ''))))
}

function Get-LineasTexto([string]$s) {
    if (-not $s) { return 0 }
    $t = $s.TrimEnd("`r", "`n")
    if (-not $t) { return 0 }
    return ($t -split "`n").Count
}

# Separa argumentos de un segmento de comando: posicionales y banderas (con valor si esta en $valFlags)
function Get-ArgsComando([string]$seg, [string[]]$valFlags) {
    $pos = @(); $flags = @{}
    $toks = @([regex]::Matches($seg, '"[^"]*"|''[^'']*''|[^\s"'']+') | ForEach-Object { $_.Value })
    for ($i = 0; $i -lt $toks.Count; $i++) {
        $t = $toks[$i]
        if ($t -match '^\x01\d+\x01$') { continue }
        if ($t -match '^-+([A-Za-z]\w*)(:(.+))?$') {
            $n = $Matches[1].ToLower()
            if ($Matches[3]) { $flags[$n] = $Matches[3].Trim('"', "'") }
            elseif (($valFlags -contains $n) -and ($i + 1 -lt $toks.Count)) { $i++; $flags[$n] = $toks[$i].Trim('"', "'") }
            else { $flags[$n] = $true }
        }
        else { $pos += $t.Trim('"', "'") }
    }
    return @{ pos = $pos; flags = $flags }
}

# Patrones y banderas de Get-EscrituraShell
$script:ShTok = '("[^"]*"|''[^'']*''|[^\s,)"'';|&<>]+)'
$script:ShAncla = '(?:^|[|;&({\r\n])[ \t]*(?:&[ \t]*)?'
$script:ShSeg = '((?:"[^"]*"|''[^'']*''|[^|;&\r\n"''])*)'
$script:ShValFlags = @('value', 'encoding', 'width', 'stream', 'filter', 'include', 'exclude', 'delimiter', 'itemtype', 'type', 'path', 'literalpath', 'filepath', 'destination', 'pspath', 'erroraction')
$script:ShPathFlags = @('path', 'literalpath', 'filepath', 'pspath')

# Registra una escritura de texto: ruta y lineas de su propia sentencia. $ctx: t, mask, sp, esc, dest
function Add-EscrituraCtx($ctx, $ruta, $idx) {
    if (-not $ruta) { return }
    $sent = Get-SentenciaEn $ctx.t $ctx.mask $idx
    [void]$ctx.esc.Add(@{ ruta = [string]$ruta; lineas = (Get-LineasSentencia $sent $ctx.sp.cuerpos) })
}

# Destino de Set-Content/Add-Content/...: una bandera de ruta o el primer argumento posicional
function Get-DestinoEscritura($a) {
    foreach ($f in $script:ShPathFlags) { if (($a.flags[$f] -is [string]) -and $a.flags[$f]) { return $a.flags[$f] } }
    if ($a.pos.Count -gt 0) { return $a.pos[0] }
    return $null
}

# PowerShell: Set-Content / Add-Content / Out-File / Tee-Object / tee / New-Item -Value
function Find-EscriturasPowerShell($ctx) {
    foreach ($m in [regex]::Matches($ctx.t, $script:ShAncla + '(Set-Content|Add-Content|Out-File|Tee-Object|New-Item|tee(?=\s|$))\b' + $script:ShSeg, 'IgnoreCase')) {
        if ($ctx.mask[$m.Groups[1].Index]) { continue }
        $verbo = $m.Groups[1].Value.ToLower()
        $a = Get-ArgsComando $m.Groups[2].Value $script:ShValFlags
        if ($verbo -eq 'new-item' -and -not $a.flags.ContainsKey('value')) { continue }
        $d = Get-DestinoEscritura $a
        if ($d) { Add-EscrituraCtx $ctx $d $m.Groups[1].Index }
    }
}

# Destino de copiar/mover: -Destination o el ultimo argumento
function Get-DestinoCopia($a) {
    if ($a.flags['destination'] -is [string]) { return $a.flags['destination'] }
    $hayOrigen = $false
    foreach ($f in $script:ShPathFlags) { if ($a.flags.ContainsKey($f)) { $hayOrigen = $true } }
    if ($a.pos.Count -ge 2 -or ($hayOrigen -and $a.pos.Count -ge 1)) { return $a.pos[$a.pos.Count - 1] }
    return $null
}

# Copiar / mover hacia un archivo (no escribe texto nuevo)
function Find-CopiasMovimientos($ctx) {
    foreach ($m in [regex]::Matches($ctx.t, $script:ShAncla + '(Copy-Item|Move-Item|cp|mv|copy|move)(?=\s|$)' + $script:ShSeg, 'IgnoreCase')) {
        if ($ctx.mask[$m.Groups[1].Index]) { continue }
        $a = Get-ArgsComando $m.Groups[2].Value $script:ShValFlags
        $d = Get-DestinoCopia $a
        if ($d) { [void]$ctx.dest.Add($d) }
    }
}

# .NET: [IO.File]::WriteAllText(ruta, ...) / AppendAllText / Create ; Copy/Move(origen, destino)
function Find-EscriturasNet($ctx) {
    foreach ($m in [regex]::Matches($ctx.t, '\[(?:System\.)?IO\.File\]::(?:Write|Append|Create)\w*\(\s*' + $script:ShTok, 'IgnoreCase')) {
        if (-not $ctx.mask[$m.Index]) { Add-EscrituraCtx $ctx $m.Groups[1].Value.Trim('"', "'") $m.Index }
    }
    foreach ($m in [regex]::Matches($ctx.t, '\[(?:System\.)?IO\.File\]::(?:Copy|Move)\(\s*' + $script:ShTok + '\s*,\s*' + $script:ShTok, 'IgnoreCase')) {
        if (-not $ctx.mask[$m.Index]) { [void]$ctx.dest.Add($m.Groups[2].Value.Trim('"', "'")) }
    }
}

# Redireccion > / >> hacia algo con extension (se ignoran 2>&1, >$null, >/dev/null, >= y los > dentro de comillas)
function Find-Redirecciones($ctx) {
    foreach ($m in [regex]::Matches($ctx.t, '(?<![\d&<>=\-|])>{1,2}(?![&=>])[ \t]*' + $script:ShTok)) {
        if ($ctx.mask[$m.Index]) { continue }
        $d = $m.Groups[1].Value.Trim('"', "'")
        if ($d -match '\.\w{1,8}$') { Add-EscrituraCtx $ctx $d $m.Index }
    }
}

# Une destinos y escrituras (sin $null, /dev/null ni nul) en el resultado final
function Get-ResultadoEscritura($ctx) {
    $nulo = '^(\$null|/dev/null|nul)$'
    $escF = @($ctx.esc | Where-Object { $_.ruta -and ($_.ruta -notmatch $nulo) })
    $todos = @(@($ctx.dest) + @($escF | ForEach-Object { $_.ruta }))
    $ds = @($todos | Where-Object { $_ -and ($_ -notmatch $nulo) } | Select-Object -Unique)
    $porRuta = @{}
    foreach ($e in $escF) { if (-not $porRuta.ContainsKey($e.ruta) -or $porRuta[$e.ruta] -lt $e.lineas) { $porRuta[$e.ruta] = $e.lineas } }
    $escrituras = @($porRuta.Keys | ForEach-Object { @{ ruta = $_; lineas = [int]$porRuta[$_] } })
    $max = 0
    foreach ($e in $escrituras) { if ($e.lineas -gt $max) { $max = $e.lineas } }
    return @{ destinos = $ds; escrituras = $escrituras; lineas = $max }
}

# Ruta de un destino de shell vista desde Windows: /d/x -> D:\x. '' si no se puede situar (/tmp, ~, variables)
function Convert-RutaShell([string]$d) {
    if ($d -match '^(\$|~|%[^%\\/]+%|/tmp(/|$))') { return '' }
    if ($d -match '^/([A-Za-z])/(.*)$') { return ($Matches[1].ToUpper() + ':\' + ($Matches[2] -replace '/', '\')) }
    return $d
}

# Filtro barato antes de Get-EscrituraShell (lento en cientos de comandos): $false = seguro que no escribe nada.
# Debe cubrir todo lo que ese analisis detecta.
function Test-PuedeEscribir([string]$cmd) {
    return ($cmd -match '-Content|Out-File|Tee-Object|New-Item|\btee\b|copy|move|\bcp\b|\bmv\b|IO\.File|(?<![\d&<>=\-|])>{1,2}(?![&=>])(?![ \t]*(?:/dev/null|\$null))')
}

# El comando hace un commit: 'commit' es el subcomando de git (tras sus opciones globales), no un argumento
function Test-EsCommit([string]$cmd) {
    $val = '(?:"[^"]*"|''[^'']*''|[^\s"''|;&])+'
    $rx = '\bgit(?:\.exe)?(?:\s+(?:-[Cc]\s+' + $val + '|--?[\w-]+(?:=' + $val + ')?))*\s+commit(?![\w-])'
    # Sin cuerpos de heredoc ni lineas de comentario (sus apostrofos descuadran la mascara): un git entre comillas es texto
    $t = (Split-Cuerpos $cmd).texto -replace '(?m)^[ \t]*#.*$', ''
    $mask = Get-MascaraComillas $t
    foreach ($m in [regex]::Matches($t, $rx, 'IgnoreCase')) { if (-not $mask[$m.Index]) { return $true } }
    return $false
}

# Archivos que un comando Bash/PowerShell escribe (mejor esfuerzo).
# Devuelve @{ destinos = rutas de todo lo que toca (escribir, copiar o mover);
#             escrituras = @(@{ ruta; lineas }) solo las que escriben texto (Set-Content, >, tee, heredoc...);
#             lineas = maximo de lineas de una escritura de texto (0 si no hay) }.
# Copiar/mover no escribe texto nuevo: no cuenta lineas. Las lineas de cada destino son las de su propia
# sentencia (cuerpos de heredoc/here-string ligados a ella + su texto), nunca las del comando entero.
function Get-EscrituraShell([string]$cmd) {
    $sp = Split-Cuerpos $cmd
    $ctx = @{
        t = $sp.texto; sp = $sp; mask = (Get-MascaraComillas $sp.texto)
        dest = (New-Object System.Collections.ArrayList); esc = (New-Object System.Collections.ArrayList)
    }
    Find-EscriturasPowerShell $ctx
    Find-CopiasMovimientos $ctx
    Find-EscriturasNet $ctx
    Find-Redirecciones $ctx
    return (Get-ResultadoEscritura $ctx)
}
