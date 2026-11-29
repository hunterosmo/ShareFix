<#
.SYNOPSIS
Punto de entrada de ShareFix. Normalmente se abre con Iniciar.bat.
.DESCRIPTION
Sin parámetros: abre la ventana principal SIN permisos de administrador.
Con -AccionPendiente: es el proceso relanzado CON permisos para una sola acción
(desactivar MPO o restaurar valores de HKLM). Muestra la vista previa, aplica,
muestra el resultado y se cierra.

Comprobaciones antes de abrir nada:
  1. PowerShell de 64 bits.
  2. Si tiene permisos: que la cuenta sea la misma que inició sesión (si no, se cierra sin cambiar nada).
  3. Si hay acción pendiente: que tenga permisos y que la acción y la ruta sean válidas.
  4. Un solo ShareFix por vez.
Cualquier error se muestra en una ventana y queda en el log.
.PARAMETER SidOriginal
SID del usuario que inició sesión (lo pasa el proceso sin permisos al relanzar).
.PARAMETER AccionPendiente
DesactivarMpo, RestaurarRespaldo o EstadoOriginal.
.PARAMETER RutaRespaldo
Respaldo a restaurar (solo RestaurarRespaldo).
.PARAMETER CrearPuntoRestauracion
Para DesactivarMpo: crear punto de restauración de Windows.
.PARAMETER PidAnterior
PID del proceso sin permisos, para esperar a que se cierre.
.EXAMPLE
.\ShareFix.ps1
#>
[CmdletBinding()]
param(
    [string] $SidOriginal,
    [ValidateSet('', 'DesactivarMpo', 'RestaurarRespaldo', 'EstadoOriginal')] [string] $AccionPendiente = '',
    [string] $RutaRespaldo,
    [switch] $CrearPuntoRestauracion,
    [int] $PidAnterior = 0
)

Add-Type -AssemblyName System.Windows.Forms, System.Drawing

function Show-ErrorArranque {
    # Muestra un mensaje de error antes de que exista la ventana principal.
    param([string] $Texto)
    [void][System.Windows.Forms.MessageBox]::Show($Texto, 'ShareFix', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
}

$bloqueo = $null
try {
    # Se importan acá TODOS los módulos cuyas funciones usa este script.
    # OJO: un módulo importado dentro de otro (por ejemplo, Log dentro de Interfaz)
    # solo queda disponible dentro de ese módulo, no acá. tests\Integracion.Tests.ps1
    # comprueba que cada función usada en este archivo exista después de estos imports.
    # Como no se usa -Force, cada módulo se carga una sola vez y todos comparten la
    # misma instancia (por ejemplo, el mismo log de la sesión).
    $modulos = Join-Path $PSScriptRoot 'modules'
    Import-Module (Join-Path $modulos 'Arranque.psm1') -ErrorAction Stop
    Import-Module (Join-Path $modulos 'Respaldo.psm1') -ErrorAction Stop
    Import-Module (Join-Path $modulos 'Log.psm1') -ErrorAction Stop

    # 1. 64 bits.
    if (-not (Test-EsProceso64)) {
        Show-ErrorArranque 'ShareFix necesita PowerShell de 64 bits. Abrilo con Iniciar.bat.'
        exit 1
    }

    # 2. Cuenta con permisos = cuenta que inició sesión.
    $esAdmin = Test-EsAdministrador
    if ($esAdmin) {
        $sidConsola = if ($SidOriginal) { $null } else { Get-SidUsuarioConsola }
        $cuenta = Test-CuentaElevada -SidOriginal $SidOriginal -SidActual (Get-SidActual) -SidConsola $sidConsola
        if (-not $cuenta.Permitido) { Show-ErrorArranque $cuenta.Mensaje; exit 1 }
    }

    # 3. Acción pendiente.
    if ($AccionPendiente) {
        if (-not $esAdmin) { Show-ErrorArranque 'No se obtuvieron permisos de administrador. No se cambió nada.'; exit 1 }
        $valida = Test-AccionPendiente -Accion $AccionPendiente -RutaRespaldo $RutaRespaldo
        if (-not $valida.Valido) { Show-ErrorArranque "$($valida.Error) No se cambió nada."; exit 1 }
        $RutaRespaldo = $valida.RutaNormalizada
    }

    # 4. Un solo ShareFix por vez (el relanzado espera a que el anterior se cierre).
    if ($PidAnterior -gt 0) { [void](Wait-ProcesoAnterior -Id $PidAnterior) }
    $bloqueo = Enter-InstanciaUnica
    if ($null -eq $bloqueo) { Show-ErrorArranque 'ShareFix ya está abierto.'; exit 1 }

    Import-Module (Join-Path $modulos 'Interfaz.psm1') -ErrorAction Stop
    [void](Start-LogShareFix)

    if ($AccionPendiente) {
        Start-AccionElevada -Accion $AccionPendiente -RutaRespaldo $RutaRespaldo -CrearPuntoRestauracion:$CrearPuntoRestauracion
    } else {
        Show-VentanaPrincipal -EsAdministrador $esAdmin -RutaScript $PSCommandPath
    }
} catch {
    $mensaje = $_.Exception.Message
    # Se intenta dejar el error en el log. Si el log no está disponible (por
    # ejemplo, el error fue al importar los módulos), el mensaje no manda a revisarlo.
    $logEscrito = $false
    $nombreLog = $null
    try {
        $logEscrito = [bool](Write-LogShareFix -Nivel ERROR -Mensaje "Error al ejecutar ShareFix: $mensaje")
        if ($logEscrito) { $nombreLog = Split-Path -Leaf (Get-RutaLog) }
    } catch { Write-Verbose 'El log no está disponible.' }
    try {
        $texto = Get-TextoErrorInesperado -Mensaje $mensaje -LogEscrito $logEscrito -NombreLog $nombreLog
    } catch {
        $texto = "Ocurrió un error inesperado: $mensaje"   # si ni siquiera se pudo importar Arranque.psm1
    }
    Show-ErrorArranque $texto
    exit 1
} finally {
    if ($bloqueo) { Exit-InstanciaUnica -Bloqueo $bloqueo }
}
