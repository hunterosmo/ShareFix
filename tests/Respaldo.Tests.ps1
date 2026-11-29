# =============================================================================
# Pruebas de Respaldo.psm1 (Pester 5, solo para desarrollo).
# -----------------------------------------------------------------------------
# SEGURIDAD: estas pruebas usan SOLO la clave de prueba
#   HKCU:\Software\ShareFix-Pruebas\<id aleatorio>
# y una carpeta temporal de Pester (TestDrive). Nunca tocan claves reales,
# nunca tocan HKLM y nunca crean puntos de restauración.
# Ejecutar con Windows PowerShell 5.1.
# =============================================================================

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\modules\Respaldo.psm1') -Force

    $RaizPruebas = 'HKCU:\Software\ShareFix-Pruebas'
    $Clave = "$RaizPruebas\" + [guid]::NewGuid().ToString('N')
    if ($Clave -notlike 'HKCU:\Software\ShareFix-Pruebas\*') { throw 'Clave de prueba inválida: se cancela todo.' }
    $ClaveNoCreada = "$Clave\NoExiste"
    $Permitidas = @($Clave, $ClaveNoCreada)
    New-Item -Path $Clave -Force | Out-Null

    # Escribe un valor en la clave de prueba con la API .NET (admite nombres con '\').
    function Set-ValorPrueba {
        param([string] $Nombre, $Valor, [Microsoft.Win32.RegistryValueKind] $Tipo)
        $k = Open-ClaveRegistro -Ruta $Clave -Escritura
        try { $k.SetValue($Nombre, $Valor, $Tipo) } finally { $k.Dispose() }
    }
    function Remove-ValorPrueba {
        param([string] $Nombre)
        $k = Open-ClaveRegistro -Ruta $Clave -Escritura
        try { $k.DeleteValue($Nombre, $false) } finally { $k.Dispose() }
    }
    function Read-JsonPrueba {
        param([string] $Ruta)
        [IO.File]::ReadAllText($Ruta) | ConvertFrom-Json
    }
    # Modifica un JSON de respaldo. Con -RecalcularHash simula a alguien que lo
    # edita a propósito y recalcula la verificación.
    function Edit-JsonPrueba {
        param([string] $Ruta, [scriptblock] $Cambio, [switch] $RecalcularHash)
        $d = Read-JsonPrueba $Ruta
        & $Cambio $d
        if ($RecalcularHash) {
            $d.verificacion = ConvertTo-HashRespaldo -Formato $d.formato -UsuarioSid $d.usuarioSid -Entradas @($d.entradas)
        }
        [IO.File]::WriteAllText($Ruta, ($d | ConvertTo-Json -Depth 6))
    }
    function New-RespaldoPrueba {
        param([object[]] $Entrada, [string] $Carpeta)
        New-Respaldo -Entrada $Entrada -Motivo 'prueba' -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
    }
}

AfterAll {
    Remove-Item -LiteralPath $Clave -Recurse -Force -ErrorAction SilentlyContinue
    $raiz = Get-Item -LiteralPath $RaizPruebas -ErrorAction SilentlyContinue
    if ($raiz -and $raiz.SubKeyCount -eq 0 -and $raiz.ValueCount -eq 0) {
        Remove-Item -LiteralPath $RaizPruebas -Force -ErrorAction SilentlyContinue
    }
}

