# =============================================================================
# Pruebas de VistaPrevia.psm1 (Pester 6.2.0, solo para desarrollo).
# Solo datos y una ventana que se arma pero NUNCA se muestra.
# No leen ni escriben el registro: los "planes" son objetos armados a mano.
# =============================================================================

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\modules\VistaPrevia.psm1') -Force
    function New-FilaPlan {
        param([string] $Clave, [string] $Nombre, [string] $Accion, [string] $Actual = '(no existe)', [string] $Nuevo = '[String] GpuPreference=2;')
        [pscustomobject]@{ Clave = $Clave; Nombre = $Nombre; ValorActual = $Actual; ValorNuevo = $Nuevo; Accion = $Accion }
    }
    $ClaveGpu = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
    $ClaveDwm = 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm'
}

Describe 'ConvertTo-VistaPrevia' {
    It 'anonimiza las rutas y muestra la clave como en el Editor del Registro' {
        $exe = "$env:USERPROFILE\AppData\Local\Discord\app-1.2.3\Discord.exe"
        $v = ConvertTo-VistaPrevia -Plan @(New-FilaPlan $ClaveGpu $exe 'Escribir valor')
        $v.Filas[0].Clave  | Should -Be 'HKCU\Software\Microsoft\DirectX\UserGpuPreferences'
        $v.Filas[0].Nombre | Should -Be 'C:\Users\<usuario>\AppData\Local\Discord\app-1.2.3\Discord.exe'
    }

    It 'arma el resumen con lo que se escribe, se borra y queda igual' {
        $v = ConvertTo-VistaPrevia -Plan @(
            (New-FilaPlan $ClaveGpu 'a.exe' 'Escribir valor'),
            (New-FilaPlan $ClaveGpu 'b.exe' 'Escribir valor'),
            (New-FilaPlan $ClaveGpu 'c.exe' 'Borrar valor'),
            (New-FilaPlan $ClaveGpu 'd.exe' 'Sin cambios')
        )
        $v.Resumen | Should -Be 'Se van a escribir 2 valor(es) y borrar 1 valor(es). 1 sin cambios.'
        $v.HayCambios | Should -BeTrue
        @($v.Filas | Where-Object SinCambios).Count | Should -Be 1
    }

    It 'avisa administrador y reinicio cuando cambia la clave Dwm de HKLM' {
        $v = ConvertTo-VistaPrevia -Plan @(New-FilaPlan $ClaveDwm 'OverlayTestMode' 'Escribir valor')
        ($v.Avisos -join ' ') | Should -BeLike '*permisos de administrador*'
        ($v.Avisos -join ' ') | Should -BeLike '*reiniciá Windows*'
    }

    It 'no avisa administrador ni reinicio si la clave de HKLM queda sin cambios' {
        $v = ConvertTo-VistaPrevia -Plan @(New-FilaPlan $ClaveDwm 'OverlayTestMode' 'Sin cambios')
        ($v.Avisos -join ' ') | Should -Not -BeLike '*administrador*'
        ($v.Avisos -join ' ') | Should -Not -BeLike '*reiniciá*'
        $v.HayCambios | Should -BeFalse
        $v.Resumen | Should -BeLike 'No hay nada para cambiar.*'
    }

    It 'punto de restauración: avisa si se va a intentar crear o no, y nada si la acción no lo ofrece' {
        $plan = @(New-FilaPlan $ClaveDwm 'OverlayTestMode' 'Escribir valor')
        ((ConvertTo-VistaPrevia -Plan $plan -PuntoRestauracion Crear).Avisos -join ' ') |
            Should -BeLike '*Se va a intentar crear un punto de restauración*24 horas*'
        ((ConvertTo-VistaPrevia -Plan $plan -PuntoRestauracion NoCrear).Avisos -join ' ') |
            Should -BeLike '*No se va a crear un punto de restauración*desmarcaste*'
        ((ConvertTo-VistaPrevia -Plan $plan).Avisos -join ' ') | Should -Not -BeLike '*punto de restauración*'
    }

    It 'punto de restauración: sin cambios no avisa nada' {
        $v = ConvertTo-VistaPrevia -Plan @(New-FilaPlan $ClaveDwm 'OverlayTestMode' 'Sin cambios') -PuntoRestauracion Crear
        ($v.Avisos -join ' ') | Should -Not -BeLike '*punto de restauración*'
    }

    It 'rechaza un valor de -PuntoRestauracion que no existe' {
        { ConvertTo-VistaPrevia -Plan @() -PuntoRestauracion 'Otro' } | Should -Throw
    }

    It 'avisa cerrar Discord si está abierto y agrega las advertencias anonimizadas' {
        $v = ConvertTo-VistaPrevia -Plan @(New-FilaPlan $ClaveGpu 'a.exe' 'Escribir valor') -DiscordAbierto $true `
            -Advertencias @("Se ignoró $env:LOCALAPPDATA\ShareFix\backups\respaldo-1.json")
        ($v.Avisos -join ' ') | Should -BeLike '*Discord está abierto*'
        ($v.Avisos -join ' ') | Should -BeLike '*C:\Users\<usuario>\AppData\Local\ShareFix*'
    }
}

Describe 'Ventana de vista previa (se arma, no se muestra)' {
    It 'Cancelar es el botón predeterminado para Enter y Esc' {
        $v = ConvertTo-VistaPrevia -Plan @(New-FilaPlan $ClaveGpu 'a.exe' 'Escribir valor')
        InModuleScope VistaPrevia -Parameters @{ Vista = $v } {
            param($Vista)
            $f = New-FormularioVistaPrevia -Vista $Vista
            try {
                $f.AcceptButton.Name | Should -Be 'btnCancelar'
                $f.CancelButton.Name | Should -Be 'btnCancelar'
                $f.Controls.Find('btnAplicar', $true)[0].Enabled | Should -BeTrue
            } finally { $f.Dispose() }
        }
    }

    It 'la tabla no corta textos largos: Clave y Nombre más anchas, texto en varias líneas y tooltip' {
        $v = ConvertTo-VistaPrevia -Plan @(New-FilaPlan $ClaveGpu 'C:\Program Files\Ejemplo\Navegador\Application\navegador.exe' 'Escribir valor')
        InModuleScope VistaPrevia -Parameters @{ Vista = $v } {
            param($Vista)
            $f = New-FormularioVistaPrevia -Vista $Vista
            try {
                $g = $f.Controls.Find('grillaCambios', $true)[0]
                $g.DefaultCellStyle.WrapMode | Should -Be ([System.Windows.Forms.DataGridViewTriState]::True)
                [string]$g.AutoSizeRowsMode | Should -Be 'AllCells'
                $g.Columns['Clave'].FillWeight  | Should -BeGreaterThan $g.Columns['Acción'].FillWeight
                $g.Columns['Nombre'].FillWeight | Should -BeGreaterThan $g.Columns['Valor nuevo'].FillWeight
                $g.Rows[0].Cells[1].ToolTipText | Should -Be 'HKCU\Software\Microsoft\DirectX\UserGpuPreferences'
            } finally { $f.Dispose() }
        }
    }

    It 'Aplicar queda deshabilitado si no hay cambios' {
        $v = ConvertTo-VistaPrevia -Plan @(New-FilaPlan $ClaveGpu 'a.exe' 'Sin cambios')
        InModuleScope VistaPrevia -Parameters @{ Vista = $v } {
            param($Vista)
            $f = New-FormularioVistaPrevia -Vista $Vista
            try { $f.Controls.Find('btnAplicar', $true)[0].Enabled | Should -BeFalse } finally { $f.Dispose() }
        }
    }
}
