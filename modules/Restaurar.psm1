# =============================================================================
# Restaurar.psm1 — Restauración del registro desde respaldos de ShareFix
# -----------------------------------------------------------------------------
# Dos formas de restaurar:
#   - Restore-Respaldo      : un respaldo concreto (por defecto, el más reciente).
#   - Restore-EstadoOriginal: "Volver al estado original": para cada valor, usa
#                             el respaldo MÁS VIEJO que lo contenga.
#
# Cómo se restaura cada entrada del respaldo:
#   - existia = true  -> se escribe el valor con el mismo tipo y contenido
#                        (si la clave ya no existe, se crea).
#   - existia = false -> se BORRA el valor (nunca se deja vacío).
#   - claveExistia = false -> además se borra la clave, solo si quedó vacía.
#
# Este módulo NO escribe en el registro por su cuenta: usa Invoke-CambioRegistro
# (Registro.psm1), que respalda el estado actual antes de restaurar (así la
# restauración también se puede deshacer) y verifica cada valor después.
# Las rutas que devuelven estas funciones son reales: la vista previa y el log
# las anonimizan antes de mostrarlas.
# =============================================================================

Import-Module (Join-Path $PSScriptRoot 'Respaldo.psm1')
Import-Module (Join-Path $PSScriptRoot 'Registro.psm1')


function New-ResultadoRestauracion {
    # Interna: resultado de una restauración que no llegó a ejecutarse.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo crea el objeto con el resultado de una restauración; no cambia el sistema.')]
    param([bool] $Exito, [string] $Mensaje, $Advertencias = @())
    [pscustomobject]@{
        Exito             = $Exito
        Mensaje           = $Mensaje
        RespaldoPrevio    = $null
        PuntoRestauracion = $null
        Detalles          = @()
        Advertencias      = @($Advertencias)
    }
}

