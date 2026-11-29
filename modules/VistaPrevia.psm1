# =============================================================================
# VistaPrevia.psm1 — Vista previa obligatoria antes de aplicar o restaurar
# -----------------------------------------------------------------------------
# Antes de cualquier cambio, el usuario ve cada clave, su valor actual y el valor
# nuevo, y confirma o cancela. Dos partes:
#   - ConvertTo-VistaPrevia: prepara los datos (anonimizados) y los avisos. Tiene pruebas.
#   - Show-VistaPrevia     : ventana modal de Windows Forms. "Cancelar" es el
#                            botón predeterminado (Enter y Esc cancelan).
# PRIVACIDAD: todas las rutas que se muestran pasan por ConvertTo-RutaAnonima.
# Este módulo no lee ni escribe el registro.
# =============================================================================

Import-Module (Join-Path $PSScriptRoot 'Diagnostico.psm1')


function ConvertTo-ClaveLegible {
    # Interna: 'HKCU:\Software\...' -> 'HKCU\Software\...' (como en el Editor del Registro).
    param([string] $Clave)
    $Clave -replace '^(HKCU|HKLM):\\', '$1\'
}

function ConvertTo-VistaPrevia {
    <#
    .SYNOPSIS
    Prepara la vista previa: filas anonimizadas, resumen y avisos.
    .DESCRIPTION
    Recibe el plan de Get-PlanCambio o Get-PlanRestauracion y devuelve:
      - Filas: Accion, Clave (formato HKCU\...), Nombre, ValorActual, ValorNuevo,
        SinCambios. Todo anonimizado.
      - Resumen: cuántos valores se escriben, se borran y quedan sin cambios.
      - Avisos: administrador (si cambia algo en HKLM), reinicio (si cambia la
        clave Dwm), cerrar Discord (si está abierto) y advertencias recibidas.
      - HayCambios: $false si todo está "Sin cambios" (no hay nada que aplicar).
    No modifica nada.
    .PARAMETER Plan
    Filas del plan (Clave, Nombre, ValorActual, ValorNuevo, Accion).
    .PARAMETER Titulo
    Qué se va a hacer (ej. 'Desactivar MPO').
    .PARAMETER Advertencias
    Advertencias extra (ej. de Get-EstadoOriginal).
    .PARAMETER DiscordAbierto
    $true si Discord está abierto.
    .PARAMETER PuntoRestauracion
    Solo para las acciones que ofrecen punto de restauración (desactivar MPO):
    'Crear' o 'NoCrear' agregan un aviso que dice si se va a intentar crear.
    Vacío (por defecto): no se dice nada, porque esa acción no lo ofrece.
    .EXAMPLE
    ConvertTo-VistaPrevia -Plan (Get-PlanCambio -Entradas (New-CambioMpo)) -Titulo 'Desactivar MPO' -PuntoRestauracion Crear
    #>
    param(
        [object[]] $Plan = @(),
        [string] $Titulo = 'Vista previa de cambios',
        [string[]] $Advertencias = @(),
        [bool] $DiscordAbierto = $false,
        [ValidateSet('', 'Crear', 'NoCrear')] [string] $PuntoRestauracion = ''
    )
    $filas = @(foreach ($p in $Plan) {
        [pscustomobject]@{
            Accion      = $p.Accion
            Clave       = ConvertTo-RutaAnonima (ConvertTo-ClaveLegible ([string]$p.Clave))
            Nombre      = ConvertTo-RutaAnonima ([string]$p.Nombre)
            ValorActual = ConvertTo-RutaAnonima ([string]$p.ValorActual)
            ValorNuevo  = ConvertTo-RutaAnonima ([string]$p.ValorNuevo)
            SinCambios  = ($p.Accion -eq 'Sin cambios')
        }
    })

    $escribir = @($Plan | Where-Object { $_.Accion -eq 'Escribir valor' }).Count
    $borrar   = @($Plan | Where-Object { $_.Accion -eq 'Borrar valor' }).Count
    $iguales  = @($Plan | Where-Object { $_.Accion -eq 'Sin cambios' }).Count
    $partes = @()
    if ($escribir) { $partes += "escribir $escribir valor(es)" }
    if ($borrar)   { $partes += "borrar $borrar valor(es)" }
    $resumen = if ($partes.Count) { 'Se van a ' + ($partes -join ' y ') + '.' } else { 'No hay nada para cambiar.' }
    if ($iguales) { $resumen += " $iguales sin cambios." }

    $cambian = @($Plan | Where-Object { $_.Accion -ne 'Sin cambios' })
    $avisos = New-Object System.Collections.Generic.List[string]
    if ($cambian.Count) { $avisos.Add('Antes de aplicar se guarda un respaldo del estado actual.') }
    # Punto de restauración: decir ANTES de aplicar si se va a intentar crear.
    # Windows puede omitirlo (por defecto permite uno cada 24 horas); el resultado
    # real se informa en el mensaje final.
    if ($cambian.Count -and $PuntoRestauracion -eq 'Crear') {
        $avisos.Add('Se va a intentar crear un punto de restauración de Windows antes del cambio (Windows puede omitirlo si ya se creó uno en las últimas 24 horas).')
    } elseif ($cambian.Count -and $PuntoRestauracion -eq 'NoCrear') {
        $avisos.Add('No se va a crear un punto de restauración de Windows (desmarcaste la opción). El respaldo de ShareFix se guarda igual.')
    }
    if (@($cambian | Where-Object { [string]$_.Clave -match '^HKLM:' }).Count) {
        $avisos.Add('Este cambio necesita permisos de administrador.')
    }
    if (@($cambian | Where-Object { [string]$_.Clave -match '\\Microsoft\\Windows\\Dwm\\?$' }).Count) {
        $avisos.Add('Después de aplicar, reiniciá Windows para que el cambio tome efecto. ShareFix no reinicia solo.')
    }
    if ($DiscordAbierto -and $cambian.Count) {
        $avisos.Add('Discord está abierto: cerralo por completo (también desde la bandeja) y volvé a abrirlo después de aplicar.')
    }
    foreach ($a in $Advertencias) { if ($a) { $avisos.Add((ConvertTo-RutaAnonima $a)) } }

    [pscustomobject]@{
        Titulo     = $Titulo
        Filas      = $filas
        Resumen    = $resumen
        Avisos     = $avisos.ToArray()
        HayCambios = ($cambian.Count -gt 0)
    }
}

