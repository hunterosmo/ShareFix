# =============================================================================
# Pruebas de Restaurar.psm1 (Pester 5, solo para desarrollo).
# -----------------------------------------------------------------------------
# SEGURIDAD: estas pruebas usan SOLO la clave de prueba
#   HKCU:\Software\ShareFix-Pruebas\<id aleatorio>
# y una carpeta temporal de Pester (TestDrive). Todas las llamadas pasan
# -ClavesPermitidas con la clave de prueba: aunque hubiera un error en el
# código, ShareFix se negaría a escribir en una clave real.
# Nunca tocan HKLM ni crean puntos de restauración.
# Ejecutar con Windows PowerShell 5.1.
# =============================================================================

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\modules\Respaldo.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\modules\Restaurar.psm1') -Force

    $RaizPruebas = 'HKCU:\Software\ShareFix-Pruebas'
    $Clave = "$RaizPruebas\" + [guid]::NewGuid().ToString('N')
    if ($Clave -notlike 'HKCU:\Software\ShareFix-Pruebas\*') { throw 'Clave de prueba inválida: se cancela todo.' }
    $ClaveNoCreada = "$Clave\NoExiste"
    $Permitidas = @($Clave, $ClaveNoCreada)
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
    function Get-ValorPrueba {
        param([string] $Nombre, [string] $EnClave = $Clave)
        Get-EntradaRegistro -Clave $EnClave -Nombre $Nombre
    }
    function New-RespaldoPrueba {
        param([object[]] $Entrada)
        New-Respaldo -Entrada $Entrada -Motivo 'prueba' -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
    }
    function Get-Par { param([string] $Nombre, [string] $EnClave = $Clave) @{ Clave = $EnClave; Nombre = $Nombre } }
}

AfterAll {
    Remove-Item -LiteralPath $Clave -Recurse -Force -ErrorAction SilentlyContinue
    $raiz = Get-Item -LiteralPath $RaizPruebas -ErrorAction SilentlyContinue
    if ($raiz -and $raiz.SubKeyCount -eq 0 -and $raiz.ValueCount -eq 0) {
        Remove-Item -LiteralPath $RaizPruebas -Force -ErrorAction SilentlyContinue
    }
}

