# =============================================================================
# Log.psm1 — Log de actividad de ShareFix
# -----------------------------------------------------------------------------
# Un archivo por sesión: %LOCALAPPDATA%\ShareFix\backups\log-AAAAMMDD-HHMMSS.txt
#   - Texto legible, UTF-8 con BOM (el Bloc de notas muestra bien los acentos).
#   - Cada línea: "2026-11-28 15:42:07  [CAMBIO]  texto".
#   - Niveles: INFO, AVISO, CAMBIO, ERROR.
#   - PRIVACIDAD: cada línea pasa por ConvertTo-RutaAnonima ANTES de escribirse,
#     dentro de Write-LogShareFix, así ningún módulo puede saltearlo. De los
#     respaldos se anota solo el nombre del archivo.
#   - El archivo recién se crea con la primera línea (una sesión sin actividad
#     no deja log).
#   - Si el log falla, NUNCA corta la operación principal: la función devuelve
#     $false y la interfaz muestra un aviso.
#   - En la v1 no se borran logs automáticamente.
# =============================================================================

Import-Module (Join-Path $PSScriptRoot 'Version.psm1')
Import-Module (Join-Path $PSScriptRoot 'Respaldo.psm1')
Import-Module (Join-Path $PSScriptRoot 'Diagnostico.psm1')

$script:RutaLog = $null
$script:EncabezadoPendiente = $null
$script:UltimoErrorLog = $null


function Start-LogShareFix {
    <#
    .SYNOPSIS
    Prepara el log de la sesión (todavía no crea el archivo).
    .DESCRIPTION
    Define el nombre log-AAAAMMDD-HHMMSS.txt (con -2, -3... si ya existe) y deja
    listo el encabezado. El archivo se crea con la primera línea que se escriba.
    El encabezado incluye la versión de ShareFix, pero no el nombre del equipo ni
    del usuario.
    .PARAMETER CarpetaRespaldos
    Carpeta del log (la misma de los respaldos). Por defecto %LOCALAPPDATA%\ShareFix\backups.
    .PARAMETER VersionApp
    Texto de versión para el encabezado. Por defecto, el de Version.psm1.
    .EXAMPLE
    Start-LogShareFix
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo prepara en memoria el nombre del log y el encabezado; el archivo lo crea Write-LogShareFix.')]
    param(
        [string] $CarpetaRespaldos = (Get-CarpetaRespaldo),
        [string] $VersionApp = (Get-VersionShareFix)
    )
    $base = 'log-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
    $nombre = $base
    $n = 1
    while (Test-Path -LiteralPath (Join-Path $CarpetaRespaldos "$nombre.txt")) {
        $n++
        $nombre = "$base-$n"
    }
    $script:RutaLog = Join-Path $CarpetaRespaldos "$nombre.txt"
    $script:EncabezadoPendiente = @(
        "$VersionApp - sesión iniciada",
        'ShareFix no se conecta a internet ni envía datos.'
    )
    $script:UltimoErrorLog = $null
    return $script:RutaLog
}

function Get-RutaLog {
    <#
    .SYNOPSIS
    Devuelve la ruta del log de la sesión (ruta real; anonimizarla antes de mostrarla).
    .EXAMPLE
    ConvertTo-RutaAnonima (Get-RutaLog)
    #>
    $script:RutaLog
}

function Get-UltimoErrorLog {
    <#
    .SYNOPSIS
    Devuelve el último error al escribir el log (o $null), para mostrar un aviso en la ventana.
    .EXAMPLE
    if (-not (Write-LogShareFix INFO 'x')) { Get-UltimoErrorLog }
    #>
    $script:UltimoErrorLog
}

