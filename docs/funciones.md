# Funciones de ShareFix

Qué hace cada función y qué archivos o claves toca.

## Diagnostico.psm1 (solo lectura)

Ninguna función de este módulo escribe en el registro ni crea archivos.

| Función | Qué hace | Qué lee |
|---|---|---|
| `Get-Diagnostico` | Ejecuta todo el diagnóstico y devuelve un solo objeto. Si una sección falla, esa sección trae un `Error` y las demás siguen. | Todo lo de abajo. |
| `Get-InfoSistema` | Nombre, versión (ej. 23H2) y compilación de Windows. | `Win32_OperatingSystem`; `HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion` → `DisplayVersion` / `ReleaseId`, `CurrentBuild`, `UBR`. |
| `Get-InfoGpu` | GPUs, fabricante, versión del driver (formato de Windows), si son físicas, si usan el driver genérico y si el equipo es híbrido (2+ GPUs físicas). | `Win32_VideoController` → `Name`, `DriverVersion`, `PNPDeviceID`. |
| `Get-InfoHdr` | Si cada monitor soporta HDR y si lo tiene activo. Si falla: "No se pudo detectar el HDR". | API de Windows `QueryDisplayConfig` + `DisplayConfigGetDeviceInfo` (user32.dll), vía `Add-Type`. |
| `Get-EstadoMpo` | Si MPO fue desactivado por registro. | `HKLM\SOFTWARE\Microsoft\Windows\Dwm` → `OverlayTestMode` (no existe = no desactivado por registro; 5 = desactivado). |
| `Get-EstadoProgramacionGpu` | Estado de HAGS (programación de GPU acelerada por hardware). Solo informativo. | `HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers` → `HwSchMode` (2 = activado, 1 = desactivado). |
| `Get-NavegadorInstalado` | Navegadores registrados y la ruta de su `.exe`. | `HKLM\SOFTWARE\Clients\StartMenuInternet`, `HKLM\SOFTWARE\WOW6432Node\Clients\StartMenuInternet`, `HKCU\SOFTWARE\Clients\StartMenuInternet` → `shell\open\command`. |
| `Get-DiscordInstalado` | Discord Stable, PTB y Canary: versión y ruta del `.exe`. | Carpetas `%LOCALAPPDATA%\Discord*\app-*`; `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\Discord*` → `DisplayVersion`. |
| `Get-DiscordAbierto` | Si Discord está abierto (para avisar que hay que reiniciarlo). No cierra nada. | Procesos `Discord`, `DiscordPTB`, `DiscordCanary`. |
| `Get-AceleracionDiscord` | Si la aceleración por hardware de cada variante de Discord está `Encendida`, `Apagada`, `PorDefecto` (sin la clave = encendida) o `NoSePudoLeer`. No modifica nada. | Solo el valor `enableHardwareAcceleration` de `%APPDATA%\discord\settings.json`, `discordptb` y `discordcanary`. Nunca `Local Storage`, `leveldb` ni `Cookies`. |
| `Get-AceleracionNavegador` | Si cada navegador instalado tiene la aceleración por hardware `Encendida`, `Apagada`, `PorDefecto` (sin el valor = encendida) o `NoSePudoVerificar` (navegador desconocido o archivo ilegible). Usa una tabla de navegadores conocidos (por `.exe` y parte de la ruta). No modifica nada. | **Chromium** (Chrome, Edge, Brave, Vivaldi, Comet, Opera, Opera GX): solo `hardware_acceleration_mode.enabled` del archivo `Local State` de la carpeta de datos; el resto del archivo (que incluye datos sensibles) se descarta en memoria. **Firefox y derivados** (Firefox, LibreWolf, Waterfox, Floorp, Mullvad Browser): `profiles.ini` para encontrar el perfil predeterminado y, de su `prefs.js`, solo la línea `layers.acceleration.disabled`. |
| `Get-EstadoInsider` | Si Windows es una versión Insider (de prueba) y de qué canal. | `HKLM\SOFTWARE\Microsoft\WindowsSelfHost\Applicability` → `BranchName`, `EnablePreviewBuilds`; `HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion` → `BuildBranch` (contiene `prerelease` en Canary/Dev). |
| `Get-PreferenciaGpu` | Preferencia de GPU guardada para cada `.exe` (valor actual para la vista previa). | `HKCU\Software\Microsoft\DirectX\UserGpuPreferences` → valor con la ruta del `.exe` (`GpuPreference=0/1/2;`). |
| `ConvertTo-RutaAnonima` | Reemplaza el nombre de usuario de Windows en un texto por `<usuario>` (solo carpetas completas). | `%USERNAME%` y el nombre de la carpeta de `%USERPROFILE%`. |
| `ConvertTo-DiagnosticoAnonimo` | Devuelve una **copia** del diagnóstico con todas las rutas anonimizadas. Se usa siempre antes de mostrar o exportar. El original no se toca. | Nada del sistema: trabaja sobre el objeto de `Get-Diagnostico`. |

