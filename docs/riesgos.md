# Riesgos de cada arreglo y cómo deshacerlo

## Diagnóstico

- **Riesgo: ninguno.** Solo lee información; no cambia el registro ni crea archivos.
- **Nota sobre antivirus:** para leer el HDR, ShareFix compila en el momento un
  pequeño bloque de código C# con `Add-Type` (está a la vista al inicio de
  `modules/Diagnostico.psm1`). Algunos antivirus pueden mirar esto con
  desconfianza. Si se bloquea, el diagnóstico informa "No se pudo detectar el HDR"
  y sigue con lo demás.

## Encender la aceleración por hardware de Discord (guía, punto 1 de "Qué hacer")

- **ShareFix no la cambia:** solo lee `settings.json` y muestra la guía. El cambio
  lo hacés vos desde Discord, así que no hay respaldo ni vista previa.
- **Qué afecta:** Discord usa la GPU para dibujar su ventana y para la transmisión.
  En la mayoría de los equipos mejora el rendimiento. En equipos con drivers muy
  viejos o problemáticos puede causar parpadeos o una ventana en blanco en Discord.
- **Batería:** en notebooks puede usar un poco más la GPU mientras transmitís.
- **Cómo deshacerlo:** Configuración de usuario → Sistema → General → apagar
  "Habilitar la aceleración por hardware" (en versiones anteriores, en Avanzado).
  Discord pide reiniciarse.

## Apagar la aceleración por hardware del navegador (plan B, punto 2 de "Qué hacer")

- **ShareFix no la cambia:** solo lee un valor de la configuración del navegador y
  muestra dónde está la opción. El cambio lo hacés vos desde el navegador, así que
  no hay respaldo ni vista previa.
- **Qué afecta:** el navegador deja de usar la GPU para dibujar. Puede andar **un
  poco más lento**, sobre todo con videos en alta resolución, juegos en el
  navegador, mapas 3D o muchas pestañas, y usar más el procesador.
- **Batería:** en notebooks, reproducir video sin la GPU puede gastar más batería.
- **Hacelo solo en el navegador que compartís**, y solo si encender la aceleración
  de Discord no alcanzó.
- **Cómo deshacerlo:** volvé a activar la misma opción y reiniciá el navegador.
- Los nombres de las opciones no se verificaron uno por uno en cada navegador: si
  ves un texto distinto, avisanos.

## Respaldos y restauración

- **Qué detecta la verificación SHA-256:** un respaldo **dañado** (archivo cortado,
  corrupto o con un valor alterado por error). **No** protege contra una
  manipulación intencional: quien edite el JSON a propósito puede recalcularla.
- **Protección contra manipulación:** ShareFix tiene una **lista fija de claves
  permitidas** (`UserGpuPreferences` y `Dwm`). Aunque un respaldo editado pase la
  verificación, ShareFix se niega a escribir en cualquier otra clave.
- **Otra cuenta de Windows:** cada respaldo guarda el identificador (SID) de la
  cuenta. Un respaldo de otra cuenta no se restaura.
- **El .reg de emergencia:** restaura los valores que existían, pero **no borra**
  los que ShareFix creó. Usarlo solo si el JSON no sirve.
- **Punto de restauración:** es opcional y puede no crearse (Protección del
  sistema apagada, o Windows solo permite uno cada 24 horas). Eso no bloquea el cambio,
  pero queda anotado en el respaldo, en el log y en el mensaje final:
  - **creado:** podés volver a ese punto desde "Restaurar sistema" de Windows.
  - **omitido por Windows:** no hay punto nuevo (suele haber uno de las últimas 24 horas).
  - **falló:** no hay punto nuevo (por ejemplo, Protección del sistema apagada).
  - **no solicitado:** desmarcaste la opción.

  En los cuatro casos el respaldo de ShareFix (JSON + .reg) se guardó igual y
  alcanza para deshacer el cambio desde la app.
- **Privacidad:** los respaldos guardan las rutas reales (con tu nombre de
  usuario), porque las necesitan para restaurar. No los compartas públicamente;
  para reportar un problema, usá el diagnóstico exportado (anonimizado).
- **Cómo deshacer una restauración:** cada restauración crea antes su propio
  respaldo. Restaurar el más reciente deshace la restauración anterior.

## Misma GPU para el navegador y Discord

