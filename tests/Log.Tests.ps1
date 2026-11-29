# =============================================================================
# Pruebas de Log.psm1 (Pester 6.2.0, solo para desarrollo).
# Escriben solo en la carpeta temporal de Pester (TestDrive). No tocan el registro.
# =============================================================================

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\modules\Log.psm1') -Force
    $Patron = '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}  \[(INFO|AVISO|CAMBIO|ERROR)\]  '
    function Get-LineasLog { [IO.File]::ReadAllLines((Get-RutaLog)) }
}

Describe 'Log de sesión' {
    BeforeEach {
        $Carpeta = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        [void](Start-LogShareFix -CarpetaRespaldos $Carpeta)
    }

    It 'usa el nombre log-AAAAMMDD-HHMMSS.txt y no crea el archivo hasta la primera línea' {
        Split-Path -Leaf (Get-RutaLog) | Should -Match '^log-\d{8}-\d{6}(-\d+)?\.txt$'
        Test-Path -LiteralPath (Get-RutaLog) | Should -BeFalse
        Write-LogShareFix -Nivel INFO -Mensaje 'hola' | Should -BeTrue
        Test-Path -LiteralPath (Get-RutaLog) | Should -BeTrue
    }

    It 'escribe en UTF-8 con BOM y con el formato fecha + nivel + texto' {
        [void](Write-LogShareFix -Nivel CAMBIO -Mensaje 'OverlayTestMode = 5')
        $bytes = [IO.File]::ReadAllBytes((Get-RutaLog))
        $bytes[0..2] | Should -Be @(0xEF, 0xBB, 0xBF)
        foreach ($l in Get-LineasLog) { $l | Should -Match $Patron }
        (Get-LineasLog)[-1] | Should -BeLike '*  `[CAMBIO`]  OverlayTestMode = 5'
    }

    It 'pone el encabezado una sola vez, sin nombre de equipo ni de usuario' {
        [void](Write-LogShareFix -Nivel INFO -Mensaje 'uno')
        [void](Write-LogShareFix -Nivel INFO -Mensaje 'dos')
        $texto = [IO.File]::ReadAllText((Get-RutaLog))
        ([regex]::Matches($texto, 'sesión iniciada')).Count | Should -Be 1
        $texto | Should -BeLike '*no se conecta a internet*'
        $texto | Should -Not -BeLike "*$env:COMPUTERNAME*"
    }

    It 'anonimiza las rutas con el nombre de usuario' {
        [void](Write-LogShareFix -Nivel INFO -Mensaje "Ruta: $env:USERPROFILE\AppData\Local\Discord\app-1.0.1\Discord.exe")
        $texto = [IO.File]::ReadAllText((Get-RutaLog))
        $texto | Should -BeLike '*C:\Users\<usuario>\AppData\Local\Discord*'
        $texto | Should -Not -BeLike "*\$env:USERNAME\*"
    }

    It 'separa un mensaje de varias líneas en varias líneas con formato' {
        [void](Write-LogShareFix -Nivel AVISO -Mensaje "primera`nsegunda")
        $l = Get-LineasLog
        $l[-2] | Should -BeLike '*  `[AVISO`]  primera'
        $l[-1] | Should -BeLike '*  `[AVISO`]  segunda'
    }

    It 'si no puede escribir, devuelve $false y no lanza error' {
        $archivo = Join-Path $TestDrive 'no-es-carpeta'
        Set-Content -LiteralPath $archivo -Value 'x'
        [void](Start-LogShareFix -CarpetaRespaldos (Join-Path $archivo 'sub'))
        { Write-LogShareFix -Nivel INFO -Mensaje 'x' } | Should -Not -Throw
        Write-LogShareFix -Nivel INFO -Mensaje 'x' | Should -BeFalse
        Get-UltimoErrorLog | Should -BeLike 'No se pudo escribir el log*'
    }
}

