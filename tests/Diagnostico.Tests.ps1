# =============================================================================
# Pruebas de Diagnostico.psm1 (Pester 6.2.0, solo para desarrollo).
# Get-AceleracionDiscord, Get-AceleracionNavegador (archivos de ejemplo en TestDrive)
# y Get-EstadoInsider (claves de prueba en HKCU). Nunca se leen datos reales.
# =============================================================================

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\modules\Diagnostico.psm1') -Force

    # Crea <AppData de prueba>\<variante>\settings.json con el contenido dado.
    function New-ConfigDiscord {
        param([string] $Variante = 'discord', [string] $Contenido)
        $carpeta = Join-Path $TestDrive "appdata\$Variante"
        New-Item -ItemType Directory -Path $carpeta -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $carpeta 'settings.json') -Value $Contenido -Encoding UTF8
    }
    function Get-Resultado { , @(Get-AceleracionDiscord -CarpetaAppData (Join-Path $TestDrive 'appdata')) }
}

Describe 'Get-AceleracionDiscord' {
    BeforeEach {
        Remove-Item -LiteralPath (Join-Path $TestDrive 'appdata') -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'appdata') -Force | Out-Null
    }

    It 'encendida: Estado Encendida y Encendida $true' {
        New-ConfigDiscord -Contenido '{ "IS_MAXIMIZED": false, "enableHardwareAcceleration": true }'
        $r = Get-Resultado
        $r.Count | Should -Be 1
        $r[0].Nombre | Should -Be 'Discord'
        $r[0].Estado | Should -Be 'Encendida'
        $r[0].Encendida | Should -BeTrue
    }

    It 'apagada: Estado Apagada y el mensaje dice que es la causa más común' {
        New-ConfigDiscord -Contenido '{ "enableHardwareAcceleration": false }'
        $r = Get-Resultado
        $r[0].Estado | Should -Be 'Apagada'
        $r[0].Encendida | Should -BeFalse
        $r[0].Mensaje | Should -BeLike '*APAGADA*causa más común*Qué hacer*'
    }

    It 'sin la clave: cuenta como encendida (valor por defecto de Discord)' {
        New-ConfigDiscord -Contenido '{ "IS_MAXIMIZED": false }'
        $r = Get-Resultado
        $r[0].Estado | Should -Be 'PorDefecto'
        $r[0].Encendida | Should -BeTrue
    }

    It 'archivo dañado: NoSePudoLeer, sin cortar el diagnóstico' {
        New-ConfigDiscord -Contenido '{ esto no es json'
        $r = Get-Resultado
        $r[0].Estado | Should -Be 'NoSePudoLeer'
        $r[0].Encendida | Should -BeNullOrEmpty
    }

    It 'valor que no es booleano: NoSePudoLeer' {
        New-ConfigDiscord -Contenido '{ "enableHardwareAcceleration": "si" }'
        (Get-Resultado)[0].Estado | Should -Be 'NoSePudoLeer'
    }

    It 'archivo vacío: NoSePudoLeer' {
        New-ConfigDiscord -Contenido ''
        (Get-Resultado)[0].Estado | Should -Be 'NoSePudoLeer'
    }

    It 'sin ninguna variante de Discord: no devuelve nada' {
        (Get-Resultado).Count | Should -Be 0
    }

    It 'informa cada variante por separado (Stable apagada, PTB encendida, Canary sin la clave)' {
        New-ConfigDiscord -Variante 'discord'       -Contenido '{ "enableHardwareAcceleration": false }'
        New-ConfigDiscord -Variante 'discordptb'    -Contenido '{ "enableHardwareAcceleration": true }'
        New-ConfigDiscord -Variante 'discordcanary' -Contenido '{}'
        $r = Get-Resultado
        ($r | ForEach-Object { "$($_.Nombre)=$($_.Estado)" }) -join ',' |
            Should -Be 'Discord=Apagada,Discord PTB=Encendida,Discord Canary=PorDefecto'
    }

    It 'no modifica settings.json' {
        New-ConfigDiscord -Contenido '{ "enableHardwareAcceleration": false }'
        $archivo = Join-Path $TestDrive 'appdata\discord\settings.json'
        $antes = Get-FileHash -LiteralPath $archivo
        $null = Get-Resultado
        (Get-FileHash -LiteralPath $archivo).Hash | Should -Be $antes.Hash
    }
}