function New-FormularioVistaPrevia {
    <#
    .SYNOPSIS
    Arma la ventana de vista previa sin mostrarla (interna; la usan Show-VistaPrevia y las pruebas).
    .DESCRIPTION
    Tabla de solo lectura con las filas (las "Sin cambios" en gris), avisos arriba
    y dos botones. "Cancelar" es el botón predeterminado para Enter y Esc.
    "Aplicar" queda deshabilitado si no hay cambios.
    .PARAMETER Vista
    El objeto de ConvertTo-VistaPrevia.
    .EXAMPLE
    $f = New-FormularioVistaPrevia -Vista $vista; $f.Dispose()
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo arma la ventana de vista previa en memoria, sin mostrarla ni aplicar nada; no cambia el sistema.')]
    param([Parameter(Mandatory)] $Vista)
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "ShareFix - $($Vista.Titulo)"
    $form.Size = New-Object System.Drawing.Size(960, 520)
    $form.MinimumSize = New-Object System.Drawing.Size(640, 360)
    $form.StartPosition = 'CenterScreen'
    $form.MinimizeBox = $false
    $form.Font = New-Object System.Drawing.Font('Segoe UI', 9)

    $tabla = New-Object System.Windows.Forms.TableLayoutPanel
    $tabla.Dock = 'Fill'
    $tabla.ColumnCount = 1
    $tabla.RowCount = 4
    $tabla.Padding = New-Object System.Windows.Forms.Padding(10)
    [void]$tabla.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('AutoSize')))
    [void]$tabla.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('AutoSize')))
    [void]$tabla.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 100)))
    [void]$tabla.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('AutoSize')))
    $form.Controls.Add($tabla)

    $lblResumen = New-Object System.Windows.Forms.Label
    $lblResumen.AutoSize = $true
    $lblResumen.Font = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Bold)
    $lblResumen.Text = $Vista.Resumen
    $lblResumen.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 6)
    $tabla.Controls.Add($lblResumen, 0, 0)

    $lblAvisos = New-Object System.Windows.Forms.Label
    $lblAvisos.AutoSize = $true
    $lblAvisos.MaximumSize = New-Object System.Drawing.Size(900, 0)
    $lblAvisos.ForeColor = [System.Drawing.Color]::DarkGoldenrod
    $lblAvisos.Text = (@($Vista.Avisos) | ForEach-Object { "• $_" }) -join [Environment]::NewLine
    $lblAvisos.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 8)
    $tabla.Controls.Add($lblAvisos, 0, 1)

    $grilla = New-Object System.Windows.Forms.DataGridView
    $grilla.Name = 'grillaCambios'
    $grilla.Dock = 'Fill'
    $grilla.ReadOnly = $true
    $grilla.AllowUserToAddRows = $false
    $grilla.AllowUserToDeleteRows = $false
    $grilla.RowHeadersVisible = $false
    $grilla.SelectionMode = 'FullRowSelect'
    $grilla.AutoSizeColumnsMode = 'Fill'
    $grilla.BackgroundColor = [System.Drawing.SystemColors]::Window
    # POR QUÉ: las claves y los nombres (rutas de .exe) son largos y con columnas
    # iguales quedaban cortados. Clave y Nombre reciben más ancho, el texto se
    # parte en varias líneas y cada fila crece lo que necesite.
    $grilla.DefaultCellStyle.WrapMode = [System.Windows.Forms.DataGridViewTriState]::True
    $grilla.AutoSizeRowsMode = 'AllCells'
    $grilla.ShowCellToolTips = $true   # al pasar el mouse se ve el texto completo
    foreach ($col in @(@('Acción', 12), @('Clave', 34), @('Nombre', 30), @('Valor actual', 12), @('Valor nuevo', 12))) {
        $i = $grilla.Columns.Add($col[0], $col[0])
        $grilla.Columns[$i].FillWeight = $col[1]
        $grilla.Columns[$i].MinimumWidth = 70
    }
    foreach ($f in @($Vista.Filas)) {
        $i = $grilla.Rows.Add($f.Accion, $f.Clave, $f.Nombre, $f.ValorActual, $f.ValorNuevo)
        foreach ($celda in $grilla.Rows[$i].Cells) { $celda.ToolTipText = [string]$celda.Value }
        if ($f.SinCambios) { $grilla.Rows[$i].DefaultCellStyle.ForeColor = [System.Drawing.Color]::Gray }
    }
    $tabla.Controls.Add($grilla, 0, 2)

    $botones = New-Object System.Windows.Forms.FlowLayoutPanel
    $botones.Dock = 'Fill'
    $botones.AutoSize = $true
    $botones.FlowDirection = 'RightToLeft'

    $btnCancelar = New-Object System.Windows.Forms.Button
    $btnCancelar.Name = 'btnCancelar'
    $btnCancelar.Text = 'Cancelar'
    $btnCancelar.AutoSize = $true
    $btnCancelar.DialogResult = [System.Windows.Forms.DialogResult]::Cancel

    $btnAplicar = New-Object System.Windows.Forms.Button
    $btnAplicar.Name = 'btnAplicar'
    $btnAplicar.Text = 'Aplicar'
    $btnAplicar.AutoSize = $true
    $btnAplicar.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $btnAplicar.Enabled = [bool]$Vista.HayCambios

    $botones.Controls.Add($btnCancelar)
    $botones.Controls.Add($btnAplicar)
    $tabla.Controls.Add($botones, 0, 3)

    # Seguridad: Enter y Esc cancelan; el foco arranca en "Cancelar".
    $form.AcceptButton = $btnCancelar
    $form.CancelButton = $btnCancelar
    $form.Add_Shown({ $btnCancelar.Focus() }.GetNewClosure())

    return $form
}

function Show-VistaPrevia {
    <#
    .SYNOPSIS
    Muestra la vista previa en una ventana y devuelve $true solo si el usuario toca "Aplicar".
    .DESCRIPTION
    Ventana modal. Cancelar es el botón predeterminado: Enter, Esc o cerrar la
    ventana cuentan como "cancelar". Si no hay cambios, "Aplicar" está deshabilitado.
    .PARAMETER Vista
    El objeto de ConvertTo-VistaPrevia.
    .EXAMPLE
    if (Show-VistaPrevia -Vista $vista) { Invoke-OpcionMpo -Opcion Desactivar }
    #>
    param([Parameter(Mandatory)] $Vista)
    $form = New-FormularioVistaPrevia -Vista $Vista
    try {
        $r = $form.ShowDialog()
        return ($r -eq [System.Windows.Forms.DialogResult]::OK)
    } finally {
        $form.Dispose()
    }
}

Export-ModuleMember -Function ConvertTo-VistaPrevia, Show-VistaPrevia
