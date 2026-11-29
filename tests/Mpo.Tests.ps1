# =============================================================================
# Pruebas de Mpo.psm1 (Pester 5+, solo para desarrollo).
# -----------------------------------------------------------------------------
# SEGURIDAD: la clave real es HKLM\SOFTWARE\Microsoft\Windows\Dwm, pero estas
# pruebas pasan -RutaDwm con la clave de prueba HKCU:\Software\ShareFix-Pruebas\<id>
# y -ClavesPermitidas solo con esa clave. NUNCA tocan HKLM, no necesitan
# administrador y no crean puntos de restauración.
# Ejecutar con Windows PowerShell 5.1.
# =============================================================================

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\modules\Respaldo.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\modules\Restaurar.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\modules\Mpo.psm1') -Force

    $RaizPruebas = 'HKCU:\Software\ShareFix-Pruebas'
    $Clave = "$RaizPruebas\" + [guid]::NewGuid().ToString('N')
    if ($Clave -notlike 'HKCU:\Software\ShareFix-Pruebas\*') { throw 'Clave de prueba inválida: se cancela todo.' }
    $Permitidas = @($Clave)
    New-Item -Path $Clave -Force | Out-Null

    function Set-MpoPrueba {
        param([int] $Valor)
        $k = Open-ClaveRegistro -Ruta $Clave -Escritura
        try { $k.SetValue('OverlayTestMode', $Valor, [Microsoft.Win32.RegistryValueKind]::DWord) } finally { $k.Dispose() }
    }
    function Remove-MpoPrueba {
        $k = Open-ClaveRegistro -Ruta $Clave -Escritura
        try { $k.DeleteValue('OverlayTestMode', $false) } finally { $k.Dispose() }
    }
    function Get-MpoPrueba { Get-EntradaRegistro -Clave $Clave -Nombre 'OverlayTestMode' }
    function Invoke-MpoPrueba {
        param([string] $Opcion)
        Invoke-OpcionMpo -Opcion $Opcion -RutaDwm $Clave -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
    }
}

AfterAll {
    Remove-Item -LiteralPath $Clave -Recurse -Force -ErrorAction SilentlyContinue
    $raiz = Get-Item -LiteralPath $RaizPruebas -ErrorAction SilentlyContinue
    if ($raiz -and $raiz.SubKeyCount -eq 0 -and $raiz.ValueCount -eq 0) {
        Remove-Item -LiteralPath $RaizPruebas -Force -ErrorAction SilentlyContinue
    }
}

