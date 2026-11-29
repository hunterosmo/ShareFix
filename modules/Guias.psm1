# =============================================================================
# Guias.psm1 — Textos de las guías de ShareFix y la lista "Qué hacer"
# -----------------------------------------------------------------------------
# Todos los textos de guía están acá, en un solo lugar:
#   - Encender la aceleración por hardware de Discord (arreglo principal).
#   - Cambiar el método de captura en Discord (secundaria). ShareFix NO modifica Discord.
#   - Aviso de HDR (ShareFix NUNCA desactiva el HDR, solo avisa).
#   - Guía oficial de NVIDIA sobre MPO (solo se muestra el link).
#   - Aviso de privacidad (sin internet ni telemetría).
#   - Dónde apagar la aceleración en cada navegador (plan B).
#   - "Qué hacer": elige qué textos mostrar según el diagnóstico (ConvertTo-QueHacer).
# Cada guía es un objeto con: Titulo, Pasos (lista), Nota y Link (o $null).
# Este módulo no lee ni escribe nada del sistema: trabaja solo con lo que recibe.
# =============================================================================

# Guía oficial de NVIDIA sobre MPO. ShareFix solo MUESTRA el link: no se conecta.
# PENDIENTE: verificar que el link siga vigente antes de publicar.
$script:LinkGuiaNvidia = 'https://nvidia.custhelp.com/app/answers/detail/a_id/5157'


function New-Guia {
    # Interna: arma una guía siempre con la misma forma.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo crea un objeto con el texto de una guía; no cambia el sistema.')]
    param([string] $Titulo, [string[]] $Pasos = @(), [string] $Nota = $null, [string] $Link = $null)
    [pscustomobject]@{
        Titulo = $Titulo
        Pasos  = @($Pasos)
        Nota   = $Nota
        Link   = if ($Link) { $Link } else { $null }
    }
}

function Get-GuiaAceleracionDiscord {
    <#
    .SYNOPSIS
    Devuelve la guía para encender la aceleración por hardware de Discord (arreglo principal).
    .DESCRIPTION
    POR QUÉ es la primera guía: con la aceleración de Discord apagada, Discord no
    puede capturar lo que el navegador dibuja con la GPU y la transmisión sale
    negra. Encenderla deja usar la aceleración del navegador sin pantalla negra.
    ShareFix no modifica Discord: el usuario hace el cambio desde Discord.
    Cómo se revierte: apagando el mismo interruptor.
    .EXAMPLE
    (Get-GuiaAceleracionDiscord).Pasos
    #>
    New-Guia -Titulo 'Encender la aceleración por hardware de Discord' -Pasos @(
        'Abrí Discord y entrá a Configuración de usuario (el engranaje, abajo a la izquierda).',
        'Entrá a Sistema → General.',
        'Encendé "Habilitar la aceleración por hardware". Discord pide reiniciarse: aceptá.',
        'En versiones anteriores de Discord, esta opción estaba en la sección Avanzado.',
        'Con la aceleración del navegador también encendida, volvé a compartir la ventana del navegador.',
        'Para deshacerlo, apagá el mismo interruptor.'
    ) -Nota 'ShareFix no modifica Discord: este cambio lo hacés vos desde Discord. Es el arreglo más común: probalo antes que los pasos 3 y 4.'
}

function Get-GuiaCapturaDiscord {
    <#
    .SYNOPSIS
    Devuelve la guía para cambiar el método de captura de pantalla en Discord (guía secundaria).
    .DESCRIPTION
    Se usa si la pantalla sigue negra con la aceleración de Discord encendida
    (ver Get-GuiaAceleracionDiscord). ShareFix no modifica Discord: el usuario
    hace estos cambios desde Discord.
    .EXAMPLE
    (Get-GuiaCapturaDiscord).Pasos
    #>
    New-Guia -Titulo 'Cambiar el método de captura en Discord' -Pasos @(
        'Abrí Discord y entrá a Configuración de usuario (el engranaje, abajo a la izquierda).',
        'Entrá a la sección Transmisión y desplegá "Mostrar ajustes avanzados de la transmisión".',
        'Cambiá "Utiliza nuestra avanzada tecnología de captura de pantalla": si está encendida, apagala; si está apagada, encendela.',
        'Volvé a compartir el navegador. Probá compartir la ventana del navegador en lugar de la pantalla completa, o al revés.',
        'Si no cambia nada, dejá la opción como estaba.'
    ) -Nota 'ShareFix no modifica Discord: estos cambios los hacés vos desde Discord. Probá esto solo si la guía de aceleración por hardware no lo resolvió.'
}

