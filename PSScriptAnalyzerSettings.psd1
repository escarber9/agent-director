@{
  Severity     = @('Error', 'Warning')
  ExcludeRules = @(
    # Los hooks usan Write-Host/salida directa a proposito (el protocolo de hooks lee stdout/stderr).
    'PSAvoidUsingWriteHost',
    # Hooks "best effort": un catch vacio es intencional, un hook nunca debe romper el turno.
    'PSAvoidUsingEmptyCatchBlock',
    # Nombres de funciones internas en espanol (New-Pasos, Get-MascaraComillas): no son cmdlets publicos.
    'PSUseSingularNouns',
    # Funciones internas de scripts; no se exponen como cmdlets con -WhatIf.
    'PSUseShouldProcessForStateChangingFunctions',
    # Falso positivo: "2>$null | Where-Object ... -gt 0" dentro de @( ) no es una comparacion mal escrita.
    'PSPossibleIncorrectUsageOfRedirectionOperator',
    # Falso positivo: Start-Job recibe las variables por -ArgumentList.
    'PSUseUsingScopeModifierInNewRunspaces'
  )
}
