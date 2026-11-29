# =============================================================================
# Pruebas de Registro.psm1 (Pester 5+, solo para desarrollo).
# -----------------------------------------------------------------------------
# SEGURIDAD: SOLO la clave de prueba HKCU:\Software\ShareFix-Pruebas\<id> y una
# carpeta temporal de Pester (TestDrive). Todas las llamadas pasan
# -ClavesPermitidas con la clave de prueba. Nunca tocan HKLM ni crean puntos de
# restauración. Ejecutar con Windows PowerShell 5.1.
# =============================================================================

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\modules\Respaldo.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\modules\Registro.psm1') -Force

    $RaizPruebas = 'HKCU:\Software\ShareFix-Pruebas'
    $Clave = "$RaizPruebas\" + [guid]::NewGuid().ToString('N')
    if ($Clave -notlike 'HKCU:\Software\ShareFix-Pruebas\*') { throw 'Clave de prueba inválida: se cancela todo.' }
    $ClaveNueva = "$Clave\Nueva"
    $Permitidas = @($Clave, $ClaveNueva)
    New-Item -Path $Clave -Force | Out-Null

    function Set-ValorPrueba {
        param([string] $Nombre, $Valor, [Microsoft.Win32.RegistryValueKind] $Tipo, [string] $EnClave = $Clave)
        $k = Open-ClaveRegistro -Ruta $EnClave -Crear
        try { $k.SetValue($Nombre, $Valor, $Tipo) } finally { $k.Dispose() }
    }
    function Remove-ValorPrueba {
        param([string] $Nombre)
        $k = Open-ClaveRegistro -Ruta $Clave -Escritura
        try { $k.DeleteValue($Nombre, $false) } finally { $k.Dispose() }
    }
    function Get-ValorPrueba { param([string] $Nombre, [string] $EnClave = $Clave) Get-EntradaRegistro -Clave $EnClave -Nombre $Nombre }
    function Invoke-CambioPrueba {
        param([object[]] $Entradas, [string[]] $ClavesALimpiar = @())
        Invoke-CambioRegistro -Entradas $Entradas -Motivo 'prueba' -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas -ClavesALimpiar $ClavesALimpiar
    }
}

AfterAll {
    Remove-Item -LiteralPath $Clave -Recurse -Force -ErrorAction SilentlyContinue
    $raiz = Get-Item -LiteralPath $RaizPruebas -ErrorAction SilentlyContinue
    if ($raiz -and $raiz.SubKeyCount -eq 0 -and $raiz.ValueCount -eq 0) {
        Remove-Item -LiteralPath $RaizPruebas -Force -ErrorAction SilentlyContinue
    }
}