## Respaldo.psm1

Lee el registro (nunca lo modifica) y escribe archivos solo en `%LOCALAPPDATA%\ShareFix\backups`.

| Función | Qué hace | Qué toca |
|---|---|---|
| `New-Respaldo` | Crea `respaldo-AAAAMMDD-HHMMSS.json` + `.reg` con el estado actual de los valores indicados (incluye los que no existen). Opcionalmente, un punto de restauración. Si algo falla, borra lo creado y da error: el cambio no se hace. | Lee las claves indicadas (solo las permitidas). Escribe en la carpeta de respaldos. Usa `reg.exe export` y, si se pide, `Checkpoint-Computer`. |
| `Read-Respaldo` | Lee y valida un respaldo completo: JSON legible, campos, formato, verificación SHA-256, claves permitidas, tipos y cuenta de Windows (SID). No escribe nada. | El `.json`. |
| `Get-ListaRespaldo` | Lista los respaldos del más nuevo al más viejo. | La carpeta de respaldos. |
| `Get-EntradaRegistro` | Lee el estado de un valor: si existe la clave, si existe el valor, tipo y contenido. | La clave indicada (vista de 64 bits). |
| `Test-EntradaIgual` | Compara dos estados de un valor (para verificar y para la vista previa). | Nada. |
| `ConvertTo-HashRespaldo` | Calcula la verificación SHA-256 de un respaldo. | Nada. |
| `Get-ClavePermitida` | Lista fija de claves que ShareFix puede respaldar y restaurar: `HKCU\Software\Microsoft\DirectX\UserGpuPreferences` y `HKLM\SOFTWARE\Microsoft\Windows\Dwm`. | Nada. |
| `Get-CarpetaRespaldo`, `Get-SidActual`, `Test-ClavePermitida`, `Open-ClaveRegistro` | Utilidades: carpeta por defecto, SID de la cuenta, chequeo de clave permitida y apertura de claves en la vista de 64 bits. | `Open-ClaveRegistro` abre claves; las demás, nada. |

## Restaurar.psm1

No escribe en el registro por su cuenta: usa `Invoke-CambioRegistro` (Registro.psm1).

| Función | Qué hace | Qué toca |
|---|---|---|
| `Restore-Respaldo` | Restaura un respaldo (por defecto, el más reciente). Valida, respalda el estado actual, restaura y verifica. | Las claves del respaldo (solo las permitidas). Crea un respaldo nuevo antes. |
| `Restore-EstadoOriginal` | "Volver al estado original": cada valor vuelve a lo que había antes del primer cambio de ShareFix (el respaldo más viejo que lo contiene). | Igual que `Restore-Respaldo`. |
| `Get-EstadoOriginal` | Arma la lista de entradas del estado original y avisa si ignoró respaldos dañados. No escribe nada. | Los `.json`. |
| `Get-PlanRestauracion` | Para la vista previa: valor actual, valor a restaurar y acción (`Escribir valor`, `Borrar valor`, `Sin cambios`). No escribe nada. | Lee las claves del respaldo. |

Cómo restaura cada valor:
- **Existía** → se escribe con el mismo tipo y contenido (si la clave ya no existe, se crea).
- **No existía** → se **borra** el valor. Nunca se deja vacío.
- **La clave no existía** → además se borra la clave, solo si quedó vacía.

## Registro.psm1 (único punto de escritura)

Ningún otro módulo escribe ni borra valores del registro.

