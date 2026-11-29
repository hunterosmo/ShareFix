# =============================================================================
# Registro.psm1 — ÚNICO punto de escritura en el registro de ShareFix
# -----------------------------------------------------------------------------
# Toda escritura o borrado en el registro pasa por Invoke-CambioRegistro, que
# siempre hace lo mismo y en este orden:
#   1. Valida cada cambio: clave en la lista permitida, tipo y valor correctos.
#   2. Si algún valor de HKLM tiene que cambiar, exige permisos de administrador
#      (y lo vuelve a comprobar al escribir cada valor).
#   3. Respalda el estado actual (si el respaldo falla, no se cambia nada).
#   4. Aplica los cambios (los que ya están en el estado pedido se saltean).
#   5. Borra las claves indicadas solo si quedaron vacías.
#   6. Vuelve a leer cada valor y verifica que quedó como se pidió.
# POR QUÉ un solo lugar: es más fácil de revisar y de auditar. Ningún otro
# módulo llama a SetValue/DeleteValue.
#
# Formato de un cambio ("entrada"): el mismo que usan los respaldos
#   clave, nombre, existia (true = el valor debe quedar con tipo/valor;
#   false = el valor debe quedar borrado), tipo, valor.
# =============================================================================

Import-Module (Join-Path $PSScriptRoot 'Respaldo.psm1')
Import-Module (Join-Path $PSScriptRoot 'Arranque.psm1')   # Test-EsAdministrador


# =============================================================================
# Utilidades internas
# =============================================================================

function ConvertFrom-ValorRespaldo {
    <#
    .SYNOPSIS
    Convierte un valor en formato de respaldo al tipo .NET que espera el registro (interna).
    .PARAMETER Tipo
    Tipo de registro (String, DWord, etc.).
    .PARAMETER Valor
    Valor en formato de respaldo (DWord = número, QWord = texto, Binary = Base64, MultiString = lista).
    .EXAMPLE
    ConvertFrom-ValorRespaldo -Tipo 'Binary' -Valor 'AQID'
    #>
    param([string] $Tipo, $Valor)
    switch ($Tipo) {
        'String'       { return [string]$Valor }
        'ExpandString' { return [string]$Valor }
        'DWord'        { return [int]$Valor }
        'QWord'        { return [long]::Parse($Valor, [Globalization.CultureInfo]::InvariantCulture) }
        # La coma inicial evita que PowerShell "desarme" la lista al devolverla.
        'MultiString'  { return , ([string[]]@($Valor)) }
        'Binary'       { return , ([Convert]::FromBase64String($Valor)) }
        default        { throw "Tipo no soportado: $Tipo" }
    }
}

function Set-EntradaRegistro {
    <#
    .SYNOPSIS
    Aplica UNA entrada al registro (interna; solo la llama Invoke-CambioRegistro).
    .DESCRIPTION
    - existia = true : escribe el valor con su tipo (crea la clave si falta).
    - existia = false: borra el valor si está. Nunca lo deja vacío.
    Usa la API .NET del registro (vista de 64 bits) y no los cmdlets, porque los
    nombres de valor de UserGpuPreferences son rutas con '\' y a veces '[ ]',
    que los cmdlets pueden interpretar como comodines.
    Devuelve la acción realizada.
    .PARAMETER Entrada
    Entrada ya validada.
    .EXAMPLE
    Set-EntradaRegistro -Entrada (New-EntradaCambio -Clave $c -Nombre 'OverlayTestMode' -Tipo DWord -Valor 5)
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param($Entrada)
    $nombre = [string]$Entrada.nombre
    # ShouldProcess: con -WhatIf no se cambia nada. La app nunca usa -WhatIf: la
    # confirmación del usuario sigue siendo la vista previa (Show-VistaPrevia).
    $accion = if ($Entrada.existia) { 'Escribir valor' } else { 'Borrar valor' }
    if (-not $PSCmdlet.ShouldProcess("$($Entrada.clave)\$nombre", $accion)) { return 'Sin cambios (-WhatIf)' }

    if ($Entrada.existia) {
        $k = Open-ClaveRegistro -Ruta $Entrada.clave -Crear
        try {
            $valor = ConvertFrom-ValorRespaldo -Tipo $Entrada.tipo -Valor $Entrada.valor
            $k.SetValue($nombre, $valor.PSObject.BaseObject, [Microsoft.Win32.RegistryValueKind]$Entrada.tipo)
        } finally { $k.Dispose() }
        return 'Escribir valor'
    }

    $k = Open-ClaveRegistro -Ruta $Entrada.clave -Escritura
    if ($null -eq $k) { return 'Sin cambios (la clave no existe)' }
    try {
        if ($k.GetValueNames() -contains $nombre) {
            $k.DeleteValue($nombre, $false)
            return 'Borrar valor'
        }
        return 'Sin cambios (el valor ya no existe)'
    } finally { $k.Dispose() }
}

