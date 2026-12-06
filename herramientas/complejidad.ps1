# Complejidad ciclomatica por funcion y a nivel de script (AST). Uso: complejidad.ps1 -Ruta <archivo|carpeta> [-Max N]
# Complejidad = 1 + if/elseif/for/foreach/while/do/cada clausula de switch/catch/trap/-and/-or.
# Cuenta tambien dentro de scriptblocks anidados (ForEach-Object {}, etc.) sin contar dos veces las funciones internas.
# El codigo fuera de funciones se mide como la unidad "<script>". LINT_VER_TODAS=1 lista todas las unidades por stderr.
# Se excluyen las pruebas (pruebas/probar-*.ps1): son scripts lineales largos de casos; siguen pasando por PSScriptAnalyzer.
param([string[]]$Ruta = @('.'), [int]$Max = 0)
$ErrorActionPreference = 'Stop'
if ($Max -le 0) {
  $Max = 15
  if ($env:LINT_MAX_COMPLEJIDAD -match '^\d+$') { $Max = [int]$env:LINT_MAX_COMPLEJIDAD }
}
$archivos = foreach ($r in $Ruta) {
  if (Test-Path -LiteralPath $r -PathType Container) { Get-ChildItem -LiteralPath $r -Recurse -Filter *.ps1 | Where-Object { $_.FullName -notmatch '[\\/](node_modules|\.git)[\\/]' } }
  else { Get-Item -LiteralPath $r }
}
$archivos = @($archivos | Where-Object { $_.Name -notmatch '^probar-.*.ps1$' })
$tipos = @(
  'IfStatementAst', 'ForStatementAst', 'ForEachStatementAst', 'WhileStatementAst',
  'DoWhileStatementAst', 'DoUntilStatementAst', 'CatchClauseAst', 'TrapStatementAst'
)
function Get-FuncionPadre($nodo) {
  $p = $nodo.Parent
  while ($p -and $p -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) { $p = $p.Parent }
  $p
}
function Get-Complejidad($raizAst, $dueno) {
  $c = 1
  $nodos = @($raizAst.FindAll({ $true }, $true) | Where-Object { (Get-FuncionPadre $_) -eq $dueno })
  foreach ($n in $nodos) {
    if ($tipos -contains $n.GetType().Name) { $c++ }
    if ($n -is [System.Management.Automation.Language.IfStatementAst]) { $c += $n.Clauses.Count - 1 }
    if ($n -is [System.Management.Automation.Language.SwitchStatementAst]) { $c += $n.Clauses.Count }
    if ($n -is [System.Management.Automation.Language.BinaryExpressionAst] -and ($n.Operator -eq 'And' -or $n.Operator -eq 'Or')) { $c++ }
  }
  $c
}
$fallos = 0
foreach ($f in $archivos) {
  $errs = $null; $tok = $null
  $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tok, [ref]$errs)
  $unidades = @(, @('<script>', $ast, $null, 1))
  foreach ($fn in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
    $unidades += , @($fn.Name, $fn.Body, $fn, $fn.Extent.StartLineNumber)
  }
  foreach ($u in $unidades) {
    $c = Get-Complejidad $u[1] $u[2]
    if ($env:LINT_VER_TODAS -eq '1') { [Console]::Error.WriteLine(("{0}:{1} {2} {3}" -f $f.Name, $u[3], $u[0], $c)) }
    if ($c -gt $Max) {
      $fallos++
      "{0}:{1} {2} complejidad {3} (max {4})" -f $f.Name, $u[3], $u[0], $c, $Max
    }
  }
}
if ($fallos -gt 0) { exit 1 }