Describe 'New-Respaldo' {
    BeforeEach {
        $Carpeta = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
    }

    It 'guarda un valor String que existía, con tipo y contenido' {
        Set-ValorPrueba 'C:\Prueba\app.exe' 'GpuPreference=1;' String
        $r = New-RespaldoPrueba @{ Clave = $Clave; Nombre = 'C:\Prueba\app.exe' } $Carpeta
        $e = (Read-JsonPrueba $r.RutaJson).entradas[0]
        $e.claveExistia | Should -BeTrue
        $e.existia      | Should -BeTrue
        $e.tipo         | Should -Be 'String'
        $e.valor        | Should -Be 'GpuPreference=1;'
    }

    It 'marca existia = false (sin tipo ni valor) si el valor no existía' {
        Remove-ValorPrueba 'NoEsta'
        $r = New-RespaldoPrueba @{ Clave = $Clave; Nombre = 'NoEsta' } $Carpeta
        $e = (Read-JsonPrueba $r.RutaJson).entradas[0]
        $e.claveExistia | Should -BeTrue
        $e.existia      | Should -BeFalse
        $e.tipo         | Should -BeNullOrEmpty
        $e.valor        | Should -BeNullOrEmpty
    }

    It 'marca claveExistia = false si la clave no existía' {
        $r = New-RespaldoPrueba @{ Clave = $ClaveNoCreada; Nombre = 'Algo' } $Carpeta
        $e = (Read-JsonPrueba $r.RutaJson).entradas[0]
        $e.claveExistia | Should -BeFalse
        $e.existia      | Should -BeFalse
    }

    It 'conserva DWord, QWord, ExpandString sin expandir, MultiString y Binary' {
        Set-ValorPrueba 'D'  5 DWord
        Set-ValorPrueba 'Q'  ([long]1234567890123) QWord
        Set-ValorPrueba 'E'  '%TEMP%\x' ExpandString
        Set-ValorPrueba 'M'  ([string[]]@('a', 'b')) MultiString
        Set-ValorPrueba 'M1' ([string[]]@('solo')) MultiString
        Set-ValorPrueba 'B'  ([byte[]](1, 2, 3)) Binary
        $r = New-RespaldoPrueba @('D', 'Q', 'E', 'M', 'M1', 'B' | ForEach-Object { @{ Clave = $Clave; Nombre = $_ } }) $Carpeta
        $e = @{}
        foreach ($x in (Read-JsonPrueba $r.RutaJson).entradas) { $e[$x.nombre] = $x }

        $e['D'].tipo  | Should -Be 'DWord';        $e['D'].valor | Should -Be 5
        $e['Q'].tipo  | Should -Be 'QWord';        $e['Q'].valor | Should -Be '1234567890123'
        $e['E'].tipo  | Should -Be 'ExpandString'; $e['E'].valor | Should -Be '%TEMP%\x'
        $e['M'].tipo  | Should -Be 'MultiString';  $e['M'].valor | Should -Be @('a', 'b')
        @($e['M1'].valor).Count | Should -Be 1
        $e['M1'].valor -is [array] | Should -BeTrue
        $e['B'].tipo  | Should -Be 'Binary';       $e['B'].valor | Should -Be 'AQID'
    }

    It 'crea el .json y el .reg con el mismo nombre y no deja archivos .tmp' {
        Set-ValorPrueba 'Valor' 'x' String
        $r = New-RespaldoPrueba @{ Clave = $Clave; Nombre = 'Valor' } $Carpeta
        $baseJson = [IO.Path]::GetFileNameWithoutExtension($r.RutaJson)
        $baseJson | Should -Match '^respaldo-\d{8}-\d{6}(-\d+)?$'
        [IO.Path]::GetFileNameWithoutExtension($r.RutaReg) | Should -Be $baseJson
        Test-Path -LiteralPath $r.RutaReg | Should -BeTrue
        (Get-Content -LiteralPath $r.RutaReg -Encoding Unicode -TotalCount 1) | Should -Be 'Windows Registry Editor Version 5.00'
        @(Get-ChildItem -LiteralPath $Carpeta -Filter '*.tmp').Count | Should -Be 0
    }

    It 'no pisa un respaldo hecho en el mismo segundo' {
        Set-ValorPrueba 'Valor' 'x' String
        $a = New-RespaldoPrueba @{ Clave = $Clave; Nombre = 'Valor' } $Carpeta
        $b = New-RespaldoPrueba @{ Clave = $Clave; Nombre = 'Valor' } $Carpeta
        $a.RutaJson | Should -Not -Be $b.RutaJson
        @(Get-ChildItem -LiteralPath $Carpeta -Filter '*.json').Count | Should -Be 2
    }

    It 'rechaza una clave fuera de la lista permitida y no crea archivos' {
        { New-RespaldoPrueba @{ Clave = 'HKCU:\Software\ShareFix-Pruebas-NoPermitida'; Nombre = 'x' } $Carpeta } |
            Should -Throw '*no permitida*'
        Test-Path -LiteralPath $Carpeta | Should -BeFalse
    }
}

