# =============================================================================
# Pruebas de Arranque.psm1 (Pester 6.2.0, solo para desarrollo).
# Solo datos simulados: no tocan el registro, no lanzan procesos, no piden UAC.
# =============================================================================

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\modules\Arranque.psm1') -Force
    function New-Fila { param([string] $Clave, [string] $Accion) [pscustomobject]@{ Clave = $Clave; Accion = $Accion } }
    $Dwm = 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm'
    $Gpu = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
}

Describe 'Test-RequiereAdministrador' {
    It 'pide permisos si un valor de HKLM cambia' {
        Test-RequiereAdministrador -Plan @(New-Fila $Dwm 'Escribir valor') | Should -BeTrue
        Test-RequiereAdministrador -Plan @(New-Fila $Dwm 'Borrar valor') | Should -BeTrue
    }
    It 'no pide permisos si el valor de HKLM queda sin cambios' {
        Test-RequiereAdministrador -Plan @(New-Fila $Dwm 'Sin cambios') | Should -BeFalse
    }
    It 'no pide permisos para cambios solo en HKCU' {
        Test-RequiereAdministrador -Plan @((New-Fila $Gpu 'Escribir valor'), (New-Fila $Gpu 'Borrar valor')) | Should -BeFalse
    }
    It 'pide permisos en un plan mixto si cambia la parte de HKLM' {
        Test-RequiereAdministrador -Plan @((New-Fila $Gpu 'Escribir valor'), (New-Fila $Dwm 'Borrar valor')) | Should -BeTrue
    }
    It 'con un plan vacío no pide permisos' {
        Test-RequiereAdministrador -Plan @() | Should -BeFalse
    }
}

Describe 'Test-CuentaElevada' {
    BeforeAll {
        $Yo   = 'S-1-5-21-1111111111-2222222222-3333333333-1001'
        $Otro = 'S-1-5-21-1111111111-2222222222-3333333333-1002'
    }
    It 'permite si el SID original es el mismo' {
        (Test-CuentaElevada -SidOriginal $Yo -SidActual $Yo).Permitido | Should -BeTrue
    }
    It 'bloquea si los permisos los dio otra cuenta' {
        $r = Test-CuentaElevada -SidOriginal $Yo -SidActual $Otro
        $r.Permitido | Should -BeFalse
        $r.Mensaje | Should -BeLike '*otra cuenta de Windows*sin cambiar nada*'
    }
    It 'sin SID original, compara con el usuario de la consola' {
        (Test-CuentaElevada -SidActual $Yo -SidConsola $Yo).Permitido | Should -BeTrue
        $r = Test-CuentaElevada -SidActual $Otro -SidConsola $Yo
        $r.Permitido | Should -BeFalse
        $r.Mensaje | Should -BeLike '*Iniciar.bat*'
    }
    It 'si no se puede verificar, bloquea' {
        $r = Test-CuentaElevada -SidActual $Yo
        $r.Permitido | Should -BeFalse
        $r.Mensaje | Should -BeLike 'No se pudo verificar*Iniciar.bat*'
    }
}

Describe 'Test-AccionPendiente' {
    BeforeAll {
        $Carpeta = Join-Path $TestDrive 'backups'
        $Valido = Join-Path $Carpeta 'respaldo-20261128-154207.json'
    }
    It 'acepta las acciones sin ruta' {
        (Test-AccionPendiente -Accion DesactivarMpo -CarpetaRespaldos $Carpeta).Valido | Should -BeTrue
        (Test-AccionPendiente -Accion EstadoOriginal -CarpetaRespaldos $Carpeta).Valido | Should -BeTrue
    }
    It 'rechaza una acción desconocida' {
        (Test-AccionPendiente -Accion 'BorrarTodo' -CarpetaRespaldos $Carpeta).Error | Should -BeLike 'Acción pendiente desconocida*'
    }
    It 'rechaza una ruta en una acción que no la lleva' {
        (Test-AccionPendiente -Accion DesactivarMpo -RutaRespaldo $Valido -CarpetaRespaldos $Carpeta).Valido | Should -BeFalse
    }
    It 'acepta un respaldo dentro de la carpeta y devuelve la ruta normalizada' {
        $r = Test-AccionPendiente -Accion RestaurarRespaldo -RutaRespaldo $Valido -CarpetaRespaldos $Carpeta
        $r.Valido | Should -BeTrue
        $r.RutaNormalizada | Should -Be ([IO.Path]::GetFullPath($Valido))
        (Test-AccionPendiente -Accion RestaurarRespaldo -RutaRespaldo (Join-Path $Carpeta 'respaldo-20261128-154207-2.json') -CarpetaRespaldos $Carpeta).Valido | Should -BeTrue
    }
    It 'rechaza "backups\..\..\otro.json" (sale de la carpeta)' {
        (Test-AccionPendiente -Accion RestaurarRespaldo -RutaRespaldo "$Carpeta\..\..\otro.json" -CarpetaRespaldos $Carpeta).Valido | Should -BeFalse
        (Test-AccionPendiente -Accion RestaurarRespaldo -RutaRespaldo 'backups\..\..\otro.json' -CarpetaRespaldos $Carpeta).Valido | Should -BeFalse
    }
    It 'rechaza un nombre de respaldo válido fuera de la carpeta usando ".."' {
        $r = Test-AccionPendiente -Accion RestaurarRespaldo -RutaRespaldo "$Carpeta\..\respaldo-20261128-154207.json" -CarpetaRespaldos $Carpeta
        $r.Valido | Should -BeFalse
        $r.Error | Should -BeLike '*carpeta de respaldos*'
    }
    It 'rechaza una subcarpeta dentro de la carpeta de respaldos' {
        (Test-AccionPendiente -Accion RestaurarRespaldo -RutaRespaldo "$Carpeta\sub\respaldo-20261128-154207.json" -CarpetaRespaldos $Carpeta).Valido | Should -BeFalse
    }
    It 'rechaza un archivo con otro nombre' {
        (Test-AccionPendiente -Accion RestaurarRespaldo -RutaRespaldo (Join-Path $Carpeta 'otro.json') -CarpetaRespaldos $Carpeta).Error | Should -BeLike '*nombre de un respaldo*'
    }
    It 'rechaza RestaurarRespaldo sin ruta' {
        (Test-AccionPendiente -Accion RestaurarRespaldo -CarpetaRespaldos $Carpeta).Valido | Should -BeFalse
    }
}

