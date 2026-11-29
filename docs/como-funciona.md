# Cómo funciona ShareFix

El proceso completo: diagnóstico → respaldo → cambio → restauración.

## 1. Diagnóstico (solo lectura)

Al tocar "Diagnosticar", ShareFix revisa el equipo sin cambiar nada:

1. **Windows**: nombre, versión y compilación.
2. **GPUs**: cuáles hay, de qué fabricante y con qué driver. Si hay dos GPUs
   físicas (por ejemplo Intel + NVIDIA en una notebook), el equipo es **híbrido**:
   es el caso más común de pantalla negra, porque el navegador y Discord pueden
   terminar usando GPUs distintas.
3. **HDR**: si algún monitor lo tiene activo. ShareFix solo avisa, nunca lo desactiva.
4. **MPO**: si fue desactivado por registro (`OverlayTestMode`).
5. **HAGS**: si la programación de GPU acelerada por hardware está activada. Solo informativo.
6. **Navegadores y Discord**: cuáles están instalados y dónde está su `.exe`.
7. **Discord abierto**: si lo está, hay que cerrarlo y volver a abrirlo después de aplicar cambios.
8. **Aceleración por hardware de Discord**: lee solo el valor
   `enableHardwareAcceleration` de `%APPDATA%\discord\settings.json` (y de
   `discordptb` y `discordcanary`). Si no está en el archivo, cuenta como encendida,
   que es el valor por defecto de Discord. Si está **apagada**, se avisa con ⚠: es la
   causa más común de la pantalla negra, porque Discord no puede capturar lo que
   el navegador dibuja con la GPU. Nunca se leen `Local Storage`, `leveldb` ni
   `Cookies`.
9. **Preferencia de GPU actual** de cada navegador y de Discord.
10. **Aceleración por hardware de cada navegador**: con una tabla de navegadores
    conocidos (por el `.exe` y parte de su ruta) se busca su configuración y se lee
    **un solo valor**:
    - Chromium (Chrome, Edge, Brave, Vivaldi, Comet, Opera, Opera GX):
      `hardware_acceleration_mode.enabled` del archivo `Local State`. Ese archivo
      tiene también datos sensibles (como la clave de cifrado del navegador): se
      interpreta en memoria, se toma solo ese valor y el resto se descarta.
    - Firefox y derivados (Firefox, LibreWolf, Waterfox, Floorp, Mullvad Browser):
      `profiles.ini` indica el perfil predeterminado y de su `prefs.js` se mira solo
      la línea `layers.acceleration.disabled`.

    Si el navegador no está en la tabla o el archivo no se puede leer: "No se pudo verificar".
11. **Windows Insider**: si es una versión de prueba (canal en
    `HKLM\SOFTWARE\Microsoft\WindowsSelfHost\Applicability` o compilación
    "prerelease"). Solo se avisa si lo es.

## 1 bis. Qué hacer

Con el diagnóstico, `ConvertTo-QueHacer` arma la lista que se ve arriba de todo en
la ventana. No lee ni cambia nada: solo elige qué texto mostrar.

1. **Discord**: aceleración apagada → encenderla (ruta exacta). No se pudo leer →
   "Revisá que esté encendida" (misma ruta). Encendida → ✓ y seguir con el punto 2.
2. **Si sigue negro**: apagar la aceleración del navegador que se comparte, con la
   ruta de cada navegador detectado; aclara que puede andar un poco más lento y
   cómo deshacerlo. Si ya está apagada, ✓.
3. **Avisos**: HDR activo (o no detectado), Windows Insider, más de una GPU (lleva
   a "Misma GPU" en Arreglos avanzados).
4. **Nota**: con servicios con protección de contenido (DRM), la pantalla negra la
   pone el servicio y ShareFix no la resuelve.

**Orden de los arreglos:** la sección "Qué hacer", arriba de todo, los ordena
según el diagnóstico: 1) encender la aceleración de Discord; 2) si sigue negro,
apagar la aceleración del navegador que se comparte (plan B); 3) avisos (HDR,
Insider, más de una GPU); 4) nota sobre servicios con protección de contenido.
Las guías de Discord (aceleración y método de captura) tienen su propia sección.
Más abajo, en "Arreglos avanzados (opcional)", están la misma GPU (solo con 2 GPUs),
MPO (último recurso) y Deshacer.
En un equipo con una sola GPU, MPO ya desactivado y video sin DRM (YouTube),
la pantalla negra se resolvió solo con encender la aceleración de Discord.
El DRM (Netflix, Disney+, etc.) es un caso aparte: ShareFix no intenta saltarlo.

Si una de estas partes falla, se muestra el error de esa parte y el resto del
diagnóstico se completa igual.

**Privacidad:** cuando el diagnóstico se muestra en pantalla o se exporta, el
nombre de usuario de Windows en las rutas se reemplaza por `<usuario>`
(por ejemplo `C:\Users\<usuario>\AppData\Local\Discord\...`), para que se pueda
compartir sin exponerlo. Los respaldos internos siguen usando la ruta real,
porque la necesitan para restaurar exactamente lo que había.

