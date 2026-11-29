# =============================================================================
# GpuPreferencia.psm1 — Misma GPU para el navegador y Discord
# -----------------------------------------------------------------------------
# QUÉ CAMBIA: HKCU\Software\Microsoft\DirectX\UserGpuPreferences
#   Cada programa tiene un valor REG_SZ cuyo NOMBRE es la ruta completa de su
#   .exe y cuyo contenido es, por ejemplo, "GpuPreference=2;".
#     GpuPreference=1 -> Ahorro de energía (GPU integrada)
#     GpuPreference=2 -> Alto rendimiento (GPU dedicada)
# POR QUÉ: en equipos con dos GPUs, si el navegador dibuja en una y Discord
#   captura desde la otra, la transmisión puede salir en negro. Poner la misma
#   GPU a los dos lo evita, sin desactivar la aceleración por hardware.
# CÓMO SE REVIERTE: con Restaurar. Vuelve a poner el texto original exacto,
#   o borra el valor si no existía.
#
# Windows 11 guarda otros ajustes en el mismo texto (ej.
# "SwapEffectUpgradeEnable=1;GpuPreference=1;"). ShareFix cambia SOLO la
# parte GpuPreference y deja el resto igual.
# No necesita permisos de administrador (es HKCU).
# Toda escritura pasa por Invoke-CambioRegistro (Registro.psm1).
# =============================================================================

Import-Module (Join-Path $PSScriptRoot 'Respaldo.psm1')
Import-Module (Join-Path $PSScriptRoot 'Registro.psm1')

$script:ClaveGpu = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'

# Nombre de un .exe de Discord dentro de su carpeta de versión (app-x.y.z).
$script:PatronExeDiscord = '\\app-[^\\]+\\Discord(PTB|Canary)?\.exe$'


# =============================================================================
# Utilidades
# =============================================================================

function Get-NumeroPreferenciaGpu {
    # Interna: extrae N de "...GpuPreference=N;..." o devuelve $null.
    param([string] $Texto)
    if ($Texto -match '(?i)(?:^|;)\s*GpuPreference=(\d+)') { return [int]$Matches[1] }
    return $null
}

function ConvertTo-TextoPreferenciaGpu {
    <#
    .SYNOPSIS
    Devuelve el texto del valor con GpuPreference cambiado, conservando los demás ajustes.
    .DESCRIPTION
    Separa el texto en partes "nombre=valor;". Si ya hay GpuPreference, cambia
    solo su número; si no, lo agrega al final. Las demás partes quedan iguales y
    en el mismo orden.
    .PARAMETER TextoActual
    Texto actual del valor ('' si no existe).
    .PARAMETER Preferencia
    1 (ahorro de energía) o 2 (alto rendimiento).
    .EXAMPLE
    ConvertTo-TextoPreferenciaGpu -TextoActual 'SwapEffectUpgradeEnable=1;GpuPreference=1;' -Preferencia 2
    # Devuelve: SwapEffectUpgradeEnable=1;GpuPreference=2;
    #>
    param([AllowEmptyString()] [string] $TextoActual = '', [Parameter(Mandatory)] [ValidateSet(1, 2)] [int] $Preferencia)

    $partes = @(([string]$TextoActual).Split(';') | Where-Object { $_.Trim() -ne '' })
    $encontrada = $false
    $nuevas = foreach ($p in $partes) {
        if ($p -match '^\s*GpuPreference\s*=') { $encontrada = $true; "GpuPreference=$Preferencia" }
        else { $p }
    }
    $nuevas = @($nuevas)
    if (-not $encontrada) { $nuevas += "GpuPreference=$Preferencia" }
    return (($nuevas -join ';') + ';')
}

function Get-OpcionPreferenciaGpu {
    <#
    .SYNOPSIS
    Devuelve las opciones de GPU para la interfaz, sin ninguna preseleccionada, y la pista.
    .DESCRIPTION
    No hay opción por defecto: lo que arregla el problema es que el navegador y
    Discord usen la MISMA GPU, y cuál conviene depende del equipo.
    .EXAMPLE
    (Get-OpcionPreferenciaGpu).Pista
    #>
    [pscustomobject]@{
        Opciones = @(
            [pscustomobject]@{ Valor = 1; Texto = 'Ahorro de energía (GPU integrada)' },
            [pscustomobject]@{ Valor = 2; Texto = 'Alto rendimiento (GPU dedicada)' }
        )
        Pista = 'Si usás la notebook enchufada, Alto rendimiento suele ser la mejor opción. Lo importante es que el navegador y Discord usen la misma.'
    }
}

