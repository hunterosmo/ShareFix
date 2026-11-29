# =============================================================================
# Pruebas de la configuración de PSScriptAnalyzer (Pester 6.2.0, solo para desarrollo).
# POR QUÉ: PSUseShouldProcessForStateChangingFunctions es la alarma de "una función
# cambia el sistema". Estas pruebas evitan que se apague por accidente:
#   - no puede excluirse en PSScriptAnalyzerSettings.psd1 (solo en tests/, desde el workflow);
#   - las funciones que cambian el sistema usan ShouldProcess y nunca se suprimen;
#   - ninguna función que escriba (registro, archivos, procesos, punto de
#     restauración) puede tener la advertencia suprimida.
# Solo leen archivos del repositorio.
# =============================================================================

BeforeAll {
    $script:Raiz = Join-Path $PSScriptRoot '..'
    $script:Config = Import-PowerShellDataFile -Path (Join-Path $Raiz 'PSScriptAnalyzerSettings.psd1')
    $script:Workflow = Get-Content -LiteralPath (Join-Path $Raiz '.github\workflows\analisis.yml') -Raw -Encoding UTF8
    $script:Regla = 'PSUseShouldProcessForStateChangingFunctions'

    # Funciones que cambian el sistema: usan ShouldProcess y NUNCA se suprimen.
    $script:CambianElSistema = @{
        'Registro'  = @('Set-EntradaRegistro', 'Remove-ClaveSiVacia')
        'Respaldo'  = @('New-PuntoRestauracionSeguro')
        'Arranque'  = @('Start-ShareFixElevado')
        'Interfaz'  = @('Start-AccionElevada', 'Update-Diagnostico')
    }
    # Lo que cuenta como "escribir": si una función lo usa, no puede suprimirse.
    $script:Escritura = '\.SetValue\(|\.DeleteValue\(|\.DeleteSubKey|Checkpoint-Computer|Start-Process|Set-Content|Add-Content|Out-File|WriteAllText|AppendAllText|Remove-Item|New-Item|Copy-Item|Move-Item'

    function Get-Funcion {
        param([string] $Modulo)
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $Raiz "modules\$Modulo.psm1"), [ref]$null, [ref]$null)
        @($ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true))
    }
    function Test-Suprimida { param($Funcion) $Funcion.Extent.Text -match "SuppressMessageAttribute\('$Regla'" }
}

Describe 'PSScriptAnalyzerSettings.psd1 y el workflow' {
    It 'el archivo excluye solo las dos reglas decididas' {
        (@($Config.ExcludeRules) | Sort-Object) -join ',' | Should -Be 'PSUseDeclaredVarsMoreThanAssignments,PSUseSingularNouns'
    }
    It 'el archivo nunca excluye la alarma de ShouldProcess' {
        $Config.ExcludeRules | Should -Not -Contain $Regla
    }
    It 'el workflow usa el archivo y apaga ShouldProcess solo para tests/' {
        $Workflow | Should -Match 'PSScriptAnalyzerSettings\.psd1'
        $Workflow | Should -Match "configTests\.ExcludeRules = .*'$Regla'"
        $Workflow | Should -Match "-like '\*\\tests\\\*'\) \{ \`$configTests \}"
        $Workflow | Should -Not -Match "configCodigo\.ExcludeRules = .*'$Regla'"
    }
}

Describe 'Funciones que cambian el sistema' {
    It '<Modulo>: usan SupportsShouldProcess y $PSCmdlet.ShouldProcess, sin supresión' -ForEach @(
        @{ Modulo = 'Registro' }, @{ Modulo = 'Respaldo' }, @{ Modulo = 'Arranque' }, @{ Modulo = 'Interfaz' }
    ) {
        $funciones = Get-Funcion $Modulo
        foreach ($nombre in $CambianElSistema[$Modulo]) {
            $f = $funciones | Where-Object Name -eq $nombre
            $f | Should -Not -BeNullOrEmpty -Because $nombre
            $f.Extent.Text | Should -Match '\[CmdletBinding\(SupportsShouldProcess\)\]' -Because $nombre
            $f.Extent.Text | Should -Match '\$PSCmdlet\.ShouldProcess\(' -Because $nombre
            Test-Suprimida $f | Should -BeFalse -Because $nombre
        }
    }
}

Describe 'Supresiones de ShouldProcess' {
    It 'ninguna función que escribe tiene la advertencia suprimida' {
        foreach ($archivo in Get-ChildItem -LiteralPath (Join-Path $Raiz 'modules') -Filter *.psm1) {
            foreach ($f in Get-Funcion $archivo.BaseName | Where-Object { Test-Suprimida $_ }) {
                $f.Extent.Text | Should -Not -Match $Escritura -Because "$($archivo.Name): $($f.Name)"
            }
        }
    }
    It 'cada supresión tiene una justificación' {
        $total = 0
        foreach ($archivo in Get-ChildItem -LiteralPath (Join-Path $Raiz 'modules') -Filter *.psm1) {
            $texto = Get-Content -LiteralPath $archivo.FullName -Raw -Encoding UTF8
            foreach ($s in [regex]::Matches($texto, "SuppressMessageAttribute\([^\]]*\)")) {
                $total++
                $s.Value | Should -Match "Justification = '[^']{10,}" -Because $archivo.Name
            }
        }
        $total | Should -BeGreaterThan 0
    }
}
