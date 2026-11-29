# =============================================================================
# Arranque.psm1 — Comprobaciones de arranque y relanzamiento con permisos
# -----------------------------------------------------------------------------
# ShareFix abre SIN permisos de administrador. Solo los pide para una acción
# que cambia algo en HKLM (desactivar MPO o restaurar un respaldo con valores
# de HKLM). En ese caso:
#   1. El proceso sin permisos (A) avisa y lanza el proceso con permisos (B),
#      pasándole su SID (-SidOriginal) y la acción pendiente. Después A se cierra.
#   2. B espera a que A termine (nunca hay dos ShareFix a la vez), comprueba que
#      la cuenta elevada sea la misma que inició sesión y que la acción sea
#      válida, muestra la vista previa, aplica, muestra el resultado y SE CIERRA.
#      Los permisos duran solo esa acción.
# Este módulo tiene la lógica que se puede probar con datos simulados.
# No lee ni escribe el registro.
# =============================================================================

Import-Module (Join-Path $PSScriptRoot 'Respaldo.psm1')

$script:AccionesPendientes = @('DesactivarMpo', 'RestaurarRespaldo', 'EstadoOriginal')
$script:NombreMutex = 'Local\ShareFix'


# =============================================================================
# Entorno
# =============================================================================

function Test-EsAdministrador {
    <#
    .SYNOPSIS
    Indica si ShareFix corre con permisos de administrador.
    .EXAMPLE
    Test-EsAdministrador
    #>
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-EsProceso64 {
    <#
    .SYNOPSIS
    Indica si PowerShell corre en 64 bits.
    .DESCRIPTION
    POR QUÉ: en 32 bits, HKLM\SOFTWARE se redirige a WOW6432Node. Iniciar.bat ya
    elige PowerShell de 64 bits; esto es una segunda barrera.
    .EXAMPLE
    Test-EsProceso64
    #>
    [Environment]::Is64BitProcess
}

function Get-SidUsuarioConsola {
    <#
    .SYNOPSIS
    Devuelve el SID del usuario que inició sesión en Windows, o $null si no se puede saber.
    .DESCRIPTION
    Se usa solo si ShareFix se abrió con permisos "a mano" (sin -SidOriginal).
    Lee Win32_ComputerSystem.UserName y lo convierte en SID. Solo lee.
    .EXAMPLE
    Get-SidUsuarioConsola
    #>
    try {
        $nombre = (Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).UserName
        if (-not $nombre) { return $null }
        return (New-Object Security.Principal.NTAccount($nombre)).Translate([Security.Principal.SecurityIdentifier]).Value
    } catch {
        return $null
    }
}


# =============================================================================
# Decisiones (con pruebas)
# =============================================================================

function Test-RequiereAdministrador {
    <#
    .SYNOPSIS
    Indica si una acción necesita permisos de administrador, según su plan.
    .DESCRIPTION
    Necesita permisos si alguna fila del plan es de HKLM y su acción NO es
    'Sin cambios'. Leer HKLM no necesita permisos; escribirlo sí.
    Invoke-CambioRegistro repite esta comprobación al momento de escribir.
    .PARAMETER Plan
    Filas de Get-PlanCambio o Get-PlanRestauracion.
    .PARAMETER PatronClaveAdministrador
    Qué claves necesitan permisos. Por defecto, las de HKLM.
    .EXAMPLE
    Test-RequiereAdministrador -Plan (Get-PlanCambio -Entradas (New-CambioMpo))
    #>
    param([object[]] $Plan = @(), [string] $PatronClaveAdministrador = '^HKLM:')
    @($Plan | Where-Object { [string]$_.Clave -match $PatronClaveAdministrador -and $_.Accion -ne 'Sin cambios' }).Count -gt 0
}

function Test-CuentaElevada {
    <#
    .SYNOPSIS
    Comprueba que la cuenta con permisos sea la misma que inició sesión.
    .DESCRIPTION
    POR QUÉ: si los permisos los da otra cuenta, HKCU y %LOCALAPPDATA% serían los
    de esa otra cuenta y los cambios quedarían en el usuario equivocado.
      - Con -SidOriginal (relanzado desde ShareFix): tiene que ser igual al actual.
      - Sin él (abierto con permisos a mano): se compara con el usuario de la consola.
      - Si no se puede verificar: se bloquea.
    Devuelve Permitido ($true/$false) y Mensaje.
    .PARAMETER SidOriginal
    SID que pasó el proceso sin permisos.
    .PARAMETER SidActual
    SID de la cuenta con permisos (Get-SidActual).
    .PARAMETER SidConsola
    SID del usuario que inició sesión (Get-SidUsuarioConsola).
    .EXAMPLE
    Test-CuentaElevada -SidOriginal $sid -SidActual (Get-SidActual)
    #>
    param([string] $SidOriginal, [Parameter(Mandatory)] [string] $SidActual, [string] $SidConsola)

    $otraCuenta = 'Los permisos de administrador los dio otra cuenta de Windows, distinta de la que inició sesión. ' +
                  'ShareFix cambia ajustes de tu usuario, así que se cierra sin cambiar nada. ' +
                  'Iniciá sesión con una cuenta de administrador, o pedile ayuda a quien administra el equipo.'
    $usarBat = 'Abrí ShareFix con Iniciar.bat, sin "Ejecutar como administrador".'

    if ($SidOriginal) {
        if ($SidOriginal -eq $SidActual) { return [pscustomobject]@{ Permitido = $true; Mensaje = $null } }
        return [pscustomobject]@{ Permitido = $false; Mensaje = $otraCuenta }
    }
    if ($SidConsola) {
        if ($SidConsola -eq $SidActual) { return [pscustomobject]@{ Permitido = $true; Mensaje = $null } }
        return [pscustomobject]@{ Permitido = $false; Mensaje = "$otraCuenta $usarBat" }
    }
    [pscustomobject]@{ Permitido = $false; Mensaje = "No se pudo verificar qué cuenta inició sesión en Windows. $usarBat" }
}

function Test-AccionPendiente {
    <#
    .SYNOPSIS
    Valida la acción pendiente que recibe el proceso con permisos.
    .DESCRIPTION
    - La acción tiene que ser DesactivarMpo, RestaurarRespaldo o EstadoOriginal.
    - RestaurarRespaldo necesita -RutaRespaldo; las otras no la aceptan.
    - La ruta se normaliza a su forma completa ([IO.Path]::GetFullPath) ANTES de
      comprobarla, para rechazar trucos como "backups\..\..\otro.json".
      Tiene que quedar DIRECTAMENTE dentro de la carpeta de respaldos y llamarse
      respaldo-AAAAMMDD-HHMMSS.json (o -N).
    Devuelve Valido, Error y RutaNormalizada.
    .PARAMETER Accion
    Nombre de la acción.
    .PARAMETER RutaRespaldo
    Ruta del .json (solo para RestaurarRespaldo).
    .PARAMETER CarpetaRespaldos
    Carpeta de respaldos. Por defecto %LOCALAPPDATA%\ShareFix\backups.
    .EXAMPLE
    Test-AccionPendiente -Accion RestaurarRespaldo -RutaRespaldo $ruta
    #>
    param([string] $Accion, [string] $RutaRespaldo, [string] $CarpetaRespaldos = (Get-CarpetaRespaldo))

    $invalida = { param($m) [pscustomobject]@{ Valido = $false; Error = $m; RutaNormalizada = $null } }
    if ($script:AccionesPendientes -notcontains $Accion) { return (& $invalida "Acción pendiente desconocida: '$Accion'.") }

    if ($Accion -ne 'RestaurarRespaldo') {
        if ($RutaRespaldo) { return (& $invalida 'Esta acción no lleva un archivo de respaldo.') }
        return [pscustomobject]@{ Valido = $true; Error = $null; RutaNormalizada = $null }
    }

    if (-not $RutaRespaldo) { return (& $invalida 'Falta el archivo de respaldo a restaurar.') }
    try {
        $completa = [IO.Path]::GetFullPath($RutaRespaldo)
        $carpeta  = [IO.Path]::GetFullPath($CarpetaRespaldos).TrimEnd('\')
    } catch {
        return (& $invalida 'La ruta del respaldo no es válida.')
    }
    if ([IO.Path]::GetDirectoryName($completa) -ine $carpeta) {
        return (& $invalida 'El respaldo tiene que estar en la carpeta de respaldos de ShareFix.')
    }
    if ((Split-Path -Leaf $completa) -notmatch '^respaldo-\d{8}-\d{6}(-\d+)?\.json$') {
        return (& $invalida 'El archivo no tiene el nombre de un respaldo de ShareFix.')
    }
    [pscustomobject]@{ Valido = $true; Error = $null; RutaNormalizada = $completa }
}

function ConvertTo-ArgumentoEntreComillas {
    # Interna: pone un valor entre comillas para la línea de comandos.
    # Rechaza comillas (no puede haber en rutas de Windows) y una '\' final
    # (antes de una comilla, Windows la interpreta como escape).
    param([string] $Valor)
    if ($Valor -match '"') { throw "El valor no puede tener comillas: $Valor" }
    if ($Valor.EndsWith('\')) { throw "El valor no puede terminar en '\': $Valor" }
    '"' + $Valor + '"'
}

function New-ArgumentoRelanzar {
    <#
    .SYNOPSIS
    Arma los argumentos para relanzar ShareFix con permisos, con una acción pendiente.
    .DESCRIPTION
    Pasa el SID del usuario sin permisos (-SidOriginal), la acción, la ruta del
    respaldo (si corresponde), si se pidió punto de restauración y el PID del
    proceso actual (-PidAnterior), para que el nuevo proceso espere a que este cierre.
    .PARAMETER RutaScript
    Ruta completa de ShareFix.ps1.
    .PARAMETER SidOriginal
    SID del usuario que inició sesión (el del proceso sin permisos).
    .PARAMETER AccionPendiente
    DesactivarMpo, RestaurarRespaldo o EstadoOriginal.
    .PARAMETER RutaRespaldo
    Ruta del .json (solo RestaurarRespaldo).
    .PARAMETER CrearPuntoRestauracion
    Para DesactivarMpo: crear punto de restauración.
    .PARAMETER PidAnterior
    PID del proceso actual. Por defecto $PID.
    .EXAMPLE
    New-ArgumentoRelanzar -RutaScript $PSCommandPath -SidOriginal (Get-SidActual) -AccionPendiente DesactivarMpo
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo arma el texto de los argumentos para relanzar; no lanza nada ni cambia el sistema.')]
    param(
        [Parameter(Mandatory)] [string] $RutaScript,
        [Parameter(Mandatory)] [string] $SidOriginal,
        [Parameter(Mandatory)] [ValidateSet('DesactivarMpo', 'RestaurarRespaldo', 'EstadoOriginal')] [string] $AccionPendiente,
        [string] $RutaRespaldo,
        [switch] $CrearPuntoRestauracion,
        [int] $PidAnterior = $PID
    )
    $partes = @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden',
        '-File', (ConvertTo-ArgumentoEntreComillas $RutaScript),
        '-SidOriginal', (ConvertTo-ArgumentoEntreComillas $SidOriginal),
        '-AccionPendiente', $AccionPendiente
    )
    if ($RutaRespaldo) { $partes += @('-RutaRespaldo', (ConvertTo-ArgumentoEntreComillas $RutaRespaldo)) }
    if ($CrearPuntoRestauracion) { $partes += '-CrearPuntoRestauracion' }
    $partes += @('-PidAnterior', [string]$PidAnterior)
    $partes -join ' '
}


function Get-TextoErrorInesperado {
    <#
    .SYNOPSIS
    Arma el mensaje de "error inesperado" según si el detalle quedó o no en el log.
    .DESCRIPTION
    Si el log NO se pudo escribir, el mensaje no manda a revisarlo.
    -EnVentana: el error pasó con la ventana abierta, así que "Ver log" muestra
    el log de esta misma sesión. Sin -EnVentana (error al arrancar), se nombra el
    archivo de log, porque una sesión nueva tendría otro log.
    .PARAMETER Mensaje
    Mensaje del error.
    .PARAMETER LogEscrito
    $true si el error quedó escrito en el log.
    .PARAMETER NombreLog
    Nombre del archivo de log (sin la ruta).
    .PARAMETER EnVentana
    El error pasó con la ventana principal abierta.
    .EXAMPLE
    Get-TextoErrorInesperado -Mensaje $_.Exception.Message -LogEscrito $false
    #>
    param([string] $Mensaje, [bool] $LogEscrito, [string] $NombreLog, [switch] $EnVentana)
    $texto = "Ocurrió un error inesperado: $Mensaje"
    $revisar = "Si estabas aplicando un cambio, abrí ShareFix de nuevo y usá 'Diagnosticar' y 'Deshacer' si hace falta."
    if ($LogEscrito -and $EnVentana) {
        return "$texto`n`nSi estabas aplicando un cambio, revisá el resultado en 'Ver log' y usá 'Deshacer' si hace falta."
    }
    if ($LogEscrito -and $NombreLog) {
        return "$texto`n`nEl detalle quedó en el log $NombreLog, en la carpeta de respaldos de ShareFix. $revisar"
    }
    if ($LogEscrito) { return "$texto`n`nEl detalle quedó en el log de ShareFix. $revisar" }
    if ($EnVentana) {
        return "$texto`n`nNo se pudo guardar el detalle en el log. Si estabas aplicando un cambio, tocá 'Diagnosticar' para ver el estado y usá 'Deshacer' si hace falta."
    }
    "$texto`n`nNo se pudo guardar el detalle en el log. $revisar"
}


# =============================================================================
# Acciones del sistema (no se prueban automáticamente: se prueban a mano)
# =============================================================================

function Start-ShareFixElevado {
    <#
    .SYNOPSIS
    Lanza ShareFix con permisos de administrador (muestra el aviso de Windows, UAC).
    .DESCRIPTION
    Usa la PowerShell de 64 bits de System32 (este proceso ya es de 64 bits).
    Si el usuario cancela el aviso de Windows, devuelve Lanzado = $false y un mensaje.
    .PARAMETER Argumentos
    El texto de New-ArgumentoRelanzar.
    .EXAMPLE
    Start-ShareFixElevado -Argumentos $args
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)] [string] $Argumentos)
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    # ShouldProcess: con -WhatIf no se cambia nada. La app nunca usa -WhatIf: la
    # confirmación del usuario sigue siendo la vista previa (Show-VistaPrevia).
    if (-not $PSCmdlet.ShouldProcess($ps, 'Abrir ShareFix con permisos de administrador')) {
        return [pscustomobject]@{ Lanzado = $false; Mensaje = 'No se abrió ShareFix con permisos (-WhatIf). No se cambió nada.' }
    }
    try {
        [void](Start-Process -FilePath $ps -ArgumentList $Argumentos -Verb RunAs -PassThru -ErrorAction Stop)
        return [pscustomobject]@{ Lanzado = $true; Mensaje = $null }
    } catch {
        return [pscustomobject]@{ Lanzado = $false; Mensaje = 'No se obtuvo el permiso de administrador (se canceló o falló). No se cambió nada.' }
    }
}