function Write-LogShareFix {
    <#
    .SYNOPSIS
    Escribe una o más líneas en el log, anonimizadas.
    .DESCRIPTION
    Cada línea del mensaje se anonimiza (ConvertTo-RutaAnonima) y se escribe con
    fecha, hora y nivel. Si el log no se puede escribir, devuelve $false y guarda
    el motivo (Get-UltimoErrorLog); nunca lanza un error.
    Si no se llamó a Start-LogShareFix, lo llama con los valores por defecto.
    .PARAMETER Nivel
    INFO, AVISO, CAMBIO o ERROR.
    .PARAMETER Mensaje
    Texto a escribir (puede tener varias líneas).
    .EXAMPLE
    Write-LogShareFix -Nivel CAMBIO -Mensaje 'OverlayTestMode = 5'
    #>
    param(
        [Parameter(Mandatory)] [ValidateSet('INFO', 'AVISO', 'CAMBIO', 'ERROR')] [string] $Nivel,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Mensaje
    )
    try {
        if (-not $script:RutaLog) { [void](Start-LogShareFix) }
        $fecha = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
        $sb = New-Object System.Text.StringBuilder

        # Encabezado: solo antes de la primera línea de la sesión.
        if ($script:EncabezadoPendiente) {
            foreach ($l in $script:EncabezadoPendiente) { [void]$sb.AppendLine("$fecha  [INFO]  $l") }
        }
        foreach ($linea in ($Mensaje -split "`r?`n")) {
            [void]$sb.AppendLine("$fecha  [$Nivel]  $(ConvertTo-RutaAnonima $linea)")
        }

        $carpeta = Split-Path -Parent $script:RutaLog
        New-Item -ItemType Directory -Path $carpeta -Force -ErrorAction Stop | Out-Null
        # UTF-8 con BOM: StreamWriter solo escribe el BOM cuando el archivo está vacío.
        [IO.File]::AppendAllText($script:RutaLog, $sb.ToString(), (New-Object System.Text.UTF8Encoding($true)))
        $script:EncabezadoPendiente = $null
        return $true
    } catch {
        $script:UltimoErrorLog = "No se pudo escribir el log: $($_.Exception.Message)"
        return $false
    }
}

function Get-TextoSeguro {
    # Interna: lee una propiedad que puede no existir (secciones del diagnóstico con error).
    param($Objeto, [string] $Propiedad)
    if ($null -eq $Objeto) { return $null }
    $p = $Objeto.PSObject.Properties[$Propiedad]
    if ($p) { return $p.Value }
    return $null
}

function Write-LogDiagnostico {
    <#
    .SYNOPSIS
    Escribe en el log un resumen del diagnóstico (anonimizado).
    .DESCRIPTION
    Una línea por tema: Windows, GPUs, HDR, MPO, HAGS, navegadores, Discord y si
    Discord está abierto. Las secciones que fallaron se anotan como AVISO.
    .PARAMETER Diagnostico
    El objeto de Get-Diagnostico.
    .EXAMPLE
    Write-LogDiagnostico -Diagnostico (Get-Diagnostico)
    #>
    param([Parameter(Mandatory)] $Diagnostico)
    $ok = $true
    $lineas = New-Object System.Collections.Generic.List[object]

    foreach ($seccion in 'Sistema', 'Gpu', 'Mpo', 'Hags', 'DiscordAbierto') {
        $err = Get-TextoSeguro (Get-TextoSeguro $Diagnostico $seccion) 'Error'
        if ($err) { $lineas.Add(@('AVISO', $err)) }
    }

    $s = $Diagnostico.Sistema
    if (Get-TextoSeguro $s 'Nombre') { $lineas.Add(@('INFO', "Windows: $($s.Nombre) $($s.Version) (compilación $($s.Compilacion))")) }

    $g = $Diagnostico.Gpu
    $gpus = @(Get-TextoSeguro $g 'Gpus' | Where-Object { $null -ne $_ })
    if ($gpus.Count -gt 0) {
        $texto = 'GPUs: ' + (($gpus | ForEach-Object { "$($_.Nombre) (driver $($_.VersionDriver))" }) -join ', ')
        if (Get-TextoSeguro $g 'EsHibrido') { $texto += ' - equipo híbrido' }
        $lineas.Add(@('INFO', $texto))
    }

    $hdr = Get-TextoSeguro $Diagnostico 'Hdr'
    if ($hdr) { $lineas.Add(@('INFO', "HDR: $($hdr.Mensaje)")) }
    foreach ($seccion in 'Mpo', 'Hags') {
        $m = Get-TextoSeguro (Get-TextoSeguro $Diagnostico $seccion) 'Mensaje'
        if ($m) { $lineas.Add(@('INFO', "$($seccion.ToUpper()): $m")) }
    }

    $nav = @($Diagnostico.Navegadores | Where-Object { Get-TextoSeguro $_ 'Nombre' })
    # Ojo: en PowerShell la coma tiene más prioridad que '+'; por eso el texto va entre paréntesis.
    $textoNav = if ($nav.Count) { ($nav | ForEach-Object { $_.Nombre }) -join ', ' } else { 'ninguno detectado' }
    $lineas.Add(@('INFO', ("Navegadores: $textoNav")))
    $dis = @($Diagnostico.Discord | Where-Object { Get-TextoSeguro $_ 'Nombre' })
    $textoDis = if ($dis.Count) { ($dis | ForEach-Object { "$($_.Nombre) $($_.Version)" }) -join ', ' } else { 'no instalado' }
    $lineas.Add(@('INFO', ("Discord: $textoDis")))
    $abierto = Get-TextoSeguro (Get-TextoSeguro $Diagnostico 'DiscordAbierto') 'Mensaje'
    if ($abierto) { $lineas.Add(@('INFO', $abierto)) }

    foreach ($l in $lineas) { if (-not (Write-LogShareFix -Nivel $l[0] -Mensaje $l[1])) { $ok = $false } }
    return $ok
}