| Función | Qué hace | Qué toca |
|---|---|---|
| `Invoke-CambioRegistro` | Valida cada cambio (clave permitida, tipo y valor) → exige administrador solo si un valor de HKLM cambia (y lo vuelve a comprobar al escribir cada valor) → respalda → aplica (saltea lo que ya está igual) → borra claves vacías indicadas → verifica. Si la validación, los permisos o el respaldo fallan, no cambia nada. | Solo las claves permitidas. Crea un respaldo antes de cada cambio. |
| `New-EntradaCambio` | Arma un cambio: "el valor debe quedar así" o, con `-Borrar`, "el valor debe quedar borrado". | Nada. |
| `Get-PlanCambio` | Para la vista previa: valor actual, valor nuevo y acción. No escribe nada. | Lee las claves de los cambios. |
| `Format-ValorRegistro` | Muestra un valor en forma legible (ej. `[DWord] 5 (0x00000005)`). | Nada. |

## GpuPreferencia.psm1

Clave: `HKCU\Software\Microsoft\DirectX\UserGpuPreferences`. Cada valor se llama como la ruta del `.exe` y contiene `GpuPreference=N;` (1 = ahorro de energía, 2 = alto rendimiento). No necesita administrador.

| Función | Qué hace | Qué toca |
|---|---|---|
| `Get-OpcionPreferenciaGpu` | Las dos opciones de GPU, sin ninguna preseleccionada, y la pista para el usuario. | Nada. |
| `Test-AplicaPreferenciaGpu` | Con una sola GPU física, el arreglo no aplica. | Nada. |
| `ConvertTo-TextoPreferenciaGpu` | Cambia solo la parte `GpuPreference` del texto y conserva los demás ajustes de Windows (ej. `SwapEffectUpgradeEnable=1;`). | Nada. |
| `New-CambioPreferenciaGpu` | Arma los cambios para la vista previa. No escribe nada. | Lee la clave. |
| `Set-PreferenciaGpu` | Pone la misma GPU a los programas elegidos, con respaldo y verificación. Avisa que Discord pierde la preferencia al actualizarse. | La clave, vía `Invoke-CambioRegistro`. |
| `Get-EstadoPreferenciaDiscord` | Detecta si Discord se actualizó y perdió la preferencia, y lista los valores huérfanos (de carpetas `app-*` que ya no existen). Solo lee. | Lee la clave y comprueba si existen los `.exe`. |
| `Remove-PreferenciaGpuHuerfana` | Borra valores huérfanos de Discord, con respaldo. Solo acepta `.exe` de Discord dentro de `app-x.y.z` que ya no existan en el disco. | La clave, vía `Invoke-CambioRegistro`. |

Límite conocido: Opera guarda su `.exe` real dentro de una carpeta de versión. Sin verificar en la v1.

## Mpo.psm1

Clave: `HKLM\SOFTWARE\Microsoft\Windows\Dwm` → `OverlayTestMode`.

| Función | Qué hace | Qué toca |
|---|---|---|
| `Invoke-OpcionMpo` | Opción elegida por el usuario (obligatoria, sin valor por defecto). En las tres, primero respalda. `NoTocar`: nada más. `Guia`: muestra el estado y la guía de NVIDIA. `Desactivar`: `OverlayTestMode = 5` (DWORD), con avisos de reinicio y de verificación. | `Desactivar` escribe vía `Invoke-CambioRegistro` (necesita administrador). Las otras dos solo respaldan. |
| `New-CambioMpo` | Arma el cambio de la opción c para la vista previa. | Nada. |
| `Get-VerificacionMpo` | Después de reiniciar, comprueba que el valor siga en 5. No puede comprobar que MPO esté realmente desactivado. | Lee la clave. |
| `Get-TextoAvisoMpo` | Textos de los avisos de reinicio y de verificación. La guía de NVIDIA está en `Guias.psm1`. | Nada. |
| `ConvertTo-TextoPuntoRestauracion` | Frase para el mensaje final: punto creado, omitido por Windows (motivo), falló (detalle), no solicitado o no hubo cambio. `Invoke-OpcionMpo -Opcion Desactivar` devuelve ese dato en `PuntoRestauracion`. | Nada. |

## Log.psm1

Archivo: `%LOCALAPPDATA%\ShareFix\backups\log-AAAAMMDD-HHMMSS.txt` (uno por sesión, UTF-8 con BOM). No toca el registro.