Describe 'Write-LogResultado y Write-LogVistaPrevia' {
    BeforeEach {
        $Carpeta = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        [void](Start-LogShareFix -CarpetaRespaldos $Carpeta)
    }

    It 'anota el resultado, solo el nombre del respaldo y cada valor' {
        $r = [pscustomobject]@{
            Exito = $true; Mensaje = 'Cambios aplicados: 1 valor(es) verificado(s).'
            RespaldoPrevio = "$env:LOCALAPPDATA\ShareFix\backups\respaldo-20261128-154207.json"
            PuntoRestauracion = 'no solicitado'
            Detalles = @([pscustomobject]@{ Clave = 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm'; Nombre = 'OverlayTestMode'; Accion = 'Escribir valor'; Resultado = 'OK'; Error = $null })
            Advertencias = @(); Avisos = @('Reiniciá Windows para que el cambio tome efecto.')
        }
        Write-LogResultado -Accion 'Desactivar MPO' -Resultado $r | Should -BeTrue
        $texto = [IO.File]::ReadAllText((Get-RutaLog))
        $texto | Should -BeLike '*`[CAMBIO`]  Desactivar MPO: Cambios aplicados*'
        $texto | Should -BeLike '*Respaldo creado: respaldo-20261128-154207.json*'
        $texto | Should -Not -BeLike '*AppData\Local\ShareFix*'
        $texto | Should -BeLike '*Escribir valor: HKLM:\SOFTWARE\Microsoft\Windows\Dwm\OverlayTestMode -> OK*'
        $texto | Should -BeLike '*`[AVISO`]  Reiniciá Windows*'
    }

    It 'anota un fallo como ERROR' {
        $r = [pscustomobject]@{ Exito = $false; Mensaje = 'Respaldo dañado. No se cambió nada.'; Detalles = @() }
        [void](Write-LogResultado -Accion 'Restaurar' -Resultado $r)
        (Get-LineasLog)[-1] | Should -BeLike '*`[ERROR`]  Restaurar: Respaldo dañado*'
    }

    It 'anota la vista previa y si el usuario canceló' {
        $vista = [pscustomobject]@{
            Titulo = 'Desactivar MPO'; Resumen = 'Se van a escribir 1 valor(es).'
            Filas = @([pscustomobject]@{ Accion = 'Escribir valor'; Clave = 'HKLM\SOFTWARE\Microsoft\Windows\Dwm'; Nombre = 'OverlayTestMode'; ValorActual = '(no existe)'; ValorNuevo = '[DWord] 5 (0x00000005)' })
        }
        Write-LogVistaPrevia -Vista $vista -Confirmado $false | Should -BeTrue
        $texto = [IO.File]::ReadAllText((Get-RutaLog))
        $texto | Should -BeLike '*Vista previa: Desactivar MPO*'
        $texto | Should -BeLike '*actual: (no existe) | nuevo: `[DWord`] 5*'
        $texto | Should -BeLike '*El usuario canceló: no se cambió nada.*'
    }
}

Describe 'Write-LogDiagnostico' {
    It 'resume el diagnóstico y anota como AVISO las secciones que fallaron' {
        [void](Start-LogShareFix -CarpetaRespaldos (Join-Path $TestDrive 'diag'))
        $d = [pscustomobject]@{
            Sistema = [pscustomobject]@{ Nombre = 'Microsoft Windows 11 Pro'; Version = '24H2'; Compilacion = '26100.1' }
            Gpu = [pscustomobject]@{ Error = 'No se pudo leer las GPUs: prueba' }
            Hdr = [pscustomobject]@{ Mensaje = 'Ningún monitor tiene HDR activo.' }
            Mpo = [pscustomobject]@{ Mensaje = 'MPO no desactivado por registro' }
            Hags = [pscustomobject]@{ Mensaje = 'HAGS activado' }
            Navegadores = @([pscustomobject]@{ Nombre = 'Google Chrome' })
            Discord = @([pscustomobject]@{ Nombre = 'Discord'; Version = '1.2.3' })
            DiscordAbierto = [pscustomobject]@{ Mensaje = 'Discord no está abierto.' }
        }
        Write-LogDiagnostico -Diagnostico $d | Should -BeTrue
        $texto = [IO.File]::ReadAllText((Get-RutaLog))
        $texto | Should -BeLike '*Windows: Microsoft Windows 11 Pro 24H2 (compilación 26100.1)*'
        $texto | Should -BeLike '*`[AVISO`]  No se pudo leer las GPUs: prueba*'
        $texto | Should -Not -BeLike '*GPUs: (driver*'
        $texto | Should -BeLike '*MPO: MPO no desactivado por registro*'
        $texto | Should -BeLike '*Navegadores: Google Chrome*'
        $texto | Should -BeLike '*Discord: Discord 1.2.3*'
    }
}