Describe 'Restore-Respaldo' {
    BeforeEach {
        $Carpeta = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        Remove-Item -LiteralPath $ClaveNoCreada -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'vuelve a poner los valores que existían, con su tipo original' {
        Set-ValorPrueba 'C:\Prueba\app.exe' 'GpuPreference=1;' String
        Set-ValorPrueba 'D' 5 DWord
        Set-ValorPrueba 'B' ([byte[]](1, 2, 3)) Binary
        Set-ValorPrueba 'M' ([string[]]@('a', 'b')) MultiString
        $r = New-RespaldoPrueba @((Get-Par 'C:\Prueba\app.exe'), (Get-Par 'D'), (Get-Par 'B'), (Get-Par 'M'))

        Set-ValorPrueba 'C:\Prueba\app.exe' 'GpuPreference=2;' String
        Set-ValorPrueba 'D' 'ahora es texto' String
        Set-ValorPrueba 'B' ([byte[]](9)) Binary
        Remove-ValorPrueba 'M'

        $res = Restore-Respaldo -Ruta $r.RutaJson -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
        $res.Exito | Should -BeTrue
        @($res.Detalles | Where-Object Resultado -ne 'OK').Count | Should -Be 0

        (Get-ValorPrueba 'C:\Prueba\app.exe').valor | Should -Be 'GpuPreference=1;'
        $d = Get-ValorPrueba 'D'; $d.tipo | Should -Be 'DWord'; $d.valor | Should -Be 5
        (Get-ValorPrueba 'B').valor | Should -Be 'AQID'
        (Get-ValorPrueba 'M').valor | Should -Be @('a', 'b')
    }

    It 'borra un valor que no existía antes (no lo deja vacío)' {
        Remove-ValorPrueba 'Nuevo'
        $r = New-RespaldoPrueba @(Get-Par 'Nuevo')
        Set-ValorPrueba 'Nuevo' 'GpuPreference=2;' String

        $res = Restore-Respaldo -Ruta $r.RutaJson -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
        $res.Exito | Should -BeTrue
        $res.Detalles[0].Accion | Should -Be 'Borrar valor'
        (Get-ValorPrueba 'Nuevo').existia | Should -BeFalse
        $k = Open-ClaveRegistro -Ruta $Clave
        try { $k.GetValueNames() | Should -Not -Contain 'Nuevo' } finally { $k.Dispose() }
    }

    It 'borra la clave que no existía si quedó vacía' {
        $r = New-RespaldoPrueba @(Get-Par 'X' $ClaveNoCreada)
        Set-ValorPrueba 'X' 'creado' String -EnClave $ClaveNoCreada

        $res = Restore-Respaldo -Ruta $r.RutaJson -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
        $res.Exito | Should -BeTrue
        Test-Path -LiteralPath $ClaveNoCreada | Should -BeFalse
    }

    It 'conserva la clave que no existía si tiene otros valores ajenos a ShareFix' {
        $r = New-RespaldoPrueba @(Get-Par 'X' $ClaveNoCreada)
        Set-ValorPrueba 'X' 'creado' String -EnClave $ClaveNoCreada
        Set-ValorPrueba 'Ajeno' 'de otro programa' String -EnClave $ClaveNoCreada

        $res = Restore-Respaldo -Ruta $r.RutaJson -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
        $res.Exito | Should -BeTrue
        Test-Path -LiteralPath $ClaveNoCreada | Should -BeTrue
        (Get-ValorPrueba 'X' $ClaveNoCreada).existia | Should -BeFalse
        (Get-ValorPrueba 'Ajeno' $ClaveNoCreada).valor | Should -Be 'de otro programa'
    }

    It 'respalda el estado actual antes de restaurar' {
        Set-ValorPrueba 'Valor' 'A' String
        $r = New-RespaldoPrueba @(Get-Par 'Valor')
        Set-ValorPrueba 'Valor' 'B' String

        $res = Restore-Respaldo -Ruta $r.RutaJson -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
        $res.RespaldoPrevio | Should -Not -BeNullOrEmpty
        $previo = Read-Respaldo -Ruta $res.RespaldoPrevio -ClavesPermitidas $Permitidas
        $previo.Valido | Should -BeTrue
        $previo.Datos.entradas[0].valor | Should -Be 'B'
        (Get-ValorPrueba 'Valor').valor | Should -Be 'A'
    }

    It 'sin -Ruta usa el respaldo más reciente' {
        Set-ValorPrueba 'Valor' 'A' String
        [void](New-RespaldoPrueba @(Get-Par 'Valor'))
        Set-ValorPrueba 'Valor' 'B' String
        [void](New-RespaldoPrueba @(Get-Par 'Valor'))
        Set-ValorPrueba 'Valor' 'C' String

        $res = Restore-Respaldo -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
        $res.Exito | Should -BeTrue
        (Get-ValorPrueba 'Valor').valor | Should -Be 'B'
    }

    It 'con un respaldo dañado no cambia nada (ni crea respaldo previo)' {
        Set-ValorPrueba 'Valor' 'A' String
        $r = New-RespaldoPrueba @(Get-Par 'Valor')
        Set-ValorPrueba 'Valor' 'B' String
        $t = [IO.File]::ReadAllText($r.RutaJson)
        [IO.File]::WriteAllText($r.RutaJson, $t.Substring(0, 40))
        $antes = @(Get-ChildItem -LiteralPath $Carpeta -Filter '*.json').Count

        $res = Restore-Respaldo -Ruta $r.RutaJson -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
        $res.Exito   | Should -BeFalse
        $res.Mensaje | Should -BeLike 'Respaldo dañado*No se cambió nada.'
        (Get-ValorPrueba 'Valor').valor | Should -Be 'B'
        @(Get-ChildItem -LiteralPath $Carpeta -Filter '*.json').Count | Should -Be $antes
    }

    It 'rechaza restaurar si la clave no está permitida' {
        Set-ValorPrueba 'Valor' 'A' String
        $r = New-RespaldoPrueba @(Get-Par 'Valor')
        Set-ValorPrueba 'Valor' 'B' String
        $otraLista = @('HKCU:\Software\ShareFix-Pruebas-NoPermitida')

        $res = Restore-Respaldo -Ruta $r.RutaJson -CarpetaRespaldos $Carpeta -ClavesPermitidas $otraLista
        $res.Exito   | Should -BeFalse
        $res.Mensaje | Should -BeLike '*clave que ShareFix no maneja*'
        (Get-ValorPrueba 'Valor').valor | Should -Be 'B'
    }
}

Describe 'Restore-EstadoOriginal' {
    BeforeEach {
        $Carpeta = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
    }

    It 'usa, para cada valor, el respaldo más viejo que lo contiene' {
        Set-ValorPrueba 'V1' 'A' String
        [void](New-RespaldoPrueba @(Get-Par 'V1'))                     # primer respaldo: V1 = A
        Set-ValorPrueba 'V1' 'B' String
        Set-ValorPrueba 'V2' 'x' String
        [void](New-RespaldoPrueba @((Get-Par 'V1'), (Get-Par 'V2')))   # segundo: V1 = B, V2 = x
        Set-ValorPrueba 'V1' 'C' String
        Set-ValorPrueba 'V2' 'y' String

        $res = Restore-EstadoOriginal -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
        $res.Exito | Should -BeTrue
        (Get-ValorPrueba 'V1').valor | Should -Be 'A'
        (Get-ValorPrueba 'V2').valor | Should -Be 'x'
    }

    It 'ignora un respaldo dañado y lo avisa en Advertencias' {
        Set-ValorPrueba 'V1' 'A' String
        $malo = New-RespaldoPrueba @(Get-Par 'V1')
        Set-ValorPrueba 'V1' 'B' String
        [void](New-RespaldoPrueba @(Get-Par 'V1'))
        [IO.File]::WriteAllText($malo.RutaJson, '{ cortado')
        Set-ValorPrueba 'V1' 'C' String

        $res = Restore-EstadoOriginal -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
        $res.Exito | Should -BeTrue
        @($res.Advertencias).Count | Should -BeGreaterThan 0
        (Get-ValorPrueba 'V1').valor | Should -Be 'B'
    }
}

Describe 'Get-PlanRestauracion' {
    BeforeEach {
        $Carpeta = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
    }

    It 'muestra valor actual, valor nuevo y acción sin cambiar nada' {
        Set-ValorPrueba 'Igual' 'mismo' String
        Set-ValorPrueba 'Cambia' 'viejo' String
        Remove-ValorPrueba 'Sobra'
        $r = New-RespaldoPrueba @((Get-Par 'Igual'), (Get-Par 'Cambia'), (Get-Par 'Sobra'))
        Set-ValorPrueba 'Cambia' 'nuevo' String
        Set-ValorPrueba 'Sobra' 'creado' String

        $datos = (Read-Respaldo -Ruta $r.RutaJson -ClavesPermitidas $Permitidas).Datos
        $plan = @{}
        foreach ($p in (Get-PlanRestauracion -Entradas $datos.entradas)) { $plan[$p.Nombre] = $p }

        $plan['Igual'].Accion       | Should -Be 'Sin cambios'
        $plan['Cambia'].Accion      | Should -Be 'Escribir valor'
        $plan['Cambia'].ValorActual | Should -Be '[String] nuevo'
        $plan['Cambia'].ValorNuevo  | Should -Be '[String] viejo'
        $plan['Sobra'].Accion       | Should -Be 'Borrar valor'
        $plan['Sobra'].ValorNuevo   | Should -Be '(no existe)'
        (Get-ValorPrueba 'Cambia').valor | Should -Be 'nuevo'   # el plan no cambió nada
    }
}