| Función | Qué hace | Qué toca |
|---|---|---|
| `Start-LogShareFix` | Define el nombre del log de la sesión. El archivo se crea con la primera línea. | Nada todavía. |
| `Write-LogShareFix` | Escribe líneas `fecha  [NIVEL]  texto`, **siempre anonimizadas**. Si falla, devuelve `$false` y no corta nada. | El `.txt` del log. |
| `Write-LogDiagnostico` | Resumen del diagnóstico; las secciones que fallaron van como `AVISO`. | El log. |
| `Write-LogVistaPrevia` | Lo que mostró la vista previa y si el usuario confirmó o canceló. | El log. |
| `Write-LogResultado` | Resultado de un cambio o restauración: mensaje, nombre del respaldo (solo el nombre), punto de restauración, cada valor y los avisos. | El log. |
| `Get-RutaLog`, `Get-UltimoErrorLog` | Ruta del log (real: anonimizarla antes de mostrarla) y último error al escribirlo. | Nada. |

En la v1 no se borran logs automáticamente.

## VistaPrevia.psm1

No toca el registro.

| Función | Qué hace | Qué toca |
|---|---|---|
| `ConvertTo-VistaPrevia` | Prepara la vista previa a partir de un plan: filas anonimizadas (clave como `HKCU\...`), resumen, avisos (administrador, reinicio, cerrar Discord, punto de restauración con `-PuntoRestauracion Crear/NoCrear`, advertencias) y si hay cambios. La tabla parte el texto largo en varias líneas, con tooltip. | Nada. |
| `Show-VistaPrevia` | Ventana modal con la tabla. **Cancelar** es el botón predeterminado (Enter y Esc cancelan). **Aplicar** se deshabilita si no hay cambios. Devuelve `$true` solo si el usuario toca Aplicar. | Nada. |

## Version.psm1

| Función | Qué devuelve |
|---|---|
| `Get-VersionShareFix` | `"ShareFix 0.2.0"` (con `-SoloNumero`, `"0.2.0"`). Es el **único** lugar donde está escrita la versión; la usan el título de la ventana, el texto del diagnóstico, el log y los respaldos. Una prueba Pester comprueba que coincida con el CHANGELOG y el README. |

## Guias.psm1

Textos de guía y la lista "Qué hacer". No lee ni escribe nada del sistema: trabaja solo con lo que recibe.

| Función | Qué devuelve |
|---|---|
| `Get-GuiaAceleracionDiscord` | Guía principal: encender "Habilitar la aceleración por hardware" en Configuración de usuario → Sistema → General (antes, en Avanzado). Cómo se revierte. |
| `Get-GuiaCapturaDiscord` | Guía secundaria: Transmisión → "Mostrar ajustes avanzados de la transmisión" → cambiar "Utiliza nuestra avanzada tecnología de captura de pantalla" (ShareFix no modifica Discord). |
| `Get-AvisoHdr` | Aviso si hay HDR activo (o si no se pudo detectar): ShareFix no lo desactiva; cómo probar sin HDR (Win + Alt + B). Sin HDR activo, nada. |
| `Get-GuiaNvidia` | Texto y link de la guía oficial de NVIDIA sobre MPO. ShareFix solo muestra el link. |
| `Get-TextoPrivacidad` | "ShareFix no se conecta a internet ni envía datos." |
| `Get-TextoLema` | El lema que aparece arriba de la ventana ("Primero intenta arreglarlo sin desactivar la aceleración del navegador; apagarla queda como plan B."). |
| `Get-RutaAceleracionNavegador` | Dónde se apaga la aceleración por hardware en cada navegador conocido (Chrome, Edge, Brave, Comet, Vivaldi, Opera, Opera GX, Firefox, LibreWolf, Waterfox, Floorp, Mullvad Browser), o `$null` si no se conoce. ShareFix no cambia el navegador. |
| `ConvertTo-QueHacer` | La lista "Qué hacer" (4 puntos en orden) a partir del diagnóstico: 1) Discord: encender la aceleración si está apagada, o "Revisá que esté encendida" si no se pudo leer (con la ruta exacta); 2) si sigue negro, apagar la aceleración del navegador que se comparte (ruta por navegador, puede andar más lento, cómo deshacerlo); 3) avisos de HDR, Windows Insider y más de una GPU; 4) nota sobre servicios con protección de contenido. Cada línea puede traer una `Accion` para un botón (`GuiaAceleracionDiscord`, `GuiaHdr`, `AvanzadoGpu`). |