- **Qué afecta:** con "Alto rendimiento", el navegador y Discord usan la GPU
  dedicada: más rendimiento, pero **más consumo de batería** en notebooks. Con
  "Ahorro de energía" usan la integrada: menos consumo, pero el navegador puede
  ir más lento en páginas pesadas o video en alta resolución.
- **Juegos:** no los afecta (solo cambia la preferencia de los programas elegidos).
- **Con una sola GPU** no se aplica: no tendría efecto.
- **Discord:** al actualizarse cambia de carpeta y pierde la preferencia. Hay que
  volver a aplicar (el diagnóstico lo detecta).
- **Cómo deshacerlo:** "Restaurar" o "Volver al estado original". Los valores que
  no existían se borran y los que existían vuelven a su texto exacto.

## Desactivar MPO (opción c)

- **Qué afecta:** puede subir un poco el uso de GPU y el consumo de batería, y en
  algunos juegos en ventana puede agregar latencia. El efecto varía según el
  driver y la versión de Windows. Por eso **nunca se hace por defecto**.
- **Necesita reiniciar** Windows para tomar efecto (también al deshacerlo).
  ShareFix nunca reinicia solo.
- **Límite de verificación:** después de reiniciar, ShareFix solo puede verificar
  que el valor quedó escrito (`OverlayTestMode = 5`), no que MPO esté realmente
  desactivado. En compilaciones nuevas de Windows (24H2 o posteriores) no está
  confirmado que `OverlayTestMode` tenga efecto.
- **Cómo deshacerlo:** "Restaurar" o "Volver al estado original" y reiniciar. Si
  `OverlayTestMode` no existía, se borra; si tenía otro valor, vuelve a ese valor.

## Log y vista previa

- **Riesgo: ninguno.** No cambian el registro.
- **Privacidad del log:** las rutas aparecen con `<usuario>` en lugar de tu nombre,
  y de los respaldos solo se anota el nombre del archivo. Se puede compartir.
  Los respaldos `.json` y `.reg`, en cambio, tienen las rutas reales: no los compartas.
- **Archivos acumulados:** en la v1 no se borran logs ni respaldos automáticamente.
  Los respaldos nunca se borran solos, especialmente el del estado original.

## Permisos de administrador

- **ShareFix abre sin administrador.** El diagnóstico, la guía de Discord, la
  misma GPU (HKCU), restaurar valores de HKCU y el log no los necesitan.
- **Solo pide permisos** para desactivar MPO o restaurar un respaldo con valores de
  HKLM, y solo si ese valor de HKLM **cambia de verdad**. Avisa antes, se cierra
  y se vuelve a abrir con permisos; nunca hay dos ShareFix abiertos a la vez. La
  acción pendiente igual pasa por la vista previa.
- **Los permisos duran solo esa acción.** El ShareFix con permisos no muestra la
  ventana principal: muestra la vista previa, aplica, muestra el resultado, avisa
  "Reiniciá Windows para que tome efecto. ShareFix se va a cerrar." y se cierra.
  Para seguir usando ShareFix, abrilo de nuevo con `Iniciar.bat` (sin permisos).
- **Segunda comprobación al escribir:** si un valor de HKLM cambió entre la vista
  previa y la escritura, y ShareFix no tiene permisos, ese valor no se escribe.
- **Ruta del respaldo:** el ShareFix con permisos solo acepta respaldos que estén
  directamente en la carpeta de respaldos, con el nombre `respaldo-*.json`. La ruta
  se normaliza antes de comprobarla, así que trucos como `..\..\otro.json` se rechazan.
- **Otra cuenta:** si los permisos los da una cuenta distinta de la que inició
  sesión, ShareFix se cierra sin cambiar nada (HKCU y los respaldos serían los de
  la otra cuenta).
- **Mientras corre con permisos, ShareFix no abre otros programas**: un programa
  abierto desde ahí también tendría permisos de administrador. Por eso:
  - "Ver log" muestra el log **dentro de la app**, en un cuadro de solo lectura
    (no abre el Bloc de notas).
  - "Abrir carpeta de respaldos" abre el Explorador **solo sin permisos**. Con
    permisos, muestra la ruta con un botón "Copiar ruta".
  - El link de la guía de NVIDIA nunca se abre desde la app: solo "Copiar link".