function Test-AplicaPreferenciaGpu {
    <#
    .SYNOPSIS
    Indica si el arreglo de GPU tiene sentido en este equipo (2 o más GPUs físicas).
    .DESCRIPTION
    Con una sola GPU, el navegador y Discord ya usan la misma: el arreglo no aplica
    y la interfaz deshabilita el botón.
    .PARAMETER CantidadGpuFisicas
    Cantidad de GPUs físicas (Get-InfoGpu).CantidadFisicas.
    .EXAMPLE
    Test-AplicaPreferenciaGpu -CantidadGpuFisicas (Get-InfoGpu).CantidadFisicas
    #>
    param([Parameter(Mandatory)] [int] $CantidadGpuFisicas)
    if ($CantidadGpuFisicas -ge 2) {
        return [pscustomobject]@{ Aplica = $true; Mensaje = "Tu equipo tiene $CantidadGpuFisicas GPUs: podés elegir cuál usan el navegador y Discord." }
    }
    [pscustomobject]@{ Aplica = $false; Mensaje = 'Tu equipo tiene una sola GPU: este arreglo no aplica (el navegador y Discord ya usan la misma).' }
}


# =============================================================================
# Preferencia de GPU
# =============================================================================

function New-CambioPreferenciaGpu {
    <#
    .SYNOPSIS
    Arma los cambios para poner la misma GPU a los programas indicados (no escribe nada).
    .DESCRIPTION
    Lee el texto actual de cada .exe y calcula el nuevo con ConvertTo-TextoPreferenciaGpu.
    El resultado se usa para la vista previa (Get-PlanCambio) y después para aplicar.
    .PARAMETER Ejecutable
    Rutas completas de los .exe (navegadores elegidos + Discord).
    .PARAMETER Preferencia
    1 (ahorro de energía) o 2 (alto rendimiento).
    .PARAMETER RutaClave
    Clave del registro. Por defecto la real; las pruebas pasan la clave de prueba.
    .EXAMPLE
    Get-PlanCambio -Entradas (New-CambioPreferenciaGpu -Ejecutable $exes -Preferencia 2)
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo arma la lista de cambios para la vista previa; la escritura la hace Invoke-CambioRegistro.')]
    param(
        [Parameter(Mandatory)] [string[]] $Ejecutable,
        [Parameter(Mandatory)] [ValidateSet(1, 2)] [int] $Preferencia,
        [string] $RutaClave = $script:ClaveGpu
    )
    $vistos = @{}
    foreach ($exe in $Ejecutable) {
        if ([string]::IsNullOrWhiteSpace($exe)) { continue }
        $id = $exe.ToLowerInvariant()
        if ($vistos.ContainsKey($id)) { continue }
        $vistos[$id] = $true

        $actual = Get-EntradaRegistro -Clave $RutaClave -Nombre $exe
        $texto = if ($actual.existia -and ($actual.tipo -eq 'String' -or $actual.tipo -eq 'ExpandString')) { [string]$actual.valor } else { '' }
        New-EntradaCambio -Clave $RutaClave -Nombre $exe -Tipo 'String' -Valor (ConvertTo-TextoPreferenciaGpu -TextoActual $texto -Preferencia $Preferencia)
    }
}

