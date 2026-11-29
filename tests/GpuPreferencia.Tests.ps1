# =============================================================================
# Pruebas de GpuPreferencia.psm1 (Pester 5+, solo para desarrollo).
# -----------------------------------------------------------------------------
# SEGURIDAD: SOLO la clave de prueba HKCU:\Software\ShareFix-Pruebas\<id> (en
# lugar de UserGpuPreferences) y una carpeta temporal de Pester (TestDrive).
# Las rutas de "Discord" son carpetas falsas dentro de TestDrive.
# Nunca tocan la clave real ni HKLM. Ejecutar con Windows PowerShell 5.1.
# =============================================================================

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\modules\Respaldo.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\modules\Restaurar.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\modules\GpuPreferencia.psm1') -Force

    $RaizPruebas = 'HKCU:\Software\ShareFix-Pruebas'
    $Clave = "$RaizPruebas\" + [guid]::NewGuid().ToString('N')
    if ($Clave -notlike 'HKCU:\Software\ShareFix-Pruebas\*') { throw 'Clave de prueba inválida: se cancela todo.' }
    $Permitidas = @($Clave)
    New-Item -Path $Clave -Force | Out-Null

    function Set-ValorPrueba {
        param([string] $Nombre, [string] $Valor)
        $k = Open-ClaveRegistro -Ruta $Clave -Escritura
        try { $k.SetValue($Nombre, $Valor, [Microsoft.Win32.RegistryValueKind]::String) } finally { $k.Dispose() }
    }
    function Clear-ClavePrueba {
        $k = Open-ClaveRegistro -Ruta $Clave -Escritura
        try { foreach ($n in $k.GetValueNames()) { $k.DeleteValue($n, $false) } } finally { $k.Dispose() }
    }
    function Get-ValorPrueba { param([string] $Nombre) Get-EntradaRegistro -Clave $Clave -Nombre $Nombre }
}

AfterAll {
    Remove-Item -LiteralPath $Clave -Recurse -Force -ErrorAction SilentlyContinue
    $raiz = Get-Item -LiteralPath $RaizPruebas -ErrorAction SilentlyContinue
    if ($raiz -and $raiz.SubKeyCount -eq 0 -and $raiz.ValueCount -eq 0) {
        Remove-Item -LiteralPath $RaizPruebas -Force -ErrorAction SilentlyContinue
    }
}

Describe 'ConvertTo-TextoPreferenciaGpu' {
    It 'crea el texto si no había nada' {
        ConvertTo-TextoPreferenciaGpu -TextoActual '' -Preferencia 2 | Should -Be 'GpuPreference=2;'
    }
    It 'cambia solo el número si ya había GpuPreference' {
        ConvertTo-TextoPreferenciaGpu -TextoActual 'GpuPreference=1;' -Preferencia 2 | Should -Be 'GpuPreference=2;'
    }
    It 'conserva otros ajustes de Windows y su orden' {
        ConvertTo-TextoPreferenciaGpu -TextoActual 'SwapEffectUpgradeEnable=1;GpuPreference=1;' -Preferencia 2 |
            Should -Be 'SwapEffectUpgradeEnable=1;GpuPreference=2;'
    }
    It 'agrega GpuPreference al final si había otros ajustes sin GPU' {
        ConvertTo-TextoPreferenciaGpu -TextoActual 'SwapEffectUpgradeEnable=1;' -Preferencia 1 |
            Should -Be 'SwapEffectUpgradeEnable=1;GpuPreference=1;'
    }
}

Describe 'Opciones y aplicabilidad' {
    It 'no tiene ninguna GPU preseleccionada y muestra la pista' {
        $o = Get-OpcionPreferenciaGpu
        @($o.Opciones).Count | Should -Be 2
        @($o.Opciones | Where-Object { $_.PSObject.Properties['Predeterminada'] }).Count | Should -Be 0
        $o.Pista | Should -Be 'Si usás la notebook enchufada, Alto rendimiento suele ser la mejor opción. Lo importante es que el navegador y Discord usen la misma.'
    }
    It 'con una sola GPU no aplica' {
        (Test-AplicaPreferenciaGpu -CantidadGpuFisicas 1).Aplica | Should -BeFalse
    }
    It '-Preferencia no tiene valor por defecto' {
        (Get-Command Set-PreferenciaGpu).Parameters['Preferencia'].Attributes.Mandatory | Should -Contain $true
    }
}

