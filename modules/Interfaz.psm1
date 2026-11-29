# =============================================================================
# Interfaz.psm1 — Ventana principal de ShareFix (Windows Forms)
# -----------------------------------------------------------------------------
# Secciones, de arriba hacia abajo (del menos al más invasivo):
#   Qué hacer        Botón "Diagnosticar" (solo lectura) y la lista ordenada en
#                    lenguaje simple que arma ConvertTo-QueHacer (Guias.psm1).
#   Diagnóstico      El detalle del diagnóstico y "Copiar".
#   Guías de Discord Aceleración por hardware y método de captura (no tocan el equipo).
#   Arreglos avanzados (opcional; la mayoría no los necesita):
#     Misma GPU para el navegador y Discord (HKCU, sin administrador).
#     MPO (último recurso). "Desactivar" pide permisos de administrador.
#     Deshacer: restaurar último cambio, elegir respaldo, volver al estado original.
#
# Toda acción que cambia algo: vista previa -> aplicar -> resultado -> log ->
# diagnóstico de nuevo. Si la acción necesita permisos y ShareFix no los tiene,
# avisa, se relanza con permisos (Arranque.psm1) y se cierra.
#
# SEGURIDAD: si la app corre con permisos, no abre otros programas. "Ver log"
# muestra el log dentro de la app; "Abrir carpeta" solo existe sin permisos;
# el link de NVIDIA solo se copia.
# PRIVACIDAD: todo lo que se muestra pasa por ConvertTo-RutaAnonima.
# =============================================================================

Import-Module (Join-Path $PSScriptRoot 'Diagnostico.psm1')
Import-Module (Join-Path $PSScriptRoot 'Respaldo.psm1')
Import-Module (Join-Path $PSScriptRoot 'Registro.psm1')
Import-Module (Join-Path $PSScriptRoot 'Restaurar.psm1')
Import-Module (Join-Path $PSScriptRoot 'GpuPreferencia.psm1')
Import-Module (Join-Path $PSScriptRoot 'Mpo.psm1')
Import-Module (Join-Path $PSScriptRoot 'Guias.psm1')
Import-Module (Join-Path $PSScriptRoot 'Log.psm1')
Import-Module (Join-Path $PSScriptRoot 'VistaPrevia.psm1')
Import-Module (Join-Path $PSScriptRoot 'Arranque.psm1')

Add-Type -AssemblyName System.Windows.Forms, System.Drawing

# La versión sale de Version.psm1 (único lugar donde está escrita).
Import-Module (Join-Path $PSScriptRoot 'Version.psm1')
$script:VersionApp = Get-VersionShareFix
$script:AnchoSeccion = 760
$script:Ui = @{}
$script:Estado = @{}


# =============================================================================
# Resumen del diagnóstico en lenguaje simple (con pruebas)
# =============================================================================

function Get-PropiedadSegura {
    # Interna: lee una propiedad que puede no existir (secciones del diagnóstico con error).
    param($Objeto, [string] $Propiedad)
    if ($null -eq $Objeto) { return $null }
    $p = $Objeto.PSObject.Properties[$Propiedad]
    if ($p) { return $p.Value }
    return $null
}

function New-LineaResumen {
    # Interna: una línea del resumen. Icono: '✓' bien, '•' informativo, '⚠' atención.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo crea un objeto con una línea de texto para la ventana; no cambia el sistema.')]
    param([string] $Icono, [string] $Texto)
    [pscustomobject]@{ Icono = $Icono; Texto = (ConvertTo-RutaAnonima $Texto) }
}

function ConvertTo-ResumenDiagnostico {
    <#
    .SYNOPSIS
    Convierte el diagnóstico en líneas simples para alguien que no sabe nada técnico.
    .DESCRIPTION
    Cada línea tiene un Icono ('✓' bien, '•' informativo, '⚠' atención) y un Texto
    anonimizado. Las secciones que fallaron aparecen con '⚠' y su error.
    .PARAMETER Diagnostico
    El objeto de Get-Diagnostico.
    .EXAMPLE
    ConvertTo-ResumenDiagnostico (Get-Diagnostico) | Format-Table
    #>
    param([Parameter(Mandatory)] $Diagnostico)
    $d = $Diagnostico
    $lineas = New-Object System.Collections.Generic.List[object]

    # Windows
    $s = Get-PropiedadSegura $d 'Sistema'
    if (Get-PropiedadSegura $s 'Error') { $lineas.Add((New-LineaResumen '⚠' $s.Error)) }
    elseif (Get-PropiedadSegura $s 'Nombre') { $lineas.Add((New-LineaResumen '✓' "Windows: $($s.Nombre) $($s.Version) (compilación $($s.Compilacion))")) }

    # Windows Insider (versión de prueba): solo se avisa si lo es.
    $ins = Get-PropiedadSegura $d 'Insider'
    if (Get-PropiedadSegura $ins 'Error') { $lineas.Add((New-LineaResumen '⚠' $ins.Error)) }
    elseif ($ins -and $ins.EsInsider) { $lineas.Add((New-LineaResumen '⚠' $ins.Mensaje)) }

    # GPUs
    $g = Get-PropiedadSegura $d 'Gpu'
    if (Get-PropiedadSegura $g 'Error') { $lineas.Add((New-LineaResumen '⚠' $g.Error)) }
    elseif ($g) {
        $fisicas = @(@(Get-PropiedadSegura $g 'Gpus') | Where-Object { $_ -and $_.EsFisica })
        $nombres = ($fisicas | ForEach-Object { $_.Nombre }) -join ' y '
        if ($fisicas.Count -eq 0)     { $lineas.Add((New-LineaResumen '⚠' 'No se detectó ninguna GPU física.')) }
        elseif ($fisicas.Count -eq 1) { $lineas.Add((New-LineaResumen '✓' "1 GPU: $nombres")) }
        else { $lineas.Add((New-LineaResumen '•' "$($fisicas.Count) GPUs: $nombres (equipo híbrido: ""Misma GPU"" en Arreglos avanzados puede ayudar)")) }
        foreach ($x in $fisicas | Where-Object { $_.SinDriverFabricante }) {
            $lineas.Add((New-LineaResumen '⚠' "$($x.Nombre) usa el driver genérico de Windows: instalá el driver del fabricante."))
        }
    }

    # HDR
    $h = Get-PropiedadSegura $d 'Hdr'
    if ($h) {
        if (-not $h.Detectado) { $lineas.Add((New-LineaResumen '⚠' 'No se pudo detectar el HDR (ver "Qué hacer").')) }
        elseif ($h.HayHdrActivo) {
            $con = (@($h.Monitores) | Where-Object { $_.HdrActivo -eq $true } | ForEach-Object { $_.Monitor }) -join ', '
            $lineas.Add((New-LineaResumen '⚠' "HDR activo en: $con (ver ""Qué hacer"")."))
        }
        else { $lineas.Add((New-LineaResumen '✓' 'HDR inactivo.')) }
    }

    # MPO y HAGS
    $m = Get-PropiedadSegura $d 'Mpo'
    if (Get-PropiedadSegura $m 'Error') { $lineas.Add((New-LineaResumen '⚠' $m.Error)) }
    elseif ($m) {
        $icono = if ($m.Estado -eq 'ValorNoEstandar') { '⚠' } else { '•' }
        $lineas.Add((New-LineaResumen $icono $m.Mensaje))
    }
    $hg = Get-PropiedadSegura $d 'Hags'
    if (Get-PropiedadSegura $hg 'Error') { $lineas.Add((New-LineaResumen '⚠' $hg.Error)) }
    elseif ($hg) { $lineas.Add((New-LineaResumen '•' $hg.Mensaje)) }

    # Navegadores
    $navTodos = @(Get-PropiedadSegura $d 'Navegadores')
    foreach ($e in $navTodos | Where-Object { Get-PropiedadSegura $_ 'Error' }) { $lineas.Add((New-LineaResumen '⚠' $e.Error)) }
    $nav = @($navTodos | Where-Object { (Get-PropiedadSegura $_ 'Nombre') -and $_.Existe })
    if ($nav.Count -eq 0) { $lineas.Add((New-LineaResumen '⚠' 'No se detectó ningún navegador.')) }
    else { $lineas.Add((New-LineaResumen '✓' ('Navegadores: ' + (($nav | ForEach-Object { $_.Nombre }) -join ', ')))) }

    # Aceleración por hardware de cada navegador: es solo información ('•'),
    # ningún estado es "malo" por sí solo (apagarla es el plan B de "Qué hacer").
    foreach ($a in @(Get-PropiedadSegura $d 'AceleracionNavegadores') | Where-Object { $_ }) {
        if (Get-PropiedadSegura $a 'Error') { $lineas.Add((New-LineaResumen '⚠' $a.Error)); continue }
        $lineas.Add((New-LineaResumen '•' $a.Mensaje))
    }

    # Discord
    $disTodos = @(Get-PropiedadSegura $d 'Discord')
    foreach ($e in $disTodos | Where-Object { Get-PropiedadSegura $_ 'Error' }) { $lineas.Add((New-LineaResumen '⚠' $e.Error)) }
    $dis = @($disTodos | Where-Object { Get-PropiedadSegura $_ 'Nombre' })
    if ($dis.Count -eq 0) { $lineas.Add((New-LineaResumen '⚠' 'No se encontró Discord instalado.')) }
    else { $lineas.Add((New-LineaResumen '✓' ('Discord: ' + (($dis | ForEach-Object { "$($_.Nombre) $($_.Version)" }) -join ', ')))) }

    # Aceleración por hardware de Discord: apagada es la causa más común (⚠).
    foreach ($a in @(Get-PropiedadSegura $d 'AceleracionDiscord') | Where-Object { $_ }) {
        if (Get-PropiedadSegura $a 'Error') { $lineas.Add((New-LineaResumen '⚠' $a.Error)); continue }
        $icono = if ($a.Encendida -eq $true) { '✓' } else { '⚠' }
        $lineas.Add((New-LineaResumen $icono $a.Mensaje))
    }

    $ab = Get-PropiedadSegura $d 'DiscordAbierto'
    if (Get-PropiedadSegura $ab 'Error') { $lineas.Add((New-LineaResumen '⚠' $ab.Error)) }
    elseif ($ab -and $ab.Abierto) { $lineas.Add((New-LineaResumen '⚠' 'Discord está abierto: cerralo por completo (también desde la bandeja) antes de aplicar cambios.')) }

    return $lineas.ToArray()
}

