# =============================================================================
# Pruebas de integración del arranque (Pester 6.2.0, solo para desarrollo).
# -----------------------------------------------------------------------------
# POR QUÉ: un módulo importado DENTRO de otro módulo solo queda disponible
# dentro de ese módulo. Si ShareFix.ps1 usa una función que solo importó otro
# módulo, falla al abrir ("The term ... is not recognized"). Estas pruebas:
#   1. Leen ShareFix.ps1 y cada módulo (sin ejecutarlos) y listan las funciones que usan.
#   2. En un PowerShell limpio (runspace nuevo, sin los -Force de otras pruebas),
#      hacen los mismos Import-Module que ShareFix.ps1, en el mismo orden.
#   3. Comprueban que cada función usada exista donde se usa.
# No abren ninguna ventana, no tocan el registro y no crean archivos.
# =============================================================================

BeforeAll {
    $Raiz = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
    $Script = Join-Path $Raiz 'ShareFix.ps1'
    $Modulos = Join-Path $Raiz 'modules'

    function Get-Ast { param([string] $Ruta) [System.Management.Automation.Language.Parser]::ParseFile($Ruta, [ref]$null, [ref]$null) }

    # Funciones que usa un archivo, sin contar las que define él mismo.
    function Get-ComandoUsado {
        param([string] $Ruta)
        $ast = Get-Ast $Ruta
        $definidas = @($ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object { $_.Name })
        @($ast.FindAll({ $args[0] -is [System.Management.Automation.Language.CommandAst] }, $true) |
            ForEach-Object { $_.GetCommandName() } | Where-Object { $_ -and $definidas -notcontains $_ } | Sort-Object -Unique)
    }

    # Módulos que importa ShareFix.ps1, en orden (los 'X.psm1' de sus Import-Module).
    function Get-ModuloImportado {
        param([string] $Ruta)
        $ast = Get-Ast $Ruta
        @($ast.FindAll({ $args[0] -is [System.Management.Automation.Language.CommandAst] -and $args[0].GetCommandName() -eq 'Import-Module' }, $true) |
            ForEach-Object { $_.FindAll({ $args[0] -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $args[0].Value -like '*.psm1' }, $true) } |
            ForEach-Object { $_.Value })
    }

    # Ejecuta un bloque en un PowerShell limpio del mismo proceso.
    function Invoke-Limpio {
        param([scriptblock] $Bloque, [object[]] $Argumentos = @())
        $ps = [powershell]::Create()
        try {
            [void]$ps.AddScript($Bloque.ToString())
            foreach ($a in $Argumentos) { [void]$ps.AddArgument($a) }
            $salida = $ps.Invoke()
            if ($ps.HadErrors) { throw (($ps.Streams.Error | ForEach-Object { $_.ToString() }) -join "`n") }
            return $salida
        } finally { $ps.Dispose() }
    }
}

Describe 'Arranque de ShareFix.ps1' {
    It 'cada módulo que importa existe' {
        $lista = Get-ModuloImportado $Script
        $lista.Count | Should -BeGreaterThan 0
        foreach ($m in $lista) { Join-Path $Modulos $m | Should -Exist }
    }

    It 'todas las funciones que usa existen después de sus Import-Module (sin abrir la ventana)' {
        $faltan = Invoke-Limpio -Argumentos @($Modulos, (Get-ModuloImportado $Script), (Get-ComandoUsado $Script)) {
            param($carpeta, $modulos, $comandos)
            foreach ($m in $modulos) { Import-Module (Join-Path $carpeta $m) -ErrorAction Stop }
            $comandos | Where-Object { -not (Get-Command -Name $_ -ErrorAction SilentlyContinue) }
        }
        @($faltan) | Should -BeNullOrEmpty -Because 'ShareFix.ps1 usa estas funciones y no están disponibles'
    }

    It 'el log que inicia ShareFix.ps1 es el mismo que usa la ventana (una sola instancia de Log)' {
        $rutas = Invoke-Limpio -Argumentos @($Modulos, (Get-ModuloImportado $Script), (Join-Path $TestDrive 'backups')) {
            param($carpeta, $modulos, $backups)
            foreach ($m in $modulos) { Import-Module (Join-Path $carpeta $m) -ErrorAction Stop }
            $inicio = Start-LogShareFix -CarpetaRespaldos $backups   # solo define la ruta, no crea archivos
            $enVentana = & (Get-Module Interfaz) { Get-RutaLog }
            @($inicio, $enVentana)
        }
        $rutas[1] | Should -Be $rutas[0]
        Test-Path -LiteralPath (Join-Path $TestDrive 'backups') | Should -BeFalse
    }
}

Describe 'Funciones que usa cada módulo' {
    It 'en <Nombre>, todas las funciones que usa existen dentro del módulo' -ForEach @(
        Get-ChildItem -Path (Join-Path $PSScriptRoot '..\modules') -Filter '*.psm1' |
            Where-Object { $_.Length -gt 0 } | ForEach-Object { @{ Nombre = $_.Name; Ruta = $_.FullName } }
    ) {
        $faltan = Invoke-Limpio -Argumentos @($Ruta, (Get-ComandoUsado $Ruta)) {
            param($ruta, $comandos)
            $mod = Import-Module $ruta -PassThru -ErrorAction Stop
            & $mod { param($c) $c | Where-Object { -not (Get-Command -Name $_ -ErrorAction SilentlyContinue) } } $comandos
        }
        @($faltan) | Should -BeNullOrEmpty -Because "$Nombre usa estas funciones y no están disponibles dentro del módulo"
    }
}