Describe 'Set-PreferenciaGpu' {
    BeforeEach {
        $Carpeta = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        Clear-ClavePrueba
        $Chrome  = 'C:\Prueba\Chrome\chrome.exe'
        $Discord = 'C:\Prueba\Discord\app-1.2.3\Discord.exe'
    }

    It 'con una sola GPU no cambia nada ni crea respaldo' {
        $r = Set-PreferenciaGpu -Ejecutable $Chrome, $Discord -Preferencia 2 -CantidadGpuFisicas 1 -RutaClave $Clave -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
        $r.Exito | Should -BeFalse
        $r.Mensaje | Should -BeLike '*una sola GPU*No se cambió nada.'
        Test-Path -LiteralPath $Carpeta | Should -BeFalse
        (Get-ValorPrueba $Chrome).existia | Should -BeFalse
    }

    It 'con dos GPUs pone la misma a los dos, conserva otros ajustes y avisa por Discord' {
        Set-ValorPrueba $Chrome 'SwapEffectUpgradeEnable=1;GpuPreference=1;'
        $r = Set-PreferenciaGpu -Ejecutable $Chrome, $Discord -Preferencia 2 -CantidadGpuFisicas 2 -RutaClave $Clave -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
        $r.Exito | Should -BeTrue
        (Get-ValorPrueba $Chrome).valor  | Should -Be 'SwapEffectUpgradeEnable=1;GpuPreference=2;'
        (Get-ValorPrueba $Discord).valor | Should -Be 'GpuPreference=2;'
        $r.AvisoDiscord | Should -BeLike '*Discord se actualiza*'
    }

    It 'Restaurar deja todo como estaba (borra lo que no existía)' {
        Set-ValorPrueba $Chrome 'SwapEffectUpgradeEnable=1;GpuPreference=1;'
        $r = Set-PreferenciaGpu -Ejecutable $Chrome, $Discord -Preferencia 2 -CantidadGpuFisicas 2 -RutaClave $Clave -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
        $res = Restore-Respaldo -Ruta $r.RespaldoPrevio -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
        $res.Exito | Should -BeTrue
        (Get-ValorPrueba $Chrome).valor     | Should -Be 'SwapEffectUpgradeEnable=1;GpuPreference=1;'
        (Get-ValorPrueba $Discord).existia  | Should -BeFalse
    }
}

Describe 'Discord: actualización y huérfanos' {
    BeforeEach {
        $Carpeta = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        Clear-ClavePrueba
        # Discord falso: solo existe app-1.0.2; app-1.0.1 ya se borró (como tras una actualización).
        $Base = Join-Path $TestDrive ('Discord-' + [guid]::NewGuid().ToString('N'))
        $ExeNuevo = Join-Path $Base 'app-1.0.2\Discord.exe'
        $ExeViejo = Join-Path $Base 'app-1.0.1\Discord.exe'
        New-Item -ItemType Directory -Path (Split-Path $ExeNuevo) -Force | Out-Null
        Set-Content -LiteralPath $ExeNuevo -Value 'falso'
        $Instalado = [pscustomobject]@{ Nombre = 'Discord'; Ejecutable = $ExeNuevo; CarpetaBase = $Base }
        Set-ValorPrueba $ExeViejo 'GpuPreference=2;'
    }

    It 'detecta que Discord se actualizó y perdió la preferencia' {
        $e = @(Get-EstadoPreferenciaDiscord -Discord $Instalado -RutaClave $Clave)[0]
        $e.NecesitaReaplicar | Should -BeTrue
        $e.Mensaje | Should -BeLike '*se actualizó*volvé a aplicar*'
        @($e.Huerfanos).Count | Should -Be 1
        $e.Huerfanos[0].Nombre | Should -Be $ExeViejo
    }

    It 'deja de pedir reaplicar cuando la versión actual tiene preferencia' {
        Set-ValorPrueba $ExeNuevo 'GpuPreference=2;'
        $e = @(Get-EstadoPreferenciaDiscord -Discord $Instalado -RutaClave $Clave)[0]
        $e.NecesitaReaplicar | Should -BeFalse
        $e.PreferenciaActual | Should -Be 2
    }

    It 'borra los huérfanos con respaldo' {
        $r = Remove-PreferenciaGpuHuerfana -Huerfano $ExeViejo -RutaClave $Clave -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
        $r.Exito | Should -BeTrue
        (Get-ValorPrueba $ExeViejo).existia | Should -BeFalse
        Test-Path -LiteralPath $r.RespaldoPrevio | Should -BeTrue
    }

    It 'se niega a borrar un .exe que todavía existe' {
        Set-ValorPrueba $ExeNuevo 'GpuPreference=2;'
        $r = Remove-PreferenciaGpuHuerfana -Huerfano $ExeNuevo -RutaClave $Clave -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
        $r.Exito | Should -BeFalse
        (Get-ValorPrueba $ExeNuevo).valor | Should -Be 'GpuPreference=2;'
    }

    It 'se niega a borrar algo que no es un .exe de Discord' {
        Set-ValorPrueba 'C:\Prueba\Chrome\chrome.exe' 'GpuPreference=2;'
        $r = Remove-PreferenciaGpuHuerfana -Huerfano 'C:\Prueba\Chrome\chrome.exe' -RutaClave $Clave -CarpetaRespaldos $Carpeta -ClavesPermitidas $Permitidas
        $r.Exito | Should -BeFalse
        (Get-ValorPrueba 'C:\Prueba\Chrome\chrome.exe').existia | Should -BeTrue
    }
}