## Arranque.psm1

No toca el registro.

| Función | Qué hace |
|---|---|
| `Test-RequiereAdministrador` | Según el plan: hace falta administrador si un valor de HKLM **cambia** (no si queda "Sin cambios"). |
| `Test-CuentaElevada` | La cuenta con permisos tiene que ser la que inició sesión (por `-SidOriginal` o, si no está, por el usuario de la consola). Si no, o si no se puede verificar, bloquea. |
| `Test-AccionPendiente` | Valida la acción del proceso con permisos (`DesactivarMpo`, `RestaurarRespaldo`, `EstadoOriginal`). Normaliza `-RutaRespaldo` con `GetFullPath` y exige que esté directamente en la carpeta de respaldos, con nombre `respaldo-*.json`. |
| `New-ArgumentoRelanzar` | Arma los argumentos para relanzar con permisos (comillas seguras; rechaza comillas y `\` final). |
| `Start-ShareFixElevado` | Lanza ShareFix con permisos (aviso UAC). Si se cancela, no cambia nada. |
| `Wait-ProcesoAnterior`, `Enter-InstanciaUnica`, `Exit-InstanciaUnica` | Un solo ShareFix por vez (mutex `Local\ShareFix`). |
| `Test-EsAdministrador`, `Test-EsProceso64`, `Get-SidUsuarioConsola` | Datos del entorno. |
| `Get-TextoErrorInesperado` | Mensaje de "error inesperado": solo manda a revisar el log si el error quedó escrito en él. |

## Interfaz.psm1

| Función | Qué hace |
|---|---|
| `Show-VentanaPrincipal` | La ventana, de arriba hacia abajo: encabezado con el lema, **Qué hacer** ("Diagnosticar" y la lista ordenada), **Diagnóstico (detalle)** con "Copiar", **Guías de Discord** (aceleración y método de captura) y **Arreglos avanzados (opcional)** ("La mayoría no los necesita"): Misma GPU, MPO y Deshacer. Abajo, Ver log. Sin opciones preseleccionadas. |
| `Update-QueHacer` | Dibuja la lista de `ConvertTo-QueHacer`: título de cada punto en negrita, líneas con sangría y color (✓ verde, ⚠ naranja), textos anonimizados y un botón por acción. Solo dibuja. |
| `New-BotonQueHacer` | Botón de una línea de "Qué hacer": "Ver guía: aceleración de Discord", "Ver cómo probar sin HDR" o "Ir a "Misma GPU"" (desplaza la ventana). Ninguno cambia nada. |
| `Test-HayRespaldo` | `$true` si hay al menos un `respaldo-*.json`. Los botones de Deshacer se habilitan solo entonces. Solo lee; no crea la carpeta. |
| `Get-TextoPuntoResultado` | Para "Desactivar MPO", la frase de qué pasó con el punto de restauración; para otras acciones, nada. |
| `Start-AccionElevada` | Proceso con permisos: vista previa de la acción pendiente → aplicar → resultado → "Reiniciá Windows para que tome efecto. ShareFix se va a cerrar." |
| `Request-Elevacion` | Avisa que hace falta permiso y relanza con permisos (Cancelar es lo predeterminado). |
| `ConvertTo-ResumenDiagnostico` | El diagnóstico en líneas simples con ✓ (bien), • (informativo) y ⚠ (atención). Anonimizado. |
| `ConvertTo-TextoDiagnostico` | El texto del botón "Copiar" (anonimizado). |
| `Show-DialogoTexto`, `Show-ElegirRespaldo` | Guías y log dentro de la app (solo lectura; "Copiar link" para NVIDIA) y lista de respaldos. |

## ShareFix.ps1 e Iniciar.bat

- `Iniciar.bat`: elige PowerShell de 64 bits (Sysnative si hace falta) y abre `ShareFix.ps1` **sin** permisos.
- `ShareFix.ps1`: importa directamente todos los módulos cuyas funciones usa (un módulo importado dentro de otro solo queda disponible dentro de ese módulo; `tests/Integracion.Tests.ps1` lo comprueba). Comprueba 64 bits, la cuenta (si tiene permisos), la acción pendiente y que no haya otro ShareFix abierto. Después abre la ventana o ejecuta la acción pendiente. Los errores se muestran en una ventana y quedan en el log.
