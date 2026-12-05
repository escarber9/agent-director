# No reanudar (PreToolUse, SendMessage): bloquea SendMessage a ids de subagente (a + 16 hex);
# reanudar arrastra toda la historia del agente. Cualquier otro caso pasa en silencio.
$ErrorActionPreference = 'SilentlyContinue'
try {
  [Console]::InputEncoding = [Text.Encoding]::UTF8
  $raw = [Console]::In.ReadToEnd()
  if (-not $raw) { exit 0 }
  $d = $raw | ConvertFrom-Json
  if ("$($d.tool_name)" -ne 'SendMessage') { exit 0 }
  if ("$($d.tool_input.to)" -match '^a[0-9a-f]{16}$') {
    [Console]::Error.WriteLine('Bloqueado: no reanudar agentes (arrastran toda su historia). Lanza uno nuevo con Agent y un pedido corto.')
    exit 2
  }
  exit 0
}
catch { exit 0 }
