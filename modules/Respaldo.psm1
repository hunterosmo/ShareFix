# =============================================================================
# Respaldo.psm1 — Respaldos del registro de ShareFix
# -----------------------------------------------------------------------------
# Antes de CUALQUIER cambio en el registro, ShareFix guarda el estado actual de
# cada valor que va a tocar. Si el respaldo no se puede crear, el cambio no se hace.
#
# Archivos (en %LOCALAPPDATA%\ShareFix\backups, con la misma fecha y hora):
#   - respaldo-AAAAMMDD-HHMMSS.json : fuente de verdad para restaurar.
#     Guarda si cada clave/valor existía, su tipo y su contenido exacto.
#   - respaldo-AAAAMMDD-HHMMSS.reg  : copia de emergencia para importar a mano.
#     LIMITACIÓN: restaura lo que existía, pero no borra lo que ShareFix creó.
#
# Los respaldos usan SIEMPRE las rutas reales (con el nombre de usuario): las
# necesitan para restaurar exactamente. Lo que se muestra en pantalla o en el
# log se anonimiza en otros módulos.
#
# Este módulo solo LEE el registro (para respaldar) y escribe archivos en la
# carpeta de respaldos. Las escrituras en el registro están en Registro.psm1.
# =============================================================================

# Versión del formato del JSON. Si cambia la estructura, se sube este número.
$script:FormatoRespaldo = 1
# La versión sale de Version.psm1 (único lugar donde está escrita).
Import-Module (Join-Path $PSScriptRoot 'Version.psm1')
$script:VersionApp = Get-VersionShareFix
$script:TiposSoportados = @('String', 'ExpandString', 'DWord', 'QWord', 'MultiString', 'Binary')


# =============================================================================
# Configuración y utilidades
# =============================================================================

function Get-ClavePermitida {
    <#
    .SYNOPSIS
    Devuelve la lista fija de claves del registro que ShareFix puede respaldar y restaurar.
    .DESCRIPTION
    POR QUÉ: es la protección contra respaldos manipulados. Aunque alguien edite
    un JSON y recalcule su verificación, ShareFix se niega a escribir en
    cualquier clave que no esté en esta lista. Las pruebas pasan su propia lista
    (la clave de prueba en HKCU) en el parámetro -ClavesPermitidas.
    .EXAMPLE
    Get-ClavePermitida
    #>
    @(
        'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences',  # preferencia de GPU por programa
        'HKLM:\SOFTWARE\Microsoft\Windows\Dwm'                  # OverlayTestMode (MPO)
    )
}

function Get-CarpetaRespaldo {
    <#
    .SYNOPSIS
    Devuelve la carpeta de respaldos por defecto: %LOCALAPPDATA%\ShareFix\backups.
    .DESCRIPTION
    Fuera de la carpeta de la app, para que los respaldos no se pierdan si se
    borra o actualiza ShareFix, y para que nunca se suban a GitHub por error.
    .EXAMPLE
    Get-CarpetaRespaldo
    #>
    Join-Path $env:LOCALAPPDATA 'ShareFix\backups'
}

function Get-SidActual {
    <#
    .SYNOPSIS
    Devuelve el SID (identificador) de la cuenta de Windows que ejecuta ShareFix.
    .DESCRIPTION
    Se guarda en cada respaldo. POR QUÉ: HKCU es distinto para cada cuenta. Si un
    respaldo se intenta restaurar desde otra cuenta, se rechaza.
    .EXAMPLE
    Get-SidActual
    #>
    ([Security.Principal.WindowsIdentity]::GetCurrent()).User.Value
}