function Remove-ClaveSiVacia {
    <#
    .SYNOPSIS
    Borra una clave solo si no tiene valores ni subclaves (interna).
    .DESCRIPTION
    Se usa para claves que no existían antes de ShareFix. Si la clave tiene algo
    más (de otro programa o del usuario), se deja como está.
    Nunca borra una clave de primer nivel (por ejemplo HKCU:\Software).
    .PARAMETER Ruta
    Ruta de la clave.
    .EXAMPLE
    Remove-ClaveSiVacia -Ruta 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([string] $Ruta)
    $k = Open-ClaveRegistro -Ruta $Ruta
    if ($null -eq $k) { return $false }
    try { $vacia = ($k.ValueCount -eq 0 -and $k.SubKeyCount -eq 0) } finally { $k.Dispose() }
    if (-not $vacia) { return $false }

    $limpia = $Ruta.TrimEnd('\')
    $i = $limpia.LastIndexOf('\')
    $padre = $limpia.Substring(0, $i)
    $hoja  = $limpia.Substring($i + 1)
    if ($padre -notmatch '^(HKCU|HKLM):\\.+') { return $false }
    # ShouldProcess: con -WhatIf no se cambia nada. La app nunca usa -WhatIf: la
    # confirmación del usuario sigue siendo la vista previa (Show-VistaPrevia).
    if (-not $PSCmdlet.ShouldProcess($Ruta, 'Borrar clave vacía')) { return $false }

    $p = Open-ClaveRegistro -Ruta $padre -Escritura
    if ($null -eq $p) { return $false }
    try { $p.DeleteSubKey($hoja, $false) } finally { $p.Dispose() }
    return $true
}

function New-ResultadoCambio {
    # Interna: resultado de Invoke-CambioRegistro (y de Restaurar, que lo reutiliza).
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo crea el objeto con el resultado de un cambio; no cambia el sistema.')]
    param([bool] $Exito, [string] $Mensaje, $RespaldoPrevio = $null, $Detalles = @(), $PuntoRestauracion = $null)
    [pscustomobject]@{
        Exito             = $Exito
        Mensaje           = $Mensaje
        RespaldoPrevio    = $RespaldoPrevio
        PuntoRestauracion = $PuntoRestauracion
        Detalles          = @($Detalles)
        Advertencias      = @()
    }
}


# =============================================================================
# Funciones públicas
# =============================================================================

function New-EntradaCambio {
    <#
    .SYNOPSIS
    Arma un cambio (entrada) para Invoke-CambioRegistro.
    .DESCRIPTION
    Con -Tipo y -Valor: el valor debe quedar así. Con -Borrar: el valor debe quedar borrado.
    El valor va en formato de respaldo (DWord = número, QWord = texto,
    Binary = Base64, MultiString = lista).
    .PARAMETER Clave
    Ruta de la clave.
    .PARAMETER Nombre
    Nombre del valor.
    .PARAMETER Tipo
    Tipo de registro.
    .PARAMETER Valor
    Valor nuevo.
    .PARAMETER Borrar
    El valor debe quedar borrado.
    .EXAMPLE
    New-EntradaCambio -Clave 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' -Nombre 'OverlayTestMode' -Tipo DWord -Valor 5
    .EXAMPLE
    New-EntradaCambio -Clave $clave -Nombre 'C:\viejo\Discord.exe' -Borrar
    #>
    [CmdletBinding(DefaultParameterSetName = 'Escribir')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo crea el objeto que describe un cambio; no lo aplica.')]
    param(
        [Parameter(Mandatory)] [string] $Clave,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Nombre,
        [Parameter(Mandatory, ParameterSetName = 'Escribir')] [string] $Tipo,
        [Parameter(Mandatory, ParameterSetName = 'Escribir')] [AllowEmptyString()] [AllowEmptyCollection()] $Valor,
        [Parameter(Mandatory, ParameterSetName = 'Borrar')] [switch] $Borrar
    )
    if ($Borrar) {
        return [pscustomobject]@{ clave = $Clave; nombre = $Nombre; existia = $false; tipo = $null; valor = $null }
    }
    [pscustomobject]@{ clave = $Clave; nombre = $Nombre; existia = $true; tipo = $Tipo; valor = $Valor }
}

function Format-ValorRegistro {
    <#
    .SYNOPSIS
    Muestra el valor de una entrada en forma legible, para la vista previa.
    .PARAMETER Entrada
    Entrada de cambio, de respaldo o leída con Get-EntradaRegistro.
    .EXAMPLE
    Format-ValorRegistro (Get-EntradaRegistro -Clave 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' -Nombre 'OverlayTestMode')
    #>
    param($Entrada)
    if (-not $Entrada.existia) { return '(no existe)' }
    $v = $Entrada.valor
    switch ([string]$Entrada.tipo) {
        'DWord'       { return ('[DWord] {0} (0x{1:X8})' -f [int]$v, [int]$v) }
        'QWord'       { return "[QWord] $v" }
        'MultiString' { return '[MultiString] ' + (@($v) -join ' | ') }
        'Binary' {
            $bytes = [Convert]::FromBase64String($v)
            $hex = ($bytes | Select-Object -First 32 | ForEach-Object { $_.ToString('X2') }) -join ' '
            if ($bytes.Length -gt 32) { $hex += ' …' }
            return "[Binary] $hex"
        }
        default { return "[$($Entrada.tipo)] $v" }
    }
}

function Get-PlanCambio {
    <#
    .SYNOPSIS
    Muestra qué haría un cambio, sin hacer nada: valor actual, valor nuevo y acción.
    .DESCRIPTION
    Base de la vista previa obligatoria. Por cada entrada devuelve Clave, Nombre,
    ValorActual, ValorNuevo y Accion ('Escribir valor', 'Borrar valor' o 'Sin cambios').
    Las rutas son reales: VistaPrevia.psm1 las anonimiza antes de mostrarlas.
    .PARAMETER Entradas
    Cambios a evaluar (de New-EntradaCambio o de un respaldo).
    .EXAMPLE
    Get-PlanCambio -Entradas (New-EntradaCambio -Clave $c -Nombre 'OverlayTestMode' -Tipo DWord -Valor 5)
    #>
    param([object[]] $Entradas = @())
    foreach ($e in $Entradas) {
        $actual = Get-EntradaRegistro -Clave $e.clave -Nombre $e.nombre
        $accion = if (Test-EntradaIgual -Esperada $e -Actual $actual) { 'Sin cambios' }
                  elseif ($e.existia) { 'Escribir valor' }
                  else { 'Borrar valor' }
        [pscustomobject]@{
            Clave       = $e.clave
            Nombre      = $e.nombre
            ValorActual = Format-ValorRegistro $actual
            ValorNuevo  = Format-ValorRegistro $e
            Accion      = $accion
        }
    }
}

function Invoke-CambioRegistro {
    <#
    .SYNOPSIS
    ÚNICO punto de escritura en el registro: valida, respalda, escribe y verifica.
    .DESCRIPTION
    1. Valida cada entrada (clave permitida, tipo soportado, valor acorde al tipo).
       Si alguna no es válida, no cambia nada.
    2. Si algún valor de HKLM tiene que CAMBIAR y no hay permisos de administrador,
       no cambia nada. (Los de HKLM que ya están en el estado pedido no piden permisos.)
       Esta comprobación se REPITE al escribir cada valor, porque el valor puede
       haber cambiado entre la vista previa y la escritura.
    3. Crea un respaldo del estado actual de todos los valores (y, si se pide, un
       punto de restauración). Si el respaldo falla, no cambia nada.
    4. Aplica cada entrada que no esté ya en el estado pedido. Si una falla, sigue con las demás.
    5. Borra las claves de -ClavesALimpiar solo si quedaron vacías.
    6. Vuelve a leer cada valor y lo compara con lo pedido.
    La confirmación del usuario (vista previa) se hace ANTES, en la interfaz.
    .PARAMETER Entradas
    Cambios a aplicar (New-EntradaCambio, o entradas de un respaldo).
    .PARAMETER Motivo
    Motivo que queda guardado en el respaldo (ej. 'Antes de: desactivar MPO').
    .PARAMETER CarpetaRespaldos
    Carpeta de respaldos. Por defecto %LOCALAPPDATA%\ShareFix\backups.
    .PARAMETER ClavesPermitidas
    Claves permitidas. Por defecto las de Get-ClavePermitida.
    .PARAMETER ClavesALimpiar
    Claves a borrar al final si quedaron vacías (las que no existían antes).
    .PARAMETER CrearPuntoRestauracion
    Intenta crear un punto de restauración de Windows junto con el respaldo.
    .PARAMETER PatronClaveAdministrador
    Qué claves necesitan permisos para escribirse. Por defecto, las de HKLM.
    SOLO PARA PRUEBAS: permite simular una clave "de administrador" dentro de la
    clave de prueba en HKCU, sin tocar HKLM.
    .EXAMPLE
    Invoke-CambioRegistro -Entradas (New-EntradaCambio -Clave 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' -Nombre 'OverlayTestMode' -Tipo DWord -Valor 5) -Motivo 'Antes de: desactivar MPO'
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [object[]] $Entradas,
        [Parameter(Mandatory)] [string] $Motivo,
        [string] $CarpetaRespaldos = (Get-CarpetaRespaldo),
        [string[]] $ClavesPermitidas = (Get-ClavePermitida),
        [string[]] $ClavesALimpiar = @(),
        [switch] $CrearPuntoRestauracion,
        [string] $PatronClaveAdministrador = '^HKLM:'
    )

    # 1. Validación (antes de tocar nada).
    foreach ($e in $Entradas) {
        if (-not (Test-ClavePermitida -Clave ([string]$e.clave) -ClavesPermitidas $ClavesPermitidas)) {
            return (New-ResultadoCambio $false "Clave no permitida: $($e.clave). No se cambió nada.")
        }
        if ($e.existia -and -not (Test-ValorSegunTipo -Tipo ([string]$e.tipo) -Valor $e.valor)) {
            return (New-ResultadoCambio $false "Cambio inválido en '$($e.nombre)': el valor no corresponde al tipo $($e.tipo). No se cambió nada.")
        }
    }
    foreach ($c in $ClavesALimpiar) {
        if (-not (Test-ClavePermitida -Clave $c -ClavesPermitidas $ClavesPermitidas)) {
            return (New-ResultadoCambio $false "Clave no permitida: $c. No se cambió nada.")
        }
    }

    # 2. Permisos: solo si algún valor de HKLM tiene que cambiar de verdad.
    $esAdmin = Test-EsAdministrador
    if (-not $esAdmin) {
        foreach ($e in $Entradas) {
            if ([string]$e.clave -notmatch $PatronClaveAdministrador) { continue }
            if (-not (Test-EntradaIgual -Esperada $e -Actual (Get-EntradaRegistro -Clave $e.clave -Nombre $e.nombre))) {
                return (New-ResultadoCambio $false 'Para esto hace falta permiso de administrador. No se cambió nada.')
            }
        }
    }

    if (-not $PSCmdlet.ShouldProcess("$($Entradas.Count) valor(es) del registro", $Motivo)) { return }

    # 3. Respaldo del estado actual.
    try {
        $pares = @($Entradas | ForEach-Object { @{ Clave = [string]$_.clave; Nombre = [string]$_.nombre } })
        $respaldo = New-Respaldo -Entrada $pares -Motivo $Motivo -CarpetaRespaldos $CarpetaRespaldos `
            -ClavesPermitidas $ClavesPermitidas -CrearPuntoRestauracion:$CrearPuntoRestauracion -Confirm:$false
    } catch {
        return (New-ResultadoCambio $false "No se pudo crear el respaldo, así que no se cambió nada. Detalle: $($_.Exception.Message)")
    }

    # 4. Aplicar (saltear lo que ya está en el estado pedido).
    #    La comprobación de permisos se repite acá, valor por valor: si un valor de
    #    HKLM cambió después de la vista previa y ahora hay que escribirlo, sin
    #    permisos no se escribe.
    $acciones = New-Object System.Collections.Generic.List[object]
    foreach ($e in $Entradas) {
        try {
            $actual = Get-EntradaRegistro -Clave $e.clave -Nombre $e.nombre
            if (Test-EntradaIgual -Esperada $e -Actual $actual) { $acciones.Add(@{ Accion = 'Sin cambios'; Error = $null }) }
            elseif ([string]$e.clave -match $PatronClaveAdministrador -and -not (Test-EsAdministrador)) {
                $acciones.Add(@{ Accion = 'Error'; Error = 'El valor cambió después de la vista previa y ahora necesita permiso de administrador. No se escribió.' })
            }
            else { $acciones.Add(@{ Accion = (Set-EntradaRegistro -Entrada $e); Error = $null }) }
        } catch {
            $acciones.Add(@{ Accion = 'Error'; Error = $_.Exception.Message })
        }
    }

    # 5. Claves que no existían: borrarlas solo si quedaron vacías.
    foreach ($c in @($ClavesALimpiar | Sort-Object -Unique)) {
        try { [void](Remove-ClaveSiVacia -Ruta $c) }
        catch { Write-Verbose "No se pudo borrar la clave vacía $($c): $($_.Exception.Message)" }
    }

    # 6. Verificar.
    $detalles = for ($i = 0; $i -lt $Entradas.Count; $i++) {
        $e = $Entradas[$i]
        $a = $acciones[$i]
        $ok = $false
        $err = $a.Error
        if ($null -eq $err) {
            try {
                $ok = Test-EntradaIgual -Esperada $e -Actual (Get-EntradaRegistro -Clave $e.clave -Nombre $e.nombre)
                if (-not $ok) { $err = 'El valor leído después del cambio no coincide con lo pedido.' }
            } catch { $err = $_.Exception.Message }
        }
        [pscustomobject]@{
            Clave     = $e.clave
            Nombre    = $e.nombre
            Accion    = $a.Accion
            Resultado = if ($ok) { 'OK' } else { 'Falló' }
            Error     = $err
        }
    }
    $detalles = @($detalles)
    $fallos = @($detalles | Where-Object { $_.Resultado -ne 'OK' }).Count

    $msg = if ($fallos -eq 0) { "Cambios aplicados: $($detalles.Count) valor(es) verificado(s)." }
           else { "Hubo errores en $fallos de $($detalles.Count) valor(es). El estado anterior quedó respaldado en $(Split-Path -Leaf $respaldo.RutaJson)." }
    return (New-ResultadoCambio ($fallos -eq 0) $msg $respaldo.RutaJson $detalles $respaldo.PuntoRestauracion)
}

Export-ModuleMember -Function New-EntradaCambio, Format-ValorRegistro, Get-PlanCambio, Invoke-CambioRegistro
