# =============================================================================
# Diagnostico.psm1 — Módulo de diagnóstico de ShareFix
# -----------------------------------------------------------------------------
# SOLO LECTURA: ninguna función de este archivo escribe en el registro, crea
# archivos ni cambia configuraciones. Solo junta información del sistema para:
#   - mostrarla en la ventana (botón "Diagnosticar"),
#   - armar la vista previa de cambios (valor actual vs. valor nuevo).
# Si una parte del diagnóstico falla, se informa el error de esa parte y el
# resto sigue funcionando (ver Invoke-SeccionSegura).
# =============================================================================


# -----------------------------------------------------------------------------
# Código C# para leer el estado HDR de cada monitor.
# POR QUÉ: Windows no expone el estado HDR con un comando de PowerShell. La
# forma documentada es la API DisplayConfig de user32.dll:
#   1. QueryDisplayConfig: lista los monitores activos.
#   2. DisplayConfigGetDeviceInfo (tipo 2): nombre del monitor.
#   3. DisplayConfigGetDeviceInfo (tipo 15, ADVANCED_COLOR_INFO_2): estado HDR
#      en Windows 11 24H2 o superior. Distingue HDR real de "color avanzado"
#      en monitores SDR (gestión automática de color).
#   4. Si el tipo 15 no existe (Windows más viejo), se usa el tipo 9
#      (ADVANCED_COLOR_INFO), donde "color avanzado activo" equivale a HDR.
# Se compila en el equipo con Add-Type (no se descarga nada). Solo LEE datos.
# -----------------------------------------------------------------------------
$script:CodigoPantallas = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace ShareFix
{
    public class MonitorHdr
    {
        public string Nombre;
        public bool? HdrSoportado;   // null = no se pudo leer
        public bool? HdrActivo;      // null = no se pudo leer
        public string Metodo;        // qué consulta de la API respondió
    }

    public static class Pantallas
    {
        const uint QDC_ONLY_ACTIVE_PATHS = 2;
        const uint TIPO_NOMBRE_MONITOR = 2;
        const uint TIPO_COLOR_AVANZADO = 9;
        const uint TIPO_COLOR_AVANZADO_2 = 15;
        const uint MODO_COLOR_HDR = 2;
        const int TAMANO_MODO = 64;  // sizeof(DISPLAYCONFIG_MODE_INFO)

        [StructLayout(LayoutKind.Sequential)]
        struct LUID { public uint LowPart; public int HighPart; }

        [StructLayout(LayoutKind.Sequential)]
        struct PATH_SOURCE_INFO { public LUID adapterId; public uint id; public uint modeInfoIdx; public uint statusFlags; }

        [StructLayout(LayoutKind.Sequential)]
        struct PATH_TARGET_INFO
        {
            public LUID adapterId; public uint id; public uint modeInfoIdx;
            public uint outputTechnology; public uint rotation; public uint scaling;
            public uint refreshNumerator; public uint refreshDenominator;
            public uint scanLineOrdering; public int targetAvailable; public uint statusFlags;
        }

        [StructLayout(LayoutKind.Sequential)]
        struct PATH_INFO { public PATH_SOURCE_INFO sourceInfo; public PATH_TARGET_INFO targetInfo; public uint flags; }

        [StructLayout(LayoutKind.Sequential)]
        struct HEADER { public uint type; public uint size; public LUID adapterId; public uint id; }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct TARGET_NAME
        {
            public HEADER header; public uint flags; public uint outputTechnology;
            public ushort edidManufactureId; public ushort edidProductCodeId; public uint connectorInstance;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string monitorFriendlyDeviceName;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string monitorDevicePath;
        }

        [StructLayout(LayoutKind.Sequential)]
        struct COLOR_INFO { public HEADER header; public uint value; public uint colorEncoding; public uint bitsPerColorChannel; }

        [StructLayout(LayoutKind.Sequential)]
        struct COLOR_INFO_2 { public HEADER header; public uint value; public uint colorEncoding; public uint bitsPerColorChannel; public uint activeColorMode; }

        [DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(uint flags, out uint numPaths, out uint numModes);
        [DllImport("user32.dll")] static extern int QueryDisplayConfig(uint flags, ref uint numPaths, [Out] PATH_INFO[] paths, ref uint numModes, IntPtr modes, IntPtr topologyId);
        [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(ref TARGET_NAME info);
        [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(ref COLOR_INFO info);
        [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(ref COLOR_INFO_2 info);

        static HEADER Cabecera(uint tipo, Type estructura, LUID adaptador, uint id)
        {
            HEADER h = new HEADER();
            h.type = tipo;
            h.size = (uint)Marshal.SizeOf(estructura);
            h.adapterId = adaptador;
            h.id = id;
            return h;
        }

        public static List<MonitorHdr> Leer()
        {
            uint numPaths, numModes;
            int err = GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, out numPaths, out numModes);
            if (err != 0) throw new System.ComponentModel.Win32Exception(err);

            PATH_INFO[] paths = new PATH_INFO[numPaths];
            IntPtr modes = Marshal.AllocHGlobal((int)(numModes * TAMANO_MODO));
            try { err = QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, ref numPaths, paths, ref numModes, modes, IntPtr.Zero); }
            finally { Marshal.FreeHGlobal(modes); }
            if (err != 0) throw new System.ComponentModel.Win32Exception(err);

            List<MonitorHdr> lista = new List<MonitorHdr>();
            for (int i = 0; i < numPaths; i++)
            {
                LUID adaptador = paths[i].targetInfo.adapterId;
                uint idMonitor = paths[i].targetInfo.id;
                MonitorHdr m = new MonitorHdr();

                // Nombre del monitor (si no se puede leer, "Monitor N").
                TARGET_NAME nombre = new TARGET_NAME();
                nombre.header = Cabecera(TIPO_NOMBRE_MONITOR, typeof(TARGET_NAME), adaptador, idMonitor);
                if (DisplayConfigGetDeviceInfo(ref nombre) == 0 && !String.IsNullOrEmpty(nombre.monitorFriendlyDeviceName))
                    m.Nombre = nombre.monitorFriendlyDeviceName;
                else
                    m.Nombre = "Monitor " + (i + 1);

                // Primero la consulta nueva (Windows 11 24H2+).
                COLOR_INFO_2 c2 = new COLOR_INFO_2();
                c2.header = Cabecera(TIPO_COLOR_AVANZADO_2, typeof(COLOR_INFO_2), adaptador, idMonitor);
                if (DisplayConfigGetDeviceInfo(ref c2) == 0)
                {
                    m.HdrSoportado = (c2.value & 0x10) != 0;   // bit 4: highDynamicRangeSupported
                    m.HdrActivo = c2.activeColorMode == MODO_COLOR_HDR;
                    m.Metodo = "ADVANCED_COLOR_INFO_2";
                }
                else
                {
                    // Consulta clásica (Windows 10 y Windows 11 anteriores a 24H2).
                    COLOR_INFO c1 = new COLOR_INFO();
                    c1.header = Cabecera(TIPO_COLOR_AVANZADO, typeof(COLOR_INFO), adaptador, idMonitor);
                    if (DisplayConfigGetDeviceInfo(ref c1) == 0)
                    {
                        m.HdrSoportado = (c1.value & 0x1) != 0;  // bit 0: advancedColorSupported
                        m.HdrActivo = (c1.value & 0x2) != 0;     // bit 1: advancedColorEnabled
                        m.Metodo = "ADVANCED_COLOR_INFO";
                    }
                    else
                    {
                        m.Metodo = "error";  // HdrSoportado y HdrActivo quedan en null
                    }
                }
                lista.Add(m);
            }
            return lista;
        }
    }
}
'@


# =============================================================================
# Funciones auxiliares (internas, no se exportan)
# =============================================================================

function Get-ValorRegistro {
    <#
    .SYNOPSIS
    Lee un valor del registro y devuelve $null si la clave o el valor no existen.
    .DESCRIPTION
    Función interna. Usa Get-Item + GetValue para no generar errores cuando
    algo no existe (eso es normal, por ejemplo con OverlayTestMode).
    Solo lee: no crea ni modifica claves.
    .PARAMETER Ruta
    Ruta de la clave en formato PowerShell, por ejemplo 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm'.
    .PARAMETER Nombre
    Nombre del valor. Vacío ('') lee el valor "(Predeterminado)" de la clave.
    .EXAMPLE
    Get-ValorRegistro -Ruta 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' -Nombre 'OverlayTestMode'
    #>
    param(
        [Parameter(Mandatory)] [string] $Ruta,
        [string] $Nombre = ''
    )
    $clave = Get-Item -LiteralPath $Ruta -ErrorAction SilentlyContinue
    if ($null -eq $clave) { return $null }
    return $clave.GetValue($Nombre, $null)
}

function Invoke-SeccionSegura {
    <#
    .SYNOPSIS
    Ejecuta una parte del diagnóstico y, si falla, devuelve un aviso en vez de cortar todo.
    .DESCRIPTION
    Función interna. POR QUÉ: si falla la lectura de, por ejemplo, las GPUs,
    el usuario igual tiene que ver el resto del diagnóstico. El error se
    devuelve como un objeto con la propiedad "Error".
    .PARAMETER Nombre
    Qué se intentaba leer (se usa en el mensaje de error).
    .PARAMETER Bloque
    El código a ejecutar.
    .EXAMPLE
    Invoke-SeccionSegura -Nombre 'las GPUs' -Bloque { Get-InfoGpu }
    #>
    param(
        [Parameter(Mandatory)] [string] $Nombre,
        [Parameter(Mandatory)] [scriptblock] $Bloque
    )
    # 'Stop' convierte los errores comunes en excepciones, para poder atraparlos.
    $ErrorActionPreference = 'Stop'
    try {
        & $Bloque
    } catch {
        [pscustomobject]@{ Error = "No se pudo leer $($Nombre): $($_.Exception.Message)" }
    }
}

function ConvertTo-VersionSegura {
    <#
    .SYNOPSIS
    Convierte un texto como "1.0.9168" en versión, o devuelve 0.0 si no se puede.
    .DESCRIPTION
    Función interna. Se usa para ordenar las carpetas app-x.y.z de Discord y
    quedarse con la más nueva, sin fallar si alguna carpeta tiene otro nombre.
    .PARAMETER Texto
    El texto con la versión.
    .EXAMPLE
    ConvertTo-VersionSegura '1.0.9168'
    #>
    param([string] $Texto)
    try { return [version]$Texto } catch { return [version]'0.0' }
}

function Get-RutaExeDeComando {
    <#
    .SYNOPSIS
    Extrae la ruta del .exe de una línea de comando del registro.
    .DESCRIPTION
    Función interna. Los navegadores guardan su comando de apertura como
    "C:\...\chrome.exe" o C:\...\firefox.exe -osint -url "%1". Esta función
    se queda solo con la ruta del ejecutable y expande variables como %ProgramFiles%.
    .PARAMETER Comando
    El texto del comando tal como está en el registro.
    .EXAMPLE
    Get-RutaExeDeComando '"C:\Program Files\Google\Chrome\Application\chrome.exe"'
    #>
    param([string] $Comando)
    if ([string]::IsNullOrWhiteSpace($Comando)) { return $null }
    $c = [Environment]::ExpandEnvironmentVariables($Comando.Trim())
    if ($c.StartsWith('"')) {
        $fin = $c.IndexOf('"', 1)
        if ($fin -gt 1) { return $c.Substring(1, $fin - 1) }
    }
    $i = $c.IndexOf('.exe', [StringComparison]::OrdinalIgnoreCase)
    if ($i -gt 0) { return $c.Substring(0, $i + 4) }
    return $c
}


# =============================================================================
# Funciones públicas de diagnóstico
# =============================================================================

function Get-InfoSistema {
    <#
    .SYNOPSIS
    Devuelve el nombre, la versión y la compilación de Windows.
    .DESCRIPTION
    Lee:
      - Win32_OperatingSystem (Caption, OSArchitecture): nombre correcto del sistema.
      - HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion: DisplayVersion
        (o ReleaseId en Windows 10 viejos), CurrentBuild y UBR.
    No usa ProductName del registro porque en Windows 11 sigue diciendo "Windows 10".
    Windows 11 se reconoce por compilación 22000 o mayor.
    .EXAMPLE
    Get-InfoSistema
    #>
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
    $rutaCv = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'

    $version = Get-ValorRegistro -Ruta $rutaCv -Nombre 'DisplayVersion'
    if (-not $version) { $version = Get-ValorRegistro -Ruta $rutaCv -Nombre 'ReleaseId' }
    $build = Get-ValorRegistro -Ruta $rutaCv -Nombre 'CurrentBuild'
    $ubr   = Get-ValorRegistro -Ruta $rutaCv -Nombre 'UBR'
    $compilacion = if ($null -ne $ubr) { "$build.$ubr" } else { "$build" }

    [pscustomobject]@{
        Nombre       = $os.Caption
        Version      = $version
        Compilacion  = $compilacion
        EsWindows11  = ([int]$build -ge 22000)
        Arquitectura = $os.OSArchitecture
    }
}

function Get-InfoGpu {
    <#
    .SYNOPSIS
    Lista las placas de video con fabricante y versión del driver.
    .DESCRIPTION
    Lee Win32_VideoController (Name, DriverVersion, PNPDeviceID).
      - Fabricante: sale del código VEN_xxxx del PNPDeviceID
        (10DE = NVIDIA, 1002 = AMD, 8086 = Intel).
      - EsFisica: el dispositivo está en el bus PCI. Los adaptadores virtuales
        (monitores virtuales, escritorio remoto) no lo están.
      - SinDriverFabricante: Windows está usando su driver genérico
        ("Microsoft Basic Display Adapter").
      - EsHibrido: hay 2 o más GPUs físicas (caso típico de notebooks con
        Intel/AMD integrada + NVIDIA/AMD dedicada, donde aparece la pantalla negra).
    La versión del driver se muestra tal cual la informa Windows.
    .EXAMPLE
    (Get-InfoGpu).Gpus | Format-Table Nombre, Fabricante, VersionDriver
    #>
    $fabricantes = @{ 'VEN_10DE' = 'NVIDIA'; 'VEN_1002' = 'AMD'; 'VEN_8086' = 'Intel'; 'VEN_1414' = 'Microsoft' }

    $gpus = foreach ($c in Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop) {
        $pnp = [string]$c.PNPDeviceID
        $fabricante = 'Desconocido'
        if ($pnp -match 'VEN_([0-9A-F]{4})') {
            $codigo = 'VEN_' + $Matches[1].ToUpper()
            $fabricante = if ($fabricantes.ContainsKey($codigo)) { $fabricantes[$codigo] } else { $codigo }
        } elseif ($c.AdapterCompatibility) {
            $fabricante = [string]$c.AdapterCompatibility
        }

        [pscustomobject]@{
            Nombre              = $c.Name
            Fabricante          = $fabricante
            VersionDriver       = $c.DriverVersion
            EsFisica            = ($pnp -like 'PCI\*')
            SinDriverFabricante = ($c.Name -like '*Basic Display*')
            PnpDeviceId         = $pnp
        }
    }

    $fisicas = @($gpus | Where-Object { $_.EsFisica })
    [pscustomobject]@{
        Gpus              = @($gpus)
        CantidadFisicas   = $fisicas.Count
        EsHibrido         = ($fisicas.Count -ge 2)
        NotaVersionDriver = 'La versión del driver está en el formato de Windows (por ejemplo 32.0.15.6094). Puede no coincidir con el número que muestra el fabricante (NVIDIA, AMD o Intel).'
    }
}

function Get-InfoHdr {
    <#
    .SYNOPSIS
    Informa si cada monitor soporta HDR y si lo tiene activo.
    .DESCRIPTION
    Usa la API DisplayConfig de Windows (ver el bloque C# al inicio del archivo).
    Solo lee: ShareFix nunca activa ni desactiva el HDR, solo avisa.
    Si la API falla por cualquier motivo, devuelve "No se pudo detectar el HDR"
    y el resto del diagnóstico sigue normalmente.
    .EXAMPLE
    (Get-InfoHdr).Monitores | Format-Table Monitor, Estado
    #>
    try {
        # Se compila una sola vez por sesión.
        if (-not ('ShareFix.Pantallas' -as [type])) {
            Add-Type -TypeDefinition $script:CodigoPantallas -Language CSharp -ErrorAction Stop
        }
        $monitores = foreach ($m in [ShareFix.Pantallas]::Leer()) {
            $estado = if ($null -eq $m.HdrActivo) { 'No se pudo detectar el HDR' }
                      elseif ($m.HdrActivo)       { 'HDR activo' }
                      else                        { 'HDR inactivo' }
            [pscustomobject]@{
                Monitor      = $m.Nombre
                HdrSoportado = $m.HdrSoportado
                HdrActivo    = $m.HdrActivo
                Estado       = $estado
            }
        }
        $monitores = @($monitores)
        $hayActivo = (@($monitores | Where-Object { $_.HdrActivo -eq $true }).Count -gt 0)
        [pscustomobject]@{
            Detectado    = $true
            Monitores    = $monitores
            HayHdrActivo = $hayActivo
            Mensaje      = if ($hayActivo) { 'Hay al menos un monitor con HDR activo.' } else { 'Ningún monitor tiene HDR activo.' }
            Detalle      = $null
        }
    } catch {
        [pscustomobject]@{
            Detectado    = $false
            Monitores    = @()
            HayHdrActivo = $null
            Mensaje      = 'No se pudo detectar el HDR'
            Detalle      = $_.Exception.Message
        }
    }
}

function Get-EstadoMpo {
    <#
    .SYNOPSIS
    Informa si MPO (Multiplane Overlay) fue desactivado por registro.
    .DESCRIPTION
    Lee HKLM\SOFTWARE\Microsoft\Windows\Dwm, valor OverlayTestMode:
      - No existe -> "MPO no desactivado por registro" (es lo normal).
        No se afirma que MPO esté activo: eso depende también del hardware y el driver.
      - 5         -> "MPO desactivado por registro".
      - Otro      -> se informa el valor tal cual.
    .PARAMETER RutaDwm
    Clave a leer. Por defecto la real; las pruebas pueden pasar otra.
    .EXAMPLE
    Get-EstadoMpo
    #>
    param([string] $RutaDwm = 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm')

    $valor = Get-ValorRegistro -Ruta $RutaDwm -Nombre 'OverlayTestMode'
    if ($null -eq $valor) {
        $estado = 'NoDesactivado'; $mensaje = 'MPO no desactivado por registro'
    } elseif ($valor -eq 5) {
        $estado = 'Desactivado';   $mensaje = 'MPO desactivado por registro (OverlayTestMode = 5)'
    } else {
        $estado = 'ValorNoEstandar'; $mensaje = "OverlayTestMode tiene un valor no estándar: $valor"
    }

    [pscustomobject]@{
        Clave       = $RutaDwm
        NombreValor = 'OverlayTestMode'
        ValorActual = $valor
        Estado      = $estado
        Mensaje     = $mensaje
    }
}

function Get-EstadoProgramacionGpu {
    <#
    .SYNOPSIS
    Informa el estado de HAGS (programación de GPU acelerada por hardware).
    .DESCRIPTION
    Lee HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers, valor HwSchMode:
      - 2         -> activado.
      - 1         -> desactivado.
      - No existe -> no configurado (Windows usa su valor por defecto).
    Es solo informativo: ShareFix no cambia HAGS.
    .PARAMETER RutaGraphicsDrivers
    Clave a leer. Por defecto la real; las pruebas pueden pasar otra.
    .EXAMPLE
    Get-EstadoProgramacionGpu
    #>
    param([string] $RutaGraphicsDrivers = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers')

    $valor = Get-ValorRegistro -Ruta $RutaGraphicsDrivers -Nombre 'HwSchMode'
    $mensaje = if ($null -eq $valor) { 'HAGS no configurado en el registro (Windows usa su valor por defecto)' }
               elseif ($valor -eq 2) { 'HAGS activado' }
               elseif ($valor -eq 1) { 'HAGS desactivado' }
               else                  { "HwSchMode tiene un valor no estándar: $valor" }

    [pscustomobject]@{
        Clave       = $RutaGraphicsDrivers
        NombreValor = 'HwSchMode'
        ValorActual = $valor
        Mensaje     = $mensaje
    }
}

function Get-NavegadorInstalado {
    <#
    .SYNOPSIS
    Lista los navegadores registrados en Windows y la ruta de su .exe.
    .DESCRIPTION
    Lee las claves donde cada navegador se registra en Windows:
      - HKLM\SOFTWARE\Clients\StartMenuInternet
      - HKLM\SOFTWARE\WOW6432Node\Clients\StartMenuInternet (navegadores de 32 bits)
      - HKCU\SOFTWARE\Clients\StartMenuInternet (instalados solo para el usuario)
    De cada uno toma el nombre (valor predeterminado de la subclave) y la ruta del
    .exe (subclave shell\open\command). Quita duplicados e Internet Explorer.
    La ruta del .exe se usa después para la preferencia de GPU.
    .EXAMPLE
    Get-NavegadorInstalado | Format-Table Nombre, Ejecutable, Existe
    #>
    $raices = @(
        'HKLM:\SOFTWARE\Clients\StartMenuInternet',
        'HKLM:\SOFTWARE\WOW6432Node\Clients\StartMenuInternet',
        'HKCU:\SOFTWARE\Clients\StartMenuInternet'
    )
    $vistos = @{}

    foreach ($raiz in $raices) {
        foreach ($sub in Get-ChildItem -LiteralPath $raiz -ErrorAction SilentlyContinue) {
            $comando = Get-ValorRegistro -Ruta "$($sub.PSPath)\shell\open\command"
            $exe = Get-RutaExeDeComando $comando
            if (-not $exe) { continue }
            if ((Split-Path -Leaf $exe) -ieq 'iexplore.exe') { continue }

            $clave = $exe.ToLowerInvariant()
            if ($vistos.ContainsKey($clave)) { continue }
            $vistos[$clave] = $true

            $nombre = $sub.GetValue('', $null)
            if (-not $nombre) { $nombre = $sub.PSChildName }

            [pscustomobject]@{
                Nombre     = $nombre
                Ejecutable = $exe
                Existe     = (Test-Path -LiteralPath $exe)
                Origen     = $raiz
            }
        }
    }
}

function Get-DiscordInstalado {
    <#
    .SYNOPSIS
    Lista las versiones de Discord instaladas (Stable, PTB, Canary).
    .DESCRIPTION
    Busca en %LOCALAPPDATA%\Discord, DiscordPTB y DiscordCanary la carpeta
    app-x.y.z más nueva y arma la ruta del .exe.
    La versión se confirma con HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\<variante>,
    valor DisplayVersion.
    AVISO: Discord cambia la carpeta app-x.y.z en cada actualización.
    .EXAMPLE
    Get-DiscordInstalado | Format-Table Nombre, Version, Ejecutable
    #>
    $variantes = @(
        @{ Nombre = 'Discord';        Carpeta = 'Discord';       Exe = 'Discord.exe' },
        @{ Nombre = 'Discord PTB';    Carpeta = 'DiscordPTB';    Exe = 'DiscordPTB.exe' },
        @{ Nombre = 'Discord Canary'; Carpeta = 'DiscordCanary'; Exe = 'DiscordCanary.exe' }
    )

    foreach ($v in $variantes) {
        $base = Join-Path $env:LOCALAPPDATA $v.Carpeta
        if (-not (Test-Path -LiteralPath $base)) { continue }

        $app = Get-ChildItem -LiteralPath $base -Directory -Filter 'app-*' -ErrorAction SilentlyContinue |
            Sort-Object { ConvertTo-VersionSegura ($_.Name -replace '^app-', '') } -Descending |
            Select-Object -First 1
        if ($null -eq $app) { continue }

        $exe = Join-Path $app.FullName $v.Exe
        $versionCarpeta  = $app.Name -replace '^app-', ''
        $versionRegistro = Get-ValorRegistro -Ruta "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\$($v.Carpeta)" -Nombre 'DisplayVersion'

        [pscustomobject]@{
            Nombre          = $v.Nombre
            Version         = if ($versionRegistro) { $versionRegistro } else { $versionCarpeta }
            VersionCarpeta  = $versionCarpeta
            VersionRegistro = $versionRegistro
            Ejecutable      = $exe
            Existe          = (Test-Path -LiteralPath $exe)
            CarpetaBase     = $base
        }
    }
}

function Get-DiscordAbierto {
    <#
    .SYNOPSIS
    Informa si Discord está abierto.
    .DESCRIPTION
    Busca los procesos Discord, DiscordPTB y DiscordCanary con Get-Process.
    POR QUÉ: los cambios de GPU se aplican recién al volver a abrir Discord,
    así que la app avisa que hay que cerrarlo. No cierra nada.
    .EXAMPLE
    Get-DiscordAbierto
    #>
    $procesos = @(Get-Process -Name 'Discord', 'DiscordPTB', 'DiscordCanary' -ErrorAction SilentlyContinue |
        Select-Object -ExpandProperty ProcessName -Unique)

    [pscustomobject]@{
        Abierto  = ($procesos.Count -gt 0)
        Procesos = $procesos
        Mensaje  = if ($procesos.Count -gt 0) { 'Discord está abierto: cerralo por completo (también desde la bandeja) y volvé a abrirlo después de aplicar cambios.' }
                   else { 'Discord no está abierto.' }
    }
}

function Get-AceleracionDiscord {
    <#
    .SYNOPSIS
    Informa si la aceleración por hardware de Discord está encendida o apagada.
    .DESCRIPTION
    Lee SOLO el valor "enableHardwareAcceleration" de %APPDATA%\<variante>\settings.json
    (discord, discordptb, discordcanary). No modifica el archivo.
    POR QUÉ: con la aceleración de Discord APAGADA, Discord no puede capturar lo
    que el navegador dibuja con la GPU (aceleración del navegador encendida) y la
    transmisión sale negra. Es la causa más común del problema.
    Si el valor no está en el archivo, Discord usa su valor por defecto: encendida.
    PRIVACIDAD: solo se abre settings.json (preferencias de la ventana y de la
    app). Nunca se leen "Local Storage", "leveldb" ni "Cookies", que pueden
    tener datos de la cuenta.
    .PARAMETER CarpetaAppData
    Carpeta donde buscar las variantes. Por defecto %APPDATA%; las pruebas pasan otra.
    .EXAMPLE
    Get-AceleracionDiscord | Format-Table Nombre, Estado
    #>
    param([string] $CarpetaAppData = $env:APPDATA)

    $variantes = @(
        @{ Nombre = 'Discord';        Carpeta = 'discord' },
        @{ Nombre = 'Discord PTB';    Carpeta = 'discordptb' },
        @{ Nombre = 'Discord Canary'; Carpeta = 'discordcanary' }
    )

    foreach ($v in $variantes) {
        $archivo = Join-Path (Join-Path $CarpetaAppData $v.Carpeta) 'settings.json'
        # Si la variante nunca se abrió, no hay archivo: no se informa nada de ella.
        if (-not (Test-Path -LiteralPath $archivo -PathType Leaf)) { continue }

        $estado = 'NoSePudoLeer'
        $encendida = $null
        try {
            $config = Get-Content -LiteralPath $archivo -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
            # Archivo vacío o que no es un objeto JSON: no se puede saber, no se asume nada.
            if ($config -isnot [System.Management.Automation.PSCustomObject]) { throw 'settings.json no es un objeto JSON' }
            $prop = $config.PSObject.Properties['enableHardwareAcceleration']
            if ($null -eq $prop)          { $estado = 'PorDefecto'; $encendida = $true }
            elseif ($prop.Value -is [bool]) {
                $encendida = $prop.Value
                $estado = if ($encendida) { 'Encendida' } else { 'Apagada' }
            }
            # Cualquier otro tipo de valor queda como 'NoSePudoLeer'.
        } catch {
            $estado = 'NoSePudoLeer'
        }

        $mensaje = switch ($estado) {
            'Encendida'    { "$($v.Nombre): aceleración por hardware encendida." }
            'PorDefecto'   { "$($v.Nombre): aceleración por hardware encendida (valor por defecto)." }
            'Apagada'      { "$($v.Nombre): la aceleración por hardware está APAGADA. Es la causa más común de la pantalla negra al compartir el navegador (ver ""Qué hacer"")." }
            default        { "$($v.Nombre): no se pudo leer si la aceleración por hardware está encendida (revisala a mano, ver ""Qué hacer"")." }
        }

        [pscustomobject]@{
            Nombre    = $v.Nombre
            Archivo   = $archivo
            Estado    = $estado
            Encendida = $encendida
            Mensaje   = $mensaje
        }
    }
}

# -----------------------------------------------------------------------------
# Tabla de navegadores conocidos y dónde guarda cada uno la aceleración por hardware.
# POR QUÉ una tabla: cada navegador guarda su configuración en otra carpeta.
# Se busca por nombre del .exe y una parte de su ruta (Pista); gana la PRIMERA
# coincidencia (por eso Mullvad, que puede usar firefox.exe, va antes que Firefox).
#   - Chromium: archivo "Local State" de la carpeta de datos (uno para todos los
#     perfiles). Solo se toma hardware_acceleration_mode.enabled.
#   - Firefox: profiles.ini indica el perfil predeterminado; de su prefs.js solo
#     se toma la línea layers.acceleration.disabled.
# Base: 'LocalAppData' (%LOCALAPPDATA%) o 'AppData' (%APPDATA%).
# Verificado = $false: la ruta no se comprobó en un equipo real (si no existe,
# el resultado es "No se pudo verificar", nunca un dato inventado).
# -----------------------------------------------------------------------------
$script:TablaNavegadores = @(
    @{ Nombre = 'Google Chrome';   Familia = 'Chromium'; Exe = 'chrome.exe';         Pista = '\Google\Chrome\';            Base = 'LocalAppData'; Carpeta = 'Google\Chrome\User Data';           Verificado = $true }
    @{ Nombre = 'Microsoft Edge';  Familia = 'Chromium'; Exe = 'msedge.exe';         Pista = '\Microsoft\Edge\';           Base = 'LocalAppData'; Carpeta = 'Microsoft\Edge\User Data';          Verificado = $true }
    @{ Nombre = 'Brave';           Familia = 'Chromium'; Exe = 'brave.exe';          Pista = '\BraveSoftware\Brave-Browser\'; Base = 'LocalAppData'; Carpeta = 'BraveSoftware\Brave-Browser\User Data'; Verificado = $true }
    @{ Nombre = 'Vivaldi';         Familia = 'Chromium'; Exe = 'vivaldi.exe';        Pista = '\Vivaldi\';                  Base = 'LocalAppData'; Carpeta = 'Vivaldi\User Data';                 Verificado = $false }
    @{ Nombre = 'Comet';           Familia = 'Chromium'; Exe = 'comet.exe';          Pista = '';                           Base = 'LocalAppData'; Carpeta = 'Perplexity\Comet\User Data';        Verificado = $false }
    @{ Nombre = 'Opera GX';        Familia = 'Chromium'; Exe = 'launcher.exe';       Pista = '\Opera GX\';                 Base = 'AppData';      Carpeta = 'Opera Software\Opera GX Stable';    Verificado = $false }
    @{ Nombre = 'Opera GX';        Familia = 'Chromium'; Exe = 'opera.exe';          Pista = '\Opera GX\';                 Base = 'AppData';      Carpeta = 'Opera Software\Opera GX Stable';    Verificado = $false }
    @{ Nombre = 'Opera';           Familia = 'Chromium'; Exe = 'launcher.exe';       Pista = '\Opera\';                    Base = 'AppData';      Carpeta = 'Opera Software\Opera Stable';       Verificado = $false }
    @{ Nombre = 'Opera';           Familia = 'Chromium'; Exe = 'opera.exe';          Pista = '\Opera\';                    Base = 'AppData';      Carpeta = 'Opera Software\Opera Stable';       Verificado = $false }
    @{ Nombre = 'Mullvad Browser'; Familia = 'Firefox';  Exe = 'mullvadbrowser.exe'; Pista = '';                           Base = 'AppData';      Carpeta = 'Mullvad\MullvadBrowser';            Verificado = $false }
    @{ Nombre = 'Mullvad Browser'; Familia = 'Firefox';  Exe = 'firefox.exe';        Pista = '\Mullvad';                   Base = 'AppData';      Carpeta = 'Mullvad\MullvadBrowser';            Verificado = $false }
    @{ Nombre = 'Firefox';         Familia = 'Firefox';  Exe = 'firefox.exe';        Pista = '';                           Base = 'AppData';      Carpeta = 'Mozilla\Firefox';                   Verificado = $true }
    @{ Nombre = 'LibreWolf';       Familia = 'Firefox';  Exe = 'librewolf.exe';      Pista = '';                           Base = 'AppData';      Carpeta = 'librewolf';                         Verificado = $false }
    @{ Nombre = 'Waterfox';        Familia = 'Firefox';  Exe = 'waterfox.exe';       Pista = '';                           Base = 'AppData';      Carpeta = 'Waterfox';                          Verificado = $false }
    @{ Nombre = 'Floorp';          Familia = 'Firefox';  Exe = 'floorp.exe';         Pista = '';                           Base = 'AppData';      Carpeta = 'Floorp';                            Verificado = $false }
)

function Find-EntradaNavegador {
    <#
    .SYNOPSIS
    Busca en la tabla de navegadores conocidos la entrada que corresponde a un .exe.
    .DESCRIPTION
    Función interna. Compara el nombre del .exe y, si la entrada tiene Pista,
    que la ruta la contenga (sin distinguir mayúsculas). Devuelve $null si el
    navegador no está en la tabla.
    .PARAMETER Ejecutable
    Ruta completa del .exe del navegador.
    .EXAMPLE
    Find-EntradaNavegador 'C:\Program Files\Google\Chrome\Application\chrome.exe'
    #>
    param([string] $Ejecutable)
    if ([string]::IsNullOrWhiteSpace($Ejecutable)) { return $null }
    $hoja = Split-Path -Leaf $Ejecutable
    foreach ($e in $script:TablaNavegadores) {
        if ($hoja -ine $e.Exe) { continue }
        if ($e.Pista -and $Ejecutable.IndexOf($e.Pista, [StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
        return $e
    }
    return $null
}

function Get-EstadoAceleracionChromium {
    <#
    .SYNOPSIS
    Lee hardware_acceleration_mode.enabled del archivo "Local State" de un navegador Chromium.
    .DESCRIPTION
    Función interna. Devuelve @{ Estado; Encendida; Archivo }.
    PRIVACIDAD: "Local State" también tiene datos sensibles (por ejemplo la clave
    de cifrado del navegador y datos de la cuenta). El archivo se interpreta en
    memoria, se toma SOLO ese valor y el resto se descarta: no se devuelve, no se
    muestra, no se guarda en el log ni en ningún archivo. No modifica el archivo.
    Si la clave no existe, Chromium usa su valor por defecto: encendida.
    .PARAMETER CarpetaDatos
    Carpeta que contiene "Local State" (por ejemplo ...\Google\Chrome\User Data).
    .EXAMPLE
    Get-EstadoAceleracionChromium "$env:LOCALAPPDATA\Google\Chrome\User Data"
    #>
    param([string] $CarpetaDatos)
    $archivo = Join-Path $CarpetaDatos 'Local State'
    if (-not (Test-Path -LiteralPath $archivo -PathType Leaf)) {
        return @{ Estado = 'NoSePudoVerificar'; Encendida = $null; Archivo = $null }
    }
    $estado = 'NoSePudoVerificar'; $encendida = $null
    try {
        $config = Get-Content -LiteralPath $archivo -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($config -isnot [System.Management.Automation.PSCustomObject]) { throw 'Local State no es un objeto JSON' }
        $modo = $config.PSObject.Properties['hardware_acceleration_mode']
        if ($null -eq $modo) { $estado = 'PorDefecto'; $encendida = $true }
        elseif ($modo.Value -is [System.Management.Automation.PSCustomObject]) {
            $valor = $modo.Value.PSObject.Properties['enabled']
            if ($null -eq $valor) { $estado = 'PorDefecto'; $encendida = $true }
            elseif ($valor.Value -is [bool]) {
                $encendida = $valor.Value
                $estado = if ($encendida) { 'Encendida' } else { 'Apagada' }
            }
        }
        # Cualquier otra forma queda como 'NoSePudoVerificar'.
    } catch {
        $estado = 'NoSePudoVerificar'; $encendida = $null
    } finally {
        $config = $null   # se descarta todo el contenido del archivo
    }
    return @{ Estado = $estado; Encendida = $encendida; Archivo = $archivo }
}

function Get-PerfilFirefox {
    <#
    .SYNOPSIS
    Devuelve la carpeta del perfil predeterminado de un navegador de la familia Firefox.
    .DESCRIPTION
    Función interna. Lee profiles.ini (formato INI, solo lectura) en este orden:
      1. La primera sección [Install...] con "Default=" (perfil de esa instalación,
         el que usan las versiones nuevas de Firefox).
      2. La sección [Profile...] con "Default=1".
      3. Si hay un solo perfil, ese.
    Las rutas relativas (IsRelative=1) se resuelven desde la carpeta de profiles.ini.
    Devuelve $null si no se puede decidir.
    .PARAMETER CarpetaRaiz
    Carpeta que contiene profiles.ini (por ejemplo %APPDATA%\Mozilla\Firefox).
    .EXAMPLE
    Get-PerfilFirefox "$env:APPDATA\Mozilla\Firefox"
    #>
    param([string] $CarpetaRaiz)
    $ini = Join-Path $CarpetaRaiz 'profiles.ini'
    if (-not (Test-Path -LiteralPath $ini -PathType Leaf)) { return $null }

    # Lectura simple de INI: lista de secciones con sus pares clave=valor.
    $secciones = New-Object System.Collections.Generic.List[object]
    $actual = $null
    foreach ($linea in Get-Content -LiteralPath $ini -Encoding UTF8 -ErrorAction Stop) {
        $l = $linea.Trim()
        if ($l -match '^\[(.+)\]$') { $actual = @{ Nombre = $Matches[1]; Valores = @{} }; $secciones.Add($actual); continue }
        if ($actual -and $l -match '^([^=;#]+)=(.*)$') { $actual.Valores[$Matches[1].Trim()] = $Matches[2].Trim() }
    }

    $perfiles = @($secciones | Where-Object { $_.Nombre -like 'Profile*' -and $_.Valores['Path'] })
    $ruta = $null; $relativa = $true
    $install = $secciones | Where-Object { $_.Nombre -like 'Install*' -and $_.Valores['Default'] } | Select-Object -First 1
    if ($install) {
        $ruta = $install.Valores['Default']
        # La sección Install no dice si es relativa: se toma lo que diga el [Profile] con esa ruta.
        $p = $perfiles | Where-Object { $_.Valores['Path'] -eq $ruta } | Select-Object -First 1
        if ($p) { $relativa = ($p.Valores['IsRelative'] -ne '0') }
    } else {
        $p = $perfiles | Where-Object { $_.Valores['Default'] -eq '1' } | Select-Object -First 1
        if (-not $p -and $perfiles.Count -eq 1) { $p = $perfiles[0] }
        if ($p) { $ruta = $p.Valores['Path']; $relativa = ($p.Valores['IsRelative'] -ne '0') }
    }
    if (-not $ruta) { return $null }
    $ruta = $ruta.Replace('/', '\')
    if ($relativa) { return (Join-Path $CarpetaRaiz $ruta) }
    return $ruta
}

function Get-EstadoAceleracionFirefox {
    <#
    .SYNOPSIS
    Lee layers.acceleration.disabled del prefs.js del perfil predeterminado (familia Firefox).
    .DESCRIPTION
    Función interna. Devuelve @{ Estado; Encendida; Archivo }.
    PRIVACIDAD: prefs.js se lee línea por línea y solo se mira la línea
    user_pref("layers.acceleration.disabled", ...). Las demás líneas no se
    guardan ni se muestran. No modifica el archivo.
    Si la preferencia no está, Firefox usa su valor por defecto: aceleración encendida.
    layers.acceleration.disabled = true significa aceleración APAGADA.
    .PARAMETER CarpetaRaiz
    Carpeta que contiene profiles.ini.
    .EXAMPLE
    Get-EstadoAceleracionFirefox "$env:APPDATA\Mozilla\Firefox"
    #>
    param([string] $CarpetaRaiz)
    $sinDato = @{ Estado = 'NoSePudoVerificar'; Encendida = $null; Archivo = $null }
    try {
        $perfil = Get-PerfilFirefox $CarpetaRaiz
        if (-not $perfil) { return $sinDato }
        $archivo = Join-Path $perfil 'prefs.js'
        if (-not (Test-Path -LiteralPath $archivo -PathType Leaf)) { return $sinDato }

        $patron = '^\s*user_pref\(\s*"layers\.acceleration\.disabled"\s*,\s*(.*?)\s*\)\s*;'
        $valor = $null
        foreach ($linea in [System.IO.File]::ReadLines($archivo)) {
            if ($linea -match $patron) { $valor = $Matches[1] }   # la última línea gana, como en Firefox
        }
        if ($null -eq $valor)      { $estado = 'PorDefecto';        $encendida = $true }
        elseif ($valor -eq 'false') { $estado = 'Encendida';         $encendida = $true }
        elseif ($valor -eq 'true')  { $estado = 'Apagada';           $encendida = $false }
        else                        { $estado = 'NoSePudoVerificar'; $encendida = $null }
        return @{ Estado = $estado; Encendida = $encendida; Archivo = $archivo }
    } catch {
        return $sinDato
    }
}

function Get-AceleracionNavegador {
    <#
    .SYNOPSIS
    Informa si cada navegador instalado tiene la aceleración por hardware encendida o apagada.
    .DESCRIPTION
    SOLO LECTURA. Para cada navegador (de Get-NavegadorInstalado) busca su entrada
    en la tabla de navegadores conocidos y lee un único valor:
      - Chromium (Chrome, Edge, Brave, Vivaldi, Comet, Opera, Opera GX):
        hardware_acceleration_mode.enabled de "Local State".
      - Firefox y derivados (Firefox, LibreWolf, Waterfox, Floorp, Mullvad Browser):
        layers.acceleration.disabled de prefs.js.
    POR QUÉ: si apagar la aceleración del navegador es el "plan B" de la sección
    "Qué hacer", hay que saber en qué estado está hoy.
    Estados: Encendida, PorDefecto (no está el valor: encendida), Apagada o
    NoSePudoVerificar (navegador desconocido o archivo ilegible).
    .PARAMETER Navegador
    Objetos con Nombre y Ejecutable. Por defecto, los de Get-NavegadorInstalado que existen.
    .PARAMETER CarpetaLocalAppData
    Por defecto %LOCALAPPDATA%; las pruebas pasan una carpeta de TestDrive.
    .PARAMETER CarpetaAppData
    Por defecto %APPDATA%; las pruebas pasan una carpeta de TestDrive.
    .EXAMPLE
    Get-AceleracionNavegador | Format-Table Nombre, Estado
    #>
    param(
        [object[]] $Navegador = @(Get-NavegadorInstalado | Where-Object { $_.Existe }),
        [string] $CarpetaLocalAppData = $env:LOCALAPPDATA,
        [string] $CarpetaAppData = $env:APPDATA
    )
    foreach ($n in $Navegador) {
        if (-not $n -or -not $n.PSObject.Properties['Ejecutable']) { continue }
        $entrada = Find-EntradaNavegador $n.Ejecutable
        $nombre = if ($n.PSObject.Properties['Nombre'] -and $n.Nombre) { $n.Nombre } else { Split-Path -Leaf $n.Ejecutable }

        if (-not $entrada) {
            $r = @{ Estado = 'NoSePudoVerificar'; Encendida = $null; Archivo = $null }
            $familia = $null
        } else {
            $base = if ($entrada.Base -eq 'LocalAppData') { $CarpetaLocalAppData } else { $CarpetaAppData }
            $carpeta = Join-Path $base $entrada.Carpeta
            $r = if ($entrada.Familia -eq 'Chromium') { Get-EstadoAceleracionChromium $carpeta } else { Get-EstadoAceleracionFirefox $carpeta }
            $familia = $entrada.Familia
        }

        $mensaje = switch ($r.Estado) {
            'Encendida'  { "$($nombre): aceleración por hardware encendida." }
            'PorDefecto' { "$($nombre): aceleración por hardware encendida (valor por defecto)." }
            'Apagada'    { "$($nombre): aceleración por hardware apagada." }
            default      { "$($nombre): no se pudo verificar la aceleración por hardware." }
        }

        [pscustomobject]@{
            Nombre     = $nombre
            Ejecutable = $n.Ejecutable
            Familia    = $familia
            Tipo       = if ($entrada) { $entrada.Nombre } else { $null }   # para elegir la guía en "Qué hacer"
            Archivo    = $r.Archivo
            Estado     = $r.Estado
            Encendida  = $r.Encendida
            Mensaje    = $mensaje
        }
    }
}

function Get-EstadoInsider {
    <#
    .SYNOPSIS
    Informa si Windows es una versión Insider (de prueba).
    .DESCRIPTION
    SOLO LECTURA. Lee:
      - HKLM\SOFTWARE\Microsoft\WindowsSelfHost\Applicability: BranchName (canal,
        por ejemplo Dev, Beta, ReleasePreview) y EnablePreviewBuilds.
      - HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion: BuildBranch. Las
        compilaciones de los canales Canary y Dev tienen "prerelease" en el nombre.
    Es Insider si la compilación es "prerelease" o si hay un canal y
    EnablePreviewBuilds no es 0 (0 = salió del programa Insider).
    POR QUÉ: las versiones de prueba pueden traer errores de captura de pantalla.
    .PARAMETER RutaSelfHost
    Por defecto la clave real; las pruebas pasan una clave de prueba en HKCU.
    .PARAMETER RutaVersion
    Por defecto la clave real; las pruebas pasan una clave de prueba en HKCU.
    .EXAMPLE
    (Get-EstadoInsider).Mensaje
    #>
    param(
        [string] $RutaSelfHost = 'HKLM:\SOFTWARE\Microsoft\WindowsSelfHost\Applicability',
        [string] $RutaVersion  = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    )
    $canal  = Get-ValorRegistro -Ruta $RutaSelfHost -Nombre 'BranchName'
    $previa = Get-ValorRegistro -Ruta $RutaSelfHost -Nombre 'EnablePreviewBuilds'
    $rama   = Get-ValorRegistro -Ruta $RutaVersion  -Nombre 'BuildBranch'

    $esPrerelease = ($rama -is [string]) -and ($rama -match 'prerelease')
    $inscripto = (-not [string]::IsNullOrWhiteSpace($canal)) -and ($null -eq $previa -or [int]$previa -ne 0)
    $esInsider = $esPrerelease -or $inscripto

    $mensaje = if ($esInsider) {
        $detalle = if ($inscripto) { " (canal $canal)" } else { '' }
        "Windows Insider$($detalle): es una versión de prueba y puede causar problemas de captura."
    } else { 'Windows no es una versión Insider.' }

    [pscustomobject]@{
        EsInsider = $esInsider
        Canal     = if ($inscripto) { $canal } else { $null }
        Mensaje   = $mensaje
    }
}

function Get-PreferenciaGpu {
    <#
    .SYNOPSIS
    Muestra la preferencia de GPU guardada en Windows para cada .exe.
    .DESCRIPTION
    Lee HKCU\Software\Microsoft\DirectX\UserGpuPreferences. Cada valor se llama
    como la ruta completa del .exe y contiene, por ejemplo, "GpuPreference=2;":
      0 = Windows decide, 1 = ahorro de energía, 2 = alto rendimiento.
    Si no hay valor, Windows decide. Sirve para la vista previa (valor actual).
    .PARAMETER Ejecutable
    Rutas completas de los .exe a consultar.
    .PARAMETER RutaClave
    Clave a leer. Por defecto la real; las pruebas pueden pasar otra.
    .EXAMPLE
    Get-PreferenciaGpu -Ejecutable 'C:\Program Files\Google\Chrome\Application\chrome.exe'
    #>
    param(
        [string[]] $Ejecutable = @(),
        [string] $RutaClave = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
    )

    foreach ($exe in $Ejecutable) {
        $valor = Get-ValorRegistro -Ruta $RutaClave -Nombre $exe
        $preferencia = $null
        if ($valor -match 'GpuPreference=(\d+)') { $preferencia = [int]$Matches[1] }

        $descripcion = if ($null -eq $preferencia) { 'Sin preferencia guardada (Windows decide)' }
                       elseif ($preferencia -eq 0) { 'Windows decide' }
                       elseif ($preferencia -eq 1) { 'Ahorro de energía' }
                       elseif ($preferencia -eq 2) { 'Alto rendimiento' }
                       else                        { "Valor no estándar: $preferencia" }

        [pscustomobject]@{
            Ejecutable  = $exe
            ValorActual = $valor
            Preferencia = $preferencia
            Descripcion = $descripcion
        }
    }
}

function Get-Diagnostico {
    <#
    .SYNOPSIS
    Ejecuta el diagnóstico completo y devuelve todo en un solo objeto.
    .DESCRIPTION
    Llama a cada función de diagnóstico. Si una falla, esa sección contiene
    un objeto con la propiedad "Error" y las demás se completan igual.
    Al final consulta la preferencia de GPU de todos los navegadores y
    versiones de Discord encontrados. No modifica nada.
    .EXAMPLE
    $d = Get-Diagnostico
    $d.Mpo.Mensaje
    #>
    $navegadores = @(Invoke-SeccionSegura -Nombre 'los navegadores' -Bloque { Get-NavegadorInstalado })
    $discord     = @(Invoke-SeccionSegura -Nombre 'Discord'         -Bloque { Get-DiscordInstalado })

    # Solo los .exe que realmente existen (se descartan los avisos de error).
    $exes = @($navegadores + $discord | Where-Object { $_.PSObject.Properties['Ejecutable'] -and $_.Existe } |
        ForEach-Object { $_.Ejecutable })

    [pscustomobject]@{
        Fecha          = Get-Date
        Sistema        = Invoke-SeccionSegura -Nombre 'la versión de Windows' -Bloque { Get-InfoSistema }
        Gpu            = Invoke-SeccionSegura -Nombre 'las GPUs'              -Bloque { Get-InfoGpu }
        Hdr            = Get-InfoHdr   # maneja sus propios errores
        Mpo            = Invoke-SeccionSegura -Nombre 'el estado de MPO'      -Bloque { Get-EstadoMpo }
        Hags           = Invoke-SeccionSegura -Nombre 'el estado de HAGS'     -Bloque { Get-EstadoProgramacionGpu }
        Navegadores    = $navegadores
        Discord        = $discord
        DiscordAbierto = Invoke-SeccionSegura -Nombre 'los procesos de Discord' -Bloque { Get-DiscordAbierto }
        AceleracionDiscord = @(Invoke-SeccionSegura -Nombre 'la aceleración por hardware de Discord' -Bloque { Get-AceleracionDiscord })
        AceleracionNavegadores = @(Invoke-SeccionSegura -Nombre 'la aceleración por hardware de los navegadores' -Bloque {
            Get-AceleracionNavegador -Navegador @($navegadores | Where-Object { $_.PSObject.Properties['Ejecutable'] -and $_.Existe })
        })
        Insider        = Invoke-SeccionSegura -Nombre 'si Windows es Insider' -Bloque { Get-EstadoInsider }
        PreferenciaGpu = @(Invoke-SeccionSegura -Nombre 'las preferencias de GPU' -Bloque { Get-PreferenciaGpu -Ejecutable $exes })
    }
}

# =============================================================================
# Anonimización para mostrar o exportar
# -----------------------------------------------------------------------------
# POR QUÉ: el diagnóstico contiene rutas como C:\Users\ejemplo\AppData\...
# Si el usuario lo comparte (captura, reporte en GitHub), no debe exponer su
# nombre de usuario. Por eso, lo que se MUESTRA o se EXPORTA pasa por estas
# funciones y el nombre se reemplaza por <usuario>.
# Los respaldos internos NO se anonimizan: necesitan la ruta real para
# poder restaurar los valores exactos del registro.
# =============================================================================

function ConvertTo-RutaAnonima {
    <#
    .SYNOPSIS
    Reemplaza el nombre de usuario de Windows en un texto por <usuario>.
    .DESCRIPTION
    Reemplaza la carpeta del perfil (%USERPROFILE%, ej. C:\Users\ejemplo) por
    C:\Users\<usuario>, y además cualquier otra carpeta que se llame igual que
    el usuario (por ejemplo en otra unidad). Solo reemplaza carpetas completas
    (entre barras), para no cortar palabras que contengan el nombre por casualidad.
    Se usan dos nombres: %USERNAME% y el nombre de la carpeta del perfil, porque
    pueden ser distintos (por ejemplo, si la cuenta se renombró).
    .PARAMETER Texto
    El texto a anonimizar. Si es $null o vacío, se devuelve igual.
    .EXAMPLE
    ConvertTo-RutaAnonima 'C:\Users\ejemplo\AppData\Local\Discord\app-1.2.3\Discord.exe'
    # Devuelve: C:\Users\<usuario>\AppData\Local\Discord\app-1.2.3\Discord.exe
    #>
    param([string] $Texto)
    if ([string]::IsNullOrEmpty($Texto)) { return $Texto }

    $nombres = @($env:USERNAME, (Split-Path -Leaf $env:USERPROFILE)) |
        Where-Object { $_ } | Select-Object -Unique
    $resultado = $Texto
    foreach ($nombre in $nombres) {
        # (?i) = sin distinguir mayúsculas. Solo una carpeta completa: \nombre\ o \nombre al final.
        $patron = '(?i)(?<=\\)' + [regex]::Escape($nombre) + '(?=\\|$)'
        $resultado = [regex]::Replace($resultado, $patron, '<usuario>')
    }
    return $resultado
}

function ConvertTo-DiagnosticoAnonimo {
    <#
    .SYNOPSIS
    Devuelve una copia del diagnóstico con el nombre de usuario reemplazado por <usuario>.
    .DESCRIPTION
    Recorre el objeto completo (propiedades, listas y sub-objetos) y pasa cada
    texto por ConvertTo-RutaAnonima. Devuelve una COPIA: el diagnóstico original
    no se modifica, así los respaldos y los cambios siguen usando las rutas reales.
    Usar esta función siempre antes de mostrar o exportar un diagnóstico.
    .PARAMETER Diagnostico
    El objeto que devuelve Get-Diagnostico (o cualquier parte de él).
    .EXAMPLE
    $paraMostrar = ConvertTo-DiagnosticoAnonimo (Get-Diagnostico)
    #>
    param($Diagnostico)

    if ($null -eq $Diagnostico) { return $null }
    if ($Diagnostico -is [string]) { return (ConvertTo-RutaAnonima $Diagnostico) }
    if ($Diagnostico -is [System.Management.Automation.PSCustomObject]) {
        $copia = [ordered]@{}
        foreach ($p in $Diagnostico.PSObject.Properties) {
            $copia[$p.Name] = ConvertTo-DiagnosticoAnonimo $p.Value
        }
        return [pscustomobject]$copia
    }
    if ($Diagnostico -is [System.Collections.IEnumerable]) {
        # La coma inicial evita que PowerShell "desarme" la lista al devolverla.
        return , @($Diagnostico | ForEach-Object { ConvertTo-DiagnosticoAnonimo $_ })
    }
    # Números, booleanos, fechas: no tienen rutas, se devuelven igual.
    return $Diagnostico
}

Export-ModuleMember -Function Get-Diagnostico, Get-InfoSistema, Get-InfoGpu, Get-InfoHdr,
    Get-EstadoMpo, Get-EstadoProgramacionGpu, Get-NavegadorInstalado,
    Get-DiscordInstalado, Get-DiscordAbierto, Get-AceleracionDiscord, Get-AceleracionNavegador,
    Get-EstadoInsider, Get-PreferenciaGpu,
    ConvertTo-RutaAnonima, ConvertTo-DiagnosticoAnonimo
