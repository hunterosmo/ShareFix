# =============================================================================
# Mpo.psm1 — Opciones de MPO (Multiplane Overlay)
# -----------------------------------------------------------------------------
# El usuario elige UNA de tres opciones. Ninguna es la opción por defecto.
#   a) NoTocar    : no cambia nada.
#   b) Guia       : no cambia nada; muestra el estado y la guía oficial de NVIDIA.
#   c) Desactivar : HKLM\SOFTWARE\Microsoft\Windows\Dwm -> OverlayTestMode = 5 (DWORD).
#                   Necesita administrador y reiniciar Windows.
# En las TRES opciones se guarda antes un respaldo del estado de OverlayTestMode.
#
# CÓMO SE REVIERTE la opción c: con Restaurar. Si OverlayTestMode no existía, se
# borra; si tenía otro valor, se vuelve a poner. Después hay que reiniciar.
#
# LÍMITE: después de reiniciar, ShareFix solo puede verificar que el valor quedó
# escrito, no que MPO esté realmente desactivado. En compilaciones nuevas de
# Windows (24H2 o posteriores) no está confirmado que OverlayTestMode tenga efecto.
#
# Toda escritura pasa por Invoke-CambioRegistro (Registro.psm1).
# =============================================================================

Import-Module (Join-Path $PSScriptRoot 'Respaldo.psm1')
Import-Module (Join-Path $PSScriptRoot 'Registro.psm1')
Import-Module (Join-Path $PSScriptRoot 'Diagnostico.psm1')
Import-Module (Join-Path $PSScriptRoot 'Guias.psm1')   # texto y link de la guía de NVIDIA

$script:ClaveDwm = 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm'
$script:NombreValorMpo = 'OverlayTestMode'
$script:ValorMpoDesactivado = 5


function Get-TextoAvisoMpo {
    <#
    .SYNOPSIS
    Devuelve los avisos que la app muestra al desactivar MPO.
    .DESCRIPTION
    - Reinicio: el cambio recién toma efecto después de reiniciar Windows.
    - Verificacion: qué puede y qué no puede comprobar ShareFix.
    .EXAMPLE
    (Get-TextoAvisoMpo).Verificacion
    #>
    [pscustomobject]@{
        Reinicio     = 'Reiniciá Windows para que el cambio tome efecto. ShareFix no reinicia solo.'
        Verificacion = 'Después de reiniciar, ShareFix solo puede verificar que el valor quedó escrito, no que MPO esté realmente desactivado. En compilaciones nuevas de Windows (24H2 o posteriores) no está confirmado que OverlayTestMode tenga efecto.'
    }
}

function ConvertTo-TextoPuntoRestauracion {
    <#
    .SYNOPSIS
    Explica en lenguaje simple qué pasó con el punto de restauración de Windows.
    .DESCRIPTION
    Recibe el texto que guarda New-Respaldo (Respaldo.psm1) y lo convierte en una
    frase para el mensaje final y el log:
      'creado'                  -> se creó.
      'omitido por Windows: ...' -> Windows no lo creó (por ejemplo, ya hay uno
                                    de las últimas 24 horas), con el motivo.
      'falló: ...'              -> no se pudo crear, con el detalle.
      'no solicitado'           -> el usuario desmarcó la opción.
      $null o vacío             -> no se llegó a crear (no hubo respaldo ni cambio).
    POR QUÉ: el punto es opcional y nunca bloquea el cambio, así que el usuario
    tiene que saber si existe antes de contar con él. El respaldo de ShareFix
    (JSON + .reg) se guarda igual en todos los casos en que hubo cambio.
    .PARAMETER Punto
    El valor de PuntoRestauracion del resultado.
    .EXAMPLE
    ConvertTo-TextoPuntoRestauracion 'creado'
    #>
    param([AllowNull()] [AllowEmptyString()] [string] $Punto)
    $respaldo = 'El respaldo de ShareFix sí se guardó.'
    if ([string]::IsNullOrWhiteSpace($Punto)) { return 'Punto de restauración: no se llegó a crear porque no se hizo ningún cambio.' }
    if ($Punto -eq 'creado')        { return "Punto de restauración de Windows: creado. $respaldo" }
    if ($Punto -eq 'no solicitado') { return "Punto de restauración de Windows: no se creó porque desmarcaste la opción. $respaldo" }
    if ($Punto -like 'omitido por Windows:*') {
        return "Punto de restauración de Windows: Windows lo omitió ($(($Punto -replace '^omitido por Windows:\s*', '').Trim())). $respaldo"
    }
    if ($Punto -like 'falló:*') {
        return "Punto de restauración de Windows: no se pudo crear ($(($Punto -replace '^falló:\s*', '').Trim())). $respaldo"
    }
    return "Punto de restauración de Windows: $Punto. $respaldo"
}