Describe 'Invoke-CambioRegistro' {
    BeforeEach {
        $Carpeta = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        Remove-Item -LiteralPath $ClaveNueva -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'escribe un valor nuevo y deja un respaldo con el estado anterior' {
        Remove-ValorPrueba 'C:\Prueba\app.exe'
        $r = Invoke-CambioPrueba @(New-EntradaCambio -Clave $Clave -Nombre 'C:\Prueba\app.exe' -Tipo String -Valor 'GpuPreference=2;')
        $r.Exito | Should -BeTrue
        $r.Detalles[0].Accion | Should -Be 'Escribir valor'
        (Get-ValorPrueba 'C:\Prueba\app.exe').valor | Should -Be 'GpuPreference=2;'
        $previo = Read-Respaldo -Ruta $r.RespaldoPrevio -ClavesPermitidas $Permitidas
        $previo.Valido | Should -BeTrue
        $previo.Datos.entradas[0].existia | Should -BeFalse
    }

    It 'escribe un DWord con su tipo' {
        $r = Invoke-CambioPrueba @(New-EntradaCambio -Clave $Clave -Nombre 'OverlayTestMode' -Tipo DWord -Valor 5)
        $r.Exito | Should -BeTrue
        $e = Get-ValorPrueba 'OverlayTestMode'
        $e.tipo | Should -Be 'DWord'
        $e.valor | Should -Be 5
    }

    It 'no reescribe lo que ya está igual, pero igual respalda' {
        Set-ValorPrueba 'Igual' 'mismo' String
        $r = Invoke-CambioPrueba @(New-EntradaCambio -Clave $Clave -Nombre 'Igual' -Tipo String -Valor 'mismo')
        $r.Exito | Should -BeTrue
        $r.Detalles[0].Accion | Should -Be 'Sin cambios'
        Test-Path -LiteralPath $r.RespaldoPrevio | Should -BeTrue
    }

    It 'borra un valor con -Borrar (no lo deja vacío)' {
        Set-ValorPrueba 'Sobra' 'x' String
        $r = Invoke-CambioPrueba @(New-EntradaCambio -Clave $Clave -Nombre 'Sobra' -Borrar)
        $r.Exito | Should -BeTrue
        $r.Detalles[0].Accion | Should -Be 'Borrar valor'
        $k = Open-ClaveRegistro -Ruta $Clave
        try { $k.GetValueNames() | Should -Not -Contain 'Sobra' } finally { $k.Dispose() }
    }

    It 'rechaza una clave no permitida sin respaldar ni escribir' {
        $r = Invoke-CambioPrueba @(New-EntradaCambio -Clave 'HKCU:\Software\ShareFix-Pruebas-NoPermitida' -Nombre 'x' -Tipo String -Valor 'y')
        $r.Exito | Should -BeFalse
        $r.Mensaje | Should -BeLike 'Clave no permitida*No se cambió nada.'
        Test-Path -LiteralPath $Carpeta | Should -BeFalse
        Test-Path -LiteralPath 'HKCU:\Software\ShareFix-Pruebas-NoPermitida' | Should -BeFalse
    }

    It 'rechaza un valor que no corresponde a su tipo sin respaldar ni escribir' {
        Set-ValorPrueba 'Valor' 'original' String
        $r = Invoke-CambioPrueba @(New-EntradaCambio -Clave $Clave -Nombre 'Valor' -Tipo DWord -Valor 'texto')
        $r.Exito | Should -BeFalse
        $r.Mensaje | Should -BeLike '*no corresponde al tipo*'
        Test-Path -LiteralPath $Carpeta | Should -BeFalse
        (Get-ValorPrueba 'Valor').valor | Should -Be 'original'
    }

    It 'si el respaldo falla, no cambia nada' {
        Set-ValorPrueba 'Valor' 'original' String
        $archivo = Join-Path $TestDrive 'no-es-carpeta'
        Set-Content -LiteralPath $archivo -Value 'x'
        $r = Invoke-CambioRegistro -Entradas @(New-EntradaCambio -Clave $Clave -Nombre 'Valor' -Tipo String -Valor 'nuevo') `
            -Motivo 'prueba' -CarpetaRespaldos $archivo -ClavesPermitidas $Permitidas
        $r.Exito | Should -BeFalse
        $r.Mensaje | Should -BeLike 'No se pudo crear el respaldo*'
        (Get-ValorPrueba 'Valor').valor | Should -Be 'original'
    }

    It 'con -ClavesALimpiar borra la clave si quedó vacía y la conserva si tiene otros valores' {
        Set-ValorPrueba 'X' 'creado' String -EnClave $ClaveNueva
        $r = Invoke-CambioPrueba @(New-EntradaCambio -Clave $ClaveNueva -Nombre 'X' -Borrar) -ClavesALimpiar @($ClaveNueva)
        $r.Exito | Should -BeTrue
        Test-Path -LiteralPath $ClaveNueva | Should -BeFalse

        Set-ValorPrueba 'X' 'creado' String -EnClave $ClaveNueva
        Set-ValorPrueba 'Ajeno' 'otro' String -EnClave $ClaveNueva
        $r = Invoke-CambioPrueba @(New-EntradaCambio -Clave $ClaveNueva -Nombre 'X' -Borrar) -ClavesALimpiar @($ClaveNueva)
        $r.Exito | Should -BeTrue
        (Get-ValorPrueba 'Ajeno' $ClaveNueva).valor | Should -Be 'otro'
    }
}

Describe 'Invoke-CambioRegistro: permisos de administrador (simulados)' {
    # No se toca HKLM: con -PatronClaveAdministrador, la clave de prueba en HKCU se
    # trata como si necesitara permisos, y Test-EsAdministrador se simula en $false.
    BeforeEach {
        $Carpeta = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        Mock Test-EsAdministrador { $false } -ModuleName Registro
        $Patron = '^' + [regex]::Escape($Clave) + '$'
    }

    It 'no pide permisos si el valor "de administrador" ya está en el estado pedido' {
        Set-ValorPrueba 'Admin' 5 DWord
        $r = Invoke-CambioRegistro -Entradas @(New-EntradaCambio -Clave $Clave -Nombre 'Admin' -Tipo DWord -Valor 5) `
            -Motivo 'prueba' -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas -PatronClaveAdministrador $Patron
        $r.Exito | Should -BeTrue
        $r.Detalles[0].Accion | Should -Be 'Sin cambios'
    }

    It 'sin permisos, no cambia un valor "de administrador" ni crea respaldo' {
        Set-ValorPrueba 'Admin' 0 DWord
        $r = Invoke-CambioRegistro -Entradas @(New-EntradaCambio -Clave $Clave -Nombre 'Admin' -Tipo DWord -Valor 5) `
            -Motivo 'prueba' -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas -PatronClaveAdministrador $Patron
        $r.Exito | Should -BeFalse
        $r.Mensaje | Should -BeLike '*permiso de administrador*No se cambió nada.'
        Test-Path -LiteralPath $Carpeta | Should -BeFalse
        (Get-ValorPrueba 'Admin').valor | Should -Be 0
    }

    It 'vuelve a comprobar al escribir: si el valor cambió después de la vista previa, no lo escribe' {
        Set-ValorPrueba 'Admin' 5 DWord   # en la vista previa ya estaba igual: no pedía permisos
        # Simula que, mientras se hacía el respaldo, otro programa cambió el valor.
        Mock New-Respaldo -ModuleName Registro {
            $k = Open-ClaveRegistro -Ruta $Clave -Escritura
            try { $k.SetValue('Admin', 7, [Microsoft.Win32.RegistryValueKind]::DWord) } finally { $k.Dispose() }
            [pscustomobject]@{ RutaJson = 'respaldo-simulado.json'; PuntoRestauracion = 'no solicitado' }
        }
        $r = Invoke-CambioRegistro -Entradas @(New-EntradaCambio -Clave $Clave -Nombre 'Admin' -Tipo DWord -Valor 5) `
            -Motivo 'prueba' -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas -PatronClaveAdministrador $Patron
        $r.Exito | Should -BeFalse
        $r.Detalles[0].Accion | Should -Be 'Error'
        $r.Detalles[0].Error | Should -BeLike '*cambió después de la vista previa*permiso de administrador*'
        (Get-ValorPrueba 'Admin').valor | Should -Be 7
    }
}

Describe 'Get-PlanCambio y Format-ValorRegistro' {
    It 'muestra valor actual, nuevo y acción sin cambiar nada' {
        Set-ValorPrueba 'Plan' 'GpuPreference=1;' String
        $p = @(Get-PlanCambio -Entradas @(New-EntradaCambio -Clave $Clave -Nombre 'Plan' -Tipo String -Valor 'GpuPreference=2;'))[0]
        $p.Accion      | Should -Be 'Escribir valor'
        $p.ValorActual | Should -Be '[String] GpuPreference=1;'
        $p.ValorNuevo  | Should -Be '[String] GpuPreference=2;'
        (Get-ValorPrueba 'Plan').valor | Should -Be 'GpuPreference=1;'
    }

    It 'muestra un DWord en decimal y hexadecimal' {
        Format-ValorRegistro (New-EntradaCambio -Clave $Clave -Nombre 'x' -Tipo DWord -Valor 5) | Should -Be '[DWord] 5 (0x00000005)'
    }
}

# =============================================================================
# ShouldProcess: con -WhatIf no se escribe ni se borra nada (solo clave de prueba).
# =============================================================================
Describe 'ShouldProcess en Registro (-WhatIf no escribe nada)' {
    BeforeAll {
        function Get-NombresValor {
            param([string] $EnClave)
            $k = Open-ClaveRegistro -Ruta $EnClave
            if ($null -eq $k) { return @() }
            try { return @($k.GetValueNames()) } finally { $k.Dispose() }
        }
    }
    It 'Set-EntradaRegistro -WhatIf no crea un valor nuevo' {
        $e = New-EntradaCambio -Clave $Clave -Nombre 'WhatIfNuevo' -Tipo DWord -Valor 5
        $r = InModuleScope Registro -Parameters @{ E = $e } { Set-EntradaRegistro -Entrada $E -WhatIf }
        $r | Should -Be 'Sin cambios (-WhatIf)'
        Get-NombresValor $Clave | Should -Not -Contain 'WhatIfNuevo'
    }
    It 'Set-EntradaRegistro -WhatIf no cambia un valor existente' {
        Set-ValorPrueba -Nombre 'WhatIfExistente' -Valor 1 -Tipo DWord
        $e = New-EntradaCambio -Clave $Clave -Nombre 'WhatIfExistente' -Tipo DWord -Valor 5
        $null = InModuleScope Registro -Parameters @{ E = $e } { Set-EntradaRegistro -Entrada $E -WhatIf }
        (Get-ItemProperty -LiteralPath $Clave -Name 'WhatIfExistente').WhatIfExistente | Should -Be 1
    }
    It 'Set-EntradaRegistro -WhatIf no borra un valor' {
        Set-ValorPrueba -Nombre 'WhatIfBorrar' -Valor 1 -Tipo DWord
        $e = New-EntradaCambio -Clave $Clave -Nombre 'WhatIfBorrar' -Borrar
        $null = InModuleScope Registro -Parameters @{ E = $e } { Set-EntradaRegistro -Entrada $E -WhatIf }
        Get-NombresValor $Clave | Should -Contain 'WhatIfBorrar'
    }
    It 'sin -WhatIf sigue escribiendo como siempre' {
        $e = New-EntradaCambio -Clave $Clave -Nombre 'SinWhatIf' -Tipo DWord -Valor 7
        $r = InModuleScope Registro -Parameters @{ E = $e } { Set-EntradaRegistro -Entrada $E }
        $r | Should -Be 'Escribir valor'
        (Get-ItemProperty -LiteralPath $Clave -Name 'SinWhatIf').SinWhatIf | Should -Be 7
    }
    It 'Remove-ClaveSiVacia -WhatIf no borra la clave vacía' {
        $vacia = "$Clave\VaciaWhatIf"
        New-Item -Path $vacia -Force | Out-Null
        $r = InModuleScope Registro -Parameters @{ R = $vacia } { Remove-ClaveSiVacia -Ruta $R -WhatIf }
        $r | Should -BeFalse
        Test-Path -LiteralPath $vacia | Should -BeTrue
        # Sin -WhatIf la borra, como antes.
        InModuleScope Registro -Parameters @{ R = $vacia } { Remove-ClaveSiVacia -Ruta $R } | Should -BeTrue
        Test-Path -LiteralPath $vacia | Should -BeFalse
    }
}
