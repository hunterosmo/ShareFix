# =============================================================================
# Pruebas de la configuración de PSScriptAnalyzer (Pester 6.2.0, solo para desarrollo).
# POR QUÉ: PSUseShouldProcessForStateChangingFunctions es la alarma de "una función
# cambia el sistema". Estas pruebas evitan que se apague por accidente: no puede
# excluirse en la configuración ni suprimirse en los módulos que tocan el registro.
# Solo leen archivos del repositorio.
# =============================================================================

BeforeAll {
    $script:Raiz = Join-Path $PSScriptRoot '..'
    $script:Config = Import-PowerShellDataFile -Path (Join-Path $Raiz 'PSScriptAnalyzerSettings.psd1')
}

Describe 'PSScriptAnalyzerSettings.psd1' {
    It 'excluye solo las dos reglas decididas' {
        (@($Config.ExcludeRules) | Sort-Object) -join ',' | Should -Be 'PSUseDeclaredVarsMoreThanAssignments,PSUseSingularNouns'
    }
    It 'nunca excluye la alarma de ShouldProcess' {
        $Config.ExcludeRules | Should -Not -Contain 'PSUseShouldProcessForStateChangingFunctions'
    }
    It 'el workflow usa este archivo' {
        (Get-Content -LiteralPath (Join-Path $Raiz '.github\workflows\analisis.yml') -Raw -Encoding UTF8) | Should -Match 'PSScriptAnalyzerSettings\.psd1'
    }
}

Describe 'Supresiones de ShouldProcess' {
    It 'no hay supresiones en los módulos que escriben en el registro o en archivos' {
        foreach ($m in 'Registro', 'Mpo', 'GpuPreferencia', 'Respaldo', 'Restaurar', 'Log', 'Arranque') {
            (Get-Content -LiteralPath (Join-Path $Raiz "modules\$m.psm1") -Raw -Encoding UTF8) | Should -Not -Match 'SuppressMessageAttribute' -Because $m
        }
    }
    It 'en Interfaz no se suprime en las funciones que aplican cambios o escriben el log' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $Raiz 'modules\Interfaz.psm1'), [ref]$null, [ref]$null)
        $funciones = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)
        foreach ($f in $funciones | Where-Object { $_.Name -in 'Update-Diagnostico', 'Start-AccionElevada', 'Invoke-AplicarGpu', 'Invoke-AplicarMpo', 'Invoke-RestaurarRuta' }) {
            $f.Extent.Text | Should -Not -Match 'SuppressMessageAttribute' -Because $f.Name
        }
    }
    It 'cada supresión tiene una justificación' {
        foreach ($m in 'Interfaz', 'VistaPrevia') {
            $texto = Get-Content -LiteralPath (Join-Path $Raiz "modules\$m.psm1") -Raw -Encoding UTF8
            $todas = [regex]::Matches($texto, "SuppressMessageAttribute\([^\]]*\)")
            $todas.Count | Should -BeGreaterThan 0
            foreach ($s in $todas) { $s.Value | Should -Match "Justification = '[^']{10,}" }
        }
    }
}
