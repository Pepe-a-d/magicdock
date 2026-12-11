# MagicDock

Una isla flotante para Mac, inspirada en la Dynamic Island del iPhone. En reposo se esconde en el notch
(o es una cápsula pequeña en el centro de la barra de menús si el Mac no tiene notch). Al acercar el ratón
se despliega con tareas rápidas, la canción que suena y el historial del portapapeles.

Música: carátula, progreso arrastrable, anterior/siguiente y volumen, con Música y Spotify. Al cambiar de
canción con la isla en reposo, baja un aviso breve con la carátula y el título. La carátula de Música solo
sale si la canción la trae; la de Spotify se descarga de su servidor.

## Descargar e instalar

1. Descarga `MagicDock.zip` de la [última versión](https://github.com/Pepe-a-d/magicdock/releases/latest) y descomprímelo.
2. Arrastra `MagicDock.app` a la carpeta Aplicaciones y ábrela.
3. La app no está firmada con una cuenta de desarrollador de Apple, así que la primera vez macOS la bloquea.
   Ve a Ajustes del Sistema → Privacidad y seguridad, baja hasta el aviso sobre MagicDock y pulsa «Abrir igualmente».
   Si lo prefieres, en Terminal: `xattr -dr com.apple.quarantine /Applications/MagicDock.app`

Funciona en macOS 14 o posterior, en Mac con Apple Silicon o Intel. Idiomas: español, inglés e italiano
(«…» → Ajustes → Aspecto → Idioma; por defecto sigue el idioma del Mac).

macOS pedirá permisos la primera vez que haga falta cada uno: Automatización (música), Bluetooth,
Descargas, Escritorio y, para ocultar el indicador de volumen y brillo del sistema, Accesibilidad.

**English:** MagicDock is a Dynamic Island-style panel for the Mac notch: music controls, quick tasks,
clipboard history, a file shelf, a timer and live notices (battery, volume, AirPods, downloads…).
Download `MagicDock.zip` from the latest release, move the app to Applications and, because it is not
notarised, allow it in System Settings → Privacy & Security → “Open Anyway”.

## Compilar y abrir

    ./build-app.sh --universal  # compila para Apple Silicon e Intel (la versión que se publica)

    ./build-app.sh              # solo compila en dist/
    ./build-app.sh --instalar   # compila, copia a /Applications y la abre

Instalada en Aplicaciones sale en Spotlight y se apunta sola para abrirse al iniciar sesión
(se cambia en «…» → Ajustes → Comportamiento).

Para cerrarla: despliega la isla, pulsa «…» y elige «Salir de MagicDock».

## Dónde guarda las cosas

- Tareas: `~/Library/Application Support/MagicDock/tareas.json`
- Portapapeles: solo en memoria (se pierde al cerrar la app, a propósito).

## Ganchos de prueba (variables de entorno)

Se usan lanzando el ejecutable directamente: `dist/MagicDock.app/Contents/MacOS/MagicDock`.

- `MAGICDOCK_EXPANDIDA=1`: la isla arranca desplegada y no se cierra.
- `MAGICDOCK_SIN_NOTCH=1`: simula un Mac sin notch.
- `MAGICDOCK_MUSICA_DEMO=1`: tres canciones inventadas con carátula; los botones funcionan sin reproductor.
- `MAGICDOCK_DEMO_CAMBIO=2`: con la demo, cambia de canción a los 2 s (para ver el aviso breve).
- `MAGICDOCK_SIN_MUSICA=1`: no mira ningún reproductor (para ver la isla sin música).
- `MAGICDOCK_DATOS=/ruta`: usa otra carpeta para las tareas (para no tocar las reales).
- `MAGICDOCK_REGISTRO=1`: escribe la geometría y los cambios del portapapeles en la salida de error.
- `MAGICDOCK_DESCARGAS=/ruta` y `MAGICDOCK_CAPTURAS=/ruta`: carpetas que se vigilan en vez de Descargas y la de capturas.
- `MAGICDOCK_GUION="1:bateria enchufar 80;4:volumen 0.6"`: ejecuta órdenes a los segundos indicados para simular eventos. Órdenes: `bateria enchufar|desenchufar|nivel N`, `volumen N`, `brillo N` (0–1), `temporizador SEG|cancelar`, `bluetooth conectar|desconectar NOMBRE`, `micro on|off`, `camara on|off`, `privacidad real`, `disco NOMBRE`, `sistema GB_LIBRES`, `red sin|wifi|cable`, `desbloqueo`, `idioma auto|es|en|it`, `tecla subir|bajar|silencio|brillo+|brillo-`, `cancion`, `bandeja /ruta`, `arrastre on|off`, `ajustes [0-3]`, `abrir`, `cerrar`, `tamano FUNCION small|normal|large`, `activar|apagar FUNCION`.

Con `MAGICDOCK_DATOS` puesto no se toca el Bluetooth real ni las carpetas Descargas y Escritorio (así las pruebas no piden permisos).

## Funciones y Ajustes

Además de música, tareas y portapapeles: batería y carga, bandeja de archivos, volumen y brillo, temporizador, Bluetooth, descargas, micrófono y cámara en uso, discos, uso del Mac y disco casi lleno, captura reciente, cambio de red y desbloqueo. Cada una se enciende, se apaga y cambia de tamaño (pequeño, normal, grande) en «…» → Ajustes; se guarda en `ajustes.json`, junto a las tareas. La bandeja se guarda en `bandeja.json`.

El código: `Settings.swift` (ajustes y lista de funciones), `Notices.swift` (avisos), `SystemMonitors.swift` y `FileMonitors.swift` (lo que se vigila), `Geometry.swift` (tamaños y reparto), `IslandController.swift` (ventana, ratón y guion de pruebas).

## Indicador de volumen y brillo de macOS

Con «Ocultar el indicador de volumen y brillo de macOS» (Ajustes → Comportamiento) MagicDock captura esas teclas (`MediaKeys.swift`), aplica el cambio él mismo y macOS no enseña su indicador. Necesita el permiso de Accesibilidad (Ajustes del Sistema → Privacidad y seguridad → Accesibilidad); sin él todo funciona como antes. Como la app va firmada sin identidad, macOS puede pedir el permiso otra vez tras recompilar: si no se activa, quita MagicDock de la lista y vuelve a añadirlo.

## Rendimiento

- El campo «Nueva tarea…» es un texto normal hasta que se hace clic: un campo de verdad obligaba a macOS a repintarlo en cada fotograma de las animaciones (era la causa principal de los tirones).
- La sombra se calcula solo con la silueta negra y el resplandor se tapa con negro en vez de usar una máscara: se ve igual y cuesta menos.
- Las carátulas se reducen a 300 px fuera del hilo principal y se guardan en `~/Library/Caches/com.pepe.magicdock/Caratulas` (tope de 50 MB, se limpia sola borrando las menos usadas). `ImageStore.swift`.
- Los mandos de música y la carátula van por colas de AppleScript distintas, con los guiones ya compilados.
- Para medir: `MAGICDOCK_REGISTRO=1` escribe líneas `rendimiento:` (parones del hilo principal al abrir y cerrar, tiempo de la carátula). `Perf.swift`. Para ver en qué se va el tiempo: `sample <pid> 10` mientras un guion abre y cierra la isla.

## Idiomas

Los textos del código están en español y pasan por `tr("…")`, que los busca en la tabla de `Lang.swift`
(inglés e italiano). Para añadir un texto nuevo: escríbelo con `tr` y añade su fila a la tabla.