function ConvertTo-TextoDiagnostico {
    <#
    .SYNOPSIS
    Arma el texto del botón "Copiar" del diagnóstico (anonimizado).
    .PARAMETER Resumen
    Las líneas de ConvertTo-ResumenDiagnostico.
    .PARAMETER Fecha
    Fecha del diagnóstico. Por defecto, ahora.
    .EXAMPLE
    ConvertTo-TextoDiagnostico (ConvertTo-ResumenDiagnostico (Get-Diagnostico))
    #>
    param([object[]] $Resumen = @(), [datetime] $Fecha = (Get-Date))
    $lineas = @("$script:VersionApp - diagnóstico ($($Fecha.ToString('yyyy-MM-dd HH:mm')))")
    $lineas += @($Resumen | ForEach-Object { ConvertTo-RutaAnonima "$($_.Icono) $($_.Texto)" })
    $lineas += (Get-TextoPrivacidad)
    $lineas -join [Environment]::NewLine
}


# =============================================================================
# Piezas de la ventana
# =============================================================================

function New-Etiqueta {
    # Interna: etiqueta que se ajusta al ancho de la sección.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo crea un control de Windows Forms en memoria; no cambia el sistema.')]
    param([string] $Texto, [switch] $Negrita, [switch] $Titulo, $Color = $null)
    $l = New-Object System.Windows.Forms.Label
    $l.AutoSize = $true
    $l.MaximumSize = New-Object System.Drawing.Size(($script:AnchoSeccion - 40), 0)
    $l.Margin = New-Object System.Windows.Forms.Padding(3, 4, 3, 4)
    $l.Text = $Texto
    if ($Titulo)      { $l.Font = New-Object System.Drawing.Font('Segoe UI', 12, [System.Drawing.FontStyle]::Bold) }
    elseif ($Negrita) { $l.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold) }
    if ($Color) { $l.ForeColor = $Color }
    return $l
}

function New-Boton {
    # Interna: botón con texto y acción.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo crea un control de Windows Forms en memoria; no cambia el sistema.')]
    param([string] $Texto, [scriptblock] $AlHacerClic)
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Texto
    $b.AutoSize = $true
    $b.Padding = New-Object System.Windows.Forms.Padding(6, 2, 6, 2)
    if ($AlHacerClic) { $b.Add_Click($AlHacerClic) }
    return $b
}

function New-Fila {
    # Interna: fila horizontal de controles.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo crea un control de Windows Forms en memoria; no cambia el sistema.')]
    param()
    $f = New-Object System.Windows.Forms.FlowLayoutPanel
    $f.FlowDirection = 'LeftToRight'
    $f.WrapContents = $true
    $f.AutoSize = $true
    $f.AutoSizeMode = 'GrowAndShrink'
    $f.MaximumSize = New-Object System.Drawing.Size(($script:AnchoSeccion - 30), 0)
    $f.Margin = New-Object System.Windows.Forms.Padding(0, 2, 0, 2)
    return $f
}

function New-Seccion {
    # Interna: recuadro con título y un panel vertical adentro.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo crea un control de Windows Forms en memoria; no cambia el sistema.')]
    param([string] $Titulo)
    $g = New-Object System.Windows.Forms.GroupBox
    $g.Text = $Titulo
    $g.AutoSize = $true
    $g.AutoSizeMode = 'GrowAndShrink'
    $g.MinimumSize = New-Object System.Drawing.Size($script:AnchoSeccion, 0)
    $g.Padding = New-Object System.Windows.Forms.Padding(10, 6, 10, 8)
    $g.Margin = New-Object System.Windows.Forms.Padding(0, 6, 0, 6)

    $p = New-Object System.Windows.Forms.FlowLayoutPanel
    $p.FlowDirection = 'TopDown'
    $p.WrapContents = $false
    $p.AutoSize = $true
    $p.AutoSizeMode = 'GrowAndShrink'
    $p.Location = New-Object System.Drawing.Point(10, 22)
    $g.Controls.Add($p)
    return @{ Grupo = $g; Contenido = $p }
}

function Show-Mensaje {
    # Interna: ventana de mensaje (anonimizada).
    param([string] $Texto, [switch] $Advertencia)
    $icono = if ($Advertencia) { [System.Windows.Forms.MessageBoxIcon]::Warning } else { [System.Windows.Forms.MessageBoxIcon]::Information }
    [void][System.Windows.Forms.MessageBox]::Show((ConvertTo-RutaAnonima $Texto), 'ShareFix', [System.Windows.Forms.MessageBoxButtons]::OK, $icono)
}

function Show-DialogoTexto {
    <#
    .SYNOPSIS
    Muestra un texto largo de solo lectura (guías, log) dentro de la app.
    .DESCRIPTION
    POR QUÉ: con permisos de administrador, ShareFix no abre el Bloc de notas ni
    otros programas. El texto se muestra en un cuadro de solo lectura.
    Con -Link, agrega "Copiar link" (nunca abre el navegador).
    .PARAMETER Titulo
    Título de la ventana.
    .PARAMETER Texto
    Contenido.
    .PARAMETER Link
    Link para copiar (opcional).
    .EXAMPLE
    Show-DialogoTexto -Titulo 'Log' -Texto 'hola'
    #>
    param([string] $Titulo, [string] $Texto, [string] $Link = $null)
    $f = New-Object System.Windows.Forms.Form
    $f.Text = "ShareFix - $Titulo"
    $f.Size = New-Object System.Drawing.Size(640, 460)
    $f.StartPosition = 'CenterParent'
    $f.MinimizeBox = $false
    $f.Font = New-Object System.Drawing.Font('Segoe UI', 9)

    $caja = New-Object System.Windows.Forms.TextBox
    $caja.Multiline = $true
    $caja.ReadOnly = $true
    $caja.ScrollBars = 'Vertical'
    $caja.Dock = 'Fill'
    $caja.BackColor = [System.Drawing.SystemColors]::Window
    $caja.Text = ConvertTo-RutaAnonima ($Texto -replace "`r?`n", "`r`n")
    $f.Controls.Add($caja)

    $fila = New-Object System.Windows.Forms.FlowLayoutPanel
    $fila.Dock = 'Bottom'
    $fila.AutoSize = $true
    $fila.FlowDirection = 'RightToLeft'
    $btnCerrar = New-Object System.Windows.Forms.Button
    $btnCerrar.Text = 'Cerrar'
    $btnCerrar.AutoSize = $true
    $btnCerrar.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $fila.Controls.Add($btnCerrar)
    if ($Link) {
        $btnLink = New-Object System.Windows.Forms.Button
        $btnLink.Text = 'Copiar link'
        $btnLink.AutoSize = $true
        $btnLink.Tag = $Link
        $btnLink.Add_Click({ param($emisor) [System.Windows.Forms.Clipboard]::SetText([string]$emisor.Tag); $emisor.Text = 'Link copiado' })
        $fila.Controls.Add($btnLink)
    }
    $f.Controls.Add($fila)
    $f.AcceptButton = $btnCerrar
    $f.CancelButton = $btnCerrar
    $caja.SelectionStart = 0
    try { [void]$f.ShowDialog() } finally { $f.Dispose() }
}

