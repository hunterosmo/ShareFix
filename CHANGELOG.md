# Changelog

Todos los cambios importantes de este proyecto se documentan en este archivo.

El formato está basado en [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/)
y el proyecto usa [Versionado Semántico](https://semver.org/lang/es/).

## [0.2.0] - 2026-11-28

Primera versión publicada. Incluye todo lo de 0.1.0.

### Agregado
- Diagnóstico: aceleración por hardware de cada navegador instalado (Chromium: solo
  `hardware_acceleration_mode` de `Local State`; Firefox y derivados: solo
  `layers.acceleration.disabled` de `prefs.js`). Si no se puede leer: "No se pudo verificar".
- Diagnóstico: aviso si Windows es una versión Insider (de prueba).
- Lista "Qué hacer" según el diagnóstico (`ConvertTo-QueHacer`): encender la aceleración de
  Discord, plan B con la ruta para apagar la aceleración de cada navegador, avisos (HDR,
  Insider, más de una GPU) y nota sobre servicios con protección de contenido.
- `Version.psm1`: la versión está escrita en un solo lugar.
- PSScriptAnalyzer: `PSScriptAnalyzerSettings.psd1` y supresiones justificadas solo en funciones
  que arman controles o datos. Las funciones que cambian el sistema (escribir o borrar en el
  registro, punto de restauración, relanzar con permisos, aplicar la acción con permisos,
  diagnosticar y anotar en el log) aceptan `-WhatIf`; la app no lo usa y la vista previa sigue
  siendo la confirmación.
- Documentación: plan B (apagar la aceleración del navegador) en README y `docs/riesgos.md`,
  "Qué hacer" en `docs/como-funciona.md`, aviso de servicios con protección de contenido y
  "si ves un texto distinto, avisanos" para los nombres de las opciones de los navegadores.

### Cambiado
- Ventana nueva: "Qué hacer" arriba de todo; detalle del diagnóstico, guías de Discord y, más
  abajo, "Arreglos avanzados (opcional)" con Misma GPU, MPO y Deshacer. Los avisos ya no
  nombran "Paso 2/3/4".
- El título de la ventana, el log y los respaldos decían "ShareFix 0.1.0": ahora toman la versión de `Version.psm1`.
- Lema: "Primero intenta arreglarlo sin desactivar la aceleración del navegador; apagarla queda como plan B."

## [0.1.0] - no publicada (incluida en 0.2.0)

### Agregado
- Estructura inicial del proyecto.
- Módulo de diagnóstico (solo lectura): Windows, GPUs, HDR, MPO, HAGS, navegadores,
  Discord (instalado y abierto) y preferencia de GPU actual.
- Al mostrar o exportar el diagnóstico, el nombre de usuario en las rutas se reemplaza por `<usuario>`.
- Respaldos (.json con verificación SHA-256 + .reg de emergencia + punto de restauración opcional)
  y restauración (más reciente, elegido de la lista o "Volver al estado original"), con pruebas Pester 5.
- Módulo `Registro.psm1`: único punto de escritura en el registro (validar, respaldar, escribir, verificar).
- Misma GPU para navegador y Discord: sin opción preseleccionada, no aplica con una sola GPU,
  conserva otros ajustes de Windows, detecta cuando Discord se actualiza y limpia valores huérfanos.
- MPO: las tres opciones (no tocar, guía de NVIDIA, desactivar), con respaldo en las tres.
- Log de actividad por sesión (`log-AAAAMMDD-HHMMSS.txt`), anonimizado.
- Vista previa obligatoria en una ventana, con "Cancelar" como botón predeterminado.
- Guías: captura en Discord, aviso de HDR, guía de NVIDIA y aviso de privacidad.
- Diagnóstico de la aceleración por hardware de Discord (solo lee `settings.json`) y guía
  para encenderla, como primer arreglo del Paso 2. La guía del método de captura usa
  los nombres exactos de las opciones y queda como secundaria.

### Corregido
- Los botones de Deshacer quedan deshabilitados hasta que exista un respaldo.
- La vista previa ya no corta la columna "Clave": Clave y Nombre son más anchas, el texto se parte en líneas y tiene tooltip.
- Desactivar MPO: la vista previa dice si se va a crear el punto de restauración y el mensaje final (y el log) dice si se creó, se omitió, falló o no se pidió.
- La ventana principal ajusta su alto al contenido (ya no queda espacio vacío abajo).
- GitHub Actions: PSScriptAnalyzer y pruebas con Pester 6.2.0.
- Ventana principal (4 pasos + Deshacer), `ShareFix.ps1` e `Iniciar.bat`.
- ShareFix abre sin permisos de administrador; los pide solo para cambiar valores de HKLM, en un proceso que hace esa sola acción y se cierra.