function Set-PreferenciaGpu {
    <#
    .SYNOPSIS
    Pone la misma GPU al navegador y a Discord (con respaldo y verificación).
    .DESCRIPTION
    1. Si hay una sola GPU física, no hace nada y lo explica.
    2. Arma los cambios (New-CambioPreferenciaGpu).
    3. Invoke-CambioRegistro: valida, respalda, escribe y verifica.
    La vista previa y la confirmación del usuario se hacen ANTES, en la interfaz.
    Si entre los programas hay un Discord, el resultado trae un aviso: la
    preferencia se pierde cuando Discord se actualiza (cambia la carpeta app-x.y.z).
    .PARAMETER Ejecutable
    Rutas completas de los .exe.
    .PARAMETER Preferencia
    1 (ahorro de energía) o 2 (alto rendimiento). No tiene valor por defecto.
    .PARAMETER CantidadGpuFisicas
    Cantidad de GPUs físicas del equipo.
    .PARAMETER RutaClave
    Clave del registro. Por defecto la real.
    .PARAMETER CarpetaRespaldos
    Carpeta de respaldos. Por defecto %LOCALAPPDATA%\ShareFix\backups.
    .PARAMETER ClavesPermitidas
    Claves permitidas. Por defecto las de Get-ClavePermitida.
    .EXAMPLE
    Set-PreferenciaGpu -Ejecutable $exes -Preferencia 2 -CantidadGpuFisicas 2
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [string[]] $Ejecutable,
        [Parameter(Mandatory)] [ValidateSet(1, 2)] [int] $Preferencia,
        [Parameter(Mandatory)] [int] $CantidadGpuFisicas,
        [string] $RutaClave = $script:ClaveGpu,
        [string] $CarpetaRespaldos = (Get-CarpetaRespaldo),
        [string[]] $ClavesPermitidas = (Get-ClavePermitida)
    )
    $aplica = Test-AplicaPreferenciaGpu -CantidadGpuFisicas $CantidadGpuFisicas
    if (-not $aplica.Aplica) {
        return [pscustomobject]@{ Exito = $false; Mensaje = "$($aplica.Mensaje) No se cambió nada."; RespaldoPrevio = $null; Detalles = @(); AvisoDiscord = $null }
    }

    $entradas = @(New-CambioPreferenciaGpu -Ejecutable $Ejecutable -Preferencia $Preferencia -RutaClave $RutaClave)
    if (-not $PSCmdlet.ShouldProcess("$($entradas.Count) programa(s)", "GpuPreference=$Preferencia")) { return }

    $r = Invoke-CambioRegistro -Entradas $entradas -Motivo "Antes de: misma GPU (GpuPreference=$Preferencia) para $($entradas.Count) programa(s)" `
        -CarpetaRespaldos $CarpetaRespaldos -ClavesPermitidas $ClavesPermitidas -Confirm:$false

    $aviso = $null
    if (@($entradas | Where-Object { $_.nombre -match $script:PatronExeDiscord }).Count -gt 0) {
        $aviso = 'Cuando Discord se actualiza, cambia de carpeta y pierde esta preferencia. Si la pantalla negra vuelve, abrí ShareFix y aplicá de nuevo.'
    }
    $r | Add-Member -NotePropertyName AvisoDiscord -NotePropertyValue $aviso -PassThru
}


# =============================================================================
# Discord: detección de actualización y valores huérfanos
# =============================================================================

function Get-EstadoPreferenciaDiscord {
    <#
    .SYNOPSIS
    Detecta si Discord se actualizó y perdió la preferencia de GPU, y lista los valores huérfanos.
    .DESCRIPTION
    Solo lee. Por cada Discord instalado:
      - PreferenciaActual: GpuPreference del .exe actual (app-x.y.z más nueva), o $null.
      - Huerfanos: valores de UserGpuPreferences que apuntan a carpetas app-* de ese
        Discord cuyo .exe ya NO existe (quedaron de versiones viejas).
      - NecesitaReaplicar: el .exe actual no tiene preferencia, pero una versión
        vieja sí la tenía -> "Discord se actualizó: volvé a aplicar".
    .PARAMETER Discord
    Objetos de Get-DiscordInstalado (necesita Nombre, Ejecutable y CarpetaBase).
    .PARAMETER RutaClave
    Clave del registro. Por defecto la real; las pruebas pasan la clave de prueba.
    .EXAMPLE
    Get-EstadoPreferenciaDiscord -Discord (Get-DiscordInstalado)
    #>
    param(
        [object[]] $Discord = @(),
        [string] $RutaClave = $script:ClaveGpu
    )
    $nombres = @()
    $k = Open-ClaveRegistro -Ruta $RutaClave
    if ($null -ne $k) {
        try { $nombres = @($k.GetValueNames()) } finally { $k.Dispose() }
    }

    foreach ($d in $Discord) {
        $prefijo = ([string]$d.CarpetaBase).TrimEnd('\') + '\app-'
        $actual = Get-EntradaRegistro -Clave $RutaClave -Nombre $d.Ejecutable
        $prefActual = if ($actual.existia) { Get-NumeroPreferenciaGpu ([string]$actual.valor) } else { $null }

        $huerfanos = @(foreach ($n in $nombres) {
            if (-not $n.StartsWith($prefijo, [StringComparison]::OrdinalIgnoreCase)) { continue }
            if ($n -ieq $d.Ejecutable) { continue }
            if ($n -notmatch $script:PatronExeDiscord) { continue }
            if (Test-Path -LiteralPath $n) { continue }
            $e = Get-EntradaRegistro -Clave $RutaClave -Nombre $n
            [pscustomobject]@{ Nombre = $n; Preferencia = (Get-NumeroPreferenciaGpu ([string]$e.valor)) }
        })

        $viejaConPref = @($huerfanos | Where-Object { $null -ne $_.Preferencia }).Count -gt 0
        $necesita = ($null -eq $prefActual -and $viejaConPref)
        [pscustomobject]@{
            Nombre            = $d.Nombre
            Ejecutable        = $d.Ejecutable
            PreferenciaActual = $prefActual
            Huerfanos         = $huerfanos
            NecesitaReaplicar = $necesita
            Mensaje           = if ($necesita) { "$($d.Nombre) se actualizó y perdió la preferencia de GPU: volvé a aplicar." }
                                elseif ($huerfanos.Count -gt 0) { "Hay $($huerfanos.Count) preferencia(s) de versiones viejas de $($d.Nombre) que ya no se usan." }
                                else { $null }
        }
    }
}

function Remove-PreferenciaGpuHuerfana {
    <#
    .SYNOPSIS
    Borra preferencias de GPU que quedaron de versiones viejas de Discord (con respaldo).
    .DESCRIPTION
    Por seguridad, solo acepta nombres que:
      - tengan forma de .exe de Discord dentro de una carpeta app-x.y.z, y
      - cuyo .exe ya NO exista en el disco.
    Si alguno no cumple, no borra nada. El borrado pasa por Invoke-CambioRegistro
    (respaldo + verificación), así que se puede deshacer con Restaurar.
    .PARAMETER Huerfano
    Nombres de valor a borrar (de Get-EstadoPreferenciaDiscord).Huerfanos.Nombre.
    .PARAMETER RutaClave
    Clave del registro. Por defecto la real.
    .PARAMETER CarpetaRespaldos
    Carpeta de respaldos. Por defecto %LOCALAPPDATA%\ShareFix\backups.
    .PARAMETER ClavesPermitidas
    Claves permitidas. Por defecto las de Get-ClavePermitida.
    .EXAMPLE
    Remove-PreferenciaGpuHuerfana -Huerfano (Get-EstadoPreferenciaDiscord -Discord (Get-DiscordInstalado)).Huerfanos.Nombre
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [string[]] $Huerfano,
        [string] $RutaClave = $script:ClaveGpu,
        [string] $CarpetaRespaldos = (Get-CarpetaRespaldo),
        [string[]] $ClavesPermitidas = (Get-ClavePermitida)
    )
    foreach ($n in $Huerfano) {
        if ($n -notmatch $script:PatronExeDiscord) {
            return [pscustomobject]@{ Exito = $false; Mensaje = "'$n' no es un .exe de una versión de Discord. No se borró nada."; RespaldoPrevio = $null; Detalles = @() }
        }
        if (Test-Path -LiteralPath $n) {
            return [pscustomobject]@{ Exito = $false; Mensaje = "'$n' todavía existe, así que no es huérfano. No se borró nada."; RespaldoPrevio = $null; Detalles = @() }
        }
    }
    $entradas = @($Huerfano | Sort-Object -Unique | ForEach-Object { New-EntradaCambio -Clave $RutaClave -Nombre $_ -Borrar })
    if (-not $PSCmdlet.ShouldProcess("$($entradas.Count) preferencia(s) huérfana(s)", 'Borrar')) { return }

    Invoke-CambioRegistro -Entradas $entradas -Motivo "Antes de: borrar $($entradas.Count) preferencia(s) de GPU de versiones viejas de Discord" `
        -CarpetaRespaldos $CarpetaRespaldos -ClavesPermitidas $ClavesPermitidas -Confirm:$false
}

Export-ModuleMember -Function ConvertTo-TextoPreferenciaGpu, Get-OpcionPreferenciaGpu, Test-AplicaPreferenciaGpu,
    New-CambioPreferenciaGpu, Set-PreferenciaGpu, Get-EstadoPreferenciaDiscord, Remove-PreferenciaGpuHuerfana
