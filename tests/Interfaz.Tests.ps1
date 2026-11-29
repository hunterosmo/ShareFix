# =============================================================================
# Pruebas de Interfaz.psm1 (Pester 6.2.0, solo para desarrollo).
# Solo la parte de lógica (resumen del diagnóstico) con datos simulados.
# No se abre ninguna ventana. La ventana se prueba a mano.
# =============================================================================

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\modules\Version.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\modules\Interfaz.psm1') -Force

    function New-DiagnosticoSimulado {
        param([int] $Gpus = 1, $Hdr = $false, [bool] $DiscordAbierto = $false)
        $lista = @([pscustomobject]@{ Nombre = 'NVIDIA GeForce RTX XXXX'; EsFisica = $true; SinDriverFabricante = $false })
        if ($Gpus -ge 2) { $lista += [pscustomobject]@{ Nombre = 'Intel UHD Graphics'; EsFisica = $true; SinDriverFabricante = $false } }
        $hdrObj = if ($null -eq $Hdr) { [pscustomobject]@{ Detectado = $false; HayHdrActivo = $null; Monitores = @() } }
                  else { [pscustomobject]@{ Detectado = $true; HayHdrActivo = $Hdr; Monitores = @([pscustomobject]@{ Monitor = 'Monitor de ejemplo'; HdrActivo = $Hdr }) } }
        [pscustomobject]@{
            Sistema        = [pscustomobject]@{ Nombre = 'Microsoft Windows 11 Pro'; Version = '24H2'; Compilacion = '26100.1' }
            Gpu            = [pscustomobject]@{ Gpus = $lista; CantidadFisicas = $lista.Count; EsHibrido = ($lista.Count -ge 2) }
            Hdr            = $hdrObj
            Mpo            = [pscustomobject]@{ Estado = 'NoDesactivado'; Mensaje = 'MPO no desactivado por registro' }
            Hags           = [pscustomobject]@{ Mensaje = 'HAGS activado' }
            Navegadores    = @([pscustomobject]@{ Nombre = 'Google Chrome'; Ejecutable = 'C:\x\chrome.exe'; Existe = $true })
            Discord        = @([pscustomobject]@{ Nombre = 'Discord'; Version = '1.2.3'; Ejecutable = "$env:USERPROFILE\AppData\Local\Discord\app-1.2.3\Discord.exe"; Existe = $true })
            DiscordAbierto = [pscustomobject]@{ Abierto = $DiscordAbierto; Mensaje = 'x' }
        }
    }
    # La coma inicial hace que siempre devuelva una lista (en PowerShell 5.1, un
    # solo objeto suelto de tipo PSCustomObject no tiene .Count).
    function Get-Linea { param($Resumen, [string] $Patron) , @($Resumen | Where-Object { $_.Texto -like $Patron }) }
}