function New-CambioMpo {
    <#
    .SYNOPSIS
    Arma el cambio de la opción c (OverlayTestMode = 5) para la vista previa. No escribe nada.
    .PARAMETER RutaDwm
    Clave del registro. Por defecto la real; las pruebas pasan la clave de prueba en HKCU.
    .EXAMPLE
    Get-PlanCambio -Entradas (New-CambioMpo)
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo arma la entrada de cambio para la vista previa; la escritura la hace Invoke-CambioRegistro.')]
    param([string] $RutaDwm = $script:ClaveDwm)
    New-EntradaCambio -Clave $RutaDwm -Nombre $script:NombreValorMpo -Tipo 'DWord' -Valor $script:ValorMpoDesactivado
}

function Invoke-OpcionMpo {
    <#
    .SYNOPSIS
    Ejecuta la opción de MPO que eligió el usuario: NoTocar, Guia o Desactivar.
    .DESCRIPTION
    En las tres opciones, primero se respalda el estado de OverlayTestMode.
      NoTocar    -> solo el respaldo. No cambia nada.
      Guia       -> respaldo + estado actual + guía de NVIDIA. No cambia nada.
      Desactivar -> Invoke-CambioRegistro: OverlayTestMode = 5 (DWORD), con
                    respaldo y verificación. Devuelve los avisos de reinicio y
                    de verificación.
    -Opcion es obligatorio y no tiene valor por defecto.
    La vista previa y la confirmación (opción c) se hacen ANTES, en la interfaz.
    .PARAMETER Opcion
    'NoTocar', 'Guia' o 'Desactivar'.
    .PARAMETER RutaDwm
    Clave del registro. Por defecto la real; las pruebas pasan la clave de prueba en HKCU.
    .PARAMETER CarpetaRespaldos
    Carpeta de respaldos. Por defecto %LOCALAPPDATA%\ShareFix\backups.
    .PARAMETER ClavesPermitidas
    Claves permitidas. Por defecto las de Get-ClavePermitida.
    .PARAMETER CrearPuntoRestauracion
    Solo para Desactivar: intenta crear un punto de restauración (la interfaz lo ofrece marcado).
    .EXAMPLE
    Invoke-OpcionMpo -Opcion Desactivar -CrearPuntoRestauracion
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [ValidateSet('NoTocar', 'Guia', 'Desactivar')] [string] $Opcion,
        [string] $RutaDwm = $script:ClaveDwm,
        [string] $CarpetaRespaldos = (Get-CarpetaRespaldo),
        [string[]] $ClavesPermitidas = (Get-ClavePermitida),
        [switch] $CrearPuntoRestauracion
    )
    $resultado = [ordered]@{
        Opcion         = $Opcion
        Exito          = $false
        Mensaje        = $null
        RespaldoPrevio = $null
        Detalles       = @()
        Estado         = $null
        Guia           = $null
        Avisos         = @()
        # Solo Desactivar: qué pasó con el punto de restauración (ver ConvertTo-TextoPuntoRestauracion).
        PuntoRestauracion = $null
    }

    if ($Opcion -eq 'Desactivar') {
        if (-not $PSCmdlet.ShouldProcess("$RutaDwm\$($script:NombreValorMpo)", "Poner $($script:ValorMpoDesactivado)")) { return }
        $r = Invoke-CambioRegistro -Entradas @(New-CambioMpo -RutaDwm $RutaDwm) -Motivo 'Antes de: desactivar MPO (OverlayTestMode = 5)' `
            -CarpetaRespaldos $CarpetaRespaldos -ClavesPermitidas $ClavesPermitidas -CrearPuntoRestauracion:$CrearPuntoRestauracion -Confirm:$false
        $resultado.Exito = $r.Exito
        $resultado.RespaldoPrevio = $r.RespaldoPrevio
        $resultado.Detalles = $r.Detalles
        $resultado.PuntoRestauracion = $r.PuntoRestauracion
        if ($r.Exito) {
            $avisos = Get-TextoAvisoMpo
            $resultado.Avisos = @($avisos.Reinicio, $avisos.Verificacion)
            $resultado.Mensaje = "OverlayTestMode quedó en 5. $($avisos.Reinicio)"
        } else {
            $resultado.Mensaje = $r.Mensaje
        }
        return [pscustomobject]$resultado
    }

    # NoTocar y Guia: solo respaldo (no cambian nada en el registro).
    try {
        $motivo = if ($Opcion -eq 'NoTocar') { 'MPO: opción "no tocar" (solo registro del estado)' } else { 'MPO: opción "guía de NVIDIA" (solo registro del estado)' }
        $respaldo = New-Respaldo -Entrada @{ Clave = $RutaDwm; Nombre = $script:NombreValorMpo } -Motivo $motivo `
            -CarpetaRespaldos $CarpetaRespaldos -ClavesPermitidas $ClavesPermitidas -Confirm:$false
    } catch {
        $resultado.Mensaje = "No se pudo crear el respaldo. Detalle: $($_.Exception.Message)"
        return [pscustomobject]$resultado
    }
    $resultado.Exito = $true
    $resultado.RespaldoPrevio = $respaldo.RutaJson
    $resultado.Estado = Get-EstadoMpo -RutaDwm $RutaDwm
    if ($Opcion -eq 'Guia') {
        $resultado.Guia = Get-GuiaNvidia
        $resultado.Mensaje = 'No se cambió nada. Se guardó un respaldo del estado de MPO y se muestra la guía de NVIDIA.'
    } else {
        $resultado.Mensaje = 'No se cambió nada. Se guardó un respaldo del estado de MPO.'
    }
    return [pscustomobject]$resultado
}