function Show-Guia {
    # Interna: muestra una guía (Titulo, Pasos, Nota, Link) en un cuadro de texto.
    param($Guia)
    if ($null -eq $Guia) { return }
    $i = 0
    $texto = @($Guia.Titulo, '') + @($Guia.Pasos | ForEach-Object { $i++; "$i. $_" })
    if ($Guia.Nota) { $texto += @('', $Guia.Nota) }
    if ($Guia.Link) { $texto += @('', "Link: $($Guia.Link)") }
    Show-DialogoTexto -Titulo $Guia.Titulo -Texto ($texto -join "`r`n") -Link $Guia.Link
}

function Show-ElegirRespaldo {
    <#
    .SYNOPSIS
    Muestra la lista de respaldos y devuelve la ruta del elegido, o $null si se cancela.
    .EXAMPLE
    $ruta = Show-ElegirRespaldo
    #>
    $lista = @(Get-ListaRespaldo -CarpetaRespaldos $script:Estado.CarpetaRespaldos)
    if ($lista.Count -eq 0) { Show-Mensaje 'Todavía no hay respaldos.'; return $null }

    $f = New-Object System.Windows.Forms.Form
    $f.Text = 'ShareFix - Elegir respaldo'
    $f.Size = New-Object System.Drawing.Size(760, 420)
    $f.StartPosition = 'CenterParent'
    $f.MinimizeBox = $false
    $f.Font = New-Object System.Drawing.Font('Segoe UI', 9)

    $lv = New-Object System.Windows.Forms.ListView
    $lv.View = 'Details'
    $lv.FullRowSelect = $true
    $lv.MultiSelect = $false
    $lv.HideSelection = $false
    $lv.Dock = 'Fill'
    foreach ($c in @(@('Fecha', 140), @('Motivo', 400), @('Archivo', 190))) { [void]$lv.Columns.Add($c[0], $c[1]) }
    foreach ($r in $lista) {
        $fecha = try { ([datetime]::Parse([string]$r.Fecha)).ToString('dd/MM/yyyy HH:mm:ss') } catch { '(dañado)' }
        $motivo = if ($r.Legible) { [string]$r.Motivo } else { '(no se puede leer)' }
        $item = New-Object System.Windows.Forms.ListViewItem($fecha)
        [void]$item.SubItems.Add($motivo)
        [void]$item.SubItems.Add($r.Archivo)
        $item.Tag = $r.Ruta
        [void]$lv.Items.Add($item)
    }
    $f.Controls.Add($lv)

    $fila = New-Object System.Windows.Forms.FlowLayoutPanel
    $fila.Dock = 'Bottom'
    $fila.AutoSize = $true
    $fila.FlowDirection = 'RightToLeft'
    $btnCancelar = New-Object System.Windows.Forms.Button
    $btnCancelar.Text = 'Cancelar'
    $btnCancelar.AutoSize = $true
    $btnCancelar.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $btnElegir = New-Object System.Windows.Forms.Button
    $btnElegir.Text = 'Restaurar este respaldo'
    $btnElegir.AutoSize = $true
    $btnElegir.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $btnElegir.Enabled = $false
    $lv.Add_SelectedIndexChanged({ param($emisor) $script:Ui.BtnElegirOk.Enabled = ($emisor.SelectedItems.Count -gt 0) })
    $script:Ui.BtnElegirOk = $btnElegir
    $fila.Controls.Add($btnCancelar)
    $fila.Controls.Add($btnElegir)
    $f.Controls.Add($fila)
    $f.AcceptButton = $btnCancelar
    $f.CancelButton = $btnCancelar

    try {
        if ($f.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK -and $lv.SelectedItems.Count -gt 0) {
            return [string]$lv.SelectedItems[0].Tag
        }
        return $null
    } finally { $f.Dispose() }
}


# =============================================================================
# Acciones
# =============================================================================

function Set-Resultado {
    # Interna: muestra el último resultado abajo en la ventana.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo cambia el texto de una etiqueta de la ventana; no cambia el sistema.')]
    param([string] $Texto)
    if ($script:Ui.LblResultado) { $script:Ui.LblResultado.Text = 'Último resultado: ' + (ConvertTo-RutaAnonima $Texto) }
}

function Invoke-Seguro {
    # Interna: ejecuta una acción de la ventana; cualquier error se muestra y queda en el log.
    param([scriptblock] $Bloque)
    $form = $script:Ui.Form
    try {
        if ($form) { $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor }
        & $Bloque
    } catch {
        $mensaje = $_.Exception.Message
        $logEscrito = [bool](Write-LogShareFix -Nivel ERROR -Mensaje "Error inesperado: $mensaje")
        Show-Mensaje (Get-TextoErrorInesperado -Mensaje $mensaje -LogEscrito $logEscrito -EnVentana) -Advertencia
    } finally {
        if ($form) { $form.Cursor = [System.Windows.Forms.Cursors]::Default }
    }
}

function Confirm-VistaPrevia {
    # Interna: muestra la vista previa, la anota en el log y devuelve $true si el usuario confirmó.
    param([object[]] $Plan, [string] $Titulo, [string[]] $Advertencias = @(), [string] $PuntoRestauracion = '')
    $abierto = [bool](Get-PropiedadSegura (Get-PropiedadSegura $script:Estado.Diagnostico 'DiscordAbierto') 'Abierto')
    $vista = ConvertTo-VistaPrevia -Plan $Plan -Titulo $Titulo -Advertencias $Advertencias -DiscordAbierto $abierto -PuntoRestauracion $PuntoRestauracion
    $ok = Show-VistaPrevia -Vista $vista
    [void](Write-LogVistaPrevia -Vista $vista -Confirmado $ok)
    if (-not $ok) { Set-Resultado "$($Titulo): cancelado, no se cambió nada." }
    return $ok
}

function Complete-Accion {
    # Interna: anota el resultado, lo muestra y vuelve a diagnosticar.
    param([string] $Accion, $Resultado)
    [void](Write-LogResultado -Accion $Accion -Resultado $Resultado)
    $texto = [string]$Resultado.Mensaje
    foreach ($extra in @((Get-PropiedadSegura $Resultado 'AvisoDiscord')) + @(Get-PropiedadSegura $Resultado 'Avisos') + @(Get-PropiedadSegura $Resultado 'Advertencias')) {
        if ($extra -and $texto -notlike "*$extra*") { $texto += "`n`n$extra" }
    }
    $punto = Get-TextoPuntoResultado $Resultado
    if ($punto) {
        $texto += "`n`n$punto"
        [void](Write-LogShareFix -Nivel INFO -Mensaje $punto)
    }
    Set-Resultado "$($Accion): $($Resultado.Mensaje)"
    Show-Mensaje $texto -Advertencia:(-not $Resultado.Exito)
    Update-Diagnostico
}

