$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
# Hook Stop "auditor": determinista, sin IA. Nunca rompe la sesion (siempre exit 0).
. (Join-Path $PSScriptRoot 'comun.ps1')
. (Join-Path $PSScriptRoot 'lib-limite.ps1')

# Mensajes visibles (informe, toast, razon del bloqueo) en espanol e ingles; marcadores {0}, {1}...
$script:Msg = @{
    es = @{
        titulo = '🔍 Auditoría (hook, no IA):'
        curso = '⏳ En curso: {0} agente(s) trabajando ({1})'
        usado = '✅ {0} usado'
        noUsadoRazon = '⚠️ No se usó {0} (se cambió código) — según el director: {1}'
        noUsado = '❌ {0} NO usado (se cambió código)'
        lecturas = '⚠️ El líder leyó/buscó {0} veces directamente (debería usar Explore)'
        sinGit = '⚠️ Sin git en esta carpeta'
        limpioCommit = '✅ Sin cambios pendientes (commit hecho)'
        limpio = '✅ Sin cambios pendientes'
        sinCommit = '❌ {0} archivos sin commit'
        motivoSinCommit = '{0} archivos sin commit'
        bloqueadas = '⚠️ {0} acción(es) bloqueada(s) por hooks'
        sinUsar = 'sin usar'
        respaldoOk = '✅ Respaldo de configuración al día'
        respaldoViejo = '⚠️ Respaldo desactualizado: {0}'
        respaldoSinCommit = '⚠️ Respaldo sin commit en {0}'
        linterOk = '✅ Linter y hook de pruebas configurados'
        linterFalta = '⚠️ Proyecto sin linter/hook de pruebas (.claude\settings.json)'
        todoOrden = '✅ Todo en orden'
        avisoLider = '⚠️ El líder hizo {0} ediciones de código y {1} comandos directamente (debería delegar)'
        toast = 'Auditoría Claude'
        subCortado = '⚠️ Lectura de subagentes cortada por tiempo: solo cuenta lo leído'
        reason = 'Auditor: falta {0}. Complétalos o escribe una línea `Sin <paso>: <razón>` (ej. `Sin tester: cambio mínimo`).'
    }
    en = @{
        titulo = '🔍 Audit (hook, not AI):'
        curso = '⏳ In progress: {0} agent(s) working ({1})'
        usado = '✅ {0} used'
        noUsadoRazon = '⚠️ {0} was not used (code changed) — per the director: {1}'
        noUsado = '❌ {0} NOT used (code changed)'
        lecturas = '⚠️ The leader read/searched directly {0} times (should use Explore)'
        sinGit = '⚠️ No git in this folder'
        limpioCommit = '✅ No pending changes (commit done)'
        limpio = '✅ No pending changes'
        sinCommit = '❌ {0} files without commit'
        motivoSinCommit = '{0} files without commit'
        bloqueadas = '⚠️ {0} action(s) blocked by hooks'
        sinUsar = 'unused'
        respaldoOk = '✅ Configuration backup up to date'
        respaldoViejo = '⚠️ Backup out of date: {0}'
        respaldoSinCommit = '⚠️ Backup has no commit in {0}'
        linterOk = '✅ Linter and test hook configured'
        linterFalta = '⚠️ Project without linter/test hook (.claude\settings.json)'
        todoOrden = '✅ All in order'
        avisoLider = '⚠️ The leader made {0} code edits and {1} commands directly (should delegate)'
        toast = 'Claude Audit'
        subCortado = '⚠️ Subagent reading cut by the time limit: only what was read counts'
        reason = 'Auditor: missing {0}. Complete them or write a line `Without <step>: <reason>` (e.g. `Without tester: minimal change`).'
    }
}
function Get-Msg([string]$clave, [object[]]$valores = @()) { return (Get-Texto $script:Msg $clave $valores) }

# JSON de una linea del transcript; $null si es enorme (>2 MB) o no se puede leer
function ConvertFrom-LineaJson([string]$l) {
    # Una captura pegada pasa de 2 MB: se vacia su base64 (no se usa) para poder leer el mensaje
    if ($l.Length -gt 2000000) { $l = $l -replace '"(data|base64)":"[A-Za-z0-9+/=]{1000,}"', '"$1":""' }
    if (-not $l -or $l.Length -gt 2000000) { return $null }
    try { return ($l | ConvertFrom-Json) } catch { return $null }
}

# Firma barata del archivo (longitud + fecha) para saber si hay que releerlo
function Get-FirmaArchivo($ruta) {
    try { $fi = Get-Item -LiteralPath $ruta -ErrorAction Stop; return "$($fi.Length)|$($fi.LastWriteTimeUtc.Ticks)" }
    catch { return '' }
}

function Get-TextoBloque($c) {
    if ($null -eq $c) { return '' }
    if ($c -is [string]) { return $c }
    $partes = @()
    foreach ($b in @($c)) {
        if ($b -is [string]) { $partes += $b }
        elseif ($b.text) { $partes += [string]$b.text }
    }
    return ($partes -join "`n")
}

# Textos que llegan como mensaje "user" pero no son del usuario (reportes de agentes, eventos)
function Test-TextoAutomatico($t) {
    $t = [regex]::Replace([string]$t, '^\s*(<system-reminder>.*?</system-reminder>\s*)+', '', 'Singleline')
    $t = $t.TrimStart()
    foreach ($p in @('Another Claude session sent a message', '<task-notification', '<agent-message', '<side-sessions-event', '<ci-monitor-event', 'Stop hook feedback', 'Auditor:')) {
        if ($t.StartsWith($p, [StringComparison]::Ordinal)) { return $true }
    }
    return $false
}

function Test-MensajeUsuario($e) {
    if ($e.type -ne 'user' -or $e.isSidechain -eq $true -or $e.isMeta -eq $true) { return $false }
    $c = $e.message.content
    if ($c -is [string]) { return (($c.Trim().Length -gt 0) -and -not (Test-TextoAutomatico $c)) }
    $partes = @(); $hay = $false
    foreach ($b in @($c)) { if ($b.type -eq 'text') { $hay = $true; $partes += [string]$b.text } }
    if (-not $hay) { return $false }
    return (-not (Test-TextoAutomatico ($partes -join "`n")))
}

