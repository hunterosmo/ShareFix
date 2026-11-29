# =============================================================================
# Pruebas de Guias.psm1 (Pester 6.2.0, solo para desarrollo).
# Textos y la lista "Qué hacer" (diagnósticos simulados): no leen ni escriben nada del sistema.
# =============================================================================

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\modules\Guias.psm1') -Force
}

Describe 'Guías' {
    It 'cada guía tiene título, pasos y nota' {
        foreach ($g in @((Get-GuiaAceleracionDiscord), (Get-GuiaCapturaDiscord), (Get-GuiaNvidia), (Get-AvisoHdr -HayHdrActivo $true))) {
            $g.Titulo | Should -Not -BeNullOrEmpty
            @($g.Pasos).Count | Should -BeGreaterThan 0
            $g.Nota | Should -Not -BeNullOrEmpty
        }
    }

    It 'la guía de Discord aclara que ShareFix no modifica Discord' {
        (Get-GuiaCapturaDiscord).Nota | Should -BeLike 'ShareFix no modifica Discord*'
        (Get-GuiaCapturaDiscord).Link | Should -BeNullOrEmpty
    }

    It 'la guía de aceleración usa la ruta actual, menciona Avanzado y cómo se revierte' {
        $g = Get-GuiaAceleracionDiscord
        $texto = $g.Pasos -join ' '
        $texto | Should -BeLike '*Sistema → General*"Habilitar la aceleración por hardware"*reiniciarse*'
        $texto | Should -BeLike '*versiones anteriores*Avanzado*'
        $texto | Should -BeLike '*apagá el mismo interruptor*'
        $g.Nota | Should -BeLike 'ShareFix no modifica Discord*'
        $g.Link | Should -BeNullOrEmpty
    }

    It 'la guía de captura usa los nombres exactos y queda como secundaria' {
        $g = Get-GuiaCapturaDiscord
        ($g.Pasos -join ' ') | Should -BeLike '*Transmisión*"Mostrar ajustes avanzados de la transmisión"*"Utiliza nuestra avanzada tecnología de captura de pantalla"*'
        $g.Nota | Should -BeLike '*solo si la guía de aceleración*'
    }

    It 'la guía de NVIDIA tiene link https y aclara que ShareFix no se conecta' {
        $g = Get-GuiaNvidia
        $g.Link | Should -BeLike 'https://*'
        $g.Nota | Should -BeLike '*no se conecta a internet*'
    }

    It 'el único link de todo el módulo es el de NVIDIA' {
        $texto = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\modules\Guias.psm1') -Raw
        $links = @([regex]::Matches($texto, 'https?://[^\s''"]+') | ForEach-Object { $_.Value } | Sort-Object -Unique)
        $links | Should -Be @((Get-GuiaNvidia).Link)
    }

    It 'el texto de privacidad dice que no se conecta a internet' {
        Get-TextoPrivacidad | Should -BeLike '*no se conecta a internet ni envía datos*'
    }
}

Describe 'Get-AvisoHdr' {
    It 'con HDR activo avisa, explica cómo probar y aclara que no lo desactiva' {
        $a = Get-AvisoHdr -HayHdrActivo $true
        $a.Titulo | Should -Be 'HDR activo'
        ($a.Pasos -join ' ') | Should -BeLike '*no desactiva el HDR*Win + Alt + B*'
    }

    It 'si no se pudo detectar, avisa para revisarlo a mano' {
        (Get-AvisoHdr -HayHdrActivo $null).Titulo | Should -Be 'No se pudo detectar el HDR'
    }

    It 'sin HDR activo no avisa nada' {
        Get-AvisoHdr -HayHdrActivo $false | Should -BeNullOrEmpty
    }
}