function Get-TextoPuntoResultado {
    <#
    .SYNOPSIS
    Devuelve la frase del punto de restauración para el mensaje final, o $null si la acción no lo ofrece.
    .DESCRIPTION
    Solo "Desactivar MPO" ofrece punto de restauración. Para las demás acciones
    no se dice nada. El texto sale de ConvertTo-TextoPuntoRestauracion (Mpo.psm1).
    .PARAMETER Resultado
    El resultado de Invoke-OpcionMpo (u otra acción).
    .EXAMPLE
    Get-TextoPuntoResultado (Invoke-OpcionMpo -Opcion Desactivar -CrearPuntoRestauracion)
    #>
    param($Resultado)
    if ((Get-PropiedadSegura $Resultado 'Opcion') -ne 'Desactivar') { return $null }
    ConvertTo-TextoPuntoRestauracion (Get-PropiedadSegura $Resultado 'PuntoRestauracion')
}

function Request-Elevacion {
    <#
    .SYNOPSIS
    Avisa que hace falta permiso de administrador y, si el usuario acepta, relanza ShareFix con permisos.
    .DESCRIPTION
    "Cancelar" es la opción predeterminada. Si el aviso de Windows (UAC) se cancela,
    ShareFix sigue abierto y no cambia nada. Si el relanzamiento funcionó, esta
    ventana se cierra (nunca hay dos ShareFix a la vez).
    .PARAMETER Accion
    DesactivarMpo, RestaurarRespaldo o EstadoOriginal.
    .PARAMETER RutaRespaldo
    Para RestaurarRespaldo.
    .PARAMETER CrearPuntoRestauracion
    Para DesactivarMpo.
    .EXAMPLE
    Request-Elevacion -Accion DesactivarMpo -CrearPuntoRestauracion
    #>
    param([string] $Accion, [string] $RutaRespaldo, [switch] $CrearPuntoRestauracion)
    $r = [System.Windows.Forms.MessageBox]::Show(
        'Para esto hace falta permiso de administrador. ShareFix se va a cerrar y volver a abrir con permisos.',
        'ShareFix', [System.Windows.Forms.MessageBoxButtons]::OKCancel,
        [System.Windows.Forms.MessageBoxIcon]::Information, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
    if ($r -ne [System.Windows.Forms.DialogResult]::OK) { Set-Resultado 'Cancelado: no se cambió nada.'; return }

    $argumentos = New-ArgumentoRelanzar -RutaScript $script:Estado.RutaScript -SidOriginal (Get-SidActual) `
        -AccionPendiente $Accion -RutaRespaldo $RutaRespaldo -CrearPuntoRestauracion:$CrearPuntoRestauracion
    $lanzado = Start-ShareFixElevado -Argumentos $argumentos
    if ($lanzado.Lanzado) {
        [void](Write-LogShareFix -Nivel INFO -Mensaje "Se relanza ShareFix con permisos de administrador para: $Accion")
        $script:Ui.Form.Close()
    } else {
        [void](Write-LogShareFix -Nivel AVISO -Mensaje $lanzado.Mensaje)
        Set-Resultado $lanzado.Mensaje
        Show-Mensaje $lanzado.Mensaje -Advertencia
    }
}

function Update-Diagnostico {
    # Interna: corre el diagnóstico (solo lectura), lo anota en el log de la
    # sesión y actualiza todas las secciones de la ventana.
    [CmdletBinding(SupportsShouldProcess)]
    param()
    # ShouldProcess: con -WhatIf no se cambia nada. La app nunca usa -WhatIf: la
    # confirmación del usuario sigue siendo la vista previa (Show-VistaPrevia).
    if (-not $PSCmdlet.ShouldProcess('log de la sesión', 'Diagnosticar y anotar el resultado')) { return }
    $d = Get-Diagnostico
    $script:Estado.Diagnostico = $d
    [void](Write-LogDiagnostico -Diagnostico $d)
    $ui = $script:Ui

    # Qué hacer: la lista ordenada según el diagnóstico.
    # El aviso de HDR se guarda antes porque el botón "Ver cómo probar sin HDR" lo usa.
    $script:Estado.AvisoHdr = Get-AvisoHdr -HayHdrActivo (Get-PropiedadSegura $d.Hdr 'HayHdrActivo')
    Update-QueHacer -Diagnostico $d

    # Diagnóstico (detalle).
    $resumen = ConvertTo-ResumenDiagnostico $d
    $script:Estado.Resumen = $resumen
    $ui.PanelResumen.SuspendLayout()
    $ui.PanelResumen.Controls.Clear()
    foreach ($l in $resumen) {
        $color = switch ($l.Icono) { '✓' { [System.Drawing.Color]::DarkGreen } '⚠' { [System.Drawing.Color]::DarkOrange } default { $null } }
        $ui.PanelResumen.Controls.Add((New-Etiqueta "$($l.Icono)  $($l.Texto)" -Color $color))
    }
    $ui.PanelResumen.ResumeLayout()
    $ui.BtnCopiar.Enabled = $true

    # Arreglos avanzados: misma GPU.
    $cant = [int](Get-PropiedadSegura $d.Gpu 'CantidadFisicas')
    $script:Estado.CantidadGpu = $cant
    $aplica = Test-AplicaPreferenciaGpu -CantidadGpuFisicas $cant
    $script:Estado.AplicaGpu = $aplica.Aplica
    $ui.LblAplicaGpu.Text = $aplica.Mensaje

    $marcados = @($ui.PanelNavegadores.Controls | Where-Object { $_.Checked } | ForEach-Object { [string]$_.Tag })
    $ui.PanelNavegadores.Controls.Clear()
    foreach ($n in @($d.Navegadores | Where-Object { (Get-PropiedadSegura $_ 'Ejecutable') -and $_.Existe })) {
        $cb = New-Object System.Windows.Forms.CheckBox
        $cb.Text = $n.Nombre
        $cb.Tag = $n.Ejecutable
        $cb.AutoSize = $true
        $cb.Checked = ($marcados -contains $n.Ejecutable)
        $cb.Add_CheckedChanged({ Update-BotonGpu })
        $ui.PanelNavegadores.Controls.Add($cb)
    }
    $script:Estado.Discord = @($d.Discord | Where-Object { (Get-PropiedadSegura $_ 'Ejecutable') -and $_.Existe })
    $estadosDiscord = @(Get-EstadoPreferenciaDiscord -Discord $script:Estado.Discord)
    $mensajes = @($estadosDiscord | Where-Object { $_.Mensaje } | ForEach-Object { "⚠ $($_.Mensaje)" })
    if ($script:Estado.Discord.Count -eq 0) { $mensajes += '⚠ No se encontró Discord instalado: este paso necesita Discord.' }
    $ui.LblDiscordGpu.Text = $mensajes -join "`n"
    $ui.LblDiscordGpu.Visible = ($mensajes.Count -gt 0)
    $script:Estado.Huerfanos = @($estadosDiscord | ForEach-Object { $_.Huerfanos } | Where-Object { $_ } | ForEach-Object { $_.Nombre })
    $ui.BtnLimpiar.Visible = ($script:Estado.Huerfanos.Count -gt 0)
    foreach ($c in @($ui.PanelNavegadores, $ui.PanelGpu)) { $c.Enabled = $aplica.Aplica }
    Update-BotonGpu

    # Habilitar las secciones que esperaban el diagnóstico.
    foreach ($s in @($ui.SeccionGuias, $ui.SeccionGpu, $ui.SeccionMpo)) { $s.Enabled = $true }
    Update-BotonMpo
    Update-BotonesDeshacer   # después de cada acción puede haber un respaldo nuevo
    Update-AltoVentana       # el resumen agrega líneas: ajustar el alto
}

function New-BotonQueHacer {
    <#
    .SYNOPSIS
    Crea el botón que acompaña una línea de "Qué hacer", o devuelve $null (interna).
    .DESCRIPTION
    Ningún botón cambia nada: abren una guía o llevan a otra sección de la ventana.
      GuiaAceleracionDiscord -> guía para encender la aceleración de Discord.
      GuiaHdr                -> cómo probar sin HDR (ShareFix nunca lo desactiva).
      AvanzadoGpu            -> desplaza la ventana hasta "Misma GPU".
    .PARAMETER Accion
    El valor Accion de la línea (de ConvertTo-QueHacer).
    .EXAMPLE
    New-BotonQueHacer -Accion 'GuiaHdr'
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo crea un botón; sus acciones abren guías o desplazan la ventana, nunca cambian el sistema.')]
    param([string] $Accion)
    switch ($Accion) {
        'GuiaAceleracionDiscord' { return (New-Boton 'Ver guía: aceleración de Discord' { Invoke-Seguro { Show-Guia (Get-GuiaAceleracionDiscord) } }) }
        'GuiaHdr'                { return (New-Boton 'Ver cómo probar sin HDR' { Invoke-Seguro { Show-Guia $script:Estado.AvisoHdr } }) }
        'AvanzadoGpu'            { return (New-Boton 'Ir a "Misma GPU"' { Invoke-Seguro { $script:Ui.Raiz.ScrollControlIntoView($script:Ui.SeccionGpu) } }) }
    }
    return $null
}

function Update-QueHacer {
    <#
    .SYNOPSIS
    Dibuja la lista "Qué hacer" a partir del diagnóstico (interna).
    .DESCRIPTION
    Pide los 4 puntos a ConvertTo-QueHacer (Guias.psm1) y los muestra: el título
    de cada punto en negrita y sus líneas con sangría, en verde (✓), naranja (⚠)
    o negro (•). Si una línea trae Accion, abajo va su botón (uno por acción y
    por punto, aunque varias líneas lo pidan). Los textos pasan por
    ConvertTo-RutaAnonima. Solo dibuja: no cambia nada del equipo.
    .PARAMETER Diagnostico
    El objeto de Get-Diagnostico.
    .EXAMPLE
    Update-QueHacer -Diagnostico (Get-Diagnostico)
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo redibuja la lista "Qué hacer" en la ventana; no cambia el sistema.')]
    param([Parameter(Mandatory)] $Diagnostico)
    $ui = $script:Ui
    $panel = $ui.PanelQueHacer
    $panel.SuspendLayout()
    $panel.Controls.Clear()
    foreach ($p in ConvertTo-QueHacer $Diagnostico) {
        $titulo = New-Etiqueta "$($p.Numero)) $($p.Titulo)" -Negrita
        $titulo.Margin = New-Object System.Windows.Forms.Padding(3, 8, 3, 2)
        $panel.Controls.Add($titulo)
        $acciones = @()
        foreach ($l in $p.Lineas) {
            $color = switch ($l.Icono) { '✓' { [System.Drawing.Color]::DarkGreen } '⚠' { [System.Drawing.Color]::DarkOrange } default { $null } }
            $et = New-Etiqueta (ConvertTo-RutaAnonima "$($l.Icono)  $($l.Texto)") -Color $color
            $et.Margin = New-Object System.Windows.Forms.Padding(20, 2, 3, 2)
            $et.MaximumSize = New-Object System.Drawing.Size(($script:AnchoSeccion - 60), 0)
            $panel.Controls.Add($et)
            if ($l.Accion -and $acciones -notcontains $l.Accion) {
                $acciones += $l.Accion
                $b = New-BotonQueHacer -Accion $l.Accion
                if ($b) { $b.Margin = New-Object System.Windows.Forms.Padding(20, 2, 3, 4); $panel.Controls.Add($b) }
            }
        }
    }
    $panel.ResumeLayout()
}

function Update-BotonGpu {
    # Interna: "Aplicar misma GPU" solo con GPU elegida, al menos un navegador y Discord.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo habilita o deshabilita controles de la ventana; no cambia el sistema.')]
    param()
    $ui = $script:Ui
    $hayNav = @($ui.PanelNavegadores.Controls | Where-Object { $_.Checked }).Count -gt 0
    $hayGpu = $ui.RbAhorro.Checked -or $ui.RbAlto.Checked
    $ui.BtnAplicarGpu.Enabled = [bool]($script:Estado.AplicaGpu -and $hayNav -and $hayGpu -and $script:Estado.Discord.Count -gt 0)
}

function Update-BotonMpo {
    # Interna: "Aplicar opción de MPO" solo con una opción elegida.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo habilita o deshabilita controles de la ventana; no cambia el sistema.')]
    param()
    $ui = $script:Ui
    $ui.ChkPunto.Visible = $ui.RbDesactivar.Checked
    $ui.BtnAplicarMpo.Enabled = ($ui.RbNoTocar.Checked -or $ui.RbGuia.Checked -or $ui.RbDesactivar.Checked)
}

function Invoke-AplicarGpu {
    # Interna: Arreglos avanzados, misma GPU.
    $ui = $script:Ui
    $exes = @($ui.PanelNavegadores.Controls | Where-Object { $_.Checked } | ForEach-Object { [string]$_.Tag }) +
            @($script:Estado.Discord | ForEach-Object { $_.Ejecutable })
    $pref = if ($ui.RbAlto.Checked) { 2 } else { 1 }
    $plan = @(Get-PlanCambio -Entradas @(New-CambioPreferenciaGpu -Ejecutable $exes -Preferencia $pref))
    if (-not (Confirm-VistaPrevia -Plan $plan -Titulo 'Misma GPU para el navegador y Discord')) { return }
    $r = Set-PreferenciaGpu -Ejecutable $exes -Preferencia $pref -CantidadGpuFisicas $script:Estado.CantidadGpu
    Complete-Accion -Accion 'Misma GPU' -Resultado $r
}

function Invoke-LimpiarHuerfanos {
    # Interna: borra preferencias de versiones viejas de Discord.
    $plan = @(Get-PlanCambio -Entradas @($script:Estado.Huerfanos | ForEach-Object { New-EntradaCambio -Clave 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' -Nombre $_ -Borrar }))
    if (-not (Confirm-VistaPrevia -Plan $plan -Titulo 'Limpiar preferencias viejas de Discord')) { return }
    $r = Remove-PreferenciaGpuHuerfana -Huerfano $script:Estado.Huerfanos
    Complete-Accion -Accion 'Limpiar preferencias viejas de Discord' -Resultado $r
}

function Invoke-AplicarMpo {
    # Interna: Arreglos avanzados, MPO.
    $ui = $script:Ui
    if ($ui.RbNoTocar.Checked) {
        Complete-Accion -Accion 'MPO: no tocarlo' -Resultado (Invoke-OpcionMpo -Opcion NoTocar)
        return
    }
    if ($ui.RbGuia.Checked) {
        $r = Invoke-OpcionMpo -Opcion Guia
        Complete-Accion -Accion 'MPO: guía de NVIDIA' -Resultado $r
        if ($r.Guia) { Show-Guia $r.Guia }
        return
    }
    $plan = @(Get-PlanCambio -Entradas @(New-CambioMpo))
    if ((Test-RequiereAdministrador -Plan $plan) -and -not $script:Estado.EsAdministrador) {
        Request-Elevacion -Accion DesactivarMpo -CrearPuntoRestauracion:$ui.ChkPunto.Checked
        return
    }
    $punto = if ($ui.ChkPunto.Checked) { 'Crear' } else { 'NoCrear' }
    if (-not (Confirm-VistaPrevia -Plan $plan -Titulo 'Desactivar MPO' -PuntoRestauracion $punto)) { return }
    Complete-Accion -Accion 'MPO: desactivar' -Resultado (Invoke-OpcionMpo -Opcion Desactivar -CrearPuntoRestauracion:$ui.ChkPunto.Checked)
}

function Invoke-RestaurarRuta {
    # Interna: restaura un respaldo concreto (pide permisos solo si cambia algo de HKLM).
    param([string] $Ruta)
    $lectura = Read-Respaldo -Ruta $Ruta
    if (-not $lectura.Valido) {
        [void](Write-LogShareFix -Nivel ERROR -Mensaje "Restaurar $(Split-Path -Leaf $Ruta): $($lectura.Error)")
        Show-Mensaje "$($lectura.Error) No se cambió nada." -Advertencia
        return
    }
    $plan = @(Get-PlanRestauracion -Entradas $lectura.Datos.entradas)
    if ((Test-RequiereAdministrador -Plan $plan) -and -not $script:Estado.EsAdministrador) {
        Request-Elevacion -Accion RestaurarRespaldo -RutaRespaldo $Ruta
        return
    }
    if (-not (Confirm-VistaPrevia -Plan $plan -Titulo "Restaurar $(Split-Path -Leaf $Ruta)")) { return }
    Complete-Accion -Accion 'Restaurar' -Resultado (Restore-Respaldo -Ruta $Ruta)
}

function Invoke-RestaurarUltimo {
    # Interna: "Restaurar último cambio".
    $ultimo = Get-ListaRespaldo -CarpetaRespaldos $script:Estado.CarpetaRespaldos | Select-Object -First 1
    if ($null -eq $ultimo) { Show-Mensaje 'Todavía no hay respaldos.'; return }
    Invoke-RestaurarRuta -Ruta $ultimo.Ruta
}

function Invoke-EstadoOriginal {
    # Interna: "Volver al estado original".
    $original = Get-EstadoOriginal -CarpetaRespaldos $script:Estado.CarpetaRespaldos
    if ($original.Entradas.Count -eq 0) {
        Show-Mensaje (@('No hay respaldos válidos para volver al estado original. No se cambió nada.') + @($original.Advertencias) -join "`n`n") -Advertencia
        return
    }
    $plan = @(Get-PlanRestauracion -Entradas $original.Entradas)
    if ((Test-RequiereAdministrador -Plan $plan) -and -not $script:Estado.EsAdministrador) {
        Request-Elevacion -Accion EstadoOriginal
        return
    }
    if (-not (Confirm-VistaPrevia -Plan $plan -Titulo 'Volver al estado original' -Advertencias $original.Advertencias)) { return }
    Complete-Accion -Accion 'Volver al estado original' -Resultado (Restore-EstadoOriginal)
}

function Test-HayRespaldo {
    <#
    .SYNOPSIS
    Devuelve $true si hay al menos un respaldo en la carpeta de respaldos.
    .DESCRIPTION
    POR QUÉ: los botones de Deshacer no tienen nada que restaurar sin respaldos,
    así que quedan deshabilitados hasta que exista uno. Cuenta cualquier
    respaldo-AAAAMMDD-HHMMSS.json (Get-ListaRespaldo); la validación completa
    se hace al restaurar. Solo lee: no crea la carpeta.
    .PARAMETER CarpetaRespaldos
    Carpeta a revisar. Por defecto %LOCALAPPDATA%\ShareFix\backups.
    .EXAMPLE
    Test-HayRespaldo
    #>
    param([string] $CarpetaRespaldos = (Get-CarpetaRespaldo))
    @(Get-ListaRespaldo -CarpetaRespaldos $CarpetaRespaldos).Count -gt 0
}

function Update-BotonesDeshacer {
    # Interna: habilita los botones de Deshacer solo si hay respaldos ("Copiar ruta" siempre).
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo habilita o deshabilita controles de la ventana; no cambia el sistema.')]
    param()
    $ui = $script:Ui
    $hay = [bool](Test-HayRespaldo -CarpetaRespaldos $script:Estado.CarpetaRespaldos)
    foreach ($b in @($ui.BtnRestaurarUltimo, $ui.BtnElegirRespaldo, $ui.BtnEstadoOriginal)) { $b.Enabled = $hay }
    $ui.LblSinRespaldos.Visible = -not $hay
}

function Update-AltoVentana {
    <#
    .SYNOPSIS
    Ajusta el alto de la ventana al contenido, sin pasarse del alto de la pantalla (interna).
    .DESCRIPTION
    POR QUÉ: con un alto fijo quedaba mucho espacio vacío abajo. Se mide el
    contenido del panel principal y se usa ese alto; si no entra en la pantalla
    (sin la barra de tareas), se usa el máximo y queda la barra de desplazamiento.
    .EXAMPLE
    Update-AltoVentana
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo cambia el alto de la ventana; no cambia el sistema.')]
    param()
    $ui = $script:Ui
    if (-not $ui.Form -or -not $ui.Raiz) { return }
    $ui.Raiz.PerformLayout()
    $contenido = 0
    # Bottom es relativo a la parte visible: se resta AutoScrollPosition.Y (negativo si hay desplazamiento).
    foreach ($c in $ui.Raiz.Controls) { if ($c.Visible) { $contenido = [Math]::Max($contenido, $c.Bottom - $ui.Raiz.AutoScrollPosition.Y + $c.Margin.Bottom) } }
    $contenido += $ui.Raiz.Padding.Bottom
    $bordes = $ui.Form.Height - $ui.Form.ClientSize.Height
    $maximo = [System.Windows.Forms.Screen]::FromControl($ui.Form).WorkingArea.Height
    $ui.Form.Height = [Math]::Min($contenido + $bordes, $maximo)
}

function Show-Log {
    # Interna: muestra el log de la sesión dentro de la app (nunca abre el Bloc de notas).
    $ruta = Get-RutaLog
    $texto = if ($ruta -and (Test-Path -LiteralPath $ruta)) { [IO.File]::ReadAllText($ruta) } else { 'Todavía no hay actividad registrada en esta sesión.' }
    Show-DialogoTexto -Titulo 'Log de esta sesión' -Texto $texto
}


# =============================================================================
# Ventana principal
# =============================================================================

function Show-VentanaPrincipal {
    <#
    .SYNOPSIS
    Muestra la ventana principal de ShareFix.
    .DESCRIPTION
    Antes de diagnosticar, las guías de Discord, Misma GPU y MPO están deshabilitadas. Ningún botón de
    opción viene marcado y los navegadores empiezan sin marcar.
    Con permisos de administrador: no aparece "Abrir carpeta" (solo "Copiar ruta").
    .PARAMETER EsAdministrador
    Si ShareFix corre con permisos.
    .PARAMETER RutaScript
    Ruta de ShareFix.ps1 (para relanzar con permisos).
    .PARAMETER CarpetaRespaldos
    Carpeta de respaldos. Por defecto %LOCALAPPDATA%\ShareFix\backups.
    .EXAMPLE
    Show-VentanaPrincipal -EsAdministrador $false -RutaScript $PSCommandPath
    #>
    param([bool] $EsAdministrador, [string] $RutaScript, [string] $CarpetaRespaldos = (Get-CarpetaRespaldo))

    $script:Estado = @{
        EsAdministrador = $EsAdministrador; RutaScript = $RutaScript; CarpetaRespaldos = $CarpetaRespaldos
        Diagnostico = $null; Resumen = @(); CantidadGpu = 0; AplicaGpu = $false
        Discord = @(); Huerfanos = @(); AvisoHdr = $null
    }
    $script:Ui = @{}
    $ui = $script:Ui

    $form = New-Object System.Windows.Forms.Form
    $form.Text = $script:VersionApp
    $form.Size = New-Object System.Drawing.Size(830, 860)
    $form.MinimumSize = New-Object System.Drawing.Size(830, 400)
    $form.StartPosition = 'CenterScreen'
    $form.Font = New-Object System.Drawing.Font('Segoe UI', 9)
    $ui.Form = $form

    $raiz = New-Object System.Windows.Forms.FlowLayoutPanel
    $raiz.Dock = 'Fill'
    $raiz.FlowDirection = 'TopDown'
    $raiz.WrapContents = $false
    $raiz.AutoScroll = $true
    $raiz.Padding = New-Object System.Windows.Forms.Padding(12)
    $form.Controls.Add($raiz)
    $ui.Raiz = $raiz

    # Encabezado.
    $raiz.Controls.Add((New-Etiqueta 'ShareFix · Pantalla negra al compartir el navegador en Discord' -Titulo))
    $raiz.Controls.Add((New-Etiqueta (Get-TextoLema)))
    $raiz.Controls.Add((New-Etiqueta (Get-TextoPrivacidad)))
    $modo = if ($EsAdministrador) { 'Modo: con permisos de administrador' } else { 'Modo: sin permisos de administrador' }
    $raiz.Controls.Add((New-Etiqueta $modo -Negrita -Color $(if ($EsAdministrador) { [System.Drawing.Color]::DarkRed } else { [System.Drawing.Color]::DimGray })))

    # Qué hacer (arriba de todo): "Diagnosticar" y la lista ordenada.
    $s = New-Seccion 'Qué hacer'
    $fila = New-Fila
    $ui.BtnDiagnosticar = New-Boton 'Diagnosticar' { Invoke-Seguro { Update-Diagnostico } }
    $fila.Controls.Add($ui.BtnDiagnosticar)
    $fila.Controls.Add((New-Etiqueta 'Revisa tu equipo. No cambia nada.' -Color ([System.Drawing.Color]::DimGray)))
    $s.Contenido.Controls.Add($fila)
    $ui.PanelQueHacer = New-Object System.Windows.Forms.FlowLayoutPanel
    $ui.PanelQueHacer.FlowDirection = 'TopDown'; $ui.PanelQueHacer.WrapContents = $false
    $ui.PanelQueHacer.AutoSize = $true; $ui.PanelQueHacer.AutoSizeMode = 'GrowAndShrink'
    $ui.PanelQueHacer.Controls.Add((New-Etiqueta 'Tocá "Diagnosticar" para empezar. Después vas a ver acá qué hacer, en orden.'))
    $s.Contenido.Controls.Add($ui.PanelQueHacer)
    $raiz.Controls.Add($s.Grupo)

    # Diagnóstico (detalle) y "Copiar".
    $s = New-Seccion 'Diagnóstico (detalle)'
    $ui.BtnCopiar = New-Boton 'Copiar' {
        Invoke-Seguro {
            [System.Windows.Forms.Clipboard]::SetText((ConvertTo-TextoDiagnostico $script:Estado.Resumen))
            Set-Resultado 'Diagnóstico copiado al portapapeles (sin tu nombre de usuario).'
        }
    }
    $ui.BtnCopiar.Enabled = $false
    $fila = New-Fila
    $fila.Controls.Add($ui.BtnCopiar)
    $s.Contenido.Controls.Add($fila)
    $ui.PanelResumen = New-Object System.Windows.Forms.FlowLayoutPanel
    $ui.PanelResumen.FlowDirection = 'TopDown'; $ui.PanelResumen.WrapContents = $false
    $ui.PanelResumen.AutoSize = $true; $ui.PanelResumen.AutoSizeMode = 'GrowAndShrink'
    $ui.PanelResumen.Controls.Add((New-Etiqueta 'Aparece después de diagnosticar.' -Color ([System.Drawing.Color]::DimGray)))
    $s.Contenido.Controls.Add($ui.PanelResumen)
    $raiz.Controls.Add($s.Grupo)

    # Guías de Discord: primero la de aceleración (arreglo más común), después la de captura.
    $s = New-Seccion 'Guías de Discord (no tocan tu equipo)'
    $fila = New-Fila
    $fila.Controls.Add((New-Boton 'Ver guía: aceleración' { Invoke-Seguro { Show-Guia (Get-GuiaAceleracionDiscord) } }))
    $fila.Controls.Add((New-Boton 'Ver guía: método de captura' { Invoke-Seguro { Show-Guia (Get-GuiaCapturaDiscord) } }))
    $s.Contenido.Controls.Add($fila)
    $ui.SeccionGuias = $s.Grupo
    $raiz.Controls.Add($s.Grupo)

    # Arreglos avanzados (opcional): Misma GPU, MPO y Deshacer.
    # POR QUÉ separados: son los únicos que cambian el equipo y casi nadie los necesita.
    $lbl = New-Etiqueta 'Arreglos avanzados (opcional)' -Titulo
    $lbl.Margin = New-Object System.Windows.Forms.Padding(3, 14, 3, 2)
    $raiz.Controls.Add($lbl)
    $raiz.Controls.Add((New-Etiqueta 'La mayoría no los necesita. Estos sí cambian tu equipo, siempre con respaldo y vista previa antes.' -Color ([System.Drawing.Color]::DimGray)))

    # Avanzado: misma GPU.
    $s = New-Seccion 'Misma GPU para el navegador y Discord'
    $ui.LblAplicaGpu = New-Etiqueta ''
    $s.Contenido.Controls.Add($ui.LblAplicaGpu)
    $s.Contenido.Controls.Add((New-Etiqueta 'Navegador que compartís:'))
    $ui.PanelNavegadores = New-Fila
    $s.Contenido.Controls.Add($ui.PanelNavegadores)
    $s.Contenido.Controls.Add((New-Etiqueta 'GPU (Discord siempre se incluye):'))
    $ui.PanelGpu = New-Fila
    $opciones = (Get-OpcionPreferenciaGpu)
    $ui.RbAhorro = New-Object System.Windows.Forms.RadioButton
    $ui.RbAhorro.Text = ($opciones.Opciones | Where-Object Valor -eq 1).Texto; $ui.RbAhorro.AutoSize = $true
    $ui.RbAlto = New-Object System.Windows.Forms.RadioButton
    $ui.RbAlto.Text = ($opciones.Opciones | Where-Object Valor -eq 2).Texto; $ui.RbAlto.AutoSize = $true
    foreach ($rb in @($ui.RbAhorro, $ui.RbAlto)) { $rb.Checked = $false; $rb.Add_CheckedChanged({ Update-BotonGpu }); $ui.PanelGpu.Controls.Add($rb) }
    $s.Contenido.Controls.Add($ui.PanelGpu)
    $s.Contenido.Controls.Add((New-Etiqueta "Pista: $($opciones.Pista)" -Color ([System.Drawing.Color]::DimGray)))
    $ui.LblDiscordGpu = New-Etiqueta '' -Color ([System.Drawing.Color]::DarkOrange)
    $ui.LblDiscordGpu.Visible = $false
    $s.Contenido.Controls.Add($ui.LblDiscordGpu)
    $fila = New-Fila
    $ui.BtnAplicarGpu = New-Boton 'Aplicar misma GPU' { Invoke-Seguro { Invoke-AplicarGpu } }
    $ui.BtnAplicarGpu.Enabled = $false
    $ui.BtnLimpiar = New-Boton 'Limpiar preferencias viejas de Discord' { Invoke-Seguro { Invoke-LimpiarHuerfanos } }
    $ui.BtnLimpiar.Visible = $false
    $fila.Controls.Add($ui.BtnAplicarGpu); $fila.Controls.Add($ui.BtnLimpiar)
    $s.Contenido.Controls.Add($fila)
    $ui.SeccionGpu = $s.Grupo
    $raiz.Controls.Add($s.Grupo)

    # Avanzado: MPO.
    $s = New-Seccion 'MPO (último recurso)'
    $ui.PanelMpo = New-Object System.Windows.Forms.FlowLayoutPanel
    $ui.PanelMpo.FlowDirection = 'TopDown'; $ui.PanelMpo.AutoSize = $true; $ui.PanelMpo.WrapContents = $false
    $ui.RbNoTocar = New-Object System.Windows.Forms.RadioButton
    $ui.RbNoTocar.Text = 'No tocarlo (solo se guarda un respaldo del estado)'
    $ui.RbGuia = New-Object System.Windows.Forms.RadioButton
    $ui.RbGuia.Text = 'Ver la guía oficial de NVIDIA (no cambia nada)'
    $ui.RbDesactivar = New-Object System.Windows.Forms.RadioButton
    $ui.RbDesactivar.Text = 'Desactivarlo (pide permiso de administrador · hay que reiniciar Windows)'
    foreach ($rb in @($ui.RbNoTocar, $ui.RbGuia, $ui.RbDesactivar)) {
        $rb.AutoSize = $true; $rb.Checked = $false
        $rb.Add_CheckedChanged({ Update-BotonMpo })
        $ui.PanelMpo.Controls.Add($rb)
    }
    $s.Contenido.Controls.Add($ui.PanelMpo)
    $ui.ChkPunto = New-Object System.Windows.Forms.CheckBox
    $ui.ChkPunto.Text = 'Crear punto de restauración de Windows'
    $ui.ChkPunto.AutoSize = $true
    $ui.ChkPunto.Checked = $true
    $ui.ChkPunto.Visible = $false
    $ui.ChkPunto.Margin = New-Object System.Windows.Forms.Padding(24, 0, 3, 3)
    $s.Contenido.Controls.Add($ui.ChkPunto)
    $fila = New-Fila
    $ui.BtnAplicarMpo = New-Boton 'Aplicar opción de MPO' { Invoke-Seguro { Invoke-AplicarMpo } }
    $ui.BtnAplicarMpo.Enabled = $false
    $fila.Controls.Add($ui.BtnAplicarMpo)
    $s.Contenido.Controls.Add($fila)
    $ui.SeccionMpo = $s.Grupo
    $raiz.Controls.Add($s.Grupo)

    # Hasta diagnosticar, las guías y los arreglos avanzados quedan deshabilitados.
    foreach ($p in @($ui.SeccionGuias, $ui.SeccionGpu, $ui.SeccionMpo)) { $p.Enabled = $false }

    # Avanzado: Deshacer.
    $s = New-Seccion 'Deshacer'
    $fila = New-Fila
    # Deshabilitados hasta que exista un respaldo (Update-BotonesDeshacer).
    $ui.BtnRestaurarUltimo = New-Boton 'Restaurar último cambio' { Invoke-Seguro { Invoke-RestaurarUltimo } }
    $ui.BtnElegirRespaldo  = New-Boton 'Elegir respaldo...' { Invoke-Seguro { $r = Show-ElegirRespaldo; if ($r) { Invoke-RestaurarRuta -Ruta $r } } }
    $ui.BtnEstadoOriginal  = New-Boton 'Volver al estado original' { Invoke-Seguro { Invoke-EstadoOriginal } }
    foreach ($b in @($ui.BtnRestaurarUltimo, $ui.BtnElegirRespaldo, $ui.BtnEstadoOriginal)) { $fila.Controls.Add($b) }
    $s.Contenido.Controls.Add($fila)
    $ui.LblSinRespaldos = New-Etiqueta 'Todavía no hay respaldos: se crean solos antes del primer cambio.' -Color ([System.Drawing.Color]::DimGray)
    $s.Contenido.Controls.Add($ui.LblSinRespaldos)
    $s.Contenido.Controls.Add((New-Etiqueta ('Respaldos: ' + (ConvertTo-RutaAnonima $CarpetaRespaldos)) -Color ([System.Drawing.Color]::DimGray)))
    $fila = New-Fila
    if (-not $EsAdministrador) {
        # Solo sin permisos: un Explorador abierto desde aquí no tiene permisos de administrador.
        $fila.Controls.Add((New-Boton 'Abrir carpeta' {
            Invoke-Seguro {
                $c = $script:Estado.CarpetaRespaldos
                if (-not (Test-Path -LiteralPath $c)) { Show-Mensaje 'Todavía no hay respaldos.'; return }
                Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList ('"' + $c + '"')
            }
        }))
    }
    $fila.Controls.Add((New-Boton 'Copiar ruta' {
        Invoke-Seguro { [System.Windows.Forms.Clipboard]::SetText($script:Estado.CarpetaRespaldos); Set-Resultado 'Ruta de los respaldos copiada.' }
    }))
    $s.Contenido.Controls.Add($fila)
    $raiz.Controls.Add($s.Grupo)

    # Pie.
    $fila = New-Fila
    $ui.LblResultado = New-Etiqueta 'Último resultado: (todavía nada)'
    $fila.Controls.Add((New-Boton 'Ver log' { Invoke-Seguro { Show-Log } }))
    $fila.Controls.Add($ui.LblResultado)
    $raiz.Controls.Add($fila)

    Update-BotonesDeshacer
    $form.Add_Shown({
        Update-AltoVentana   # se mide cuando la ventana ya tiene su tamaño real
        $script:Ui.BtnDiagnosticar.Focus()
    })
    try { [void]$form.ShowDialog() } finally { $form.Dispose() }
}


# =============================================================================
# Proceso con permisos: UNA acción y se cierra
# =============================================================================

function Start-AccionElevada {
    <#
    .SYNOPSIS
    Ejecuta la acción pendiente en el proceso con permisos: vista previa, aplicar, resultado y cierre.
    .DESCRIPTION
    No muestra la ventana principal. Los permisos duran solo esta acción:
    después de mostrar el resultado avisa "Reiniciá Windows para que tome efecto.
    ShareFix se va a cerrar." y termina. Si el usuario cancela la vista previa,
    no cambia nada y también se cierra.
    .PARAMETER Accion
    DesactivarMpo, RestaurarRespaldo o EstadoOriginal (ya validada).
    .PARAMETER RutaRespaldo
    Ruta normalizada del respaldo (RestaurarRespaldo).
    .PARAMETER CrearPuntoRestauracion
    Para DesactivarMpo.
    .EXAMPLE
    Start-AccionElevada -Accion DesactivarMpo -CrearPuntoRestauracion
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)] [string] $Accion, [string] $RutaRespaldo, [switch] $CrearPuntoRestauracion)
    # ShouldProcess: con -WhatIf no se cambia nada. La app nunca usa -WhatIf: la
    # confirmación del usuario sigue siendo la vista previa (Show-VistaPrevia).
    if (-not $PSCmdlet.ShouldProcess($Accion, 'Ejecutar la acción con permisos de administrador')) { return }
    $cierre = 'ShareFix se va a cerrar.'
    $script:Estado = @{ Diagnostico = $null }
    [void](Write-LogShareFix -Nivel INFO -Mensaje "ShareFix se abrió con permisos de administrador para una sola acción: $Accion")

    $advertencias = @()
    $punto = ''   # solo DesactivarMpo ofrece punto de restauración
    switch ($Accion) {
        'DesactivarMpo' {
            $titulo = 'Desactivar MPO'
            $punto = if ($CrearPuntoRestauracion) { 'Crear' } else { 'NoCrear' }
            $plan = @(Get-PlanCambio -Entradas @(New-CambioMpo))
        }
        'RestaurarRespaldo' {
            $titulo = "Restaurar $(Split-Path -Leaf $RutaRespaldo)"
            $lectura = Read-Respaldo -Ruta $RutaRespaldo
            if (-not $lectura.Valido) {
                [void](Write-LogShareFix -Nivel ERROR -Mensaje "$($titulo): $($lectura.Error)")
                Show-Mensaje "$($lectura.Error) No se cambió nada. $cierre" -Advertencia
                return
            }
            $plan = @(Get-PlanRestauracion -Entradas $lectura.Datos.entradas)
        }
        'EstadoOriginal' {
            $titulo = 'Volver al estado original'
            $original = Get-EstadoOriginal
            if ($original.Entradas.Count -eq 0) {
                Show-Mensaje "No hay respaldos válidos para volver al estado original. No se cambió nada. $cierre" -Advertencia
                return
            }
            $plan = @(Get-PlanRestauracion -Entradas $original.Entradas)
            $advertencias = @($original.Advertencias)
        }
    }

    $vista = ConvertTo-VistaPrevia -Plan $plan -Titulo $titulo -Advertencias $advertencias -DiscordAbierto ([bool](Get-DiscordAbierto).Abierto) -PuntoRestauracion $punto
    $ok = Show-VistaPrevia -Vista $vista
    [void](Write-LogVistaPrevia -Vista $vista -Confirmado $ok)
    if (-not $ok) { Show-Mensaje "No se cambió nada. $cierre"; return }

    switch ($Accion) {
        'DesactivarMpo'     { $r = Invoke-OpcionMpo -Opcion Desactivar -CrearPuntoRestauracion:$CrearPuntoRestauracion }
        'RestaurarRespaldo' { $r = Restore-Respaldo -Ruta $RutaRespaldo }
        'EstadoOriginal'    { $r = Restore-EstadoOriginal }
    }
    [void](Write-LogResultado -Accion $titulo -Resultado $r)
    # Qué pasó con el punto de restauración (solo DesactivarMpo; también si falló la escritura).
    $textoPunto = Get-TextoPuntoResultado $r
    if ($textoPunto) { [void](Write-LogShareFix -Nivel INFO -Mensaje $textoPunto) }

    if ($r.Exito) {
        $texto = if ($Accion -eq 'DesactivarMpo') { "OverlayTestMode quedó en 5.`n`n$((Get-TextoAvisoMpo).Verificacion)" } else { $r.Mensaje }
        foreach ($a in @(Get-PropiedadSegura $r 'Advertencias')) { if ($a) { $texto += "`n`n$a" } }
        if ($textoPunto) { $texto += "`n`n$textoPunto" }
        Show-Mensaje "$texto`n`nReiniciá Windows para que tome efecto. $cierre"
    } else {
        $texto = [string]$r.Mensaje
        if ($textoPunto) { $texto += "`n`n$textoPunto" }
        Show-Mensaje "$texto`n`n$cierre" -Advertencia
    }
}

Export-ModuleMember -Function ConvertTo-ResumenDiagnostico, ConvertTo-TextoDiagnostico,
    Show-DialogoTexto, Show-ElegirRespaldo, Request-Elevacion, Show-VentanaPrincipal, Start-AccionElevada,
    Test-HayRespaldo, Get-TextoPuntoResultado