function Get-AvisoHdr {
    <#
    .SYNOPSIS
    Devuelve el aviso de HDR según el diagnóstico, o $null si no hace falta avisar.
    .DESCRIPTION
    ShareFix nunca desactiva el HDR. Solo avisa y explica cómo probar sin él.
      $true  -> aviso de HDR activo.
      $null  -> no se pudo detectar: aviso para revisarlo a mano.
      $false -> $null (no hay nada que avisar).
    .PARAMETER HayHdrActivo
    El valor de (Get-InfoHdr).HayHdrActivo.
    .EXAMPLE
    Get-AvisoHdr -HayHdrActivo (Get-InfoHdr).HayHdrActivo
    #>
    param([AllowNull()] $HayHdrActivo)
    $comoProbar = @(
        'ShareFix no desactiva el HDR.',
        'Si querés probar sin HDR, apagalo con Win + Alt + B o desde Configuración > Sistema > Pantalla > HDR.',
        'Después podés volver a activarlo de la misma forma.'
    )
    if ($null -eq $HayHdrActivo) {
        return (New-Guia -Titulo 'No se pudo detectar el HDR' -Pasos $comoProbar `
            -Nota 'Si tenés HDR activo, la transmisión puede verse lavada o negra.')
    }
    if ($HayHdrActivo) {
        return (New-Guia -Titulo 'HDR activo' -Pasos $comoProbar `
            -Nota 'Con HDR activo, la transmisión puede verse lavada o negra.')
    }
    return $null
}

function Get-GuiaNvidia {
    <#
    .SYNOPSIS
    Devuelve el texto y el link de la guía oficial de NVIDIA sobre MPO (opción b de MPO).
    .DESCRIPTION
    ShareFix no abre el link ni se conecta a internet: solo lo muestra para que
    el usuario lo abra en su navegador si quiere.
    .EXAMPLE
    (Get-GuiaNvidia).Link
    #>
    New-Guia -Titulo 'Guía oficial de NVIDIA sobre MPO' -Pasos @(
        'NVIDIA publicó una guía oficial sobre parpadeos y pantallas negras relacionados con MPO, con los pasos para desactivarlo y volver a activarlo.',
        'Podés abrirla en tu navegador con el link de abajo.'
    ) -Nota 'ShareFix no se conecta a internet: el link lo abrís vos si querés.' -Link $script:LinkGuiaNvidia
}

function Get-TextoPrivacidad {
    <#
    .SYNOPSIS
    Devuelve el aviso de privacidad que se muestra en la app.
    .EXAMPLE
    Get-TextoPrivacidad
    #>
    'ShareFix no se conecta a internet ni envía datos. Todo queda en tu equipo.'
}

function Get-TextoLema {
    <#
    .SYNOPSIS
    Devuelve el lema de ShareFix que se muestra arriba de la ventana.
    .DESCRIPTION
    POR QUÉ: deja claro desde el principio que apagar la aceleración del
    navegador no es lo primero que se prueba, sino el plan B.
    .EXAMPLE
    Get-TextoLema
    #>
    'Primero intenta arreglarlo sin desactivar la aceleración del navegador; apagarla queda como plan B.'
}

# =============================================================================
# "Qué hacer": lista ordenada en lenguaje simple según el diagnóstico
# -----------------------------------------------------------------------------
# POR QUÉ acá: son textos de guía y deben estar en un solo lugar. La lógica es
# solo elegir qué texto mostrar; no lee ni cambia nada del sistema (recibe el
# objeto de Get-Diagnostico), así que se prueba sin ventana y sin el equipo real.
# =============================================================================

# Dónde está la opción en Discord (nombres exactos comprobados en Discord).
$script:RutaAceleracionDiscord = 'Configuración de usuario (el engranaje, abajo a la izquierda) → Sistema → General → "Habilitar la aceleración por hardware"'