# Razon dada por el director: linea "Sin tester: ..." / "Without tester: ..." (o reviewer; admite viñetas y negritas)
function Get-Razon($texto, $quien) {
    $rx = '(?i)^[\s\-\*]*(?:Sin|Without) ' + $quien + '\**:\s*\**\s*(\S.*?)[\s\*]*$'
    foreach ($ln in ([string]$texto -split "`r?`n")) {
        # linea entera entre acentos graves
        if ($ln -match '^[\s\-\*]*`(.*)`[\s\*\.]*$') { $ln = $Matches[1] }
        if ($ln -match $rx) {
            $r = $Matches[1]
            # el marcador literal de la plantilla no es una razon
            if ($r -match '^[\s\*`]*<(?:raz\S{1,4}n|reason)>[\s\*`]*$') { continue }
            return $r
        }
    }
    return ''
}

# Lee el siguiente bloque (hacia atras) del transcript y devuelve sus lineas; $null si no tiene salto de linea
# (la linea incompleta pasa al bloque siguiente). $st: fs, enc, pos, resto.
function Read-BloqueAtras($st) {
    $fs = $st.fs
    $n = [int][Math]::Min(65536, $st.pos); $st.pos -= $n
    $buf = New-Object byte[] ($n + $st.resto.Length)
    [void]$fs.Seek($st.pos, [IO.SeekOrigin]::Begin)
    $leidos = 0
    while ($leidos -lt $n) { $k = $fs.Read($buf, $leidos, $n - $leidos); if ($k -le 0) { break }; $leidos += $k }
    [Array]::Copy($st.resto, 0, $buf, $n, $st.resto.Length)
    # Lo anterior al primer salto de linea es una linea incompleta: pasa al bloque siguiente
    $nl = -1
    if ($st.pos -gt 0) {
        $nl = [Array]::IndexOf($buf, [byte]10)
        if ($nl -lt 0) { $st.resto = $buf; return $null }
        $st.resto = New-Object byte[] $nl
        [Array]::Copy($buf, 0, $st.resto, 0, $nl)
    }
    $txt = $st.enc.GetString($buf, $nl + 1, $buf.Length - $nl - 1)
    return , ($txt -split "`n")
}

# Los tool_result (tienen "tool_use_id") no son mensajes del usuario: no se parsean aqui
# (siguen en $rev; el bucle principal los lee para bloqueos y agentes async)
function Test-LineaUsuarioReal([string]$l) {
    if (-not ($l.Contains('"type":"user"') -and -not $l.Contains('"tool_use_id"'))) { return $false }
    $eu = ConvertFrom-LineaJson $l
    return [bool]($eu -and (Test-MensajeUsuario $eu))
}

# Anade al final de $st.rev las lineas de $ls de atras hacia delante; marca $st.hallado al llegar al mensaje del usuario
function Add-LineasInversas($st, $ls) {
    for ($i = $ls.Count - 1; $i -ge 0; $i--) {
        $l = $ls[$i].TrimEnd("`r")
        if (-not $l.Trim()) { continue }
        [void]$st.rev.Add($l)
        if (Test-LineaUsuarioReal $l) { $st.hallado = $true; break }
    }
}

