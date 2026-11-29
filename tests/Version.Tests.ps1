# =============================================================================
# Pruebas de Version.psm1 (Pester 6.2.0, solo para desarrollo).
# La versión está escrita en un solo lugar; estas pruebas comprueban que el
# CHANGELOG, el README y los módulos no se desfasen de ella.
# =============================================================================

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\modules\Version.psm1') -Force
    $script:Raiz = Join-Path $PSScriptRoot '..'
    $script:Numero = Get-VersionShareFix -SoloNumero
}

Describe 'Get-VersionShareFix' {
    It 'devuelve "ShareFix x.y.z" y el número solo con -SoloNumero' {
        $Numero | Should -Match '^\d+\.\d+\.\d+$'
        Get-VersionShareFix | Should -Be "ShareFix $Numero"
    }
    It 'coincide con la primera versión del CHANGELOG' {
        $primera = Select-String -LiteralPath (Join-Path $Raiz 'CHANGELOG.md') -Pattern '^## \[(\d+\.\d+\.\d+)\]' | Select-Object -First 1
        $primera.Matches[0].Groups[1].Value | Should -Be $Numero
    }
    It 'coincide con la versión que dice el README' {
        (Get-Content -LiteralPath (Join-Path $Raiz 'README.md') -Raw -Encoding UTF8) | Should -Match ([regex]::Escape("(v$Numero)"))
    }
    It 'ningún otro módulo ni script tiene la versión escrita a mano' {
        $archivos = @(Get-ChildItem -LiteralPath (Join-Path $Raiz 'modules') -Filter *.psm1 -File) +
                    @(Get-ChildItem -LiteralPath $Raiz -Filter *.ps1 -File) | Where-Object { $_.Name -ne 'Version.psm1' }
        $archivos.Count | Should -BeGreaterThan 5
        $conVersion = $archivos | Where-Object { (Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8) -match "ShareFix \d+\.\d+\.\d+" }
        @($conVersion).Count | Should -Be 0 -Because (($conVersion | ForEach-Object { $_.Name }) -join ', ')
    }
    It 'Respaldo, Log e Interfaz usan Version.psm1' {
        foreach ($m in 'Respaldo.psm1', 'Log.psm1', 'Interfaz.psm1') {
            (Get-Content -LiteralPath (Join-Path $Raiz "modules\$m") -Raw -Encoding UTF8) | Should -Match "Version\.psm1" -Because $m
        }
    }
}