Describe 'New-ArgumentoRelanzar' {
    It 'arma los argumentos con comillas, espacios y acentos' {
        $a = New-ArgumentoRelanzar -RutaScript 'C:\Mis Programas\Configuración\ShareFix\ShareFix.ps1' -SidOriginal 'S-1-5-21-1-2-3-1001' `
            -AccionPendiente RestaurarRespaldo -RutaRespaldo 'C:\Users\José Pérez\AppData\Local\ShareFix\backups\respaldo-20261128-154207.json' -PidAnterior 4321
        $a | Should -BeLike '*-File "C:\Mis Programas\Configuración\ShareFix\ShareFix.ps1"*'
        $a | Should -BeLike '*-SidOriginal "S-1-5-21-1-2-3-1001" -AccionPendiente RestaurarRespaldo*'
        $a | Should -BeLike '*-RutaRespaldo "C:\Users\José Pérez\AppData\Local\ShareFix\backups\respaldo-20261128-154207.json"*'
        $a | Should -BeLike '*-PidAnterior 4321'
        $a | Should -Not -BeLike '*-CrearPuntoRestauracion*'
    }
    It 'agrega -CrearPuntoRestauracion solo si se pide y no agrega -RutaRespaldo si no hay' {
        $a = New-ArgumentoRelanzar -RutaScript 'C:\x\ShareFix.ps1' -SidOriginal 'S-1-5-21-1-2-3-1001' -AccionPendiente DesactivarMpo -CrearPuntoRestauracion
        $a | Should -BeLike '*-CrearPuntoRestauracion*'
        $a | Should -Not -BeLike '*-RutaRespaldo*'
    }
    It 'rechaza valores con comillas o terminados en "\"' {
        { New-ArgumentoRelanzar -RutaScript 'C:\x"y\ShareFix.ps1' -SidOriginal 'S-1' -AccionPendiente DesactivarMpo } | Should -Throw
        { New-ArgumentoRelanzar -RutaScript 'C:\x\' -SidOriginal 'S-1' -AccionPendiente DesactivarMpo } | Should -Throw
    }
    It 'solo acepta las tres acciones conocidas' {
        { New-ArgumentoRelanzar -RutaScript 'C:\x\ShareFix.ps1' -SidOriginal 'S-1' -AccionPendiente 'BorrarTodo' } | Should -Throw
    }
}

Describe 'Get-TextoErrorInesperado' {
    It 'si el log no se pudo escribir, no manda a revisar el log' {
        foreach ($t in @((Get-TextoErrorInesperado -Mensaje 'x' -LogEscrito $false), (Get-TextoErrorInesperado -Mensaje 'x' -LogEscrito $false -EnVentana))) {
            $t | Should -BeLike 'Ocurrió un error inesperado: x*No se pudo guardar el detalle en el log*'
            $t | Should -Not -BeLike '*Ver log*'
            $t | Should -Not -BeLike '*quedó en el log*'
        }
    }
    It 'al arrancar, con log escrito, nombra el archivo de log (no "Ver log")' {
        $t = Get-TextoErrorInesperado -Mensaje 'x' -LogEscrito $true -NombreLog 'log-20261128-154207.txt'
        $t | Should -BeLike '*quedó en el log log-20261128-154207.txt*'
        $t | Should -Not -BeLike '*Ver log*'
    }
    It 'con la ventana abierta y log escrito, manda a "Ver log"' {
        Get-TextoErrorInesperado -Mensaje 'x' -LogEscrito $true -EnVentana | Should -BeLike "*revisá el resultado en 'Ver log'*"
    }
}

# =============================================================================
# ShouldProcess al relanzar con permisos. Start-Process está simulado (Mock):
# nunca se abre un proceso ni el aviso de Windows.
# =============================================================================
Describe 'ShouldProcess en Start-ShareFixElevado' {
    BeforeAll {
        Mock Start-Process -ModuleName Arranque { [pscustomobject]@{ Id = 1 } }
    }
    It '-WhatIf no abre ningún proceso' {
        $r = Start-ShareFixElevado -Argumentos '-NoProfile' -WhatIf
        $r.Lanzado | Should -BeFalse
        $r.Mensaje | Should -BeLike '*-WhatIf*No se cambió nada*'
        Should -Invoke Start-Process -ModuleName Arranque -Times 0 -Exactly
    }
    It 'sin -WhatIf lo lanza como siempre (simulado)' {
        (Start-ShareFixElevado -Argumentos '-NoProfile').Lanzado | Should -BeTrue
        Should -Invoke Start-Process -ModuleName Arranque -Times 1 -Exactly
    }
}