function Get-VerificacionMpo {
    <#
    .SYNOPSIS
    Comprueba (después de reiniciar) si OverlayTestMode sigue escrito en 5.
    .DESCRIPTION
    Solo lee. Verifica el VALOR del registro; no puede comprobar si MPO está
    realmente desactivado (ver Get-TextoAvisoMpo).
    .PARAMETER RutaDwm
    Clave del registro. Por defecto la real.
    .EXAMPLE
    Get-VerificacionMpo
    #>
    param([string] $RutaDwm = $script:ClaveDwm)
    $e = Get-EntradaRegistro -Clave $RutaDwm -Nombre $script:NombreValorMpo
    $escrito = ($e.existia -and $e.tipo -eq 'DWord' -and $e.valor -eq $script:ValorMpoDesactivado)
    [pscustomobject]@{
        ValorEscrito = $escrito
        ValorActual  = if ($e.existia) { $e.valor } else { $null }
        Mensaje      = if ($escrito) { "El valor quedó escrito (OverlayTestMode = 5). $((Get-TextoAvisoMpo).Verificacion)" }
                       else { 'OverlayTestMode no está en 5: MPO no está desactivado por registro.' }
    }
}

Export-ModuleMember -Function Get-TextoAvisoMpo, ConvertTo-TextoPuntoRestauracion, New-CambioMpo, Invoke-OpcionMpo, Get-VerificacionMpo