Describe 'ConvertTo-ResumenDiagnostico' {
    It 'con 1 GPU: línea con ✓ y sin "híbrido"' {
        $r = ConvertTo-ResumenDiagnostico (New-DiagnosticoSimulado -Gpus 1)
        $l = Get-Linea $r '1 GPU:*'
        $l.Count | Should -Be 1
        $l[0].Icono | Should -Be '✓'
        (Get-Linea $r '*híbrido*').Count | Should -Be 0
    }
    It 'con 2 GPUs: línea informativa que menciona Misma GPU en Arreglos avanzados' {
        $l = Get-Linea (ConvertTo-ResumenDiagnostico (New-DiagnosticoSimulado -Gpus 2)) '2 GPUs:*'
        $l[0].Icono | Should -Be '•'
        $l[0].Texto | Should -BeLike '*RTX XXXX y Intel UHD Graphics*Misma GPU*Arreglos avanzados*'
    }
    It 'HDR: inactivo ✓, activo ⚠ con el monitor, sin detectar ⚠' {
        (Get-Linea (ConvertTo-ResumenDiagnostico (New-DiagnosticoSimulado -Hdr $false)) 'HDR inactivo*')[0].Icono | Should -Be '✓'
        $act = Get-Linea (ConvertTo-ResumenDiagnostico (New-DiagnosticoSimulado -Hdr $true)) 'HDR activo*'
        $act[0].Icono | Should -Be '⚠'
        $act[0].Texto | Should -BeLike '*Monitor de ejemplo*Qué hacer*'
        (Get-Linea (ConvertTo-ResumenDiagnostico (New-DiagnosticoSimulado -Hdr $null)) 'No se pudo detectar el HDR*')[0].Icono | Should -Be '⚠'
    }
    It 'avisa si Discord está abierto' {
        (Get-Linea (ConvertTo-ResumenDiagnostico (New-DiagnosticoSimulado -DiscordAbierto $true)) 'Discord está abierto*')[0].Icono | Should -Be '⚠'
        (Get-Linea (ConvertTo-ResumenDiagnostico (New-DiagnosticoSimulado)) 'Discord está abierto*').Count | Should -Be 0
    }
    It 'aceleración de Discord: apagada ⚠, encendida ✓, sin poder leer ⚠' {
        $d = New-DiagnosticoSimulado
        $d | Add-Member -NotePropertyName AceleracionDiscord -NotePropertyValue @(
            [pscustomobject]@{ Nombre = 'Discord';        Estado = 'Apagada';      Encendida = $false; Mensaje = 'Discord: APAGADA' },
            [pscustomobject]@{ Nombre = 'Discord PTB';    Estado = 'Encendida';    Encendida = $true;  Mensaje = 'Discord PTB: encendida' },
            [pscustomobject]@{ Nombre = 'Discord Canary'; Estado = 'NoSePudoLeer'; Encendida = $null;  Mensaje = 'Discord Canary: no se pudo leer' }
        )
        $r = ConvertTo-ResumenDiagnostico $d
        (Get-Linea $r 'Discord: APAGADA')[0].Icono | Should -Be '⚠'
        (Get-Linea $r 'Discord PTB: encendida')[0].Icono | Should -Be '✓'
        (Get-Linea $r 'Discord Canary: no se pudo leer')[0].Icono | Should -Be '⚠'
    }
    It 'sin el dato de aceleración (diagnóstico viejo) no falla ni agrega líneas' {
        (Get-Linea (ConvertTo-ResumenDiagnostico (New-DiagnosticoSimulado)) '*aceleración*').Count | Should -Be 0
    }
    It 'aceleración de los navegadores: una línea informativa (•) por navegador' {
        $d = New-DiagnosticoSimulado
        $d | Add-Member -NotePropertyName AceleracionNavegadores -NotePropertyValue @(
            [pscustomobject]@{ Nombre = 'Google Chrome'; Estado = 'Apagada'; Mensaje = 'Google Chrome: aceleración por hardware apagada.' },
            [pscustomobject]@{ Nombre = 'Firefox'; Estado = 'NoSePudoVerificar'; Mensaje = 'Firefox: no se pudo verificar la aceleración por hardware.' }
        )
        $r = ConvertTo-ResumenDiagnostico $d
        (Get-Linea $r 'Google Chrome: aceleración*')[0].Icono | Should -Be '•'
        (Get-Linea $r 'Firefox: no se pudo verificar*')[0].Icono | Should -Be '•'
    }
    It 'Insider: avisa con ⚠ solo si lo es' {
        $d = New-DiagnosticoSimulado
        $d | Add-Member -NotePropertyName Insider -NotePropertyValue ([pscustomobject]@{ EsInsider = $true; Canal = 'Dev'; Mensaje = 'Windows Insider (canal Dev): prueba' })
        (Get-Linea (ConvertTo-ResumenDiagnostico $d) 'Windows Insider*')[0].Icono | Should -Be '⚠'
        $d.Insider = [pscustomobject]@{ EsInsider = $false; Canal = $null; Mensaje = 'Windows no es una versión Insider.' }
        (Get-Linea (ConvertTo-ResumenDiagnostico $d) '*Insider*').Count | Should -Be 0
    }
    It 'muestra con ⚠ las secciones que fallaron y no se corta' {
        $d = New-DiagnosticoSimulado
        $d.Gpu = [pscustomobject]@{ Error = 'No se pudo leer las GPUs: prueba' }
        $r = ConvertTo-ResumenDiagnostico $d
        (Get-Linea $r 'No se pudo leer las GPUs*')[0].Icono | Should -Be '⚠'
        (Get-Linea $r 'Navegadores:*').Count | Should -Be 1
    }
    It 'avisa si no hay navegadores ni Discord' {
        $d = New-DiagnosticoSimulado
        $d.Navegadores = @(); $d.Discord = @()
        $r = ConvertTo-ResumenDiagnostico $d
        (Get-Linea $r 'No se detectó ningún navegador*').Count | Should -Be 1
        (Get-Linea $r 'No se encontró Discord*').Count | Should -Be 1
    }
}

