# Seguridad

## Cómo reportar un problema de seguridad

**No abras un issue público** para un problema de seguridad: cualquiera podría
leerlo antes de que esté arreglado.

Reportalo en privado desde GitHub:

1. Entrá a la pestaña **Security** de este repositorio.
2. Tocá **Report a vulnerability**.
3. Contá qué encontraste, cómo reproducirlo y en qué versión de ShareFix y de Windows.

Ese reporte solo lo ven los mantenedores. Si podés, sumá el diagnóstico copiado
desde la app (ya viene sin tu nombre de usuario). **No adjuntes tus respaldos**
(`respaldo-*.json` / `.reg`): tienen rutas reales de tu equipo.

## Versiones que reciben arreglos

Solo la **última versión publicada** recibe arreglos de seguridad. Si usás una
versión anterior, actualizá antes de reportar.

| Versión | Recibe arreglos |
|---|---|
| La última publicada | Sí |
| Anteriores | No |

## Qué hace ShareFix con tu sistema

- **Lee** (sin cambiar nada):
  - la versión de Windows, las GPUs, el HDR, MPO, HAGS y si Windows es Insider;
  - los navegadores y Discord instalados, y si Discord está abierto;
  - **un solo valor** de configuración de Discord (`enableHardwareAcceleration` en
    `settings.json`) y de cada navegador (`hardware_acceleration_mode` en
    `Local State`, o `layers.acceleration.disabled` en `prefs.js`). Nada más de
    esos archivos se muestra ni se guarda.
- **Escribe en el registro solo si vos lo confirmás**, después de una vista previa
  y de guardar un respaldo:
  - `HKCU\Software\Microsoft\DirectX\UserGpuPreferences`: la GPU de los programas
    que elegís (sin administrador);
  - `HKLM\SOFTWARE\Microsoft\Windows\Dwm` → `OverlayTestMode` (solo si elegís
    desactivar MPO; pide administrador).
- **Crea archivos** solo en `%LOCALAPPDATA%\ShareFix\backups`: respaldos (`.json`
  y `.reg`) y el log de la sesión (`.txt`).
- **Puede crear un punto de restauración de Windows**, solo si lo dejás marcado
  antes de desactivar MPO.
- **Pide permisos de administrador** solo para cambiar o restaurar valores de
  `HKLM`, en un proceso que hace esa sola acción y se cierra.

## Qué NO hace ShareFix

- No se conecta a internet, no descarga nada y no tiene telemetría.
- No queda corriendo en segundo plano, no instala servicios ni tareas programadas.
- No modifica Discord ni los navegadores: los cambios en ellos los hacés vos,
  siguiendo las guías.
- No desactiva el HDR.
- No lee cookies, contraseñas, historial, `Local Storage` ni datos de cuentas.
- No abre otros programas cuando corre con permisos de administrador.
- No borra respaldos.

El código es PowerShell legible: podés revisar exactamente qué hace en la carpeta
`modules/`. Cada release publica su hash SHA-256 y un link al análisis de VirusTotal.
