# Busquedas colgadas (Stop): si hay find/grep/rg/findstr (o Get-ChildItem -Recurse) con mas de 10 minutos
# lanzados desde Claude, no deja terminar (codigo 2) y avisa con PID, comando y tiempo.
# AUDIT_BUSQUEDA_MIN cambia los minutos; audit_busqueda = 0 (o AUDIT_BUSQUEDA=0) lo apaga.
$ErrorActionPreference = 'SilentlyContinue'

$script:Msg = @{
  es = @{
    aviso = '[HOOK-BLOQUEO] El plugin agent-director detectó búsquedas con más de {0} minutos de vida lanzadas desde Claude (pueden estar trabando el PC):'
    linea = '  PID {0} ({1}, {2} min): {3}'
    cierre = 'Comprueba si siguen corriendo y detén solo las que haya lanzado esta sesión (Stop-Process -Id <PID>); no toques procesos ajenos. Para desactivar este aviso: opción audit_busqueda = 0 (o variable AUDIT_BUSQUEDA=0).'
  }
  en = @{
    aviso = '[HOOK-BLOQUEO] The agent-director plugin found searches older than {0} minutes launched from Claude (they may be freezing the PC):'
    linea = '  PID {0} ({1}, {2} min): {3}'
    cierre = 'Check whether they are still running and stop only the ones this session started (Stop-Process -Id <PID>); do not touch other processes. To turn off this notice: option audit_busqueda = 0 (or variable AUDIT_BUSQUEDA=0).'
  }
}

function Get-TextoColgadas($lista, [int]$minMin) {
  $l = @(Get-Texto $script:Msg 'aviso' @($minMin))
  foreach ($x in $lista) {
    $cmd = $x.comando; if ($cmd.Length -gt 200) { $cmd = $cmd.Substring(0, 200) + '...' }
    $l += (Get-Texto $script:Msg 'linea' @($x.pid, $x.nombre, $x.minutos, $cmd))
  }
  $l += (Get-Texto $script:Msg 'cierre')
  return ($l -join "`n")
}

try {
  [Console]::InputEncoding = [Text.Encoding]::UTF8
  . (Join-Path $PSScriptRoot 'comun.ps1')
  . (Join-Path $PSScriptRoot 'lib-busqueda.ps1')
  . (Join-Path $PSScriptRoot 'lib-limite.ps1')
  $raw = [Console]::In.ReadToEnd()
  $sesion = ''
  if ($raw) { $sesion = [string]($raw | ConvertFrom-Json).session_id }
  if ((Get-OpcionPlugin 'AUDIT_BUSQUEDA' 1) -eq 0) { exit 0 }
  if (Test-PausaActiva) { exit 0 }   # en pausa no se pueden detener procesos: se avisara despues
  $minMin = Get-IntEnv 'AUDIT_BUSQUEDA_MIN' 10
  $procs = @(Get-CimInstance Win32_Process -ErrorAction Stop)
  $claude = Get-ClaudeDeProceso $procs $PID   # solo cuentan las busquedas de ESTE Claude; si no se sabe, no se bloquea
  $lista = @(Select-BusquedasColgadas $procs (Get-Date) $minMin $claude | Where-Object { $_.pid -ne $PID })
  $tmp = [IO.Path]::GetTempPath()
  $lista = @(Select-SinAviso $lista $tmp $sesion)   # cada busqueda se avisa una sola vez por sesion (marca en TEMP)
  if ($lista.Count -eq 0) { exit 0 }
  Set-MarcasAviso $lista $tmp $sesion
  Remove-MarcasViejas $tmp
  [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
  [Console]::Error.WriteLine((Get-TextoColgadas $lista $minMin))
  exit 2
}
catch { exit 0 }