function Invoke-Restauracion {
    <#
    .SYNOPSIS
    Restaura una lista de entradas de respaldo usando Invoke-CambioRegistro (interna).
    .DESCRIPTION
    Pasa a Invoke-CambioRegistro las entradas y, como claves a limpiar, las que
    no existían antes (claveExistia = false). Ajusta el mensaje final.
    .PARAMETER Entradas
    Entradas ya validadas.
    .PARAMETER Motivo
    Motivo del respaldo previo.
    .PARAMETER CarpetaRespaldos
    Carpeta de respaldos.
    .PARAMETER ClavesPermitidas
    Claves permitidas.
    .EXAMPLE
    Invoke-Restauracion -Entradas $datos.entradas -Motivo 'Antes de restaurar' -CarpetaRespaldos $c -ClavesPermitidas $p
    #>
    param([object[]] $Entradas, [string] $Motivo, [string] $CarpetaRespaldos, [string[]] $ClavesPermitidas)

    $clavesNuevas = @($Entradas | Where-Object { -not $_.claveExistia } | ForEach-Object { [string]$_.clave } | Sort-Object -Unique)
    $r = Invoke-CambioRegistro -Entradas $Entradas -Motivo $Motivo -CarpetaRespaldos $CarpetaRespaldos `
        -ClavesPermitidas $ClavesPermitidas -ClavesALimpiar $clavesNuevas -Confirm:$false

    if ($r.Exito) {
        $r.Mensaje = "Restauración completa: $($r.Detalles.Count) valor(es) verificado(s)."
    } elseif ($r.RespaldoPrevio) {
        $fallos = @($r.Detalles | Where-Object { $_.Resultado -ne 'OK' }).Count
        $r.Mensaje = "La restauración terminó con errores en $fallos de $($r.Detalles.Count) valor(es). El estado anterior quedó respaldado en $(Split-Path -Leaf $r.RespaldoPrevio)."
    }
    return $r
}


# =============================================================================
# Funciones públicas
# =============================================================================

function Get-EstadoOriginal {
    <#
    .SYNOPSIS
    Arma el "estado original": para cada valor, la entrada del respaldo más viejo que lo contiene.
    .DESCRIPTION
    Recorre los respaldos del más viejo al más nuevo. La primera vez que aparece
    un valor (clave + nombre), esa entrada es su estado original; las siguientes
    se ignoran. Así, si el primer cambio fue la GPU y después MPO, cada uno vuelve
    a lo que había antes de que ShareFix lo tocara por primera vez.
    Los respaldos dañados o inválidos se saltean y se informan en Advertencias.
    No escribe nada.
    .PARAMETER CarpetaRespaldos
    Carpeta de respaldos. Por defecto %LOCALAPPDATA%\ShareFix\backups.
    .PARAMETER ClavesPermitidas
    Claves permitidas. Por defecto las de Get-ClavePermitida.
    .EXAMPLE
    (Get-EstadoOriginal).Entradas
    #>
    param(
        [string] $CarpetaRespaldos = (Get-CarpetaRespaldo),
        [string[]] $ClavesPermitidas = (Get-ClavePermitida)
    )
    $lista = @(Get-ListaRespaldo -CarpetaRespaldos $CarpetaRespaldos)
    [array]::Reverse($lista)   # del más viejo al más nuevo

    $vistos = @{}
    $entradas = New-Object System.Collections.Generic.List[object]
    $usados = New-Object System.Collections.Generic.List[string]
    $advertencias = New-Object System.Collections.Generic.List[string]

    foreach ($r in $lista) {
        $lectura = Read-Respaldo -Ruta $r.Ruta -ClavesPermitidas $ClavesPermitidas
        if (-not $lectura.Valido) {
            $advertencias.Add("Se ignoró $($r.Archivo): $($lectura.Error)")
            continue
        }
        $aporta = $false
        foreach ($e in $lectura.Datos.entradas) {
            $id = ([string]$e.clave).TrimEnd('\').ToLowerInvariant() + '|' + ([string]$e.nombre).ToLowerInvariant()
            if (-not $vistos.ContainsKey($id)) {
                $vistos[$id] = $true
                $entradas.Add($e)
                $aporta = $true
            }
        }
        if ($aporta) { $usados.Add($r.Archivo) }
    }
    if ($advertencias.Count -gt 0) {
        $advertencias.Add('Si un respaldo ignorado era de los primeros, el estado original puede no ser exacto para algunos valores.')
    }

    [pscustomobject]@{
        Entradas        = $entradas.ToArray()
        RespaldosUsados = $usados.ToArray()
        Advertencias    = $advertencias.ToArray()
    }
}

function Get-PlanRestauracion {
    <#
    .SYNOPSIS
    Muestra qué haría una restauración, sin hacer nada: valor actual, valor a restaurar y acción.
    .DESCRIPTION
    Base para la vista previa obligatoria (usa Get-PlanCambio de Registro.psm1).
    Por cada entrada devuelve Clave, Nombre, ValorActual, ValorNuevo y Accion
    ('Escribir valor', 'Borrar valor' o 'Sin cambios').
    Las rutas son reales: VistaPrevia.psm1 las anonimiza antes de mostrarlas.
    .PARAMETER Entradas
    Entradas de un respaldo validado (Read-Respaldo) o de Get-EstadoOriginal.
    .EXAMPLE
    Get-PlanRestauracion -Entradas (Read-Respaldo -Ruta $ruta).Datos.entradas
    #>
    param([object[]] $Entradas = @())
    Get-PlanCambio -Entradas $Entradas
}

function Restore-Respaldo {
    <#
    .SYNOPSIS
    Restaura un respaldo. Sin -Ruta, usa el más reciente.
    .DESCRIPTION
    Valida el respaldo por completo (Read-Respaldo). Si no es válido, no cambia
    nada y devuelve el motivo. Si es válido: respalda el estado actual, restaura,
    y verifica cada valor.
    Nota: como cada restauración crea su propio respaldo previo, restaurar dos
    veces seguidas "el más reciente" deshace la restauración anterior.
    La confirmación del usuario (vista previa) se hace en la interfaz, antes de llamar a esta función.
    .PARAMETER Ruta
    Ruta del .json a restaurar. Opcional.
    .PARAMETER CarpetaRespaldos
    Carpeta de respaldos. Por defecto %LOCALAPPDATA%\ShareFix\backups.
    .PARAMETER ClavesPermitidas
    Claves permitidas. Por defecto las de Get-ClavePermitida.
    .EXAMPLE
    Restore-Respaldo
    .EXAMPLE
    Restore-Respaldo -Ruta "$env:LOCALAPPDATA\ShareFix\backups\respaldo-20261128-154207.json"
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string] $Ruta,
        [string] $CarpetaRespaldos = (Get-CarpetaRespaldo),
        [string[]] $ClavesPermitidas = (Get-ClavePermitida)
    )
    if (-not $Ruta) {
        $ultimo = Get-ListaRespaldo -CarpetaRespaldos $CarpetaRespaldos | Select-Object -First 1
        if ($null -eq $ultimo) { return (New-ResultadoRestauracion $false 'No hay respaldos para restaurar.') }
        $Ruta = $ultimo.Ruta
    }

    $lectura = Read-Respaldo -Ruta $Ruta -ClavesPermitidas $ClavesPermitidas
    if (-not $lectura.Valido) {
        return (New-ResultadoRestauracion $false "$($lectura.Error) No se cambió nada.")
    }
    if (-not $PSCmdlet.ShouldProcess((Split-Path -Leaf $Ruta), 'Restaurar respaldo')) { return }

    Invoke-Restauracion -Entradas @($lectura.Datos.entradas) -Motivo "Antes de restaurar $(Split-Path -Leaf $Ruta)" `
        -CarpetaRespaldos $CarpetaRespaldos -ClavesPermitidas $ClavesPermitidas
}

function Restore-EstadoOriginal {
    <#
    .SYNOPSIS
    "Volver al estado original": deja cada valor como estaba antes del primer cambio de ShareFix.
    .DESCRIPTION
    Usa Get-EstadoOriginal (respaldo más viejo de cada valor). Igual que
    Restore-Respaldo: respalda el estado actual, restaura y verifica.
    Las advertencias (respaldos dañados ignorados) se devuelven en el resultado.
    .PARAMETER CarpetaRespaldos
    Carpeta de respaldos. Por defecto %LOCALAPPDATA%\ShareFix\backups.
    .PARAMETER ClavesPermitidas
    Claves permitidas. Por defecto las de Get-ClavePermitida.
    .EXAMPLE
    Restore-EstadoOriginal
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string] $CarpetaRespaldos = (Get-CarpetaRespaldo),
        [string[]] $ClavesPermitidas = (Get-ClavePermitida)
    )
    $original = Get-EstadoOriginal -CarpetaRespaldos $CarpetaRespaldos -ClavesPermitidas $ClavesPermitidas
    if ($original.Entradas.Count -eq 0) {
        return (New-ResultadoRestauracion $false 'No hay respaldos válidos para volver al estado original. No se cambió nada.' $original.Advertencias)
    }
    if (-not $PSCmdlet.ShouldProcess('estado original', 'Restaurar')) { return }

    $r = Invoke-Restauracion -Entradas $original.Entradas -Motivo 'Antes de volver al estado original' `
        -CarpetaRespaldos $CarpetaRespaldos -ClavesPermitidas $ClavesPermitidas
    $r.Advertencias = @($original.Advertencias)
    return $r
}

Export-ModuleMember -Function Get-EstadoOriginal, Get-PlanRestauracion, Restore-Respaldo, Restore-EstadoOriginal