# Dónde se apaga la aceleración en cada navegador. La clave es el "Tipo" que
# devuelve Get-AceleracionNavegador (nombre de la tabla de navegadores).
# Los nombres de las opciones no se verificaron uno por uno en cada navegador y
# cambian entre versiones: el README pide "si ves un texto distinto, avisanos".
$script:RutasAceleracionNavegador = @{
    'Google Chrome'   = 'Configuración → Sistema → desactivá "Usar aceleración de gráficos cuando esté disponible"'
    'Microsoft Edge'  = 'Configuración → Sistema y rendimiento → desactivá "Usar aceleración de gráficos cuando esté disponible"'
    'Brave'           = 'Configuración → Sistema → desactivá "Usar aceleración de gráficos cuando esté disponible"'
    'Comet'           = 'Configuración → Sistema → desactivá "Usar aceleración de gráficos cuando esté disponible"'
    'Vivaldi'         = 'Configuración → Páginas web → desmarcá "Usar aceleración por hardware cuando esté disponible"'
    'Opera'           = 'Configuración → Avanzado → Navegador → Sistema → desactivá "Usar aceleración por hardware cuando esté disponible"'
    'Opera GX'        = 'Configuración → Avanzado → Navegador → Sistema → desactivá "Usar aceleración por hardware cuando esté disponible"'
    'Firefox'         = 'Ajustes → General → Rendimiento → desmarcá "Usar la configuración de rendimiento recomendada" y después "Usar aceleración por hardware cuando esté disponible"'
    'LibreWolf'       = 'Ajustes → General → Rendimiento → desmarcá "Usar la configuración de rendimiento recomendada" y después "Usar aceleración por hardware cuando esté disponible"'
    'Waterfox'        = 'Ajustes → General → Rendimiento → desmarcá "Usar la configuración de rendimiento recomendada" y después "Usar aceleración por hardware cuando esté disponible"'
    'Floorp'          = 'Ajustes → General → Rendimiento → desmarcá "Usar la configuración de rendimiento recomendada" y después "Usar aceleración por hardware cuando esté disponible"'
    'Mullvad Browser' = 'Ajustes → General → Rendimiento → desmarcá "Usar la configuración de rendimiento recomendada" y después "Usar aceleración por hardware cuando esté disponible"'
}

function Get-RutaAceleracionNavegador {
    <#
    .SYNOPSIS
    Devuelve dónde se apaga la aceleración por hardware en un navegador, o $null si no se conoce.
    .DESCRIPTION
    ShareFix no cambia la configuración del navegador: solo dice dónde está la
    opción. Cómo se revierte: volviendo a activar la misma opción.
    .PARAMETER Tipo
    El "Tipo" de Get-AceleracionNavegador (por ejemplo 'Google Chrome' o 'Firefox').
    .EXAMPLE
    Get-RutaAceleracionNavegador -Tipo 'Microsoft Edge'
    #>
    param([string] $Tipo)
    if ([string]::IsNullOrWhiteSpace($Tipo) -or -not $script:RutasAceleracionNavegador.ContainsKey($Tipo)) { return $null }
    return $script:RutasAceleracionNavegador[$Tipo]
}

function New-LineaQueHacer {
    # Interna: una línea de "Qué hacer". Accion = botón que la ventana puede
    # mostrar al lado ('GuiaAceleracionDiscord', 'GuiaHdr', 'AvanzadoGpu') o $null.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Solo crea un objeto con una línea de texto de "Qué hacer"; no cambia el sistema.')]
    param([string] $Icono, [string] $Texto, [string] $Accion = $null)
    [pscustomobject]@{ Icono = $Icono; Texto = $Texto; Accion = if ($Accion) { $Accion } else { $null } }
}

function Get-DatoSeguro {
    # Interna: lee una propiedad sin fallar si el objeto es $null o no la tiene
    # (diagnósticos viejos o secciones que fallaron).
    param($Objeto, [string] $Nombre)
    if ($null -eq $Objeto) { return $null }
    $p = $Objeto.PSObject.Properties[$Nombre]
    if ($p) { return $p.Value }
    return $null
}