# Turno actual: lee el transcript desde el final en bloques de 64 KB y devuelve las lineas desde el
# ultimo mensaje real del usuario hasta el final (nada si no hay ninguno). No lee el archivo entero.
function Get-TurnoActual($ruta) {
    $fs = $null
    try {
        $fs = New-Object IO.FileStream($ruta, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        $st = @{ fs = $fs; enc = (New-Object Text.UTF8Encoding $false); pos = $fs.Length; resto = (New-Object byte[] 0); rev = (New-Object System.Collections.ArrayList); hallado = $false }
        while ($st.pos -gt 0 -and -not $st.hallado) {
            $ls = Read-BloqueAtras $st
            if ($null -eq $ls) { continue }
            Add-LineasInversas $st $ls
        }
        if (-not $st.hallado) { return }
        $arr = $st.rev.ToArray()
        [Array]::Reverse($arr)
        return $arr
    }
    catch { return }
    finally { if ($fs) { $fs.Dispose() } }
}

# El ultimo texto del asistente en esas lineas coincide con el que trae el hook?
function Test-UltimoTexto($lineas, $lam) {
    $obj = ([string]$lam).Trim()
    $ls = @($lineas)
    for ($i = $ls.Count - 1; $i -ge 0; $i--) {
        $l = [string]$ls[$i]
        if (-not ($l.Contains('"type":"assistant"') -and $l.Contains('"type":"text"'))) { continue }
        $e = ConvertFrom-LineaJson $l
        if (-not $e -or $e.type -ne 'assistant' -or $e.isSidechain -eq $true) { continue }
        $txt = ''
        foreach ($b in @($e.message.content)) { if ($b.type -eq 'text' -and ([string]$b.text).Trim()) { $txt = ([string]$b.text).Trim() } }
        if (-not $txt) { continue }
        return (($txt -eq $obj) -or $txt.EndsWith($obj) -or $obj.EndsWith($txt))
    }
    return $false
}

# Estado de un paso: ok | omitido (con razon del director) | falta | na (no aplica)
function Get-EstadoPaso($usado, $aplica, $razon) {
    if ($usado) { return 'ok' }
    if (-not $aplica) { return 'na' }
    if ($razon) { return 'omitido' }
    return 'falta'
}

# Lista ordenada de los 6 pasos a partir de un hashtable paso -> @(estado, motivo)
function New-Pasos($est) {
    $sal = @()
    foreach ($n in 'Explore', 'implementer', 'tester', 'reviewer', 'commit') {
        $e = if ($est.ContainsKey($n)) { $est[$n] } else { @('na', '') }
        $sal += [ordered]@{ paso = $n; estado = [string]$e[0]; motivo = [string]$e[1] }
    }
    return $sal
}

function Get-Fase($cwd) {
    try {
        if (-not $cwd) { return '' }
        $p = Join-Path $cwd 'PROGRESO.md'
        if (-not (Test-Path -LiteralPath $p)) { return '' }
        foreach ($l in [IO.File]::ReadLines($p)) {
            $t = $l.Trim()
            if ($t -and ($t.StartsWith('#') -or $t -match 'Fase|Phase')) { return $t.Substring(0, [Math]::Min(120, $t.Length)) }
        }
    }
    catch { Write-Verbose "ignorado (best effort): $_" }
    return ''
}

# Registro jsonl para el panel. Cualquier error se ignora.
function Get-RegistroPath {
    if ($env:AUDIT_REGISTRO) { return $env:AUDIT_REGISTRO }
    return (Join-Path (Get-UserClaudeDir) 'auditoria\registro.jsonl')
}

# Anti-bucle: un solo bloqueo por turno (clave = sesion + inicio del turno), guardado junto al registro
function Test-YaBloqueado($clave) {
    try {
        $f = Join-Path (Split-Path -Parent (Get-RegistroPath)) 'bloqueos.txt'
        if (-not (Test-Path -LiteralPath $f)) { return $false }
        return (@([IO.File]::ReadAllLines($f)) -contains $clave)
    }
    catch { return $false }
}
function Set-Bloqueado($clave) {
    try {
        $f = Join-Path (Split-Path -Parent (Get-RegistroPath)) 'bloqueos.txt'
        $dir = Split-Path -Parent $f
        if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $l = @(); if (Test-Path -LiteralPath $f) { $l = @([IO.File]::ReadAllLines($f)) }
        $l = @($l + $clave | Select-Object -Last 200)
        [IO.File]::WriteAllLines($f, [string[]]$l, (New-Object Text.UTF8Encoding $false))
    }
    catch { Write-Verbose "ignorado (best effort): $_" }
}

# Ruta absoluta normalizada (relativa al cwd si hace falta)
function Resolve-Archivo($f, $cwd) {
    $f = ([string]$f) -replace '/', '\'
    if ($f -notmatch '^[A-Za-z]:\\' -and $cwd) { $f = Join-Path $cwd $f }
    return $f
}

function New-EstadoAuditoria {
    return @{
        entrada = $null; tp = ''; cwd = $null; lineasTr = @(); lamEnTr = $false
        entradas = $null; terminados = @{}
        agentes = @{}; lanz = (New-Object System.Collections.ArrayList); asyncIds = @{}
        bloqTextos = @(); textoAsist = ''; ultimoTexto = ''; editados = @()
        trabajo = $false; bloqueos = 0; nEdit = 0; nCmd = 0; nLect = 0; hizoCommit = $false
        avisado = $false; ctx = [long]0; agList = @(); pendTipos = @(); pend = 0
        maxEdit = 4; maxCmd = 6; maxLect = 5; avisos = @()
        archivos = @(); pasos = @(); lineas = @(); faltan = @(); claveBloqueo = ''
        git = $null; codigoCambiado = $false; sinCommit = 0; rd = $null; repoResp = $null
        inicioTurno = $null; subReloj = $null; subMs = 5000; subCortado = $false
    }
}

function Write-Registro($Aud, $estado, $lineasMostradas) {
    try {
        $p = Get-RegistroPath
        $dir = Split-Path -Parent $p
        if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $carpeta = ''
        if ($Aud.cwd) { $carpeta = Split-Path $Aud.cwd -Leaf }
        $bl = @($Aud.bloqTextos | ForEach-Object { if ($_.Length -gt 200) { $_.Substring(0, 200) } else { $_ } })
        $arch = @($Aud.archivos | Select-Object -Unique | Select-Object -First 30)
        $d = [ordered]@{
            ts         = (Get-Date).ToString('o')
            session_id = [string]$Aud.entrada.session_id
            cwd        = [string]$Aud.cwd
            proyecto   = $carpeta
            estado     = $estado
            agentes    = [object[]]@($Aud.agList)
            lineas     = [object[]]@($lineasMostradas)
            pasos      = [object[]]@($Aud.pasos)
            avisado    = [bool]$Aud.avisado
            ctx        = [long]$Aud.ctx
            bloqueos   = [object[]]$bl
            archivos   = [object[]]$arch
            fase       = (Get-Fase $Aud.cwd)
        }
        $json = $d | ConvertTo-Json -Compress -Depth 6
        $enc = New-Object Text.UTF8Encoding $false
        [IO.File]::AppendAllText($p, $json + "`n", $enc)
        $todas = [IO.File]::ReadAllLines($p, $enc)
        if ($todas.Count -gt 3000) {
            [IO.File]::WriteAllLines($p, [string[]]$todas[($todas.Count - 2000)..($todas.Count - 1)], $enc)
        }
    }
    catch { Write-Verbose "ignorado (best effort): $_" }
}

# --- Entrada y turno ---------------------------------------------------------------------------

# Lee el JSON del hook. $false si no hay que auditar (vacio, subagente o sin transcript)
function Read-EntradaHook($Aud) {
    [Console]::InputEncoding = [Text.Encoding]::UTF8
    $raw = [Console]::In.ReadToEnd()
    if (-not $raw) { return $false }
    $in = $raw | ConvertFrom-Json
    if ($in.agent_id) { return $false }
    $tp = $in.transcript_path
    if (-not $tp -or -not (Test-Path -LiteralPath $tp)) { return $false }
    $Aud.entrada = $in
    $Aud.tp = $tp
    return $true
}

# Solo el turno actual (desde el ultimo mensaje real del usuario), leido desde el final del archivo.
# El transcript se escribe asincrono: si el hook trae el ultimo mensaje del asistente y aun no esta, se espera y relee.
function Wait-TurnoCompleto($Aud) {
    $lam = [string]$Aud.entrada.last_assistant_message
    $espera = Get-IntEnv 'AUDIT_ESPERA_MS' 3000
    $firma = Get-FirmaArchivo $Aud.tp
    $Aud.lineasTr = @(Get-TurnoActual $Aud.tp)
    $Aud.lamEnTr = $false
    if (-not $lam.Trim()) { return }
    $Aud.lamEnTr = Test-UltimoTexto $Aud.lineasTr $lam
    $reloj = [Diagnostics.Stopwatch]::StartNew()
    while (-not $Aud.lamEnTr -and $reloj.ElapsedMilliseconds -lt $espera) {
        Start-Sleep -Milliseconds 250
        # Solo se relee y parsea si el archivo cambio (longitud/fecha)
        $f2 = Get-FirmaArchivo $Aud.tp
        if ($f2 -eq $firma) { continue }
        $firma = $f2
        $nuevo = @(Get-TurnoActual $Aud.tp)
        if ($nuevo.Count -gt 0) { $Aud.lineasTr = $nuevo }
        $Aud.lamEnTr = Test-UltimoTexto $Aud.lineasTr $lam
    }
}

# Ids de agentes con <task-notification> en una linea cruda del turno
function Add-Terminados($terminados, [string]$l) {
    if (-not $l.Contains('tool-use-id')) { return }
    $n = $l -replace '\\u003c', '<' -replace '\\u003e', '>'
    if (-not $n.Contains('<status>')) { return }
    foreach ($m in [regex]::Matches($n, '<tool-use-id>\s*([^<\s]+?)\s*</tool-use-id>')) { $terminados[$m.Groups[1].Value] = $true }
}

# Parsea las lineas del turno: entradas user/assistant y ids de agentes terminados. $false si no hay entradas
function Read-EntradasTurno($Aud) {
    $entradas = New-Object System.Collections.ArrayList
    $terminados = @{}
    foreach ($l in $Aud.lineasTr) {
        Add-Terminados $terminados $l
        if ($l -notmatch '"type":"(user|assistant)"') { continue }
        $e = ConvertFrom-LineaJson $l
        if ($e -and ($e.type -eq 'user' -or $e.type -eq 'assistant')) { [void]$entradas.Add($e) }
    }
    $Aud.entradas = $entradas
    $Aud.terminados = $terminados
    return ($entradas.Count -gt 0)
}

# --- Analisis del turno ------------------------------------------------------------------------

function Add-Agente($Aud, $b) {
    $s = ([string]$b.input.subagent_type) -replace "^[^:]+:", ''
    if ($s) { $Aud.agentes[$s.ToLower()] = $true }
    if ($s -eq 'implementer') { $Aud.trabajo = $true }
    [void]$Aud.lanz.Add(@{ id = [string]$b.id; tipo = $s; descripcion = [string]$b.input.description })
}

function Add-Edicion($Aud, $b) {
    $Aud.trabajo = $true
    # Solo cuenta como "debió delegar" si edita código (no .md de diseño/plan)
    $fp = [string]$b.input.file_path; if (-not $fp) { $fp = [string]$b.input.notebook_path }
    if ($fp) { $Aud.editados += $fp }
    if ($fp -and (Test-EsCodigo $fp)) { $Aud.nEdit += 1 }
}

# Escribir archivos por shell (Set-Content, >, tee, heredoc, cp...) cuenta como trabajo, igual que Edit/Write
function Add-DestinosShell($Aud, $destinos) {
    $Aud.trabajo = $true
    $esCod = $false
    foreach ($dd in $destinos) {
        $r = Convert-RutaShell $dd
        if ($r) { $Aud.editados += $r }
        # La ruta ya convertida: '' (/tmp, ~, variables) no es codigo del proyecto
        if (Test-EsCodigo $r) { $esCod = $true }
    }
    if ($esCod) { $Aud.nEdit += 1 } else { $Aud.nCmd += 1 }
}

function Test-ComandoRutina([string]$cmd) {
    return (($cmd.TrimStart() -match '^git(\s|$)') -or ($cmd.TrimStart() -match '^py -m unittest') -or ($cmd -like '*auditoria.ps1*'))
}

# Un comando de rutina no suma a nCmd y su salida a archivos que no son codigo (logs, parches) no es trabajo
function Add-ComandoShell($Aud, $b) {
    $cmd = [string]$b.input.command
    if (Test-EsCommit $cmd) { $Aud.hizoCommit = $true }
    $rutina = Test-ComandoRutina $cmd
    $ds = @((Get-EscrituraShell $cmd).destinos)
    if ($rutina) { $ds = @($ds | Where-Object { Test-EsCodigo $_ }) }
    if ($ds.Count -gt 0) { Add-DestinosShell $Aud $ds }
    elseif (-not $rutina) { $Aud.nCmd += 1 }
}

function Add-ToolUse($Aud, $b) {
    if ($b.name -eq 'Agent' -or $b.name -eq 'Task') { Add-Agente $Aud $b }
    elseif ($b.name -in @('Edit', 'Write', 'MultiEdit', 'NotebookEdit')) { Add-Edicion $Aud $b }
    elseif ($b.name -in @('Read', 'Grep', 'Glob')) { $Aud.nLect += 1 }
    elseif ($b.name -in @('Bash', 'PowerShell')) { Add-ComandoShell $Aud $b }
}

function Add-ToolResult($Aud, $b) {
    $tb = Get-TextoBloque $b.content
    if (($b.is_error -eq $true -and $tb.Contains('[HOOK-BLOQUEO]')) -or $tb.TrimStart().StartsWith('[HOOK-BLOQUEO]')) {
        $Aud.bloqueos += 1
        $k = $tb.IndexOf('[HOOK-BLOQUEO]')
        $Aud.bloqTextos += $tb.Substring($k + 14).Trim()
    }
    if ($tb.TrimStart().StartsWith('Async agent launched')) { $Aud.asyncIds[[string]$b.tool_use_id] = $true }
}

function Add-TextoAsistente($Aud, [string]$texto) {
    $Aud.textoAsist += "`n" + $texto
    if ($texto.Trim()) { $Aud.ultimoTexto = $texto }
}

function Add-Entrada($Aud, $e) {
    $c = $e.message.content
    if ($c -is [string]) {
        if ($e.type -eq 'assistant') { $Aud.textoAsist += "`n$c"; $Aud.ultimoTexto = $c }
        return
    }
    foreach ($b in @($c)) {
        if ($e.type -eq 'assistant' -and $b.type -eq 'tool_use') { Add-ToolUse $Aud $b }
        elseif ($e.type -eq 'assistant' -and $b.type -eq 'text') { Add-TextoAsistente $Aud ([string]$b.text) }
        elseif ($e.type -eq 'user' -and $b.type -eq 'tool_result') { Add-ToolResult $Aud $b }
    }
}

function Read-Turno($Aud) {
    foreach ($e in $Aud.entradas) {
        if ($e.isSidechain -eq $true) { continue }
        Add-Entrada $Aud $e
    }
    # El hook trae el ultimo mensaje del asistente (el transcript puede no tenerlo aun): solo se suma si no esta ya
    $lam = [string]$Aud.entrada.last_assistant_message
    if ($lam.Trim() -and -not $Aud.lamEnTr) { $Aud.textoAsist += "`n$lam"; $Aud.ultimoTexto = $lam }
}

# --- Ediciones de los subagentes ----------------------------------------------------------------

# Transcripts en <sesion>\subagents: agent-X.jsonl, ligado al lanzamiento por el toolUseId de agent-X.meta.json
function Get-IndiceSubagentes($tp) {
    $idx = @{}
    try {
        $dir = Join-Path ($tp -replace '\.jsonl$', '') 'subagents'
        foreach ($m in [IO.Directory]::GetFiles($dir, '*.meta.json')) {
            if ([IO.File]::ReadAllText($m) -match '"toolUseId"\s*:\s*"([^"]+)"') { $idx[$Matches[1]] = $m -replace '\.meta\.json$', '.jsonl' }
        }
    }
    catch { Write-Verbose "ignorado (best effort): $_" }
    return $idx
}

# Archivos que escribe una herramienta usada por un subagente
function Get-RutasSubagente($b) {
    $rutas = @()
    if ($b.name -in @('Edit', 'Write', 'MultiEdit', 'NotebookEdit')) { $rutas = @([string]$b.input.file_path, [string]$b.input.notebook_path) }
    elseif ($b.name -in @('Bash', 'PowerShell') -and (Test-PuedeEscribir ([string]$b.input.command))) {
        $rutas = @((Get-EscrituraShell ([string]$b.input.command)).destinos | ForEach-Object { Convert-RutaShell $_ })
    }
    return @($rutas | Where-Object { $_ })
}

# Tope de tiempo compartido por todos los subagentes (hooks.json corta el hook entero a los 15 s)
function Test-SinTiempo($Aud) {
    if ($Aud.subReloj.ElapsedMilliseconds -ge $Aud.subMs) { $Aud.subCortado = $true }
    return $Aud.subCortado
}

# Encargo al subagente: su primer mensaje, o uno posterior que lo reanuda
function Test-LineaEncargo([string]$l, $esPrimero) {
    if (-not $l.Contains('"type":"user"') -or $l.Contains('"tool_use_id"')) { return $false }
    return ($esPrimero -or $l -match '"content":"(The coordinator sent a|Another Claude session sent a)')
}

# Lo leido de un subagente cuenta desde el inicio del turno; si su ultimo encargo es anterior (lanzado
# antes y sin reanudar), desde ese encargo. Sin horas no se filtra. Sigue los agentes que lanzo.
function Add-UsosSubagente($Aud, $usos, $encargo, $cola) {
    $corte = $Aud.inicioTurno
    if ($encargo -and $corte -and $encargo -lt $corte) { $corte = $encargo }
    foreach ($e in $usos) {
        $hora = $e.timestamp -as [DateTimeOffset]
        if ($hora -and $corte -and $hora -lt $corte) { continue }
        foreach ($b in @($e.message.content)) {
            if ($b.type -ne 'tool_use') { continue }
            if ($b.name -in @('Agent', 'Task')) { $cola.Enqueue([string]$b.id) }
            foreach ($r in (Get-RutasSubagente $b)) {
                $Aud.editados += Resolve-Archivo $r $e.cwd
                $Aud.trabajo = $true
            }
        }
    }
}

function Read-Subagente($Aud, $ruta, $cola) {
    $usos = New-Object System.Collections.ArrayList
    $encargo = $null; $primero = $true
    try {
        foreach ($l in [IO.File]::ReadLines($ruta)) {
            if (Test-SinTiempo $Aud) { break }
            if (Test-LineaEncargo $l $primero) {
                $primero = $false
                $encargo = (ConvertFrom-LineaJson $l).timestamp -as [DateTimeOffset]
                continue
            }
            # Solo se parsean las lineas que pueden editar o lanzar: estos transcripts son grandes
            if ($l -notmatch '"name":"(Edit|Write|MultiEdit|NotebookEdit|Bash|PowerShell|Agent|Task)"') { continue }
            $e = ConvertFrom-LineaJson $l
            if ($e.type -eq 'assistant') { [void]$usos.Add($e) }
            # Se aplica sobre la marcha para que un corte no pierda lo ya leido
            if ($usos.Count -ge 20) { Add-UsosSubagente $Aud $usos $encargo $cola; $usos.Clear() }
        }
        Add-UsosSubagente $Aud $usos $encargo $cola
    }
    catch { Write-Verbose "ignorado (best effort): $_" }
}

# Suma a lo editado lo de los agentes terminados en el turno (lanzados en el, o antes y avisados en el).
# Sin transcript no se supone nada.
function Add-EdicionesSubagentes($Aud) {
    $cola = New-Object System.Collections.Queue
    foreach ($a in $Aud.lanz) { if (-not (Test-EnCurso $Aud $a.id)) { $cola.Enqueue($a.id) } }
    foreach ($id in $Aud.terminados.Keys) { $cola.Enqueue($id) }
    if ($cola.Count -eq 0) { return }
    $Aud.inicioTurno = $Aud.entradas[0].timestamp -as [DateTimeOffset]
    $Aud.subMs = Get-IntEnv 'AUDIT_SUB_MS' 5000
    $Aud.subReloj = [Diagnostics.Stopwatch]::StartNew()
    $idx = Get-IndiceSubagentes $Aud.tp
    $vistos = @{}
    while ($cola.Count -gt 0 -and -not $Aud.subCortado) {
        $id = [string]$cola.Dequeue()
        if ($vistos.ContainsKey($id) -or -not $idx.ContainsKey($id)) { continue }
        $vistos[$id] = $true
        Read-Subagente $Aud $idx[$id] $cola
    }
}

function Test-EnCurso($Aud, $id) { return ($Aud.asyncIds.ContainsKey($id) -and -not $Aud.terminados.ContainsKey($id)) }

# Agentes: en curso = lanzados en async sin task-notification
function Resolve-Agentes($Aud) {
    $agList = @()
    $pendTipos = @()
    foreach ($a in $Aud.lanz) {
        $en = Test-EnCurso $Aud $a.id
        if ($en) { $pendTipos += $a.tipo }
        $agList += @{ tipo = $a.tipo; descripcion = $a.descripcion; estado = $(if ($en) { 'en_curso' } else { 'terminado' }) }
    }
    $Aud.agList = $agList
    $Aud.pendTipos = $pendTipos
    $Aud.pend = $pendTipos.Count
}

# Tamano de contexto: ultima respuesta del asistente (no sidechain) con usage
function Get-ContextoTokens($entradas) {
    for ($i = $entradas.Count - 1; $i -ge 0; $i--) {
        $e = $entradas[$i]
        if ($e.type -eq 'assistant' -and $e.isSidechain -ne $true -and $e.message.usage) {
            $u = $e.message.usage
            return ([long]$u.input_tokens + [long]$u.cache_read_input_tokens + [long]$u.cache_creation_input_tokens)
        }
    }
    return [long]0
}

# El aviso de memoria lo da el panel (umbrales contra el limite de compactacion); aqui solo se registra el contexto
function Get-AvisosLider($Aud) {
    $Aud.maxEdit = Get-IntEnv 'AUDIT_MAX_EDIT' 4
    $Aud.maxCmd = Get-IntEnv 'AUDIT_MAX_CMD' 6
    $Aud.maxLect = Get-IntEnv 'AUDIT_MAX_LECTURAS' 5
    $avisos = @()
    if ($Aud.nEdit -ge $Aud.maxEdit -or $Aud.nCmd -ge $Aud.maxCmd) { $avisos += Get-Msg 'avisoLider' @($Aud.nEdit, $Aud.nCmd) }
    if ($Aud.subCortado) { $avisos += Get-Msg 'subCortado' }
    $Aud.avisos = $avisos
}

function Get-CwdNormal($cwd) {
    if ($cwd) {
        $cwd = ($cwd -replace '/', '\').TrimEnd('\')
        if ($cwd -match '^[A-Za-z]:$') { $cwd += '\' }
    }
    return $cwd
}

# --- Informe (lineas y pasos) ------------------------------------------------------------------

# Lo editado en el turno que cae dentro de $raiz: ruta completa y relativa
function Get-EditadosEn($Aud, $raiz) {
    $raiz = (([string]$raiz) -replace '/', '\').TrimEnd('\')
    if (-not $raiz) { return }
    $vistos = @{}
    foreach ($f0 in $Aud.editados) {
        $f = Resolve-Archivo $f0 $Aud.cwd
        try { $f = [IO.Path]::GetFullPath($f) } catch { continue }
        if ($vistos.ContainsKey($f) -or -not $f.StartsWith($raiz + '\', [StringComparison]::OrdinalIgnoreCase)) { continue }
        $vistos[$f] = $true
        @{ abs = $f; rel = $f.Substring($raiz.Length + 1) }
    }
}

# Anota los archivos del turno y si alguno es codigo que existe (un temporal borrado o un Write rechazado no)
function Add-Archivos($Aud, $editados) {
    foreach ($x in $editados) {
        $Aud.archivos += $x.rel
        if ((Test-EsCodigo $x.abs) -and (Test-Path -LiteralPath $x.abs)) { $Aud.codigoCambiado = $true }
    }
}

# Codigo que ya no esta en disco: cuenta si git lo da como pendiente o esta en un commit del turno
function Test-CodigoAusenteEnGit($Aud, $editados) {
    $cod = @($editados | Where-Object { Test-EsCodigo $_.abs } | Select-Object -First 100)
    if ($cod.Count -eq 0) { return $false }
    $abs = @($cod | ForEach-Object { $_.abs })
    if (@(git -C $Aud.cwd status --porcelain -uall -- $abs 2>$null | Where-Object { $_ }).Count -gt 0) { return $true }
    $desde = [string]$Aud.entradas[0].timestamp
    if (-not $desde) { return $false }
    $commit = @(git -C $Aud.cwd -c core.quotepath=false log "--since=$desde" --name-only --pretty=format: -- $abs 2>$null | Where-Object { $_ })
    return ($commit.Count -gt 0)
}

# Estado git del cwd: numero de cambios pendientes, archivos editados en este turno y los que siguen sin commit.
# Sin git solo se anotan los archivos editados dentro del cwd.
function Get-EstadoGit($Aud) {
    $cwd = $Aud.cwd
    if (-not ($cwd -and (Test-Path -LiteralPath $cwd))) { return }
    $null = git -C $cwd rev-parse --is-inside-work-tree 2>$null
    if ($LASTEXITCODE -ne 0) { Add-Archivos $Aud @(Get-EditadosEn $Aud $cwd); return }
    $st = @(git -C $cwd status --porcelain 2>$null | Where-Object { $_ })
    $Aud.git = $st.Count
    # Solo lo editado en este turno (lider y subagentes) y dentro del repo del cwd
    $dentro = @(Get-EditadosEn $Aud ([string](git -C $cwd rev-parse --show-toplevel 2>$null)))
    Add-Archivos $Aud $dentro
    if (-not $Aud.codigoCambiado) { $Aud.codigoCambiado = Test-CodigoAusenteEnGit $Aud $dentro }
    # Una llamada a git por cada 100 archivos, no una por archivo
    for ($i = 0; $i -lt $dentro.Count; $i += 100) {
        $lote = @($dentro[$i..([Math]::Min($i + 99, $dentro.Count - 1))] | ForEach-Object { $_.abs })
        $Aud.sinCommit += @(git -C $cwd status --porcelain -uall -- $lote 2>$null | Where-Object { $_ }).Count
    }
}

function Add-LineasAgentes($Aud) {
    foreach ($a in 'Explore', 'implementer', 'tester', 'reviewer', 'operator') {
        if ($Aud.agentes.ContainsKey($a.ToLower())) { $Aud.lineas += Get-Msg 'usado' @($a) }
    }
    if ($Aud.codigoCambiado -and $Aud.pend -eq 0) {
        foreach ($a in 'tester', 'reviewer') {
            if ($Aud.agentes.ContainsKey($a)) { continue }
            $rz = Get-Razon $Aud.textoAsist $a
            if ($rz) { $Aud.lineas += Get-Msg 'noUsadoRazon' @($a, $rz) }
            else { $Aud.lineas += Get-Msg 'noUsado' @($a) }
        }
    }
    if ($Aud.nLect -ge $Aud.maxLect -and -not $Aud.agentes.ContainsKey('explore')) { $Aud.lineas += Get-Msg 'lecturas' @($Aud.nLect) }
}

function Add-LineasCommit($Aud) {
    if ($null -eq $Aud.git) { $Aud.lineas += Get-Msg 'sinGit' }
    elseif ($Aud.sinCommit -eq 0) { $Aud.lineas += $(if ($Aud.hizoCommit) { Get-Msg 'limpioCommit' } else { Get-Msg 'limpio' }) }
    else { $Aud.lineas += Get-Msg 'sinCommit' @($Aud.sinCommit) }
}

function Add-LineasGit($Aud) {
    if ($Aud.pend -eq 0) { Add-LineasCommit $Aud }
    if ($Aud.bloqueos -gt 0) { $Aud.lineas += Get-Msg 'bloqueadas' @($Aud.bloqueos) }
}

function Test-AplicaPaso($Aud, $a) {
    if ($a -eq 'Explore') { return ($Aud.nLect -ge $Aud.maxLect) }
    if ($a -eq 'implementer') { return ($Aud.nEdit -ge $Aud.maxEdit) }
    return ($Aud.codigoCambiado -and $Aud.pend -eq 0)
}

# Pasos estructurados para el panel
function Set-PasosAuditoria($Aud) {
    $est = @{}
    foreach ($a in 'Explore', 'implementer', 'tester', 'reviewer') {
        $aplica = Test-AplicaPaso $Aud $a
        $rz = if ($aplica) { Get-Razon $Aud.textoAsist $a } else { '' }
        $mot = if ($rz) { $rz } elseif ($aplica) { Get-Msg 'sinUsar' } else { '' }
        $est[$a] = @((Get-EstadoPaso ($Aud.agentes.ContainsKey($a.ToLower())) $aplica $rz), $mot)
    }
    $hayPend = ($Aud.pend -eq 0) -and ($null -ne $Aud.git) -and ($Aud.sinCommit -gt 0)
    $rzc = if ($hayPend) { Get-Razon $Aud.textoAsist 'commit' } else { '' }
    $motc = if ($rzc) { $rzc } elseif ($hayPend) { Get-Msg 'motivoSinCommit' @($Aud.sinCommit) } else { '' }
    $est['commit'] = @((Get-EstadoPaso ($Aud.hizoCommit -and ($Aud.pend -eq 0) -and ($null -ne $Aud.git) -and ($Aud.sinCommit -eq 0)) $hayPend $rzc), $motc)
    $Aud.pasos = New-Pasos $est
}

# Archivos de configuracion que se respaldan (rutas relativas a la carpeta de config)
function Get-ArchivosConfig($cd) {
    $rels = @('CLAUDE.md', 'settings.json')
    foreach ($sub in @(@('agents', '*.md'), @('hooks', '*.ps1'))) {
        $rels += @(Get-ChildItem -LiteralPath (Join-Path $cd $sub[0]) -Filter $sub[1] -File | ForEach-Object { "$($sub[0])\$($_.Name)" })
    }
    $rels += @(Get-ChildItem -LiteralPath (Join-Path $cd 'skills') -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md') } | ForEach-Object { "skills\$($_.Name)\SKILL.md" })
    $modsDir = Join-Path $cd 'mods'
    if (Test-Path -LiteralPath $modsDir) {
        $rels += @(Get-ChildItem -LiteralPath $modsDir -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName.Substring($cd.TrimEnd('\').Length + 1) } | Where-Object { ($_ -notmatch '(?i)(^|\\)node_modules(\\|$)') -and ($_ -notmatch '(?i)\.claude-plugin\\types(\\|$)') })
    }
    return $rels
}

function Get-DiferenciasRespaldo($cd, $rd) {
    $dif = @()
    foreach ($r in (Get-ArchivosConfig $cd)) {
        $a = Join-Path $cd $r; $b = Join-Path $rd $r
        if (-not (Test-Path -LiteralPath $a)) { continue }
        if (-not (Test-Path -LiteralPath $b) -or (Get-FileHash -LiteralPath $a).Hash -ne (Get-FileHash -LiteralPath $b).Hash) { $dif += (Split-Path $r -Leaf) }
    }
    return $dif
}

function Add-LineasRespaldo($Aud) {
    $cd = Get-ConfigDir
    $rd = Get-RespaldoDir
    $Aud.rd = $rd
    $Aud.repoResp = if ($env:AUDIT_REPO_RESPALDO) { $env:AUDIT_REPO_RESPALDO } else { $rd }
    if (-not $rd) { return }
    $dif = @(Get-DiferenciasRespaldo $cd $rd)
    if ($dif.Count -eq 0) { $Aud.lineas += Get-Msg 'respaldoOk' }
    else { $Aud.lineas += Get-Msg 'respaldoViejo' @($dif -join ', ') }
    if (@(git -C $Aud.repoResp status --porcelain 2>$null | Where-Object { $_ }).Count -gt 0) { $Aud.lineas += Get-Msg 'respaldoSinCommit' @($Aud.repoResp) }
}

# El cwd es la carpeta del propio respaldo o una que la contiene (no se evalua)
function Test-EsCarpetaRespaldo($cwd, $rd, $repoResp) {
    foreach ($rp in @($rd, $repoResp)) {
        if (-not $rp -or -not $cwd) { continue }
        $rpn = ([string]$rp -replace '/', '\').TrimEnd('\')
        if ($rpn -ieq $cwd.TrimEnd('\') -or $rpn.StartsWith($cwd.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

# Busqueda en anchura (profundidad 3, 2000 entradas) de un archivo de codigo
function Test-HayCodigo($cwd) {
    $exts = $script:ExtCodigo
    $hayCodigo = $false
    $cola = New-Object System.Collections.Queue
    $excluir = @('node_modules', '.git', 'build', 'dist', 'bin', 'obj', '.venv', 'venv', 'site-packages', 'Library', '__pycache__', '.godot', '.gradle', 'AppData')
    $revisados = 0
    $cola.Enqueue(@($cwd, 0))
    while ($cola.Count -gt 0 -and -not $hayCodigo -and $revisados -lt 2000) {
        $it = $cola.Dequeue()
        foreach ($f in @(Get-ChildItem -LiteralPath $it[0] -Force)) {
            if (++$revisados -gt 2000) { break }
            if ($f.PSIsContainer) {
                if ($it[1] -lt 3 -and $f.Name -notin $excluir) { $cola.Enqueue(@($f.FullName, $it[1] + 1)) }
            }
            elseif ($exts -contains $f.Extension.ToLower()) { $hayCodigo = $true; break }
        }
    }
    return $hayCodigo
}

# Proyecto con codigo sin linter/hook (no se evalua la carpeta del propio respaldo ni una que la contenga)
function Add-LineaLinter($Aud) {
    $cwd = $Aud.cwd
    if (Test-EsCarpetaRespaldo $cwd $Aud.rd $Aud.repoResp) { return }
    if (-not ($cwd -and (Test-Path -LiteralPath $cwd) -and ($cwd -notmatch '^[A-Za-z]:\\?$') -and ($cwd -notmatch '^[A-Za-z]:\\Users\\[^\\]+$'))) { return }
    if (-not (Test-HayCodigo $cwd)) { return }
    $ps = Join-Path $cwd '.claude\settings.json'
    $txt = if (Test-Path -LiteralPath $ps) { [IO.File]::ReadAllText($ps) } else { '' }
    if ($txt -match 'Stop' -and $txt -match 'PostToolUse') { $Aud.lineas += Get-Msg 'linterOk' }
    else { $Aud.lineas += Get-Msg 'linterFalta' }
}

# Informe cuando el lider hizo trabajo: lineas y pasos
function Set-InformeTrabajo($Aud) {
    Get-EstadoGit $Aud
    Add-LineasAgentes $Aud
    Add-LineasGit $Aud
    Set-PasosAuditoria $Aud
    if ($Aud.pend -eq 0) {
        Add-LineasRespaldo $Aud
        Add-LineaLinter $Aud
    }
    $Aud.lineas += $Aud.avisos
    if ($Aud.pend -eq 0 -and @($Aud.lineas | Where-Object { $_ -match '❌|⚠️' }).Count -eq 0) {
        $Aud.lineas = @($Aud.lineas[0], (Get-Msg 'todoOrden')) + @($Aud.lineas | Select-Object -Skip 1)
    }
}

# Arma $Aud.lineas y $Aud.pasos. $false si no hay nada que informar (se registra sin_trabajo)
function Set-Informe($Aud) {
    $Aud.lineas = @(Get-Msg 'titulo')
    if ($Aud.pend -gt 0) {
        $Aud.lineas += Get-Msg 'curso' @($Aud.pend, (@($Aud.pendTipos | Select-Object -Unique) -join ', '))
    }
    if ($Aud.trabajo) { Set-InformeTrabajo $Aud; return $true }
    if ($Aud.avisos.Count -eq 0 -and $Aud.pend -eq 0) {
        Write-Registro $Aud 'sin_trabajo' @()
        return $false
    }
    $Aud.lineas += $Aud.avisos
    return $true
}

# --- Bloqueo, registro, notificacion y salida ---------------------------------------------------

function Test-TerminaPregunta($texto) {
    return ([string]$texto).Trim().TrimEnd('*', '_', '"', ')', ' ').EndsWith('?')
}

# Aviso al lider: si falta algo (y no es un reintento del propio hook), se bloquea el Stop una vez
function Resolve-Bloqueo($Aud) {
    $faltan = @($Aud.pasos | Where-Object { $_.estado -eq 'falta' } | ForEach-Object { $_.paso })
    $avisado = ($faltan.Count -gt 0) -and ($Aud.entrada.stop_hook_active -ne $true)
    # No bloquear si el asistente termina preguntando al usuario
    if ($avisado -and (Test-TerminaPregunta $Aud.ultimoTexto)) { $avisado = $false }
    # En la pausa por limite no se puede lanzar tester ni reviewer: se informa sin bloquear
    if ($avisado -and (Test-PausaActiva)) { $avisado = $false }
    # Maximo un bloqueo por turno
    $tsIni = [string]$Aud.entradas[0].timestamp; if (-not $tsIni) { $tsIni = 'idx0' }
    $sid = [string]$Aud.entrada.session_id; if (-not $sid) { $sid = [string]$Aud.tp }
    $Aud.claveBloqueo = "$sid|$tsIni"
    if ($avisado -and (Test-YaBloqueado $Aud.claveBloqueo)) { $avisado = $false }
    $Aud.faltan = $faltan
    $Aud.avisado = $avisado
}

# Titulo y XML del toast nativo
function Get-ToastDatos($Aud) {
    $cuerpo = @($Aud.lineas | Select-Object -Skip 1)
    $mal = @($cuerpo | Where-Object { $_ -match '❌|⚠️' }).Count -gt 0
    $carpeta = if ($Aud.cwd) { Split-Path $Aud.cwd.TrimEnd('\', '/') -Leaf } else { '' }
    $icono = if ($mal) { '⚠️' } else { '🔍' }
    $titulo = [Security.SecurityElement]::Escape("$icono $(Get-Msg 'toast') — $carpeta")
    $n1 = [Math]::Min(4, $cuerpo.Count)
    $t1 = [Security.SecurityElement]::Escape(($cuerpo[0..($n1 - 1)] -join "`n"))
    $xml = "<toast><visual><binding template=`"ToastGeneric`"><text>$titulo</text><text>$t1</text>"
    if ($cuerpo.Count -gt 4) {
        $t2 = [Security.SecurityElement]::Escape(($cuerpo[4..($cuerpo.Count - 1)] -join "`n"))
        $xml += "<text>$t2</text>"
    }
    $xml += '</binding></visual></toast>'
    return @{ titulo = $titulo; xml = $xml }
}

function Show-Toast($xml) {
    $null = [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
    $null = [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
    $doc = New-Object Windows.Data.Xml.Dom.XmlDocument
    $doc.LoadXml($xml)
    $appId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
    $toast = New-Object Windows.UI.Notifications.ToastNotification $doc
    [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($appId).Show($toast)
}

# Notificacion toast nativa (la app de escritorio no muestra systemMessage)
function Send-Toast($Aud) {
    $sinToast = $false
    try { $sinToast = [bool]$env:AUDIT_NO_TOAST -or (Test-Path -LiteralPath (Join-Path (Get-UserClaudeDir) 'auditoria\sin-notificacion')) }
    catch { Write-Verbose "ignorado (best effort): $_" }
    if ($sinToast) { return }
    try {
        $t = Get-ToastDatos $Aud
        if ($env:AUDIT_TOAST_LOG) {
            # modo prueba: registrar en vez de mostrar
            [IO.File]::AppendAllText($env:AUDIT_TOAST_LOG, $t.titulo + "`n")
        }
        else { Show-Toast $t.xml }
    }
    catch { Write-Verbose "ignorado (best effort): $_" }
}

function Write-Salida($Aud) {
    $salida = [ordered]@{ systemMessage = ($Aud.lineas -join "`n") }
    if ($Aud.avisado) {
        Set-Bloqueado $Aud.claveBloqueo
        $salida['decision'] = 'block'
        $salida['reason'] = Get-Msg 'reason' @($Aud.faltan -join ', ')
    }
    $salida | ConvertTo-Json -Compress
}

function Invoke-Auditoria {
    $Aud = New-EstadoAuditoria
    if (-not (Read-EntradaHook $Aud)) { return }
    Wait-TurnoCompleto $Aud
    # Sin ningun mensaje de usuario: no se audita toda la sesion
    if ($Aud.lineasTr.Count -eq 0) { return }
    if (-not (Read-EntradasTurno $Aud)) { return }
    Read-Turno $Aud
    Resolve-Agentes $Aud
    Add-EdicionesSubagentes $Aud
    $Aud.ctx = Get-ContextoTokens $Aud.entradas
    Get-AvisosLider $Aud
    $Aud.cwd = Get-CwdNormal $Aud.entrada.cwd
    $Aud.pasos = New-Pasos @{}
    if (-not (Set-Informe $Aud)) { return }
    Resolve-Bloqueo $Aud
    Write-Registro $Aud $(if ($Aud.pend -gt 0) { 'en_curso' } else { 'terminado' }) @($Aud.lineas | Select-Object -Skip 1)
    Send-Toast $Aud
    Write-Salida $Aud
}

try { Invoke-Auditoria }
catch { Write-Verbose "ignorado (best effort): $_" }
exit 0