function Write-LogVistaPrevia {
    <#
    .SYNOPSIS
    Escribe en el log lo que se mostró en la vista previa y si el usuario confirmó o canceló.
    .PARAMETER Vista
    El objeto de ConvertTo-VistaPrevia (ya anonimizado).
    .PARAMETER Confirmado
    $true si el usuario tocó "Aplicar", $false si canceló.
    .EXAMPLE
    Write-LogVistaPrevia -Vista $vista -Confirmado $true
    #>
    param([Parameter(Mandatory)] $Vista, [Parameter(Mandatory)] [bool] $Confirmado)
    $ok = Write-LogShareFix -Nivel INFO -Mensaje "Vista previa: $($Vista.Titulo). $($Vista.Resumen)"
    foreach ($f in @($Vista.Filas)) {
        $r = Write-LogShareFix -Nivel INFO -Mensaje "  $($f.Accion): $($f.Clave)\$($f.Nombre) | actual: $($f.ValorActual) | nuevo: $($f.ValorNuevo)"
        $ok = $ok -and $r
    }
    $decision = if ($Confirmado) { 'El usuario confirmó: se aplica.' } else { 'El usuario canceló: no se cambió nada.' }
    $r = Write-LogShareFix -Nivel INFO -Mensaje $decision
    return ($ok -and $r)
}

function Write-LogResultado {
    <#
    .SYNOPSIS
    Escribe en el log el resultado de un cambio o una restauración.
    .DESCRIPTION
    Anota el mensaje general, el nombre del respaldo creado (solo el nombre del
    archivo), el punto de restauración, el resultado de cada valor y las advertencias.
    .PARAMETER Accion
    Qué se hizo (ej. 'Desactivar MPO', 'Restaurar').
    .PARAMETER Resultado
    El objeto que devuelven Invoke-CambioRegistro, Restore-Respaldo, Set-PreferenciaGpu, etc.
    .EXAMPLE
    Write-LogResultado -Accion 'Desactivar MPO' -Resultado $r
    #>
    param([Parameter(Mandatory)] [string] $Accion, [Parameter(Mandatory)] $Resultado)
    $nivel = if ($Resultado.Exito) { 'CAMBIO' } else { 'ERROR' }
    $ok = Write-LogShareFix -Nivel $nivel -Mensaje "$($Accion): $($Resultado.Mensaje)"

    $previo = Get-TextoSeguro $Resultado 'RespaldoPrevio'
    if ($previo) { $ok = (Write-LogShareFix -Nivel INFO -Mensaje "Respaldo creado: $(Split-Path -Leaf $previo)") -and $ok }
    $punto = Get-TextoSeguro $Resultado 'PuntoRestauracion'
    if ($punto) { $ok = (Write-LogShareFix -Nivel INFO -Mensaje "Punto de restauración: $punto") -and $ok }

    foreach ($d in @(Get-TextoSeguro $Resultado 'Detalles')) {
        if ($null -eq $d) { continue }
        $niv = if ($d.Resultado -eq 'OK') { 'CAMBIO' } else { 'ERROR' }
        $texto = "  $($d.Accion): $($d.Clave)\$($d.Nombre) -> $($d.Resultado)"
        if ($d.Error) { $texto += " ($($d.Error))" }
        $ok = (Write-LogShareFix -Nivel $niv -Mensaje $texto) -and $ok
    }
    foreach ($a in @(Get-TextoSeguro $Resultado 'Advertencias')) {
        if ($a) { $ok = (Write-LogShareFix -Nivel AVISO -Mensaje $a) -and $ok }
    }
    foreach ($a in @(Get-TextoSeguro $Resultado 'Avisos')) {
        if ($a) { $ok = (Write-LogShareFix -Nivel AVISO -Mensaje $a) -and $ok }
    }
    return $ok
}

Export-ModuleMember -Function Start-LogShareFix, Get-RutaLog, Get-UltimoErrorLog, Write-LogShareFix,
    Write-LogDiagnostico, Write-LogVistaPrevia, Write-LogResultado