Describe 'Test-HayRespaldo (botones de Deshacer)' {
    It 'carpeta que no existe: no hay respaldos y no la crea' {
        $c = Join-Path $TestDrive 'no-existe'
        Test-HayRespaldo -CarpetaRespaldos $c | Should -BeFalse
        Test-Path -LiteralPath $c | Should -BeFalse
    }
    It 'carpeta vacía o solo con logs: no hay respaldos' {
        $c = Join-Path $TestDrive 'solo-logs'
        New-Item -ItemType Directory -Path $c -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $c 'log-20261128-154207.txt') -Value 'x'
        Test-HayRespaldo -CarpetaRespaldos $c | Should -BeFalse
    }
    It 'con un respaldo: hay respaldos' {
        $c = Join-Path $TestDrive 'con-respaldo'
        New-Item -ItemType Directory -Path $c -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $c 'respaldo-20261128-154207.json') -Value '{ "fecha": "2026-11-28", "motivo": "ejemplo" }'
        Test-HayRespaldo -CarpetaRespaldos $c | Should -BeTrue
    }
}

Describe 'Get-TextoPuntoResultado' {
    It 'Desactivar MPO: explica qué pasó con el punto' {
        Get-TextoPuntoResultado ([pscustomobject]@{ Opcion = 'Desactivar'; PuntoRestauracion = 'creado' }) | Should -BeLike '*creado*'
        Get-TextoPuntoResultado ([pscustomobject]@{ Opcion = 'Desactivar'; PuntoRestauracion = 'no solicitado' }) | Should -BeLike '*desmarcaste*'
    }
    It 'otras acciones (sin punto de restauración): no dice nada' {
        Get-TextoPuntoResultado ([pscustomobject]@{ Opcion = 'NoTocar'; PuntoRestauracion = $null }) | Should -BeNullOrEmpty
        Get-TextoPuntoResultado ([pscustomobject]@{ Exito = $true; Mensaje = 'Restaurado' }) | Should -BeNullOrEmpty
    }
}

Describe 'ConvertTo-TextoDiagnostico' {
    It 'arma el texto para copiar, anonimizado y con el aviso de privacidad' {
        $r = @([pscustomobject]@{ Icono = '✓'; Texto = "Ruta $env:USERPROFILE\AppData\x" })
        $t = ConvertTo-TextoDiagnostico -Resumen $r -Fecha ([datetime]'2026-11-28 15:42')
        $t | Should -BeLike "$(Get-VersionShareFix) - diagnóstico (2026-11-28 15:42)*"
        $t | Should -BeLike '*✓ Ruta C:\Users\<usuario>\AppData\x*'
        $t | Should -Not -BeLike "*\$env:USERNAME\*"
        $t | Should -BeLike '*no se conecta a internet*'
    }
}

# =============================================================================
# Ventana nueva: "Qué hacer" arriba de todo y "Arreglos avanzados" abajo.
# Update-QueHacer se prueba con un panel de Windows Forms en memoria: no se
# abre ninguna ventana y no se toca el equipo.
# =============================================================================
Describe 'Update-QueHacer' {
    It 'dibuja los 4 puntos, con sangría, colores y un botón por acción' {
        $d = New-DiagnosticoSimulado -Hdr $true -Gpus 2
        $d | Add-Member -NotePropertyName AceleracionDiscord -NotePropertyValue @(
            [pscustomobject]@{ Nombre = 'Discord'; Estado = 'Apagada'; Encendida = $false },
            [pscustomobject]@{ Nombre = 'Discord PTB'; Estado = 'NoSePudoLeer'; Encendida = $null })
        InModuleScope Interfaz -Parameters @{ D = $d } {
            $panel = New-Object System.Windows.Forms.FlowLayoutPanel
            $script:Ui = @{ PanelQueHacer = $panel }
            try {
                Update-QueHacer -Diagnostico $D
                $textos = @($panel.Controls | ForEach-Object { $_.Text })
                @($textos | Where-Object { $_ -match '^[1-4]\) ' }).Count | Should -Be 4
                $textos[0] | Should -Be '1) Encendé la aceleración por hardware de Discord'
                # Dos líneas de Discord piden la misma guía: un solo botón.
                @($textos | Where-Object { $_ -eq 'Ver guía: aceleración de Discord' }).Count | Should -Be 1
                $textos | Should -Contain 'Ver cómo probar sin HDR'
                $textos | Should -Contain 'Ir a "Misma GPU"'
                $aviso = $panel.Controls | Where-Object { $_.Text -like '⚠*APAGADA*' } | Select-Object -First 1
                $aviso.ForeColor | Should -Be ([System.Drawing.Color]::DarkOrange)
                $aviso.Margin.Left | Should -Be 20
            } finally { $panel.Dispose() }
        }
    }
    It 'redibuja desde cero (no acumula líneas al diagnosticar de nuevo)' {
        $d = New-DiagnosticoSimulado
        InModuleScope Interfaz -Parameters @{ D = $d } {
            $panel = New-Object System.Windows.Forms.FlowLayoutPanel
            $script:Ui = @{ PanelQueHacer = $panel }
            try {
                Update-QueHacer -Diagnostico $D
                $antes = $panel.Controls.Count
                Update-QueHacer -Diagnostico $D
                $panel.Controls.Count | Should -Be $antes
            } finally { $panel.Dispose() }
        }
    }
    It 'anonimiza las rutas que aparezcan en los textos' {
        $d = New-DiagnosticoSimulado
        $d | Add-Member -NotePropertyName AceleracionNavegadores -NotePropertyValue @(
            [pscustomobject]@{ Nombre = "Navegador en $env:USERPROFILE\x"; Tipo = $null; Estado = 'NoSePudoVerificar' })
        InModuleScope Interfaz -Parameters @{ D = $d } {
            $panel = New-Object System.Windows.Forms.FlowLayoutPanel
            $script:Ui = @{ PanelQueHacer = $panel }
            try {
                Update-QueHacer -Diagnostico $D
                ($panel.Controls | ForEach-Object { $_.Text }) -join ' ' | Should -BeLike '*C:\Users\<usuario>\x*'
            } finally { $panel.Dispose() }
        }
    }
}