## 2. Respaldo (antes de cualquier cambio)

Antes de tocar el registro, ShareFix guarda el estado actual de cada valor que va
a cambiar, **incluso si el valor no existe** (queda anotado como "no existía").
Si el respaldo no se puede crear, el cambio no se hace.

En `%LOCALAPPDATA%\ShareFix\backups` quedan dos archivos con la misma fecha y hora:

- `respaldo-AAAAMMDD-HHMMSS.json`: el que usa ShareFix para restaurar.
- `respaldo-AAAAMMDD-HHMMSS.reg`: copia de emergencia para importar con doble clic.

Opcionalmente, también se crea un punto de restauración de Windows.

## 3. Cambio

Todo cambio sigue los mismos pasos (en `Registro.psm1`, el único lugar que escribe en el registro):

1. **Vista previa**: cada clave, su valor actual y el valor nuevo. Confirmás o cancelás.
2. **Validación**: solo claves de la lista permitida, con tipo y valor correctos.
3. **Respaldo** del estado actual. Si falla, no se cambia nada.
4. **Escritura** de los valores que cambian.
5. **Verificación**: se vuelve a leer cada valor.

Los arreglos:

- **Misma GPU** (solo si hay 2 o más GPUs): elegís "Ahorro de energía" o "Alto
  rendimiento" (no hay opción marcada de antemano) y qué navegadores incluir.
  Discord va siempre. Cuando Discord se actualiza pierde la preferencia: el
  diagnóstico lo detecta y te pide volver a aplicar. También ofrece borrar las
  preferencias que quedaron de versiones viejas.
- **MPO**: elegís una de tres opciones (ninguna viene marcada). En las tres se
  guarda un respaldo.
  - *No tocarlo*: no cambia nada.
  - *Guía de NVIDIA*: no cambia nada; muestra el estado y el link a la guía oficial.
  - *Desactivarlo*: pone `OverlayTestMode = 5` (necesita administrador). Hay que
    **reiniciar** Windows. ShareFix solo puede verificar que el valor quedó
    escrito, no que MPO esté realmente desactivado.

## 4. Restauración

Hay dos botones:

- **Restaurar**: usa el respaldo más reciente (o el que elijas de la lista).
- **Volver al estado original**: deja cada valor como estaba antes del primer cambio de ShareFix.

En los dos casos:

1. Se valida el respaldo completo. Si está dañado, incompleto o es de otra cuenta, no se cambia nada.
2. Se muestra la vista previa: valor actual y valor que se va a restaurar. Confirmás o cancelás.
3. Se respalda el estado actual, así la restauración también se puede deshacer.
4. Se restaura cada valor. Los que no existían antes se **borran**.
5. Se vuelve a leer cada valor para verificar que quedó bien.

## Vista previa y log

- **Vista previa:** antes de aplicar o restaurar se abre una ventana con cada
  clave, su valor actual y el valor nuevo, más los avisos (administrador,
  reinicio, cerrar Discord). El botón predeterminado es **Cancelar**: Enter, Esc
  o cerrar la ventana no cambian nada. Solo "Aplicar" sigue adelante.
  Las claves y rutas largas se muestran en varias líneas, y al pasar el mouse
  se ve el texto completo.
- **Punto de restauración (desactivar MPO):** la vista previa dice si se va a
  intentar crear o si desmarcaste la opción. El mensaje final dice qué pasó:
  creado, omitido por Windows (con el motivo), falló (con el detalle) o no solicitado.
  Lo mismo queda en el log.
- **Deshacer:** sus botones están deshabilitados hasta que exista el primer respaldo.
- **Ventana:** el alto se ajusta al contenido, sin pasarse del alto de la pantalla.
- **Log:** cada sesión deja un archivo `log-AAAAMMDD-HHMMSS.txt` en la carpeta de
  respaldos, con el diagnóstico, lo que se mostró en la vista previa, tu
  decisión y el resultado de cada valor. Las rutas aparecen con `<usuario>` en
  lugar de tu nombre, así podés compartirlo para pedir ayuda.

## Permisos de administrador

ShareFix abre **sin** permisos. Si elegís "Desactivar MPO" o restaurar un respaldo
que cambia valores de HKLM:

1. Te avisa: "Para esto hace falta permiso de administrador. ShareFix se va a cerrar y volver a abrir con permisos."
2. Si aceptás, Windows muestra el aviso de permisos (UAC). Si lo cancelás, no cambia nada.
3. ShareFix se cierra y se abre de nuevo con permisos, **solo para esa acción**:
   comprueba que la cuenta sea la tuya, te muestra la vista previa, aplica y te
   muestra el resultado.
4. Te avisa "Reiniciá Windows para que tome efecto. ShareFix se va a cerrar." y se cierra.
