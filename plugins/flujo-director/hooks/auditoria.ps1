$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
# Hook Stop "auditor": determinista, sin IA. Nunca rompe la sesion (siempre exit 0).
. (Join-Path $PSScriptRoot 'comun.ps1')

# JSON de una linea del transcript; $null si es enorme (>2 MB) o no se puede leer
function ConvertFrom-LineaJson([string]$l) {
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

# Razon dada por el director: linea "Sin tester: ..." / "Sin reviewer: ..." (admite viñetas y negritas)
function Get-Razon($texto, $quien) {
    $rx = '(?i)^[\s\-\*]*Sin ' + $quien + ':\s*\**\s*(\S.*?)[\s\*]*$'
    foreach ($ln in ([string]$texto -split "`r?`n")) {
        if ($ln -match $rx) {
            $r = $Matches[1]
            # el marcador literal de la plantilla no es una razon
            if ($r -match '^[\s\*`]*<raz\S{1,4}n>[\s\*`]*$') { continue }
            return $r
        }
    }
    return ''
}

# Turno actual: lee el transcript desde el final en bloques de 64 KB y devuelve las lineas desde el
# ultimo mensaje real del usuario hasta el final (nada si no hay ninguno). No lee el archivo entero.
function Get-TurnoActual($ruta) {
    $fs = $null
    try {
        $fs = New-Object IO.FileStream($ruta, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        $enc = New-Object Text.UTF8Encoding $false
        $pos = $fs.Length
        $resto = New-Object byte[] 0
        $rev = New-Object System.Collections.ArrayList
        $hallado = $false
        while ($pos -gt 0 -and -not $hallado) {
            $n = [int][Math]::Min(65536, $pos); $pos -= $n
            $buf = New-Object byte[] ($n + $resto.Length)
            [void]$fs.Seek($pos, [IO.SeekOrigin]::Begin)
            $leidos = 0
            while ($leidos -lt $n) { $k = $fs.Read($buf, $leidos, $n - $leidos); if ($k -le 0) { break }; $leidos += $k }
            [Array]::Copy($resto, 0, $buf, $n, $resto.Length)
            # Lo anterior al primer salto de linea es una linea incompleta: pasa al bloque siguiente
            $nl = -1
            if ($pos -gt 0) {
                $nl = [Array]::IndexOf($buf, [byte]10)
                if ($nl -lt 0) { $resto = $buf; continue }
                $resto = New-Object byte[] $nl
                [Array]::Copy($buf, 0, $resto, 0, $nl)
            }
            $txt = $enc.GetString($buf, $nl + 1, $buf.Length - $nl - 1)
            $ls = $txt -split "`n"
            for ($i = $ls.Count - 1; $i -ge 0; $i--) {
                $l = $ls[$i].TrimEnd("`r")
                if (-not $l.Trim()) { continue }
                [void]$rev.Add($l)
                # Los tool_result (tienen "tool_use_id") no son mensajes del usuario: no se parsean aqui
                # (siguen en $rev; el bucle principal los lee para bloqueos y agentes async)
                if ($l.Contains('"type":"user"') -and -not $l.Contains('"tool_use_id"')) {
                    $eu = ConvertFrom-LineaJson $l
                    if ($eu -and (Test-MensajeUsuario $eu)) { $hallado = $true; break }
                }
            }
        }
        if (-not $hallado) { return }
        $arr = $rev.ToArray()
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
            if ($t -and ($t.StartsWith('#') -or $t -match 'Fase')) { return $t.Substring(0, [Math]::Min(120, $t.Length)) }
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

function Write-Registro($estado, $lineasMostradas) {
    try {
        $p = Get-RegistroPath
        $dir = Split-Path -Parent $p
        if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $carpeta = ''
        if ($cwd) { $carpeta = Split-Path $cwd -Leaf }
        $bl = @($bloqTextos | ForEach-Object { if ($_.Length -gt 200) { $_.Substring(0, 200) } else { $_ } })
        $arch = @($archivos | Select-Object -Unique | Select-Object -First 30)
        $d = [ordered]@{
            ts         = (Get-Date).ToString('o')
            session_id = [string]$in.session_id
            cwd        = [string]$cwd
            proyecto   = $carpeta
            estado     = $estado
            agentes    = [object[]]@($agList)
            lineas     = [object[]]@($lineasMostradas)
            pasos      = [object[]]@($pasos)
            avisado    = [bool]$avisado
            ctx        = [long]$ctx
            bloqueos   = [object[]]$bl
            archivos   = [object[]]$arch
            fase       = (Get-Fase $cwd)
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

try {
    [Console]::InputEncoding = [Text.Encoding]::UTF8
    $raw = [Console]::In.ReadToEnd()
    if (-not $raw) { exit 0 }
    $in = $raw | ConvertFrom-Json
    if ($in.agent_id) { exit 0 }
    $tp = $in.transcript_path
    if (-not $tp -or -not (Test-Path -LiteralPath $tp)) { exit 0 }

    # Solo el turno actual (desde el ultimo mensaje real del usuario), leido desde el final del archivo.
    # El transcript se escribe asincrono: si el hook trae el ultimo mensaje del asistente y aun no esta, se espera y relee.
    $lam = [string]$in.last_assistant_message
    $espera = Get-IntEnv 'AUDIT_ESPERA_MS' 3000
    $firma = Get-FirmaArchivo $tp
    $lineasTr = @(Get-TurnoActual $tp)
    $lamEnTr = $false
    if ($lam.Trim()) {
        $lamEnTr = Test-UltimoTexto $lineasTr $lam
        $reloj = [Diagnostics.Stopwatch]::StartNew()
        while (-not $lamEnTr -and $reloj.ElapsedMilliseconds -lt $espera) {
            Start-Sleep -Milliseconds 250
            # Solo se relee y parsea si el archivo cambio (longitud/fecha)
            $f2 = Get-FirmaArchivo $tp
            if ($f2 -eq $firma) { continue }
            $firma = $f2
            $nuevo = @(Get-TurnoActual $tp)
            if ($nuevo.Count -gt 0) { $lineasTr = $nuevo }
            $lamEnTr = Test-UltimoTexto $lineasTr $lam
        }
    }
    # Sin ningun mensaje de usuario: no se audita toda la sesion
    if ($lineasTr.Count -eq 0) { exit 0 }

    $entradas = New-Object System.Collections.ArrayList
    $terminados = @{}   # ids de agentes con <task-notification> (lineas crudas del turno)
    for ($i = 0; $i -lt $lineasTr.Count; $i++) {
        $l = $lineasTr[$i]
        if ($l.Contains('tool-use-id')) {
            $n = $l -replace '\\u003c', '<' -replace '\\u003e', '>'
            if ($n.Contains('<status>')) {
                foreach ($m in [regex]::Matches($n, '<tool-use-id>\s*([^<\s]+?)\s*</tool-use-id>')) { $terminados[$m.Groups[1].Value] = $true }
            }
        }
        if ($l -notmatch '"type":"(user|assistant)"') { continue }
        $e = ConvertFrom-LineaJson $l
        if ($e -and ($e.type -eq 'user' -or $e.type -eq 'assistant')) { [void]$entradas.Add($e) }
    }
    if ($entradas.Count -eq 0) { exit 0 }
    $inicio = 0

    $agentes = @{}
    $lanz = New-Object System.Collections.ArrayList
    $asyncIds = @{}
    $bloqTextos = @()
    $textoAsist = ''
    $ultimoTexto = ''
    $editados = @()
    $trabajo = $false
    $bloqueos = 0
    $nEdit = 0
    $nCmd = 0
    $nLect = 0
    $hizoCommit = $false
    $avisado = $false
    for ($i = $inicio; $i -lt $entradas.Count; $i++) {
        $e = $entradas[$i]
        if ($e.isSidechain -eq $true) { continue }
        $c = $e.message.content
        if ($c -is [string]) {
            if ($e.type -eq 'assistant') { $textoAsist += "`n$c"; $ultimoTexto = $c }
            continue
        }
        foreach ($b in @($c)) {
            if ($e.type -eq 'assistant' -and $b.type -eq 'tool_use') {
                if ($b.name -eq 'Agent' -or $b.name -eq 'Task') {
                    $s = ([string]$b.input.subagent_type) -replace "^[^:]+:", ''
                    if ($s) { $agentes[$s.ToLower()] = $true }
                    if ($s -eq 'implementer') { $trabajo = $true }
                    [void]$lanz.Add(@{ id = [string]$b.id; tipo = $s; descripcion = [string]$b.input.description })
                }
                elseif ($b.name -in @('Edit', 'Write', 'MultiEdit', 'NotebookEdit')) {
                    $trabajo = $true
                    # Solo cuenta como "debió delegar" si edita código (no .md de diseño/plan)
                    $fp = [string]$b.input.file_path; if (-not $fp) { $fp = [string]$b.input.notebook_path }
                    if ($fp) { $editados += $fp }
                    if ($fp -and (Test-EsCodigo $fp)) { $nEdit++ }
                }
                elseif ($b.name -in @('Read', 'Grep', 'Glob')) { $nLect++ }
                elseif ($b.name -in @('Bash', 'PowerShell')) {
                    $cmd = [string]$b.input.command
                    if ($cmd -match '\bgit\b[^\r\n|;&]*\scommit\b') { $hizoCommit = $true }
                    $rutina = ($cmd.TrimStart() -match '^git(\s|$)') -or ($cmd.TrimStart() -match '^py -m unittest') -or ($cmd -like '*auditoria.ps1*')
                    if (-not $rutina) {
                        # Escribir archivos por shell (Set-Content, >, tee, heredoc, cp...) cuenta como trabajo, igual que Edit/Write
                        $w = Get-EscrituraShell $cmd
                        if ($w.destinos.Count -gt 0) {
                            $trabajo = $true
                            $esCod = $false
                            foreach ($dd in $w.destinos) {
                                if ($dd -notmatch '^\$') { $editados += $dd }
                                if (Test-EsCodigo $dd) { $esCod = $true }
                            }
                            if ($esCod) { $nEdit++ } else { $nCmd++ }
                        }
                        else { $nCmd++ }
                    }
                }
            }
            elseif ($e.type -eq 'assistant' -and $b.type -eq 'text') { $textoAsist += "`n" + [string]$b.text; if (([string]$b.text).Trim()) { $ultimoTexto = [string]$b.text } }
            elseif ($e.type -eq 'user' -and $b.type -eq 'tool_result') {
                $tb = Get-TextoBloque $b.content
                if (($b.is_error -eq $true -and $tb.Contains('[HOOK-BLOQUEO]')) -or $tb.TrimStart().StartsWith('[HOOK-BLOQUEO]')) {
                    $bloqueos++
                    $k = $tb.IndexOf('[HOOK-BLOQUEO]')
                    $bloqTextos += $tb.Substring($k + 14).Trim()
                }
                if ($tb.Contains('Async agent launched')) { $asyncIds[[string]$b.tool_use_id] = $true }
            }
        }
    }

    # El hook trae el ultimo mensaje del asistente (el transcript puede no tenerlo aun): solo se suma si no esta ya
    $lam = [string]$in.last_assistant_message
    if ($lam.Trim() -and -not $lamEnTr) { $textoAsist += "`n$lam"; $ultimoTexto = $lam }

    # Agentes: en curso = lanzados en async sin task-notification
    $agList = @()
    $pendTipos = @()
    foreach ($a in $lanz) {
        $en = $asyncIds.ContainsKey($a.id) -and -not $terminados.ContainsKey($a.id)
        if ($en) { $pendTipos += $a.tipo }
        $agList += @{ tipo = $a.tipo; descripcion = $a.descripcion; estado = $(if ($en) { 'en_curso' } else { 'terminado' }) }
    }
    $pend = $pendTipos.Count

    # Tamano de contexto: ultima respuesta del asistente (no sidechain) con usage
    $ctx = 0
    for ($i = $entradas.Count - 1; $i -ge 0; $i--) {
        $e = $entradas[$i]
        if ($e.type -eq 'assistant' -and $e.isSidechain -ne $true -and $e.message.usage) {
            $u = $e.message.usage
            $ctx = [long]$u.input_tokens + [long]$u.cache_read_input_tokens + [long]$u.cache_creation_input_tokens
            break
        }
    }
    # El aviso de memoria lo da el panel (umbrales contra el limite de compactacion); aqui solo se registra $ctx
    $maxEdit = Get-IntEnv 'AUDIT_MAX_EDIT' 4
    $maxCmd = Get-IntEnv 'AUDIT_MAX_CMD' 6
    $avisos = @()
    if ($nEdit -ge $maxEdit -or $nCmd -ge $maxCmd) { $avisos += "⚠️ El líder hizo $nEdit ediciones de código y $nCmd comandos directamente (debería delegar)" }

    $cwd = $in.cwd
    if ($cwd) {
        $cwd = ($cwd -replace '/', '\').TrimEnd('\')
        if ($cwd -match '^[A-Za-z]:$') { $cwd += '\' }
    }
    $archivos = @()
    $est = @{}
    $pasos = New-Pasos $est
    $lineas = @('🔍 Auditoría (hook, no IA):')
    if ($pend -gt 0) {
        $lineas += "⏳ En curso: $pend agente(s) trabajando ($(@($pendTipos | Select-Object -Unique) -join ', '))"
    }
    if (-not $trabajo) {
        if ($avisos.Count -eq 0 -and $pend -eq 0) {
            Write-Registro 'sin_trabajo' @()
            exit 0
        }
        $lineas += $avisos
    }
    else {
    $git = $null
    $codigoCambiado = $false
    $sinCommit = 0
    if ($cwd -and (Test-Path -LiteralPath $cwd)) {
        $null = git -C $cwd rev-parse --is-inside-work-tree 2>$null
        if ($LASTEXITCODE -eq 0) {
            $st = @(git -C $cwd status --porcelain 2>$null | Where-Object { $_ })
            $git = $st.Count
            # Solo lo editado en este turno (Edit/Write/NotebookEdit) y dentro del repo del cwd
            $top = [string](git -C $cwd rev-parse --show-toplevel 2>$null)
            $top = ($top -replace '/', '\').TrimEnd('\')
            foreach ($f0 in @($editados | Select-Object -Unique)) {
                $f = Resolve-Archivo $f0 $cwd
                if (-not $top -or -not $f.StartsWith($top + '\', [StringComparison]::OrdinalIgnoreCase)) { continue }
                $archivos += $f.Substring($top.Length + 1)
                if (Test-EsCodigo $f) { $codigoCambiado = $true }
                if (@(git -C $cwd status --porcelain -- $f 2>$null | Where-Object { $_ }).Count -gt 0) { $sinCommit++ }
            }
        }
    }

    foreach ($a in 'Explore', 'implementer', 'tester', 'reviewer') {
        if ($agentes.ContainsKey($a.ToLower())) { $lineas += "✅ $a usado" }
    }
    if ($codigoCambiado -and $pend -eq 0) {
        foreach ($a in 'tester', 'reviewer') {
            if (-not $agentes.ContainsKey($a)) {
                $rz = Get-Razon $textoAsist $a
                if ($rz) { $lineas += "⚠️ No se usó $a (se cambió código) — según el director: $rz" }
                else { $lineas += "❌ $a NO usado (se cambió código)" }
            }
        }
    }
    $maxLect = Get-IntEnv 'AUDIT_MAX_LECTURAS' 5
    if ($nLect -ge $maxLect -and -not $agentes.ContainsKey('explore')) { $lineas += "⚠️ El líder leyó/buscó $nLect veces directamente (debería usar Explore)" }
    if ($pend -eq 0) {
        if ($null -eq $git) { $lineas += '⚠️ Sin git en esta carpeta' }
        elseif ($sinCommit -eq 0) { $lineas += $(if ($hizoCommit) { '✅ Sin cambios pendientes (commit hecho)' } else { '✅ Sin cambios pendientes' }) }
        else { $lineas += "❌ $sinCommit archivos sin commit" }
    }
    if ($bloqueos -gt 0) { $lineas += "⚠️ $bloqueos acción(es) bloqueada(s) por hooks" }

    # Pasos estructurados para el panel
    foreach ($a in 'Explore', 'implementer', 'tester', 'reviewer') {
        $aplica = switch ($a) {
            'Explore' { $nLect -ge $maxLect }
            'implementer' { $nEdit -ge $maxEdit }
            default { $codigoCambiado -and $pend -eq 0 }
        }
        $rz = if ($aplica) { Get-Razon $textoAsist $a } else { '' }
        $mot = if ($rz) { $rz } elseif ($aplica) { 'sin usar' } else { '' }
        $est[$a] = @((Get-EstadoPaso ($agentes.ContainsKey($a.ToLower())) $aplica $rz), $mot)
    }
    $hayPend = ($pend -eq 0) -and ($null -ne $git) -and ($sinCommit -gt 0)
    $rzc = if ($hayPend) { Get-Razon $textoAsist 'commit' } else { '' }
    $motc = if ($rzc) { $rzc } elseif ($hayPend) { "$sinCommit archivos sin commit" } else { '' }
    $est['commit'] = @((Get-EstadoPaso ($hizoCommit -and ($pend -eq 0) -and ($null -ne $git) -and ($sinCommit -eq 0)) $hayPend $rzc), $motc)
    $pasos = New-Pasos $est

    if ($pend -eq 0) {
    # Respaldo de configuracion
    $cd = Get-ConfigDir
    $rd = Get-RespaldoDir
    $repoResp = if ($env:AUDIT_REPO_RESPALDO) { $env:AUDIT_REPO_RESPALDO } else { $rd }
    if ($rd) {
    $dif = @()
    $rels = @('CLAUDE.md', 'settings.json')
    foreach ($sub in @(@('agents', '*.md'), @('hooks', '*.ps1'))) {
        $rels += @(Get-ChildItem -LiteralPath (Join-Path $cd $sub[0]) -Filter $sub[1] -File | ForEach-Object { "$($sub[0])\$($_.Name)" })
    }
    $rels += @(Get-ChildItem -LiteralPath (Join-Path $cd 'skills') -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md') } | ForEach-Object { "skills\$($_.Name)\SKILL.md" })
    $modsDir = Join-Path $cd 'mods'
    if (Test-Path -LiteralPath $modsDir) {
        $rels += @(Get-ChildItem -LiteralPath $modsDir -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName.Substring($cd.TrimEnd('\').Length + 1) } | Where-Object { ($_ -notmatch '(?i)(^|\\)node_modules(\\|$)') -and ($_ -notmatch '(?i)\.claude-plugin\\types(\\|$)') })
    }
    foreach ($r in $rels) {
        $a = Join-Path $cd $r; $b = Join-Path $rd $r
        if (-not (Test-Path -LiteralPath $a)) { continue }
        if (-not (Test-Path -LiteralPath $b) -or (Get-FileHash -LiteralPath $a).Hash -ne (Get-FileHash -LiteralPath $b).Hash) { $dif += (Split-Path $r -Leaf) }
    }
    if ($dif.Count -eq 0) { $lineas += '✅ Respaldo de configuración al día' }
    else { $lineas += "⚠️ Respaldo desactualizado: $($dif -join ', ')" }
    if (@(git -C $repoResp status --porcelain 2>$null | Where-Object { $_ }).Count -gt 0) { $lineas += "⚠️ Respaldo sin commit en $repoResp" }
    }

    # Proyecto con codigo sin linter/hook (no se evalua la carpeta del propio respaldo ni una que la contenga)
    $esRespaldo = $false
    foreach ($rp in @($rd, $repoResp)) {
        if (-not $rp -or -not $cwd) { continue }
        $rpn = ([string]$rp -replace '/', '\').TrimEnd('\')
        if ($rpn -ieq $cwd.TrimEnd('\') -or $rpn.StartsWith($cwd.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { $esRespaldo = $true }
    }
    if ($cwd -and (Test-Path -LiteralPath $cwd) -and -not $esRespaldo -and ($cwd -notmatch '^[A-Za-z]:\\?$') -and ($cwd -notmatch '^[A-Za-z]:\\Users\\[^\\]+$')) {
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
        if ($hayCodigo) {
            $ps = Join-Path $cwd '.claude\settings.json'
            $txt = if (Test-Path -LiteralPath $ps) { [IO.File]::ReadAllText($ps) } else { '' }
            if ($txt -match 'Stop' -and $txt -match 'PostToolUse') { $lineas += '✅ Linter y hook de pruebas configurados' }
            else { $lineas += '⚠️ Proyecto sin linter/hook de pruebas (.claude\settings.json)' }
        }
    }
    }

    $lineas += $avisos
    if ($pend -eq 0 -and @($lineas | Where-Object { $_ -match '❌|⚠️' }).Count -eq 0) {
        $lineas = @($lineas[0], '✅ Todo en orden') + @($lineas | Select-Object -Skip 1)
    }
    }

    # Aviso al lider: si falta algo (y no es un reintento del propio hook), se bloquea el Stop una vez
    $faltan = @($pasos | Where-Object { $_.estado -eq 'falta' } | ForEach-Object { $_.paso })
    $avisado = ($faltan.Count -gt 0) -and ($in.stop_hook_active -ne $true)
    # No bloquear si el asistente termina preguntando al usuario
    if ($avisado -and ([string]$ultimoTexto).Trim().TrimEnd('*', '_', '"', ')', ' ').EndsWith('?')) { $avisado = $false }
    # Maximo un bloqueo por turno
    $tsIni = [string]$entradas[$inicio].timestamp; if (-not $tsIni) { $tsIni = "idx$inicio" }
    $sid = [string]$in.session_id; if (-not $sid) { $sid = [string]$tp }
    $claveBloqueo = "$sid|$tsIni"
    if ($avisado -and (Test-YaBloqueado $claveBloqueo)) { $avisado = $false }

    Write-Registro $(if ($pend -gt 0) { 'en_curso' } else { 'terminado' }) @($lineas | Select-Object -Skip 1)

    # Notificacion toast nativa (la app de escritorio no muestra systemMessage)
    $sinToast = $false
    try { $sinToast = [bool]$env:AUDIT_NO_TOAST -or (Test-Path -LiteralPath (Join-Path (Get-UserClaudeDir) 'auditoria\sin-notificacion')) }
    catch { Write-Verbose "ignorado (best effort): $_" }
    if (-not $sinToast) {
        try {
            $cuerpo = @($lineas | Select-Object -Skip 1)
            $mal = @($cuerpo | Where-Object { $_ -match '❌|⚠️' }).Count -gt 0
            $carpeta = if ($cwd) { Split-Path $cwd.TrimEnd('\', '/') -Leaf } else { '' }
            $icono = if ($mal) { '⚠️' } else { '🔍' }
            $titulo = [Security.SecurityElement]::Escape("$icono Auditoría Claude — $carpeta")
            $n1 = [Math]::Min(4, $cuerpo.Count)
            $t1 = [Security.SecurityElement]::Escape(($cuerpo[0..($n1 - 1)] -join "`n"))
            $xml = "<toast><visual><binding template=`"ToastGeneric`"><text>$titulo</text><text>$t1</text>"
            if ($cuerpo.Count -gt 4) {
                $t2 = [Security.SecurityElement]::Escape(($cuerpo[4..($cuerpo.Count - 1)] -join "`n"))
                $xml += "<text>$t2</text>"
            }
            $xml += '</binding></visual></toast>'
            if ($env:AUDIT_TOAST_LOG) {
                # modo prueba: registrar en vez de mostrar
                [IO.File]::AppendAllText($env:AUDIT_TOAST_LOG, $titulo + "`n")
            }
            else {
                $null = [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
                $null = [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
                $doc = New-Object Windows.Data.Xml.Dom.XmlDocument
                $doc.LoadXml($xml)
                $appId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
                $toast = New-Object Windows.UI.Notifications.ToastNotification $doc
                [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($appId).Show($toast)
            }
        }
        catch { Write-Verbose "ignorado (best effort): $_" }
    }

    $salida = [ordered]@{ systemMessage = ($lineas -join "`n") }
    if ($avisado) {
        Set-Bloqueado $claveBloqueo
        $salida['decision'] = 'block'
        $salida['reason'] = "Auditor: falta $($faltan -join ', '). Complétalos o escribe una línea ``Sin <paso>: <razón>`` (ej. ``Sin tester: cambio mínimo``)."
    }
    $salida | ConvertTo-Json -Compress
    exit 0
}
catch { exit 0 }
