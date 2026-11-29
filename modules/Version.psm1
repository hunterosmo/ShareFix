# =============================================================================
# Version.psm1 — Versión de ShareFix (ÚNICO lugar donde está escrita)
# -----------------------------------------------------------------------------
# POR QUÉ: la versión aparece en el título de la ventana, en el texto del
# diagnóstico, en el encabezado del log y dentro de cada respaldo JSON. Si
# estuviera escrita en cada módulo, tarde o temprano quedarían distintas.
# Al publicar una versión nueva se cambia SOLO $script:Version (y el CHANGELOG
# y el README; una prueba Pester comprueba que coincidan).
# =============================================================================

$script:Version = '0.2.0'

function Get-VersionShareFix {
    <#
    .SYNOPSIS
    Devuelve la versión de ShareFix.
    .DESCRIPTION
    Sin parámetros devuelve el texto para mostrar ("ShareFix 0.2.0").
    Con -SoloNumero devuelve solo el número ("0.2.0").
    .PARAMETER SoloNumero
    Devuelve solo el número de versión.
    .EXAMPLE
    Get-VersionShareFix
    .EXAMPLE
    Get-VersionShareFix -SoloNumero
    #>
    param([switch] $SoloNumero)
    if ($SoloNumero) { return $script:Version }
    return "ShareFix $script:Version"
}

Export-ModuleMember -Function Get-VersionShareFix