Describe 'Read-Respaldo' {
    BeforeEach {
        $Carpeta = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        Set-ValorPrueba 'Valor' 'original' String
        $Ruta = (New-RespaldoPrueba @{ Clave = $Clave; Nombre = 'Valor' } $Carpeta).RutaJson
    }

    It 'acepta un respaldo válido' {
        $r = Read-Respaldo -Ruta $Ruta -ClavesPermitidas $Permitidas
        $r.Valido | Should -BeTrue
        $r.Error  | Should -BeNullOrEmpty
    }

    It 'rechaza un JSON cortado como "Respaldo dañado"' {
        $t = [IO.File]::ReadAllText($Ruta)
        [IO.File]::WriteAllText($Ruta, $t.Substring(0, [int]($t.Length / 2)))
        $r = Read-Respaldo -Ruta $Ruta -ClavesPermitidas $Permitidas
        $r.Valido | Should -BeFalse
        $r.Error  | Should -BeLike 'Respaldo dañado*'
    }

    It 'rechaza un archivo vacío como "Respaldo dañado"' {
        [IO.File]::WriteAllText($Ruta, '')
        (Read-Respaldo -Ruta $Ruta -ClavesPermitidas $Permitidas).Error | Should -BeLike 'Respaldo dañado*'
    }

    It 'detecta un valor cambiado sin recalcular la verificación como "Respaldo dañado"' {
        Edit-JsonPrueba $Ruta { param($d) $d.entradas[0].valor = 'otro' }
        $r = Read-Respaldo -Ruta $Ruta -ClavesPermitidas $Permitidas
        $r.Valido | Should -BeFalse
        $r.Error  | Should -BeLike 'Respaldo dañado*SHA-256*'
    }

    It 'rechaza un respaldo al que le falta un campo' {
        Edit-JsonPrueba $Ruta { param($d) $d.PSObject.Properties.Remove('entradas') }
        (Read-Respaldo -Ruta $Ruta -ClavesPermitidas $Permitidas).Error | Should -BeLike 'Respaldo incompleto*'
    }

    It 'rechaza un respaldo de otro formato' {
        Edit-JsonPrueba $Ruta { param($d) $d.formato = 99 }
        (Read-Respaldo -Ruta $Ruta -ClavesPermitidas $Permitidas).Error | Should -BeLike '*otra versión*'
    }

    It 'rechaza una clave no permitida aunque se recalcule la verificación (protección contra manipulación)' {
        # Solo se escribe texto en el JSON de TestDrive: no se toca el registro.
        Edit-JsonPrueba $Ruta { param($d) $d.entradas[0].clave = 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' } -RecalcularHash
        $r = Read-Respaldo -Ruta $Ruta -ClavesPermitidas $Permitidas
        $r.Valido | Should -BeFalse
        $r.Error  | Should -BeLike '*clave que ShareFix no maneja*'
    }

    It 'rechaza un contenido que no corresponde a su tipo' {
        Edit-JsonPrueba $Ruta { param($d) $d.entradas[0].tipo = 'DWord' } -RecalcularHash
        (Read-Respaldo -Ruta $Ruta -ClavesPermitidas $Permitidas).Error | Should -BeLike '*no corresponde a su tipo*'
    }

    It 'rechaza un respaldo de otra cuenta de Windows' {
        Edit-JsonPrueba $Ruta { param($d) $d.usuarioSid = 'S-1-5-21-0-0-0-9999' } -RecalcularHash
        (Read-Respaldo -Ruta $Ruta -ClavesPermitidas $Permitidas).Error | Should -BeLike '*otra cuenta de Windows*'
    }
}

Describe 'Get-ListaRespaldo' {
    It 'ordena del más nuevo al más viejo, con el sufijo -2 después del original del mismo segundo' {
        $c = Join-Path $TestDrive 'orden'
        New-Item -ItemType Directory -Path $c | Out-Null
        foreach ($n in 'respaldo-20250101-000000', 'respaldo-20260101-120000', 'respaldo-20260101-120000-2') {
            Set-Content -LiteralPath (Join-Path $c "$n.json") -Value '{}'
        }
        Set-Content -LiteralPath (Join-Path $c 'otro.json') -Value '{}'
        $lista = @(Get-ListaRespaldo -CarpetaRespaldos $c)
        $lista.Archivo | Should -Be @('respaldo-20260101-120000-2.json', 'respaldo-20260101-120000.json', 'respaldo-20250101-000000.json')
    }
}

# =============================================================================
# ShouldProcess del punto de restauración. Checkpoint-Computer está SIEMPRE
# simulado (Mock): estas pruebas nunca crean un punto de restauración real.
# =============================================================================
Describe 'ShouldProcess en New-PuntoRestauracionSeguro' {
    BeforeAll {
        Mock Checkpoint-Computer -ModuleName Respaldo { }
    }
    It '-WhatIf no llama a Checkpoint-Computer' {
        $r = InModuleScope Respaldo { New-PuntoRestauracionSeguro -Descripcion 'ShareFix: prueba' -WhatIf }
        $r | Should -Be 'omitido (-WhatIf)'
        Should -Invoke Checkpoint-Computer -ModuleName Respaldo -Times 0 -Exactly
    }
    It 'sin -WhatIf lo llama una vez (simulado)' {
        $r = InModuleScope Respaldo { New-PuntoRestauracionSeguro -Descripcion 'ShareFix: prueba' }
        $r | Should -Be 'creado'
        Should -Invoke Checkpoint-Computer -ModuleName Respaldo -Times 1 -Exactly
    }
}