function Wait-ProcesoAnterior {
    <#
    .SYNOPSIS
    Espera a que termine el proceso de ShareFix anterior (el que no tenía permisos).
    .PARAMETER Id
    PID del proceso anterior.
    .PARAMETER Segundos
    Máximo de espera.
    .EXAMPLE
    Wait-ProcesoAnterior -Id 1234
    #>
    param([Parameter(Mandatory)] [int] $Id, [int] $Segundos = 10)
    try {
        $p = Get-Process -Id $Id -ErrorAction Stop
        [void]$p.WaitForExit($Segundos * 1000)
        return $p.HasExited
    } catch {
        return $true   # ya no existe
    }
}

function Enter-InstanciaUnica {
    <#
    .SYNOPSIS
    Toma el bloqueo "un solo ShareFix por vez". Devuelve el bloqueo, o $null si ya hay otro abierto.
    .DESCRIPTION
    Usa un mutex con nombre (Local\ShareFix) de la sesión de Windows. El proceso
    con y sin permisos de la misma sesión comparten este nombre.
    .EXAMPLE
    $bloqueo = Enter-InstanciaUnica; if (-not $bloqueo) { 'ya abierto' }
    #>
    $m = New-Object System.Threading.Mutex($false, $script:NombreMutex)
    try { $ok = $m.WaitOne(0) }
    catch [System.Threading.AbandonedMutexException] { $ok = $true }   # el anterior se cerró sin liberarlo
    if ($ok) { return $m }
    $m.Dispose()
    return $null
}

function Exit-InstanciaUnica {
    <#
    .SYNOPSIS
    Libera el bloqueo "un solo ShareFix por vez".
    .PARAMETER Bloqueo
    Lo que devolvió Enter-InstanciaUnica.
    .EXAMPLE
    Exit-InstanciaUnica -Bloqueo $bloqueo
    #>
    param($Bloqueo)
    if ($null -eq $Bloqueo) { return }
    try { $Bloqueo.ReleaseMutex() } catch { Write-Verbose 'El bloqueo ya estaba liberado.' }
    $Bloqueo.Dispose()
}

Export-ModuleMember -Function Test-EsAdministrador, Test-EsProceso64, Get-SidUsuarioConsola,
    Test-RequiereAdministrador, Test-CuentaElevada, Test-AccionPendiente, New-ArgumentoRelanzar, Get-TextoErrorInesperado,
    Start-ShareFixElevado, Wait-ProcesoAnterior, Enter-InstanciaUnica, Exit-InstanciaUnica