# =============================================================================
# ConvertTo-QueHacer: diagnósticos simulados (datos de ejemplo, nada real).
# =============================================================================
Describe 'ConvertTo-QueHacer' {
    BeforeAll {
        function New-Diag {
            param(
                [object[]] $Discord = @([pscustomobject]@{ Nombre = 'Discord'; Estado = 'Encendida'; Encendida = $true }),
                [object[]] $Navegadores = @([pscustomobject]@{ Nombre = 'Google Chrome'; Tipo = 'Google Chrome'; Estado = 'Encendida'; Encendida = $true }),
                [int] $Gpus = 1, $Hdr = $false, [bool] $Insider = $false
            )
            $lista = @([pscustomobject]@{ Nombre = 'GPU de ejemplo A'; EsFisica = $true })
            if ($Gpus -ge 2) { $lista += [pscustomobject]@{ Nombre = 'GPU de ejemplo B'; EsFisica = $true } }
            $hdrObj = if ($null -eq $Hdr) { [pscustomobject]@{ Detectado = $false; HayHdrActivo = $null; Monitores = @() } }
                      else { [pscustomobject]@{ Detectado = $true; HayHdrActivo = $Hdr; Monitores = @([pscustomobject]@{ Monitor = 'Monitor de ejemplo'; HdrActivo = $Hdr }) } }
            [pscustomobject]@{
                Gpu = [pscustomobject]@{ Gpus = $lista }
                Hdr = $hdrObj
                Insider = [pscustomobject]@{ EsInsider = $Insider; Canal = $null; Mensaje = 'Windows Insider: es una versión de prueba y puede causar problemas de captura.' }
                Navegadores = @()
                AceleracionDiscord = $Discord
                AceleracionNavegadores = $Navegadores
            }
        }
        function Get-Punto { param($Diag, [int] $Numero) (ConvertTo-QueHacer $Diag | Where-Object Numero -eq $Numero) }
        function Get-Textos { param($Punto) ($Punto.Lineas | ForEach-Object { $_.Texto }) -join ' | ' }
    }

    It 'siempre devuelve 4 puntos en orden' {
        (ConvertTo-QueHacer (New-Diag) | ForEach-Object { $_.Numero }) -join ',' | Should -Be '1,2,3,4'
    }

    Context '1) Discord' {
        It 'apagada: pide encenderla con la ruta exacta y ofrece la guía' {
            $p = Get-Punto (New-Diag -Discord @([pscustomobject]@{ Nombre = 'Discord'; Estado = 'Apagada'; Encendida = $false })) 1
            $p.Titulo | Should -Be 'Encendé la aceleración por hardware de Discord'
            $p.Lineas[0].Icono | Should -Be '⚠'
            $p.Lineas[0].Texto | Should -BeLike '*APAGADA*Sistema → General → "Habilitar la aceleración por hardware"*'
            $p.Lineas[0].Accion | Should -Be 'GuiaAceleracionDiscord'
        }
        It 'no se pudo leer: "Revisá que esté encendida" con la ruta' {
            $p = Get-Punto (New-Diag -Discord @([pscustomobject]@{ Nombre = 'Discord'; Estado = 'NoSePudoLeer'; Encendida = $null })) 1
            $p.Titulo | Should -Be 'Revisá la aceleración por hardware de Discord'
            $p.Lineas[0].Texto | Should -BeLike '*Revisá que esté encendida en: Configuración de usuario*Habilitar la aceleración por hardware*'
        }
        It 'sin ningún dato de Discord (o la sección falló): también "Revisá que esté encendida"' {
            (Get-Textos (Get-Punto (New-Diag -Discord @()) 1)) | Should -BeLike '*Revisá que esté encendida*'
            (Get-Textos (Get-Punto (New-Diag -Discord @([pscustomobject]@{ Error = 'falló' })) 1)) | Should -BeLike '*Revisá que esté encendida*'
        }
        It 'encendida (o por defecto): ✓ y sigue con el punto 2' {
            $p = Get-Punto (New-Diag -Discord @([pscustomobject]@{ Nombre = 'Discord'; Estado = 'PorDefecto'; Encendida = $true })) 1
            $p.Lineas.Count | Should -Be 1
            $p.Lineas[0].Icono | Should -Be '✓'
            $p.Lineas[0].Texto | Should -BeLike '*seguí con el punto 2*'
        }
        It 'varias variantes: nombra solo las apagadas y las dudosas' {
            $p = Get-Punto (New-Diag -Discord @(
                [pscustomobject]@{ Nombre = 'Discord'; Estado = 'Encendida'; Encendida = $true },
                [pscustomobject]@{ Nombre = 'Discord PTB'; Estado = 'Apagada'; Encendida = $false },
                [pscustomobject]@{ Nombre = 'Discord Canary'; Estado = 'NoSePudoLeer'; Encendida = $null })) 1
            $p.Lineas.Count | Should -Be 2
            $p.Lineas[0].Texto | Should -BeLike 'Discord PTB tiene*'
            $p.Lineas[1].Texto | Should -BeLike '*si Discord Canary tiene*'
        }
    }

    Context '2) Navegador (plan B)' {
        It 'ruta exacta por navegador detectado y aviso de que puede andar más lento' {
            $p = Get-Punto (New-Diag -Navegadores @(
                [pscustomobject]@{ Nombre = 'Google Chrome'; Tipo = 'Google Chrome'; Estado = 'Encendida' },
                [pscustomobject]@{ Nombre = 'Firefox'; Tipo = 'Firefox'; Estado = 'PorDefecto' })) 2
            $t = Get-Textos $p
            $t | Should -BeLike '*un poco más lento*'
            $t | Should -BeLike '*Google Chrome: Configuración → Sistema → desactivá*'
            $t | Should -BeLike '*Firefox: Ajustes → General → Rendimiento*'
            $t | Should -BeLike '*Para deshacerlo*'
        }
        It 'ya apagada: ✓ sin repetir la ruta' {
            $p = Get-Punto (New-Diag -Navegadores @([pscustomobject]@{ Nombre = 'Microsoft Edge'; Tipo = 'Microsoft Edge'; Estado = 'Apagada' })) 2
            $l = $p.Lineas | Where-Object { $_.Texto -like 'Microsoft Edge*' }
            $l.Icono | Should -Be '✓'
            $l.Texto | Should -Not -BeLike '*Configuración →*'
        }
        It 'no se pudo verificar: lo aclara y da la ruta igual' {
            $t = Get-Textos (Get-Punto (New-Diag -Navegadores @([pscustomobject]@{ Nombre = 'Brave'; Tipo = 'Brave'; Estado = 'NoSePudoVerificar' })) 2)
            $t | Should -BeLike '*Brave (no se pudo verificar si está encendida): Configuración → Sistema*'
        }
        It 'navegador desconocido: instrucción genérica' {
            $t = Get-Textos (Get-Punto (New-Diag -Navegadores @([pscustomobject]@{ Nombre = 'Navegador Raro'; Tipo = $null; Estado = 'NoSePudoVerificar' })) 2)
            $t | Should -BeLike '*Navegador Raro*buscá en su configuración*'
        }
        It 'sin datos de aceleración usa los navegadores instalados' {
            $d = New-Diag -Navegadores @()
            $d.Navegadores = @([pscustomobject]@{ Nombre = 'Google Chrome'; Ejecutable = 'C:\x\chrome.exe'; Existe = $true })
            (Get-Textos (Get-Punto $d 2)) | Should -BeLike '*Google Chrome (no se pudo verificar*'
        }
        It 'sin ningún navegador: ⚠ con instrucción genérica' {
            $p = Get-Punto (New-Diag -Navegadores @()) 2
            $p.Lineas.Count | Should -Be 1
            $p.Lineas[0].Icono | Should -Be '⚠'
        }
        It 'todos los navegadores de la tabla tienen ruta' {
            foreach ($t in 'Google Chrome', 'Microsoft Edge', 'Brave', 'Comet', 'Vivaldi', 'Opera', 'Opera GX', 'Firefox', 'LibreWolf', 'Waterfox', 'Floorp', 'Mullvad Browser') {
                Get-RutaAceleracionNavegador -Tipo $t | Should -Not -BeNullOrEmpty -Because $t
            }
            Get-RutaAceleracionNavegador -Tipo 'Otro' | Should -BeNullOrEmpty
            Get-RutaAceleracionNavegador -Tipo $null | Should -BeNullOrEmpty
        }
    }

    Context '3) Avisos' {
        It 'sin nada para avisar: ✓' {
            $p = Get-Punto (New-Diag) 3
            $p.Lineas.Count | Should -Be 1
            $p.Lineas[0].Icono | Should -Be '✓'
        }
        It 'HDR activo: ⚠ con el monitor y la guía de HDR; nunca dice que lo desactiva' {
            $l = (Get-Punto (New-Diag -Hdr $true) 3).Lineas[0]
            $l.Icono | Should -Be '⚠'
            $l.Texto | Should -BeLike '*Monitor de ejemplo*ShareFix no lo desactiva*'
            $l.Accion | Should -Be 'GuiaHdr'
        }
        It 'HDR sin detectar: aviso informativo' {
            (Get-Punto (New-Diag -Hdr $null) 3).Lineas[0].Texto | Should -BeLike 'No se pudo detectar el HDR*'
        }
        It 'Insider: ⚠ con el mensaje del diagnóstico' {
            (Get-Textos (Get-Punto (New-Diag -Insider $true) 3)) | Should -BeLike '*Windows Insider*'
        }
        It 'más de una GPU: apunta a "Misma GPU" en Arreglos avanzados' {
            $l = (Get-Punto (New-Diag -Gpus 2) 3).Lineas | Where-Object { $_.Texto -like '*GPUs*' }
            $l.Texto | Should -BeLike 'Tenés 2 GPUs*Misma GPU*Arreglos avanzados*'
            $l.Accion | Should -Be 'AvanzadoGpu'
        }
        It 'todos los avisos juntos' {
            (Get-Punto (New-Diag -Hdr $true -Insider $true -Gpus 2) 3).Lineas.Count | Should -Be 3
        }
    }

    It '4) la nota de contenido protegido aparece siempre' {
        $p = Get-Punto (New-Diag) 4
        $p.Titulo | Should -Be 'Nota'
        $p.Lineas[0].Texto | Should -BeLike '*protección de contenido*la pone el propio servicio*no puede resolverla*'
    }

    It 'no falla con un diagnóstico vacío' {
        $r = ConvertTo-QueHacer ([pscustomobject]@{})
        $r.Count | Should -Be 4
    }
}

Describe 'README al día con los navegadores' {
    It 'cada navegador con ruta en Guias.psm1 aparece en el README, junto al pedido de aviso' {
        $readme = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\README.md') -Raw -Encoding UTF8
        $readme | Should -BeLike '*Si ves un texto distinto, avisanos*'
        $tipos = InModuleScope Guias { @($script:RutasAceleracionNavegador.Keys) }
        foreach ($t in $tipos) {
            $corto = $t -replace '^(Google|Microsoft) ', ''   # el README dice "Chrome" y "Edge"
            $readme | Should -BeLike "*$corto*" -Because $t
        }
    }
}