function ConvertTo-QueHacer {
    <#
    .SYNOPSIS
    Arma la lista "Qué hacer" (4 puntos, en orden) a partir del diagnóstico.
    .DESCRIPTION
    Solo elige textos; no lee ni cambia nada del sistema.
      1) Discord: si la aceleración está apagada, encenderla (ruta exacta). Si no
         se pudo leer, "Revisá que esté encendida" con la misma ruta. Si está
         encendida, se dice que está bien y que se siga con el punto 2.
      2) Si sigue negro: apagar la aceleración del navegador que se comparte
         (ruta exacta por cada navegador detectado; puede andar un poco más lento).
      3) Avisos: HDR, Windows Insider, más de una GPU.
      4) Nota: con servicios con protección de contenido (DRM) la pantalla negra
         la pone el servicio y ShareFix no la resuelve.
    Cada punto tiene Numero, Titulo y Lineas (Icono, Texto, Accion).
    .PARAMETER Diagnostico
    El objeto de Get-Diagnostico.
    .EXAMPLE
    ConvertTo-QueHacer (Get-Diagnostico) | ForEach-Object { $_.Titulo }
    #>
    param([Parameter(Mandatory)] $Diagnostico)
    $d = $Diagnostico

    # --- 1) Aceleración de Discord ---------------------------------------------
    $acc = @(@(Get-DatoSeguro $d 'AceleracionDiscord') | Where-Object { $_ })
    $conDato  = @($acc | Where-Object { Get-DatoSeguro $_ 'Nombre' })
    $apagadas = @($conDato | Where-Object { $_.Estado -eq 'Apagada' })
    # Dudosas: no se pudo leer, la sección falló (objeto con Error) o no hay ningún dato.
    $dudosas  = @($conDato | Where-Object { $_.Estado -ne 'Apagada' -and $_.Encendida -ne $true })
    $sinDato  = ($conDato.Count -eq 0)

    $lineas = New-Object System.Collections.Generic.List[object]
    if ($apagadas.Count -gt 0) {
        $nombres = ($apagadas | ForEach-Object { $_.Nombre }) -join ', '
        $lineas.Add((New-LineaQueHacer '⚠' "$nombres tiene la aceleración por hardware APAGADA. Es la causa más común de la pantalla negra. Encendela en: $script:RutaAceleracionDiscord. Discord se reinicia." 'GuiaAceleracionDiscord'))
    }
    if ($dudosas.Count -gt 0 -or $sinDato) {
        $quien = if ($sinDato) { 'Discord' } else { ($dudosas | ForEach-Object { $_.Nombre }) -join ', ' }
        $lineas.Add((New-LineaQueHacer '⚠' "No se pudo leer si $quien tiene la aceleración por hardware encendida. Revisá que esté encendida en: $script:RutaAceleracionDiscord." 'GuiaAceleracionDiscord'))
    }
    if ($lineas.Count -eq 0) {
        $lineas.Add((New-LineaQueHacer '✓' 'Discord ya tiene la aceleración por hardware encendida. Si la pantalla sigue negra, seguí con el punto 2.'))
    }
    $titulo1 = if ($apagadas.Count -gt 0) { 'Encendé la aceleración por hardware de Discord' }
               elseif ($lineas[0].Icono -eq '⚠') { 'Revisá la aceleración por hardware de Discord' }
               else { 'Aceleración por hardware de Discord' }
    $punto1 = [pscustomobject]@{ Numero = 1; Titulo = $titulo1; Lineas = $lineas.ToArray() }

    # --- 2) Aceleración del navegador (plan B) -----------------------------------
    $lineas = New-Object System.Collections.Generic.List[object]
    $navs = @(@(Get-DatoSeguro $d 'AceleracionNavegadores') | Where-Object { Get-DatoSeguro $_ 'Nombre' })
    if ($navs.Count -eq 0) {
        # Diagnóstico sin el dato de aceleración: se usan los navegadores instalados, sin estado.
        $navs = @(@(Get-DatoSeguro $d 'Navegadores') | Where-Object { (Get-DatoSeguro $_ 'Nombre') -and (Get-DatoSeguro $_ 'Existe') } |
            ForEach-Object { [pscustomobject]@{ Nombre = $_.Nombre; Tipo = $null; Estado = 'NoSePudoVerificar' } })
    }
    if ($navs.Count -eq 0) {
        $lineas.Add((New-LineaQueHacer '⚠' 'No se detectó ningún navegador. Buscá en la configuración del tuyo la opción "aceleración por hardware" y desactivala.'))
    } else {
        $lineas.Add((New-LineaQueHacer '•' 'Hacelo solo en el navegador que compartís. Puede andar un poco más lento.'))
        foreach ($n in $navs) {
            if ($n.Estado -eq 'Apagada') {
                $lineas.Add((New-LineaQueHacer '✓' "$($n.Nombre): la aceleración por hardware ya está apagada."))
                continue
            }
            $aclaracion = if ($n.Estado -eq 'NoSePudoVerificar') { ' (no se pudo verificar si está encendida)' } else { '' }
            $ruta = Get-RutaAceleracionNavegador -Tipo (Get-DatoSeguro $n 'Tipo')
            $como = if ($ruta) { $ruta } else { 'buscá en su configuración la opción "aceleración por hardware" y desactivala' }
            $lineas.Add((New-LineaQueHacer '•' "$($n.Nombre)$($aclaracion): $como. Después cerralo y abrilo de nuevo."))
        }
        $lineas.Add((New-LineaQueHacer '•' 'Para deshacerlo, volvé a activar la misma opción.'))
    }
    $punto2 = [pscustomobject]@{ Numero = 2; Titulo = 'Si sigue negro: probá apagar la aceleración por hardware del navegador que compartís'; Lineas = $lineas.ToArray() }

    # --- 3) Avisos -----------------------------------------------------------------
    $lineas = New-Object System.Collections.Generic.List[object]
    $hdr = Get-DatoSeguro $d 'Hdr'
    if ($hdr) {
        if (-not (Get-DatoSeguro $hdr 'Detectado')) {
            $lineas.Add((New-LineaQueHacer '•' 'No se pudo detectar el HDR. Si lo usás, la transmisión puede verse negra o lavada.' 'GuiaHdr'))
        } elseif (Get-DatoSeguro $hdr 'HayHdrActivo') {
            $mon = (@(Get-DatoSeguro $hdr 'Monitores') | Where-Object { $_ -and $_.HdrActivo -eq $true } | ForEach-Object { $_.Monitor }) -join ', '
            $lineas.Add((New-LineaQueHacer '⚠' "HDR activo en $($mon): la transmisión puede verse negra o lavada. ShareFix no lo desactiva." 'GuiaHdr'))
        }
    }
    $ins = Get-DatoSeguro $d 'Insider'
    if ((Get-DatoSeguro $ins 'EsInsider') -eq $true) { $lineas.Add((New-LineaQueHacer '⚠' $ins.Mensaje)) }
    $gpus = @(@(Get-DatoSeguro (Get-DatoSeguro $d 'Gpu') 'Gpus') | Where-Object { $_ -and $_.EsFisica })
    if ($gpus.Count -ge 2) {
        $lineas.Add((New-LineaQueHacer '•' "Tenés $($gpus.Count) GPUs. Si nada de lo anterior funcionó, probá ""Misma GPU"" en Arreglos avanzados." 'AvanzadoGpu'))
    }
    if ($lineas.Count -eq 0) { $lineas.Add((New-LineaQueHacer '✓' 'Nada para avisar.')) }
    $punto3 = [pscustomobject]@{ Numero = 3; Titulo = 'Avisos'; Lineas = $lineas.ToArray() }

    # --- 4) Nota sobre contenido protegido (siempre) --------------------------------
    $punto4 = [pscustomobject]@{ Numero = 4; Titulo = 'Nota'; Lineas = @(
        New-LineaQueHacer '•' 'En Netflix, Disney+, Prime Video y otros servicios con protección de contenido, la pantalla negra la pone el propio servicio. ShareFix no puede resolverla.'
    ) }

    return @($punto1, $punto2, $punto3, $punto4)
}

Export-ModuleMember -Function Get-GuiaAceleracionDiscord, Get-GuiaCapturaDiscord, Get-AvisoHdr, Get-GuiaNvidia, Get-TextoPrivacidad, Get-TextoLema,
    Get-RutaAceleracionNavegador, ConvertTo-QueHacer
