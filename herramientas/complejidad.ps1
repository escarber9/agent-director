# Complejidad ciclomatica por funcion (AST). Uso: complejidad.ps1 -Ruta <archivo|carpeta> [-Max 32]
# Complejidad = 1 + if/elseif/for/foreach/while/do/cada clausula de switch/catch/trap/-and/-or.
param([string[]]$Ruta = @('.'), [int]$Max = 0)
$ErrorActionPreference = 'Stop'
if ($Max -le 0) {
  $Max = 32
  if ($env:LINT_MAX_COMPLEJIDAD -match '^\d+$') { $Max = [int]$env:LINT_MAX_COMPLEJIDAD }
}
$archivos = foreach ($r in $Ruta) {
  if (Test-Path $r -PathType Container) { Get-ChildItem $r -Recurse -Filter *.ps1 | Where-Object { $_.FullName -notmatch '[\\/](node_modules|\.git)[\\/]' } }
  else { Get-Item $r }
}
$tipos = @(
  'IfStatementAst', 'ForStatementAst', 'ForEachStatementAst', 'WhileStatementAst',
  'DoWhileStatementAst', 'DoUntilStatementAst', 'CatchClauseAst', 'TrapStatementAst'
)
function Get-Complejidad($nodo) {
  $c = 1
  $c += @($nodo.FindAll({ param($n) $tipos -contains $n.GetType().Name }, $false)).Count
  # elseif cuenta como IfStatement anidado en Clauses: sumar clausulas extra de cada if
  foreach ($i in $nodo.FindAll({ param($n) $n -is [System.Management.Automation.Language.IfStatementAst] }, $false)) {
    $c += $i.Clauses.Count - 1
  }
  foreach ($s in $nodo.FindAll({ param($n) $n -is [System.Management.Automation.Language.SwitchStatementAst] }, $false)) {
    $c += $s.Clauses.Count
  }
  $c += @($nodo.FindAll({ param($n)
        $n -is [System.Management.Automation.Language.BinaryExpressionAst] -and
        ($n.Operator -eq 'And' -or $n.Operator -eq 'Or') }, $false)).Count
  $c
}
$fallos = 0
foreach ($f in $archivos) {
  $errs = $null; $tok = $null
  $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tok, [ref]$errs)
  foreach ($fn in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
    $c = Get-Complejidad $fn.Body
    if ($c -gt $Max) {
      $fallos++
      "{0}:{1} {2} complejidad {3} (max {4})" -f $f.Name, $fn.Extent.StartLineNumber, $fn.Name, $c, $Max
    }
  }
}
if ($fallos -gt 0) { exit 1 }