function Test-ClavePermitida {
    <#
    .SYNOPSIS
    Indica si una clave está en la lista de claves permitidas (comparación exacta, sin subclaves).
    .PARAMETER Clave
    Ruta de la clave, por ejemplo 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm'.
    .PARAMETER ClavesPermitidas
    Lista contra la cual comparar.
    .EXAMPLE
    Test-ClavePermitida -Clave 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' -ClavesPermitidas (Get-ClavePermitida)
    #>
    param([string] $Clave, [string[]] $ClavesPermitidas)
    if ([string]::IsNullOrWhiteSpace($Clave)) { return $false }
    $c = $Clave.TrimEnd('\')
    foreach ($p in $ClavesPermitidas) {
        if ($c -ieq $p.TrimEnd('\')) { return $true }
    }
    return $false
}

function Open-ClaveRegistro {
    <#
    .SYNOPSIS
    Abre una clave del registro en la vista de 64 bits.
    .DESCRIPTION
    Acepta rutas 'HKCU:\...' o 'HKLM:\...'. Usa siempre la vista de 64 bits
    (Registry64). POR QUÉ: si PowerShell corriera en 32 bits, HKLM\SOFTWARE se
    redirigiría a WOW6432Node y ShareFix leería o escribiría la clave equivocada.
    Devuelve $null si la clave no existe (salvo con -Crear).
    Quien la llama debe cerrarla con .Dispose().
    .PARAMETER Ruta
    Ruta de la clave.
    .PARAMETER Escritura
    Abre la clave con permiso de escritura.
    .PARAMETER Crear
    Crea la clave si no existe (y la abre con permiso de escritura).
    .EXAMPLE
    $k = Open-ClaveRegistro -Ruta 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm'; $k.GetValueNames(); $k.Dispose()
    #>
    param(
        [Parameter(Mandatory)] [string] $Ruta,
        [switch] $Escritura,
        [switch] $Crear
    )
    if ($Ruta -notmatch '^(HKCU|HKLM):\\(.+)$') { throw "Ruta de registro no soportada: $Ruta" }
    $colmena = if ($Matches[1] -eq 'HKCU') { [Microsoft.Win32.RegistryHive]::CurrentUser } else { [Microsoft.Win32.RegistryHive]::LocalMachine }
    $subclave = $Matches[2].TrimEnd('\')
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($colmena, [Microsoft.Win32.RegistryView]::Registry64)
    if ($Crear) { return $base.CreateSubKey($subclave) }
    return $base.OpenSubKey($subclave, [bool]$Escritura)
}

function ConvertTo-Base64Texto {
    # Interna: texto -> Base64 (UTF-8). Se usa para armar el texto de verificación sin ambigüedades.
    param([string] $Texto)
    [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Texto))
}

function ConvertTo-TextoCanonico {
    <#
    .SYNOPSIS
    Convierte un valor en un texto fijo y comparable (interna).
    .DESCRIPTION
    Da siempre el mismo texto para el mismo valor, venga del registro o del JSON:
    $null -> '<null>', lista -> 'A:' + elementos en Base64, resto -> 'S:' + Base64.
    Se usa para la verificación SHA-256 y para comparar valores al verificar una restauración.
    .PARAMETER Valor
    El valor a convertir.
    .EXAMPLE
    ConvertTo-TextoCanonico 'GpuPreference=2;'
    #>
    param($Valor)
    if ($null -eq $Valor) { return '<null>' }
    if ($Valor -is [array]) {
        return 'A:' + ((@($Valor) | ForEach-Object { ConvertTo-Base64Texto ([string]$_) }) -join ',')
    }
    return 'S:' + (ConvertTo-Base64Texto ([string]$Valor))
}

function ConvertTo-HashRespaldo {
    <#
    .SYNOPSIS
    Calcula la verificación SHA-256 de un respaldo.
    .DESCRIPTION
    Se calcula sobre un texto armado por este código (formato, SID y cada entrada
    con sus 6 campos), no sobre el JSON tal cual, para que no cambie si cambia
    la forma en que PowerShell escribe el JSON.
    IMPORTANTE: sirve para detectar un respaldo DAÑADO (cortado, corrupto). No
    protege contra manipulación intencional: quien edite el JSON puede
    recalcularlo. La protección contra manipulación es la lista de claves permitidas.
    .PARAMETER Formato
    Número de formato del respaldo.
    .PARAMETER UsuarioSid
    SID guardado en el respaldo.
    .PARAMETER Entradas
    Lista de entradas del respaldo.
    .EXAMPLE
    ConvertTo-HashRespaldo -Formato 1 -UsuarioSid (Get-SidActual) -Entradas $datos.entradas
    #>
    param($Formato, $UsuarioSid, [object[]] $Entradas = @())

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("formato=$Formato`n")
    [void]$sb.Append('sid=' + (ConvertTo-TextoCanonico $UsuarioSid) + "`n")
    foreach ($e in $Entradas) {
        $campos = @(
            (ConvertTo-TextoCanonico $e.clave),
            (ConvertTo-TextoCanonico $e.nombre),
            (ConvertTo-TextoCanonico $e.claveExistia),
            (ConvertTo-TextoCanonico $e.existia),
            (ConvertTo-TextoCanonico $e.tipo),
            (ConvertTo-TextoCanonico $e.valor)
        )
        [void]$sb.Append(($campos -join '|') + "`n")
    }

    $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($sb.ToString())) }
    finally { $sha.Dispose() }
    'sha256:' + (($hash | ForEach-Object { $_.ToString('x2') }) -join '')
}

function New-ObjetoEntrada {
    # Interna: arma una entrada con los 6 campos del respaldo, siempre en el mismo orden.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo crea en memoria el objeto de una entrada de respaldo; no cambia el sistema.')]
    param($Clave, $Nombre, [bool] $ClaveExistia, [bool] $Existia, $Tipo, $Valor)
    [pscustomobject]@{
        clave        = $Clave
        nombre       = $Nombre
        claveExistia = $ClaveExistia
        existia      = $Existia
        tipo         = $Tipo
        valor        = $Valor
    }
}


# =============================================================================
# Lectura del estado actual del registro
# =============================================================================

function Get-EntradaRegistro {
    <#
    .SYNOPSIS
    Lee el estado actual de un valor del registro, listo para guardar en un respaldo.
    .DESCRIPTION
    Devuelve: clave, nombre, claveExistia, existia, tipo y valor. Solo lee.
    Cómo se guarda cada tipo en el JSON:
      String / ExpandString -> texto (ExpandString SIN expandir, ej. '%TEMP%\x')
      DWord                 -> número
      QWord                 -> texto (para no perder precisión)
      MultiString           -> lista de textos
      Binary                -> Base64
    Otros tipos -> error (el respaldo se cancela y no se cambia nada).
    .PARAMETER Clave
    Ruta de la clave ('HKCU:\...' o 'HKLM:\...').
    .PARAMETER Nombre
    Nombre del valor ('' = valor predeterminado).
    .EXAMPLE
    Get-EntradaRegistro -Clave 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' -Nombre 'OverlayTestMode'
    #>
    param(
        [Parameter(Mandatory)] [string] $Clave,
        [AllowNull()] [AllowEmptyString()] [string] $Nombre = ''
    )
    $k = Open-ClaveRegistro -Ruta $Clave
    if ($null -eq $k) { return (New-ObjetoEntrada $Clave $Nombre $false $false $null $null) }

    try {
        if (-not ($k.GetValueNames() -contains $Nombre)) {
            return (New-ObjetoEntrada $Clave $Nombre $true $false $null $null)
        }
        $tipo  = $k.GetValueKind($Nombre).ToString()
        $crudo = $k.GetValue($Nombre, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)

        if ($tipo -eq 'String' -or $tipo -eq 'ExpandString') { $valor = [string]$crudo }
        elseif ($tipo -eq 'DWord')       { $valor = [int]$crudo }
        elseif ($tipo -eq 'QWord')       { $valor = ([long]$crudo).ToString([Globalization.CultureInfo]::InvariantCulture) }
        elseif ($tipo -eq 'MultiString') { $valor = [string[]]$crudo }
        elseif ($tipo -eq 'Binary')      { $valor = [Convert]::ToBase64String([byte[]]$crudo) }
        else { throw "El valor '$Nombre' de '$Clave' es de un tipo que ShareFix no sabe respaldar: $tipo" }

        return (New-ObjetoEntrada $Clave $Nombre $true $true $tipo $valor)
    } finally {
        $k.Dispose()
    }
}

function Test-EntradaIgual {
    <#
    .SYNOPSIS
    Indica si dos entradas representan el mismo estado (existe/no existe, tipo y valor).
    .DESCRIPTION
    Se usa para verificar una restauración y para la vista previa ("Sin cambios").
    No compara claveExistia: una clave puede quedar aunque el valor se haya borrado
    (si tiene otros valores que no son de ShareFix).
    .PARAMETER Esperada
    La entrada del respaldo.
    .PARAMETER Actual
    La entrada leída ahora del registro.
    .EXAMPLE
    Test-EntradaIgual -Esperada $e -Actual (Get-EntradaRegistro -Clave $e.clave -Nombre $e.nombre)
    #>
    param($Esperada, $Actual)
    if ([bool]$Esperada.existia -ne [bool]$Actual.existia) { return $false }
    if (-not $Esperada.existia) { return $true }
    if ([string]$Esperada.tipo -ne [string]$Actual.tipo) { return $false }
    return ((ConvertTo-TextoCanonico $Esperada.valor) -ceq (ConvertTo-TextoCanonico $Actual.valor))
}


# =============================================================================
# Creación del respaldo
# =============================================================================

function Export-RegRespaldo {
    <#
    .SYNOPSIS
    Escribe el .reg de emergencia con las claves indicadas (interna).
    .DESCRIPTION
    Usa reg.exe export (vista de 64 bits) para cada clave y junta todo en un solo
    archivo UTF-16, que es el formato de los .reg de Windows. Las claves que no
    existían quedan anotadas como comentario. Escribe primero un .tmp y después
    lo renombra, para no dejar un archivo a medias.
    .PARAMETER Claves
    Claves a exportar.
    .PARAMETER RutaDestino
    Ruta final del .reg.
    .EXAMPLE
    Export-RegRespaldo -Claves 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' -RutaDestino 'C:\...\respaldo-20261128-154207.reg'
    #>
    param([string[]] $Claves, [string] $RutaDestino)
    # 'Continue' local: en PowerShell 5.1, con 'Stop', cualquier texto de reg.exe
    # en la salida de error cortaría el proceso aunque reg.exe termine bien.
    $ErrorActionPreference = 'Continue'
    $carpeta = Split-Path -Parent $RutaDestino

    $lineas = New-Object System.Collections.Generic.List[string]
    $lineas.Add('Windows Registry Editor Version 5.00')
    $lineas.Add('')
    $lineas.Add('; Respaldo de emergencia de ShareFix.')
    $lineas.Add('; AVISO: importar este archivo restaura los valores que existían, pero NO borra')
    $lineas.Add('; los valores que ShareFix creó. Para restaurar por completo, usá "Restaurar" en ShareFix.')
    $lineas.Add('')

    foreach ($clave in $Claves) {
        $rutaReg = $clave -replace '^(HKCU|HKLM):\\', '$1\'
        $k = Open-ClaveRegistro -Ruta $clave
        if ($null -eq $k) {
            $lineas.Add("; La clave no existía al momento del respaldo: $rutaReg")
            $lineas.Add('')
            continue
        }
        $k.Dispose()

        $tmp = Join-Path $carpeta ([guid]::NewGuid().ToString('N') + '.reg.tmp')
        try {
            $salida = & "$env:SystemRoot\System32\reg.exe" export $rutaReg $tmp /y /reg:64 2>&1 | Out-String
            if ($LASTEXITCODE -ne 0) { throw "reg.exe no pudo exportar $($rutaReg): $($salida.Trim())" }
            # Se saltea la primera línea (encabezado), que ya está al principio del archivo.
            foreach ($l in (Get-Content -LiteralPath $tmp -Encoding Unicode | Select-Object -Skip 1)) { $lineas.Add($l) }
        } finally {
            Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        }
    }

    $tmpFinal = "$RutaDestino.tmp"
    Set-Content -LiteralPath $tmpFinal -Value $lineas -Encoding Unicode -ErrorAction Stop
    Move-Item -LiteralPath $tmpFinal -Destination $RutaDestino -ErrorAction Stop
}

function New-PuntoRestauracionSeguro {
    <#
    .SYNOPSIS
    Intenta crear un punto de restauración de Windows y devuelve qué pasó (interna).
    .DESCRIPTION
    Nunca corta el proceso: Windows puede tener la Protección del sistema apagada
    o puede omitirlo (por defecto permite uno cada 24 horas). El resultado queda
    anotado en el respaldo: 'creado', 'omitido por Windows: ...' o 'falló: ...'.
    .PARAMETER Descripcion
    Texto que se verá en la lista de puntos de restauración de Windows.
    .EXAMPLE
    New-PuntoRestauracionSeguro -Descripcion 'ShareFix: antes de desactivar MPO'
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([string] $Descripcion)
    # ShouldProcess: con -WhatIf no se cambia nada. La app nunca usa -WhatIf: la
    # confirmación del usuario sigue siendo la vista previa (Show-VistaPrevia).
    if (-not $PSCmdlet.ShouldProcess('Windows', "Crear punto de restauración '$Descripcion'")) { return 'omitido (-WhatIf)' }
    try {
        $avisos = $null
        Checkpoint-Computer -Description $Descripcion -RestorePointType MODIFY_SETTINGS `
            -ErrorAction Stop -WarningAction SilentlyContinue -WarningVariable avisos
        if ($avisos) { return "omitido por Windows: $($avisos[0])" }
        return 'creado'
    } catch {
        return "falló: $($_.Exception.Message)"
    }
}

function New-Respaldo {
    <#
    .SYNOPSIS
    Crea un respaldo (.json + .reg) del estado actual de los valores indicados.
    .DESCRIPTION
    Pasos:
      1. Verifica que todas las claves estén en la lista permitida (si no, error y no crea nada).
      2. Lee el estado actual de cada valor (incluye los que NO existen: existia = false).
      3. Exporta el .reg de emergencia.
      4. Si se pidió, intenta crear un punto de restauración (no bloquea si falla).
      5. Escribe el JSON con su verificación SHA-256 (primero .tmp y después renombra).
    Si algo falla, borra lo que haya creado y lanza un error: quien llama NO debe
    hacer ningún cambio en el registro.
    Nunca sobrescribe un respaldo: si ya hay uno en el mismo segundo, agrega -2, -3...
    .PARAMETER Entrada
    Lista de valores a respaldar, cada uno con Clave y Nombre (hashtable u objeto).
    .PARAMETER Motivo
    Texto que explica para qué se hizo el respaldo (se guarda en el JSON).
    .PARAMETER CarpetaRespaldos
    Carpeta destino. Por defecto %LOCALAPPDATA%\ShareFix\backups.
    .PARAMETER ClavesPermitidas
    Claves que se pueden respaldar. Por defecto las de Get-ClavePermitida.
    .PARAMETER CrearPuntoRestauracion
    Intenta crear además un punto de restauración de Windows.
    .EXAMPLE
    New-Respaldo -Entrada @{ Clave = 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm'; Nombre = 'OverlayTestMode' } -Motivo 'Antes de: desactivar MPO'
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [object[]] $Entrada,
        [Parameter(Mandatory)] [string] $Motivo,
        [string] $CarpetaRespaldos = (Get-CarpetaRespaldo),
        [string[]] $ClavesPermitidas = (Get-ClavePermitida),
        [switch] $CrearPuntoRestauracion
    )

    # 1 y 2. Validar claves y leer el estado actual (sin duplicados).
    $lista = New-Object System.Collections.Generic.List[object]
    $vistos = @{}
    foreach ($e in $Entrada) {
        $clave  = [string]$e.Clave
        $nombre = [string]$e.Nombre
        if (-not (Test-ClavePermitida -Clave $clave -ClavesPermitidas $ClavesPermitidas)) {
            throw "Clave no permitida para respaldo: $clave. No se creó ningún respaldo."
        }
        $id = ($clave.TrimEnd('\') + '|' + $nombre).ToLowerInvariant()
        if ($vistos.ContainsKey($id)) { continue }
        $vistos[$id] = $true
        $lista.Add((Get-EntradaRegistro -Clave $clave -Nombre $nombre))
    }
    if ($lista.Count -eq 0) { throw 'No hay valores para respaldar.' }

    if (-not $PSCmdlet.ShouldProcess($CarpetaRespaldos, 'Crear respaldo')) { return }

    New-Item -ItemType Directory -Path $CarpetaRespaldos -Force -ErrorAction Stop | Out-Null

    # Nombre único: respaldo-AAAAMMDD-HHMMSS (y -2, -3... si ya existe).
    $base = 'respaldo-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
    $nombreBase = $base
    $n = 1
    while ((Test-Path -LiteralPath (Join-Path $CarpetaRespaldos "$nombreBase.json")) -or
           (Test-Path -LiteralPath (Join-Path $CarpetaRespaldos "$nombreBase.reg"))) {
        $n++
        $nombreBase = "$base-$n"
    }
    $rutaJson = Join-Path $CarpetaRespaldos "$nombreBase.json"
    $rutaReg  = Join-Path $CarpetaRespaldos "$nombreBase.reg"

    $creados = New-Object System.Collections.Generic.List[string]
    try {
        # 3. .reg de emergencia.
        $claves = @($lista | ForEach-Object { $_.clave } | Sort-Object -Unique)
        Export-RegRespaldo -Claves $claves -RutaDestino $rutaReg
        $creados.Add($rutaReg)

        # 4. Punto de restauración (opcional; nunca bloquea).
        $punto = 'no solicitado'
        if ($CrearPuntoRestauracion) { $punto = New-PuntoRestauracionSeguro -Descripcion "ShareFix: $Motivo" }

        # 5. JSON con verificación.
        $sid = Get-SidActual
        $entradas = $lista.ToArray()
        $datos = [pscustomobject]@{
            formato           = $script:FormatoRespaldo
            app               = $script:VersionApp
            fecha             = (Get-Date).ToString('o')
            motivo            = $Motivo
            usuarioSid        = $sid
            entradas          = $entradas
            archivoReg        = (Split-Path -Leaf $rutaReg)
            puntoRestauracion = $punto
            verificacion      = (ConvertTo-HashRespaldo -Formato $script:FormatoRespaldo -UsuarioSid $sid -Entradas $entradas)
        }
        $json = $datos | ConvertTo-Json -Depth 6
        $tmp = "$rutaJson.tmp"
        [IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
        Move-Item -LiteralPath $tmp -Destination $rutaJson -ErrorAction Stop
        $creados.Add($rutaJson)
    } catch {
        # Limpieza: no dejar respaldos a medias.
        foreach ($f in @($creados) + @("$rutaJson.tmp", "$rutaReg.tmp")) {
            Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
        }
        throw "No se pudo crear el respaldo: $($_.Exception.Message)"
    }

    [pscustomobject]@{
        RutaJson          = $rutaJson
        RutaReg           = $rutaReg
        PuntoRestauracion = $punto
        Datos             = $datos
    }
}


# =============================================================================
# Lectura y validación de respaldos
# =============================================================================

function New-ResultadoLectura {
    # Interna: resultado de Read-Respaldo.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo crea el objeto con el resultado de leer un respaldo; no cambia el sistema.')]
    param([string] $Ruta, [string] $ErrorTexto, $Datos = $null)
    [pscustomobject]@{
        Valido = ($null -eq $ErrorTexto -or $ErrorTexto -eq '')
        Error  = $ErrorTexto
        Ruta   = $Ruta
        Datos  = $Datos
    }
}

function Test-ValorSegunTipo {
    <#
    .SYNOPSIS
    Indica si un valor del JSON corresponde a su tipo de registro (interna).
    .PARAMETER Tipo
    Tipo de registro (String, DWord, etc.).
    .PARAMETER Valor
    Valor leído del JSON.
    .EXAMPLE
    Test-ValorSegunTipo -Tipo 'DWord' -Valor 5
    #>
    param([string] $Tipo, $Valor)
    switch ($Tipo) {
        'String'       { return ($Valor -is [string]) }
        'ExpandString' { return ($Valor -is [string]) }
        'DWord'        { return (($Valor -is [int] -or $Valor -is [long]) -and $Valor -ge [int]::MinValue -and $Valor -le [int]::MaxValue) }
        'QWord' {
            [long]$n = 0
            return ($Valor -is [string] -and [long]::TryParse($Valor, [Globalization.NumberStyles]::AllowLeadingSign, [Globalization.CultureInfo]::InvariantCulture, [ref]$n))
        }
        'MultiString' {
            if ($Valor -isnot [array]) { return $false }
            foreach ($i in $Valor) { if ($i -isnot [string]) { return $false } }
            return $true
        }
        'Binary' {
            if ($Valor -isnot [string]) { return $false }
            try { [void][Convert]::FromBase64String($Valor); return $true } catch { return $false }
        }
        default { return $false }
    }
}

function Read-Respaldo {
    <#
    .SYNOPSIS
    Lee un respaldo y lo valida por completo antes de usarlo.
    .DESCRIPTION
    No escribe nada. Devuelve un objeto con Valido, Error, Ruta y Datos.
    Comprueba, en este orden:
      1. Que el archivo exista y sea un JSON legible     -> si no: "Respaldo dañado".
      2. Que tenga todos los campos y el formato 1        -> si no: "Respaldo incompleto" / "de otra versión".
      3. Que la verificación SHA-256 coincida             -> si no: "Respaldo dañado" (cortado o corrupto).
      4. Que cada entrada use una clave permitida y que tipo y valor coincidan
         -> si no: se rechaza. Esta es la protección contra respaldos manipulados.
      5. Que sea de la misma cuenta de Windows (SID)      -> si no: se rechaza.
    Un respaldo que no pasa TODAS las comprobaciones no se restaura.
    .PARAMETER Ruta
    Ruta del .json.
    .PARAMETER ClavesPermitidas
    Claves permitidas. Por defecto las de Get-ClavePermitida.
    .PARAMETER SidEsperado
    SID de la cuenta actual. Por defecto el de quien ejecuta ShareFix.
    .EXAMPLE
    $r = Read-Respaldo -Ruta 'C:\...\respaldo-20261128-154207.json'; if (-not $r.Valido) { $r.Error }
    #>
    param(
        [Parameter(Mandatory)] [string] $Ruta,
        [string[]] $ClavesPermitidas = (Get-ClavePermitida),
        [string] $SidEsperado = (Get-SidActual)
    )

    # 1. Archivo legible.
    if (-not (Test-Path -LiteralPath $Ruta -PathType Leaf)) {
        return (New-ResultadoLectura $Ruta 'No se encontró el archivo de respaldo.')
    }
    try {
        $texto = [IO.File]::ReadAllText($Ruta)
        if ([string]::IsNullOrWhiteSpace($texto)) { throw 'archivo vacío' }
        $datos = $texto | ConvertFrom-Json -ErrorAction Stop
    } catch {
        return (New-ResultadoLectura $Ruta 'Respaldo dañado: el archivo no se puede leer (puede estar cortado o corrupto).')
    }
    if ($datos -isnot [System.Management.Automation.PSCustomObject]) {
        return (New-ResultadoLectura $Ruta 'Respaldo dañado: el contenido no tiene el formato esperado.')
    }

    # 2. Campos obligatorios y formato.
    foreach ($campo in 'formato', 'fecha', 'usuarioSid', 'entradas', 'verificacion') {
        if (-not $datos.PSObject.Properties[$campo] -or $null -eq $datos.$campo) {
            return (New-ResultadoLectura $Ruta "Respaldo incompleto: falta el campo '$campo'.")
        }
    }
    if ($datos.formato -ne $script:FormatoRespaldo) {
        return (New-ResultadoLectura $Ruta "Respaldo de otra versión de ShareFix (formato $($datos.formato)). Esta versión solo lee el formato $($script:FormatoRespaldo).")
    }
    if ($datos.entradas -isnot [array] -or $datos.entradas.Count -eq 0) {
        return (New-ResultadoLectura $Ruta 'Respaldo incompleto: no tiene entradas.')
    }
    $entradas = @($datos.entradas)
    foreach ($e in $entradas) {
        if ($e -isnot [System.Management.Automation.PSCustomObject]) {
            return (New-ResultadoLectura $Ruta 'Respaldo incompleto: hay una entrada con formato inválido.')
        }
        foreach ($campo in 'clave', 'nombre', 'claveExistia', 'existia', 'tipo', 'valor') {
            if (-not $e.PSObject.Properties[$campo]) {
                return (New-ResultadoLectura $Ruta "Respaldo incompleto: a una entrada le falta el campo '$campo'.")
            }
        }
    }

    # 3. Verificación SHA-256 (detecta daño o corte, no manipulación intencional).
    $calculado = ConvertTo-HashRespaldo -Formato $datos.formato -UsuarioSid $datos.usuarioSid -Entradas $entradas
    if ($calculado -ne [string]$datos.verificacion) {
        return (New-ResultadoLectura $Ruta 'Respaldo dañado: la verificación SHA-256 no coincide (el archivo puede estar cortado o corrupto).')
    }

    # 4. Contenido de cada entrada.
    foreach ($e in $entradas) {
        if (-not (Test-ClavePermitida -Clave ([string]$e.clave) -ClavesPermitidas $ClavesPermitidas)) {
            return (New-ResultadoLectura $Ruta "El respaldo contiene una clave que ShareFix no maneja: $($e.clave). No se restaura nada.")
        }
        if ($e.nombre -isnot [string] -or $e.claveExistia -isnot [bool] -or $e.existia -isnot [bool]) {
            return (New-ResultadoLectura $Ruta 'Respaldo inválido: una entrada tiene campos con tipo incorrecto.')
        }
        if ($e.existia) {
            if (-not $e.claveExistia) {
                return (New-ResultadoLectura $Ruta "Respaldo inválido: el valor '$($e.nombre)' figura como existente en una clave que no existía.")
            }
            if ($script:TiposSoportados -notcontains [string]$e.tipo) {
                return (New-ResultadoLectura $Ruta "Respaldo inválido: tipo de valor no soportado ($($e.tipo)) en '$($e.nombre)'.")
            }
            if (-not (Test-ValorSegunTipo -Tipo $e.tipo -Valor $e.valor)) {
                return (New-ResultadoLectura $Ruta "Respaldo inválido: el contenido de '$($e.nombre)' no corresponde a su tipo ($($e.tipo)).")
            }
        } elseif ($null -ne $e.tipo -or $null -ne $e.valor) {
            return (New-ResultadoLectura $Ruta "Respaldo inválido: '$($e.nombre)' figura como inexistente pero tiene tipo o valor.")
        }
    }

    # 5. Misma cuenta de Windows.
    if ([string]$datos.usuarioSid -ne $SidEsperado) {
        return (New-ResultadoLectura $Ruta 'Este respaldo es de otra cuenta de Windows. No se restaura nada.')
    }

    return (New-ResultadoLectura $Ruta $null $datos)
}

function Get-ClaveOrdenRespaldo {
    # Interna: clave para ordenar respaldo-AAAAMMDD-HHMMSS[-N] por fecha y luego por N.
    # POR QUÉ: ordenar por nombre pondría "...-2" antes que el original del mismo segundo.
    param([string] $NombreBase)
    if ($NombreBase -match '^respaldo-(\d{8}-\d{6})(?:-(\d+))?$') {
        $n = if ($Matches[2]) { [int]$Matches[2] } else { 1 }
        return ('{0}-{1:D5}' -f $Matches[1], $n)
    }
    return $NombreBase
}

function Get-ListaRespaldo {
    <#
    .SYNOPSIS
    Lista los respaldos de la carpeta, del más nuevo al más viejo.
    .DESCRIPTION
    Hace una lectura rápida de cada JSON solo para mostrar fecha y motivo. La
    validación completa se hace al restaurar (Read-Respaldo).
    El primero de la lista es el más reciente; el último, el más viejo (estado original).
    .PARAMETER CarpetaRespaldos
    Carpeta a revisar. Por defecto %LOCALAPPDATA%\ShareFix\backups.
    .EXAMPLE
    Get-ListaRespaldo | Format-Table Archivo, Fecha, Motivo, Legible
    #>
    param([string] $CarpetaRespaldos = (Get-CarpetaRespaldo))

    if (-not (Test-Path -LiteralPath $CarpetaRespaldos)) { return }
    Get-ChildItem -LiteralPath $CarpetaRespaldos -Filter 'respaldo-*.json' -File |
        Where-Object { $_.Name -match '^respaldo-\d{8}-\d{6}(-\d+)?\.json$' } |
        Sort-Object { Get-ClaveOrdenRespaldo $_.BaseName } -Descending |
        ForEach-Object {
            $fecha = $null; $motivo = $null; $legible = $true
            try {
                $d = [IO.File]::ReadAllText($_.FullName) | ConvertFrom-Json -ErrorAction Stop
                $fecha = $d.fecha; $motivo = $d.motivo
            } catch { $legible = $false }
            [pscustomobject]@{
                Archivo = $_.Name
                Ruta    = $_.FullName
                Fecha   = $fecha
                Motivo  = $motivo
                Legible = $legible
            }
        }
}

Export-ModuleMember -Function Get-ClavePermitida, Get-CarpetaRespaldo, Get-SidActual,
    Test-ClavePermitida, Open-ClaveRegistro, ConvertTo-HashRespaldo,
    Get-EntradaRegistro, Test-EntradaIgual, Test-ValorSegunTipo, New-Respaldo, Read-Respaldo, Get-ListaRespaldo