Describe 'Invoke-OpcionMpo' {
    BeforeEach {
        $Carpeta = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        Remove-MpoPrueba
    }

    It '-Opcion es obligatoria (no hay opción por defecto)' {
        (Get-Command Invoke-OpcionMpo).Parameters['Opcion'].Attributes.Mandatory | Should -Contain $true
    }

    It 'rechaza una opción que no existe' {
        { Invoke-MpoPrueba 'Otra' } | Should -Throw
    }

    It 'a) NoTocar: respalda y no cambia nada' {
        $r = Invoke-MpoPrueba 'NoTocar'
        $r.Exito | Should -BeTrue
        Test-Path -LiteralPath $r.RespaldoPrevio | Should -BeTrue
        (Get-MpoPrueba).existia | Should -BeFalse
        $r.Mensaje | Should -BeLike 'No se cambió nada*'
    }

    It 'b) Guia: respalda, no cambia nada y devuelve estado y link' {
        $r = Invoke-MpoPrueba 'Guia'
        $r.Exito | Should -BeTrue
        Test-Path -LiteralPath $r.RespaldoPrevio | Should -BeTrue
        (Get-MpoPrueba).existia | Should -BeFalse
        $r.Estado.Mensaje | Should -Be 'MPO no desactivado por registro'
        $r.Guia.Link | Should -BeLike 'https://*'
    }

    It 'c) Desactivar: escribe OverlayTestMode = 5 (DWORD) y avisa reinicio y límite de verificación' {
        $r = Invoke-MpoPrueba 'Desactivar'
        $r.Exito | Should -BeTrue
        $e = Get-MpoPrueba
        $e.tipo  | Should -Be 'DWord'
        $e.valor | Should -Be 5
        ($r.Avisos -join ' ') | Should -BeLike '*Reiniciá Windows*'
        ($r.Avisos -join ' ') | Should -BeLike '*solo puede verificar que el valor quedó escrito*24H2*'
    }

    It 'c) Desactivar sin punto de restauración: el resultado dice "no solicitado"' {
        # Sin -CrearPuntoRestauracion: nunca se llama a Checkpoint-Computer.
        $r = Invoke-MpoPrueba 'Desactivar'
        $r.PuntoRestauracion | Should -Be 'no solicitado'
    }

    It 'a) y b) no informan punto de restauración' {
        (Invoke-MpoPrueba 'NoTocar').PuntoRestauracion | Should -BeNullOrEmpty
        (Invoke-MpoPrueba 'Guia').PuntoRestauracion | Should -BeNullOrEmpty
    }

    It 'c) Restaurar borra OverlayTestMode si no existía antes' {
        $r = Invoke-MpoPrueba 'Desactivar'
        $res = Restore-Respaldo -Ruta $r.RespaldoPrevio -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
        $res.Exito | Should -BeTrue
        (Get-MpoPrueba).existia | Should -BeFalse
    }

    It 'c) Restaurar vuelve a poner el valor anterior si existía' {
        Set-MpoPrueba 3
        $r = Invoke-MpoPrueba 'Desactivar'
        $res = Restore-Respaldo -Ruta $r.RespaldoPrevio -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
        $res.Exito | Should -BeTrue
        (Get-MpoPrueba).valor | Should -Be 3
    }
}

Describe 'ConvertTo-TextoPuntoRestauracion' {
    It 'creado' {
        ConvertTo-TextoPuntoRestauracion 'creado' | Should -Be 'Punto de restauración de Windows: creado. El respaldo de ShareFix sí se guardó.'
    }
    It 'omitido por Windows, con el motivo' {
        $t = ConvertTo-TextoPuntoRestauracion 'omitido por Windows: ya se creó uno en las últimas 24 horas'
        $t | Should -BeLike '*Windows lo omitió (ya se creó uno en las últimas 24 horas)*respaldo de ShareFix sí se guardó*'
    }
    It 'falló, con el detalle' {
        ConvertTo-TextoPuntoRestauracion 'falló: Protección del sistema apagada' |
            Should -BeLike '*no se pudo crear (Protección del sistema apagada)*respaldo de ShareFix sí se guardó*'
    }
    It 'no solicitado: dice que se desmarcó la opción' {
        ConvertTo-TextoPuntoRestauracion 'no solicitado' | Should -BeLike '*desmarcaste la opción*'
    }
    It 'vacío o $null: no se hizo ningún cambio' {
        ConvertTo-TextoPuntoRestauracion $null | Should -BeLike '*no se hizo ningún cambio*'
        ConvertTo-TextoPuntoRestauracion '' | Should -BeLike '*no se hizo ningún cambio*'
    }
}

Describe 'Get-VerificacionMpo' {
    BeforeEach { Remove-MpoPrueba }

    It 'confirma solo que el valor quedó escrito, con el aviso de 24H2' {
        Set-MpoPrueba 5
        $v = Get-VerificacionMpo -RutaDwm $Clave
        $v.ValorEscrito | Should -BeTrue
        $v.Mensaje | Should -BeLike 'El valor quedó escrito*no que MPO esté realmente desactivado*24H2*'
    }

    It 'informa cuando el valor no está en 5' {
        (Get-VerificacionMpo -RutaDwm $Clave).ValorEscrito | Should -BeFalse
    }
}
