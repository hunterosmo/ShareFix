# ShareFix

> **Versión actual (v0.2.0).** Descargala desde [Releases](https://github.com/hunterosmo/ShareFix/releases).

Herramienta para Windows 10/11 que arregla la **pantalla negra al compartir el
navegador en Discord**.

**Primero intenta arreglarlo sin desactivar la aceleración del navegador; apagarla queda como plan B.**

- Se ejecuta, la usás y se cierra. No queda nada corriendo en segundo plano.
- **No se conecta a internet ni envía datos.** No tiene telemetría.
- Código abierto, en PowerShell, para que cualquiera pueda leer qué hace.

## La causa más común: la aceleración por hardware de Discord está apagada

Si el navegador tiene la aceleración por hardware **encendida** y Discord la
tiene **apagada**, Discord no puede capturar lo que el navegador dibuja con la
GPU y la transmisión sale negra. Encenderla en Discord suele resolverlo sin
tocar nada más:

**Configuración de usuario → Sistema → General → "Habilitar la aceleración por
hardware"** (Discord pide reiniciarse). En versiones anteriores de Discord,
esta opción estaba en **Avanzado**. Para deshacerlo, se apaga el mismo interruptor.

El diagnóstico de ShareFix lo detecta (solo lee `%APPDATA%\discord\settings.json`)
y el punto 1 de "Qué hacer" te dice exactamente dónde está la opción. ShareFix no cambia esa opción por vos.

## Plan B: apagar la aceleración del navegador

Si con la aceleración de Discord encendida la transmisión sigue negra, el punto 2
de "Qué hacer" te muestra dónde se apaga la aceleración por hardware **en cada
navegador que tenés instalado** (Chrome, Edge, Brave, Comet, Vivaldi, Opera,
Opera GX, Firefox, LibreWolf, Waterfox, Floorp y Mullvad Browser). Hacelo solo en
el navegador que compartís: **puede andar un poco más lento**. Para deshacerlo,
volvés a activar la misma opción. ShareFix no cambia la configuración del navegador.

> Los nombres de las opciones de cada navegador no se verificaron uno por uno y
> cambian entre versiones. **Si ves un texto distinto, avisanos** abriendo un
> issue en GitHub, así lo corregimos.

## Lo que ShareFix no puede resolver

En Netflix, Disney+, Prime Video y otros servicios con **protección de contenido**
(DRM), la pantalla negra la pone el propio servicio a propósito. Ninguna
configuración de Windows, Discord o el navegador lo cambia, y ShareFix tampoco.

## ⚠ Aviso: ShareFix cambia el registro de Windows

Algunos arreglos cambian valores del registro de Windows. Antes de **cualquier**
cambio, ShareFix:

1. te muestra una **vista previa** con cada valor actual y el nuevo (podés cancelar),
2. guarda un **respaldo** del estado actual,
3. y después de aplicar, **verifica** que el valor haya quedado bien.

Todo se puede deshacer desde la misma app (ver [Cómo deshacer](#cómo-deshacer)).

| Arreglo | Qué cambia | Permisos |
|---|---|---|
| Misma GPU para navegador y Discord | `HKCU\Software\Microsoft\DirectX\UserGpuPreferences` (solo los programas que elijas) | Sin administrador |
| Desactivar MPO (opcional, último recurso) | `HKLM\SOFTWARE\Microsoft\Windows\Dwm` → `OverlayTestMode = 5` | Pide administrador. Hay que reiniciar Windows. |

El diagnóstico y las guías de Discord **no cambian nada**. ShareFix
**nunca** modifica Discord ni desactiva el HDR.

## Cómo usarlo

1. Descargá `ShareFix-0.2.0.zip` desde [Releases](https://github.com/hunterosmo/ShareFix/releases)
   y, si querés, comprobá que no fue modificado (ver [Verificar la descarga](#verificar-la-descarga)).
   **Desbloquealo antes de descomprimirlo** (ver [Desbloquear el zip](#desbloquear-el-zip)) y
   después descomprimilo.
2. Hacé doble clic en **`Iniciar.bat`**. ShareFix se abre **sin permisos de administrador**.
3. Tocá **Diagnosticar**: revisa tu equipo sin cambiar nada.
4. Seguí la lista **Qué hacer**, en orden. Está armada según lo que encontró el diagnóstico:
   1. **Discord**: si la aceleración por hardware está apagada, te dice dónde
      encenderla (si no se pudo leer, te pide revisarla).
   2. **Si sigue negro**: dónde apagar la aceleración de tu navegador (plan B).
   3. **Avisos**: HDR activo, Windows Insider (versión de prueba, puede causar
      problemas de captura) o más de una GPU.
   4. **Nota** sobre servicios con protección de contenido.
5. Solo si nada de eso funcionó, mirá **Arreglos avanzados (opcional)**, más abajo.
   La mayoría no los necesita: **Misma GPU** (solo con 2 GPUs), **MPO** (último
   recurso) y **Deshacer**. Son los únicos que cambian tu equipo.

Las guías de Discord (aceleración por hardware y método de captura) tienen su
propia sección y no cambian nada: los cambios los hacés vos desde Discord.

### Desbloquear el zip

Windows marca los archivos bajados de internet. Si no desbloqueás el zip, Windows
puede mostrar avisos de seguridad o bloquear los scripts de ShareFix. Hacelo
**antes de descomprimir**, de una de estas dos formas:

- **Con el mouse:** clic derecho en `ShareFix-0.2.0.zip` → **Propiedades** → en la
  pestaña General, marcá **Desbloquear** → **Aceptar**.
- **Con PowerShell:**
  ```powershell
  Unblock-File -Path "$env:USERPROFILE\Downloads\ShareFix-0.2.0.zip"
  ```

Si ya lo descomprimiste sin desbloquearlo, abrí PowerShell en la carpeta de
ShareFix y ejecutá `Get-ChildItem -Recurse | Unblock-File`.

Desbloquear solo quita la marca de "descargado de internet". No cambia nada de
ShareFix ni de tu equipo.

### Verificar la descarga

Cada release publica el **SHA-256** del zip. Para comprobar que el archivo que
bajaste es exactamente el publicado:

```powershell
Get-FileHash -Algorithm SHA256 "$env:USERPROFILE\Downloads\ShareFix-0.2.0.zip"
```

El valor que aparece en `Hash` tiene que ser igual al del release. Si no coincide,
no lo uses. Cada release también tiene un link a su análisis de VirusTotal.

### Permisos de administrador

ShareFix abre **sin** permisos de administrador. Solo los pide para dos cosas:

- **Desactivar MPO**, o
- **restaurar un respaldo** que tenga valores de `HKLM`.

En esos casos te avisa: *"Para esto hace falta permiso de administrador. ShareFix
se va a cerrar y volver a abrir con permisos."* Si aceptás, Windows te muestra el
aviso de permisos (UAC) y ShareFix vuelve a abrirse con permisos **solo para esa
acción**: te muestra la vista previa, aplica, te muestra el resultado, avisa
*"Reiniciá Windows para que tome efecto. ShareFix se va a cerrar."* y se cierra.
Nunca hay dos ShareFix abiertos a la vez.

Si los permisos los da **otra cuenta** de Windows (distinta de la que inició
sesión), ShareFix se cierra sin cambiar nada: los ajustes de tu usuario
quedarían en la cuenta equivocada.

## Cómo deshacer

En la sección **Deshacer** (dentro de "Arreglos avanzados"):

- **Restaurar último cambio**: deshace el cambio más reciente.
- **Elegir respaldo...**: elegís un respaldo de la lista.
- **Volver al estado original**: deja todo como estaba antes del primer cambio de ShareFix.

Los valores que no existían antes se **borran** (no quedan vacíos). Si el cambio
fue MPO, hay que reiniciar Windows después de deshacerlo.

Los respaldos están en `%LOCALAPPDATA%\ShareFix\backups` y **nunca se borran solos**.
Cada respaldo tiene también un archivo `.reg` de emergencia; usalo solo si la app
no puede restaurar (restaura los valores que existían, pero no borra los que
ShareFix creó).

## Privacidad

- ShareFix no se conecta a internet ni envía datos.
- El diagnóstico copiado y el log muestran las rutas con `<usuario>` en lugar de
  tu nombre de usuario, así podés compartirlos para pedir ayuda.
- Para saber si la aceleración del navegador está encendida, ShareFix lee **un
  solo valor** de su configuración (`hardware_acceleration_mode` del archivo
  `Local State` en los navegadores Chromium, `layers.acceleration.disabled` de
  `prefs.js` en Firefox y derivados). Nada más de esos archivos se muestra ni se guarda.
- Los respaldos (`.json` y `.reg`) guardan las rutas reales porque las necesitan
  para restaurar. **No los compartas públicamente.**

## Más información

- [Cómo funciona](docs/como-funciona.md): el proceso paso a paso.
- [Funciones](docs/funciones.md): qué hace cada parte y qué claves toca.
- [Riesgos](docs/riesgos.md): qué afecta cada arreglo y cómo deshacerlo.
- [Seguridad](SECURITY.md) · [Cambios](CHANGELOG.md) · [Licencia MIT](LICENSE)

## Créditos

Desarrollado por Hunterosmo con asistencia de Claude Code. Todas las decisiones de diseño y seguridad, y las pruebas en un equipo real, fueron revisadas por el autor.