# =============================================================================
# Get-AceleracionNavegador: archivos "Local State" y profiles.ini/prefs.js de
# ejemplo en TestDrive. No se lee ningún archivo real de los navegadores.
# =============================================================================
Describe 'Get-AceleracionNavegador' {
    BeforeAll {
        $script:Local = Join-Path $TestDrive 'nav\local'
        $script:Roaming = Join-Path $TestDrive 'nav\roaming'

        function New-Archivo {
            param([string] $Ruta, [string] $Contenido)
            New-Item -ItemType Directory -Path (Split-Path $Ruta) -Force | Out-Null
            Set-Content -LiteralPath $Ruta -Value $Contenido -Encoding UTF8
        }
        function New-Nav { param([string] $Nombre, [string] $Exe) [pscustomobject]@{ Nombre = $Nombre; Ejecutable = $Exe; Existe = $true } }
        function Get-Nav {
            param([object[]] $Navegador)
            , @(Get-AceleracionNavegador -Navegador $Navegador -CarpetaLocalAppData $script:Local -CarpetaAppData $script:Roaming)
        }
        # Junta líneas de un INI o prefs.js de ejemplo.
        function Join-Lineas { param([string[]] $Lineas) $Lineas -join "`r`n" }

        $script:Chrome  = New-Nav 'Google Chrome' 'C:\Program Files\Google\Chrome\Application\chrome.exe'
        $script:Firefox = New-Nav 'Firefox' 'C:\Program Files\Mozilla Firefox\firefox.exe'
        $script:RutaLocalState = Join-Path $script:Local 'Google\Chrome\User Data\Local State'
        $script:RaizFirefox = Join-Path $script:Roaming 'Mozilla\Firefox'
    }
    BeforeEach {
        Remove-Item -LiteralPath (Join-Path $TestDrive 'nav') -Recurse -Force -ErrorAction SilentlyContinue
    }

    Context 'Chromium (Local State)' {
        It 'enabled true: Encendida' {
            New-Archivo $RutaLocalState '{ "hardware_acceleration_mode": { "enabled": true } }'
            $r = Get-Nav $Chrome
            $r[0].Estado | Should -Be 'Encendida'; $r[0].Encendida | Should -BeTrue; $r[0].Familia | Should -Be 'Chromium'
        }
        It 'enabled false: Apagada' {
            New-Archivo $RutaLocalState '{ "hardware_acceleration_mode": { "enabled": false } }'
            $r = Get-Nav $Chrome
            $r[0].Estado | Should -Be 'Apagada'; $r[0].Encendida | Should -BeFalse
            $r[0].Mensaje | Should -Be 'Google Chrome: aceleración por hardware apagada.'
        }
        It 'sin la clave: PorDefecto (encendida)' {
            New-Archivo $RutaLocalState '{ "browser": { "enabled_labs_experiments": [] } }'
            $r = Get-Nav $Chrome
            $r[0].Estado | Should -Be 'PorDefecto'; $r[0].Encendida | Should -BeTrue
        }
        It 'JSON roto: NoSePudoVerificar' {
            New-Archivo $RutaLocalState '{ "hardware_acceleration_mode": { "enabled": fal'
            (Get-Nav $Chrome)[0].Estado | Should -Be 'NoSePudoVerificar'
        }
        It 'JSON que no es un objeto: NoSePudoVerificar' {
            New-Archivo $RutaLocalState '[1, 2, 3]'
            (Get-Nav $Chrome)[0].Estado | Should -Be 'NoSePudoVerificar'
        }
        It 'enabled que no es booleano: NoSePudoVerificar' {
            New-Archivo $RutaLocalState '{ "hardware_acceleration_mode": { "enabled": "si" } }'
            (Get-Nav $Chrome)[0].Estado | Should -Be 'NoSePudoVerificar'
        }
        It 'sin archivo: NoSePudoVerificar con el mensaje correcto' {
            $r = Get-Nav $Chrome
            $r[0].Estado | Should -Be 'NoSePudoVerificar'
            $r[0].Mensaje | Should -Be 'Google Chrome: no se pudo verificar la aceleración por hardware.'
        }
        It 'Edge, Brave y Comet usan su propia carpeta' {
            New-Archivo (Join-Path $Local 'Microsoft\Edge\User Data\Local State') '{ "hardware_acceleration_mode": { "enabled": false } }'
            New-Archivo (Join-Path $Local 'BraveSoftware\Brave-Browser\User Data\Local State') '{ "hardware_acceleration_mode": { "enabled": true } }'
            New-Archivo (Join-Path $Local 'Perplexity\Comet\User Data\Local State') '{ "hardware_acceleration_mode": { "enabled": false } }'
            $r = Get-Nav @(
                (New-Nav 'Microsoft Edge' 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'),
                (New-Nav 'Brave' 'C:\Program Files\BraveSoftware\Brave-Browser\Application\brave.exe'),
                (New-Nav 'Comet' 'C:\Users\ejemplo\AppData\Local\Perplexity\Comet\Application\comet.exe'))
            ($r | ForEach-Object { "$($_.Tipo)=$($_.Estado)" }) -join ',' | Should -Be 'Microsoft Edge=Apagada,Brave=Encendida,Comet=Apagada'
        }
        It 'Opera GX no se confunde con Opera' {
            New-Archivo (Join-Path $Roaming 'Opera Software\Opera GX Stable\Local State') '{ "hardware_acceleration_mode": { "enabled": false } }'
            New-Archivo (Join-Path $Roaming 'Opera Software\Opera Stable\Local State') '{}'
            $r = Get-Nav @(
                (New-Nav 'Opera GX' 'C:\Users\ejemplo\AppData\Local\Programs\Opera GX\launcher.exe'),
                (New-Nav 'Opera' 'C:\Users\ejemplo\AppData\Local\Programs\Opera\launcher.exe'))
            ($r | ForEach-Object { "$($_.Tipo)=$($_.Estado)" }) -join ',' | Should -Be 'Opera GX=Apagada,Opera=PorDefecto'
        }
        It 'PRIVACIDAD: ningún otro dato de Local State llega al resultado ni al texto anonimizado' {
            New-Archivo $RutaLocalState '{ "os_crypt": { "encrypted_key": "CLAVE-SECRETA-DE-EJEMPLO" }, "account_info": [ { "email": "persona@ejemplo.com" } ], "hardware_acceleration_mode": { "enabled": true } }'
            $r = Get-Nav $Chrome
            $texto = ($r | ConvertTo-Json -Depth 5) + (ConvertTo-DiagnosticoAnonimo $r | ConvertTo-Json -Depth 5)
            $texto | Should -Not -Match 'CLAVE-SECRETA|persona@ejemplo|os_crypt|account_info'
            $r[0].PSObject.Properties.Name -join ',' | Should -Be 'Nombre,Ejecutable,Familia,Tipo,Archivo,Estado,Encendida,Mensaje'
        }
        It 'no modifica Local State' {
            New-Archivo $RutaLocalState '{ "hardware_acceleration_mode": { "enabled": false } }'
            $antes = (Get-FileHash -LiteralPath $RutaLocalState).Hash
            $null = Get-Nav $Chrome
            (Get-FileHash -LiteralPath $RutaLocalState).Hash | Should -Be $antes
        }
    }

    Context 'Firefox y derivados (profiles.ini + prefs.js)' {
        It 'perfil de [Install] con disabled true: Apagada' {
            New-Archivo (Join-Path $RaizFirefox 'profiles.ini') (Join-Lineas '[Install308046B0AF4A39CB]', 'Default=Profiles/abc.default-release', '', '[Profile0]', 'Name=default-release', 'IsRelative=1', 'Path=Profiles/abc.default-release')
            New-Archivo (Join-Path $RaizFirefox 'Profiles\abc.default-release\prefs.js') (Join-Lineas 'user_pref("browser.startup.homepage", "https://ejemplo.com");', 'user_pref("layers.acceleration.disabled", true);')
            $r = Get-Nav $Firefox
            $r[0].Estado | Should -Be 'Apagada'; $r[0].Encendida | Should -BeFalse; $r[0].Familia | Should -Be 'Firefox'
        }
        It 'disabled false: Encendida' {
            New-Archivo (Join-Path $RaizFirefox 'profiles.ini') (Join-Lineas '[Profile0]', 'IsRelative=1', 'Path=Profiles/x.default', 'Default=1')
            New-Archivo (Join-Path $RaizFirefox 'Profiles\x.default\prefs.js') 'user_pref("layers.acceleration.disabled", false);'
            (Get-Nav $Firefox)[0].Estado | Should -Be 'Encendida'
        }
        It 'sin la preferencia: PorDefecto (encendida)' {
            New-Archivo (Join-Path $RaizFirefox 'profiles.ini') (Join-Lineas '[Profile0]', 'IsRelative=1', 'Path=Profiles/x.default')
            New-Archivo (Join-Path $RaizFirefox 'Profiles\x.default\prefs.js') 'user_pref("browser.startup.page", 3);'
            $r = Get-Nav $Firefox
            $r[0].Estado | Should -Be 'PorDefecto'; $r[0].Encendida | Should -BeTrue
        }
        It 'varios perfiles: usa el de Default=1, no el primero' {
            New-Archivo (Join-Path $RaizFirefox 'profiles.ini') (Join-Lineas '[Profile0]', 'IsRelative=1', 'Path=Profiles/a.otro', '', '[Profile1]', 'IsRelative=1', 'Path=Profiles/b.default', 'Default=1')
            New-Archivo (Join-Path $RaizFirefox 'Profiles\a.otro\prefs.js') 'user_pref("layers.acceleration.disabled", false);'
            New-Archivo (Join-Path $RaizFirefox 'Profiles\b.default\prefs.js') 'user_pref("layers.acceleration.disabled", true);'
            (Get-Nav $Firefox)[0].Estado | Should -Be 'Apagada'
        }
        It 'varios perfiles sin predeterminado: NoSePudoVerificar' {
            New-Archivo (Join-Path $RaizFirefox 'profiles.ini') (Join-Lineas '[Profile0]', 'Path=Profiles/a', '[Profile1]', 'Path=Profiles/b')
            (Get-Nav $Firefox)[0].Estado | Should -Be 'NoSePudoVerificar'
        }
        It 'línea con un valor raro: NoSePudoVerificar' {
            New-Archivo (Join-Path $RaizFirefox 'profiles.ini') (Join-Lineas '[Profile0]', 'IsRelative=1', 'Path=Profiles/x')
            New-Archivo (Join-Path $RaizFirefox 'Profiles\x\prefs.js') (Join-Lineas 'basura sin sentido', 'user_pref("layers.acceleration.disabled", "quizas");')
            (Get-Nav $Firefox)[0].Estado | Should -Be 'NoSePudoVerificar'
        }
        It 'sin profiles.ini: NoSePudoVerificar' {
            (Get-Nav $Firefox)[0].Estado | Should -Be 'NoSePudoVerificar'
        }
        It 'Mullvad Browser con firefox.exe no se confunde con Firefox' {
            New-Archivo (Join-Path $Roaming 'Mullvad\MullvadBrowser\profiles.ini') (Join-Lineas '[Profile0]', 'IsRelative=1', 'Path=p')
            New-Archivo (Join-Path $Roaming 'Mullvad\MullvadBrowser\p\prefs.js') 'user_pref("layers.acceleration.disabled", true);'
            $r = Get-Nav (New-Nav 'Mullvad Browser' 'C:\Users\ejemplo\AppData\Local\Mullvad\MullvadBrowser\Release\firefox.exe')
            $r[0].Tipo | Should -Be 'Mullvad Browser'; $r[0].Estado | Should -Be 'Apagada'
        }
        It 'LibreWolf usa su carpeta' {
            New-Archivo (Join-Path $Roaming 'librewolf\profiles.ini') (Join-Lineas '[Profile0]', 'IsRelative=1', 'Path=Profiles/l')
            New-Archivo (Join-Path $Roaming 'librewolf\Profiles\l\prefs.js') 'user_pref("layers.acceleration.disabled", false);'
            (Get-Nav (New-Nav 'LibreWolf' 'C:\Program Files\LibreWolf\librewolf.exe'))[0].Estado | Should -Be 'Encendida'
        }
        It 'PRIVACIDAD: ninguna otra preferencia de prefs.js llega al resultado' {
            New-Archivo (Join-Path $RaizFirefox 'profiles.ini') (Join-Lineas '[Profile0]', 'IsRelative=1', 'Path=Profiles/x')
            New-Archivo (Join-Path $RaizFirefox 'Profiles\x\prefs.js') (Join-Lineas 'user_pref("services.sync.username", "persona@ejemplo.com");', 'user_pref("layers.acceleration.disabled", true);')
            (Get-Nav $Firefox | ConvertTo-Json -Depth 5) | Should -Not -Match 'persona@ejemplo|services\.sync'
        }
    }

    It 'navegador que no está en la tabla: NoSePudoVerificar, sin familia' {
        $r = Get-Nav (New-Nav 'Navegador Raro' 'C:\Raro\raro.exe')
        $r[0].Estado | Should -Be 'NoSePudoVerificar'; $r[0].Familia | Should -BeNullOrEmpty; $r[0].Tipo | Should -BeNullOrEmpty
    }
    It 'ignora objetos sin Ejecutable (avisos de error)' {
        (Get-Nav @([pscustomobject]@{ Error = 'x' })).Count | Should -Be 0
    }
}

# =============================================================================
# Get-EstadoInsider: SOLO con claves de prueba en HKCU:\Software\ShareFix-Pruebas.
# Nunca se leen ni se escriben las claves reales de HKLM.
# =============================================================================
Describe 'Get-EstadoInsider' {
    BeforeAll {
        $script:RaizPruebas = 'HKCU:\Software\ShareFix-Pruebas'
        $script:ClaveIns = "$RaizPruebas\" + [guid]::NewGuid().ToString('N')
        if ($ClaveIns -notlike 'HKCU:\Software\ShareFix-Pruebas\*') { throw 'Clave de prueba inválida: se cancela todo.' }
        $script:SelfHost = "$ClaveIns\SelfHost"
        $script:Version  = "$ClaveIns\Version"
        function Set-Prueba {
            param([hashtable] $SelfHostValores = @{}, [hashtable] $VersionValores = @{})
            Remove-Item -LiteralPath $ClaveIns -Recurse -Force -ErrorAction SilentlyContinue
            New-Item -Path $SelfHost -Force | Out-Null
            New-Item -Path $Version -Force | Out-Null
            foreach ($k in $SelfHostValores.Keys) { New-ItemProperty -LiteralPath $SelfHost -Name $k -Value $SelfHostValores[$k] -Force | Out-Null }
            foreach ($k in $VersionValores.Keys)  { New-ItemProperty -LiteralPath $Version  -Name $k -Value $VersionValores[$k]  -Force | Out-Null }
        }
        function Get-Ins { Get-EstadoInsider -RutaSelfHost $SelfHost -RutaVersion $Version }
    }
    AfterAll {
        Remove-Item -LiteralPath $ClaveIns -Recurse -Force -ErrorAction SilentlyContinue
        $raiz = Get-Item -LiteralPath $RaizPruebas -ErrorAction SilentlyContinue
        if ($raiz -and $raiz.SubKeyCount -eq 0 -and $raiz.ValueCount -eq 0) { Remove-Item -LiteralPath $RaizPruebas -Force }
    }

    It 'Windows normal: no es Insider' {
        Set-Prueba -VersionValores @{ BuildBranch = 'ge_release' }
        $r = Get-Ins
        $r.EsInsider | Should -BeFalse; $r.Canal | Should -BeNullOrEmpty
    }
    It 'canal Beta inscripto: Insider con el canal en el mensaje' {
        Set-Prueba -SelfHostValores @{ BranchName = 'Beta'; EnablePreviewBuilds = 2 } -VersionValores @{ BuildBranch = 'ge_release' }
        $r = Get-Ins
        $r.EsInsider | Should -BeTrue; $r.Canal | Should -Be 'Beta'
        $r.Mensaje | Should -BeLike '*Insider (canal Beta)*problemas de captura*'
    }
    It 'compilación prerelease sin canal registrado: Insider' {
        Set-Prueba -VersionValores @{ BuildBranch = 'rs_prerelease' }
        (Get-Ins).EsInsider | Should -BeTrue
    }
    It 'salió del programa (EnablePreviewBuilds = 0) con compilación normal: no es Insider' {
        Set-Prueba -SelfHostValores @{ BranchName = 'Dev'; EnablePreviewBuilds = 0 } -VersionValores @{ BuildBranch = 'ge_release' }
        (Get-Ins).EsInsider | Should -BeFalse
    }
    It 'sin ninguna clave: no es Insider y no falla' {
        Remove-Item -LiteralPath $ClaveIns -Recurse -Force -ErrorAction SilentlyContinue
        (Get-Ins).EsInsider | Should -BeFalse
    }
}