Describe 'Orden de la ventana principal' {
    It 'Qué hacer va arriba; Misma GPU, MPO y Deshacer van dentro de Arreglos avanzados' {
        $codigo = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\modules\Interfaz.psm1') -Raw -Encoding UTF8
        $orden = "New-Seccion 'Qué hacer'", "New-Seccion 'Diagnóstico (detalle)'", "New-Seccion 'Guías de Discord",
                 "'Arreglos avanzados (opcional)'", "La mayoría no los necesita", "New-Seccion 'Misma GPU",
                 "New-Seccion 'MPO (último recurso)'", "New-Seccion 'Deshacer'"
        $posiciones = $orden | ForEach-Object { $codigo.IndexOf($_) }
        $posiciones | Should -Not -Contain -1
        ($posiciones | Sort-Object) -join ',' | Should -Be ($posiciones -join ',')
        $codigo | Should -Not -Match "New-Seccion 'Paso \d"
    }
}

# =============================================================================
# ShouldProcess en la ventana: con -WhatIf no se diagnostica, no se escribe el
# log y no se aplica ninguna acción. Todo lo que cambiaría algo está simulado.
# =============================================================================
Describe 'ShouldProcess en Interfaz (-WhatIf no escribe nada)' {
    It 'Update-Diagnostico -WhatIf no diagnostica ni escribe el log' {
        Mock Get-Diagnostico -ModuleName Interfaz { throw 'no debería llamarse' }
        Mock Write-LogDiagnostico -ModuleName Interfaz { }
        InModuleScope Interfaz { Update-Diagnostico -WhatIf }
        Should -Invoke Get-Diagnostico -ModuleName Interfaz -Times 0 -Exactly
        Should -Invoke Write-LogDiagnostico -ModuleName Interfaz -Times 0 -Exactly
    }
    It 'Start-AccionElevada -WhatIf no muestra la vista previa, no aplica y no escribe el log' {
        Mock Write-LogShareFix -ModuleName Interfaz { }
        Mock Show-VistaPrevia -ModuleName Interfaz { $true }
        Mock Show-Mensaje -ModuleName Interfaz { }
        Mock Invoke-OpcionMpo -ModuleName Interfaz { throw 'no debería llamarse' }
        Mock Restore-Respaldo -ModuleName Interfaz { throw 'no debería llamarse' }
        Mock Restore-EstadoOriginal -ModuleName Interfaz { throw 'no debería llamarse' }
        foreach ($accion in 'DesactivarMpo', 'EstadoOriginal') {
            Start-AccionElevada -Accion $accion -WhatIf
        }
        foreach ($c in 'Write-LogShareFix', 'Show-VistaPrevia', 'Invoke-OpcionMpo', 'Restore-Respaldo', 'Restore-EstadoOriginal') {
            Should -Invoke $c -ModuleName Interfaz -Times 0 -Exactly
        }
    }
}
