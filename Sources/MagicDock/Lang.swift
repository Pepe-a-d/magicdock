import Foundation

/// Idioma de la interfaz. Los textos del código están en español; `tr` los pasa
/// al inglés o al italiano con esta tabla. Lo que no esté en la tabla sale en español.
enum Lang {
    static let choices: [(code: String, name: String)] = [("es", "Español"), ("en", "English"), ("it", "Italiano")]

    /// Código en uso: "es", "en" o "it". Lo fija Settings al arrancar y al cambiar el ajuste.
    static var code = "es"

    /// "auto" sigue el idioma del Mac; si no es ninguno de los tres, inglés.
    static func resolve(_ setting: String) -> String {
        if choices.contains(where: { $0.code == setting }) { return setting }
        for preferred in Locale.preferredLanguages {
            let short = String(preferred.prefix(2)).lowercased()
            if choices.contains(where: { $0.code == short }) { return short }
        }
        return "en"
    }

    /// Los decimales llevan coma en español e italiano y punto en inglés.
    static func number(_ text: String) -> String {
        code == "en" ? text : text.replacingOccurrences(of: ".", with: ",")
    }

    static let table: [String: [String]] = [
        "Tareas": ["Tasks", "Attività"],
        "Borrar hechas": ["Clear done", "Elimina fatte"],
        "Nueva tarea…": ["New task…", "Nuova attività…"],
        "Borrar": ["Delete", "Elimina"],
        "Sin tareas. Escribe una y pulsa Intro.": ["No tasks. Type one and press Return.", "Nessuna attività. Scrivine una e premi Invio."],
        "Portapapeles": ["Clipboard", "Appunti"],
        "Copiar de nuevo": ["Copy again", "Copia di nuovo"],
        "Lo que copies aparecerá aquí. Un clic lo vuelve a copiar.": ["What you copy will show up here. Click to copy it again.", "Quello che copi apparirà qui. Un clic lo copia di nuovo."],
        "Bandeja": ["Shelf", "Vassoio"],
        "Vaciar": ["Clear", "Svuota"],
        "Suelta aquí": ["Drop here", "Rilascia qui"],
        "Expulsar": ["Eject", "Espelli"],
        "Todo está apagado. Enciende algo en Ajustes.": ["Everything is off. Turn something on in Settings.", "È tutto spento. Attiva qualcosa in Impostazioni."],
        "Ajustes…": ["Settings…", "Impostazioni…"],
        "Vaciar el historial del portapapeles": ["Clear clipboard history", "Svuota la cronologia degli appunti"],
        "Salir de MagicDock": ["Quit MagicDock", "Esci da MagicDock"],
        "Abierto, sin canción": ["Open, nothing playing", "Aperto, nessun brano"],
        "Nada sonando": ["Nothing playing", "Niente in riproduzione"],
        "Pon algo en Música o Spotify": ["Play something in Music or Spotify", "Riproduci qualcosa in Musica o Spotify"],
        "Reproducir o pausar": ["Play or pause", "Riproduci o metti in pausa"],
        "Anterior": ["Previous", "Precedente"],
        "Siguiente": ["Next", "Successivo"],
        "Música": ["Music", "Musica"],
        "Dispositivo": ["Device", "Dispositivo"],
        "Conectado": ["Connected", "Connesso"],
        "Desconectado": ["Disconnected", "Disconnesso"],
        "Descarga terminada": ["Download finished", "Download completato"],
        "Descargado": ["Downloaded", "Scaricato"],
        "Abrir": ["Open", "Apri"],
        "Captura de pantalla": ["Screenshot", "Istantanea schermo"],
        "Arrastra la miniatura o cópiala": ["Drag the thumbnail or copy it", "Trascina la miniatura o copiala"],
        "Captura": ["Screenshot", "Istantanea"],
        "Copiar": ["Copy", "Copia"],
        "Cargando": ["Charging", "In carica"],
        "Con batería": ["On battery", "A batteria"],
        "Batería baja": ["Low battery", "Batteria scarica"],
        "Silencio": ["Muted", "Silenzioso"],
        "Volumen": ["Volume", "Volume"],
        "Brillo": ["Brightness", "Luminosità"],
        "Temporizador terminado": ["Timer finished", "Timer terminato"],
        "¡Tiempo!": ["Time's up!", "Tempo!"],
        "Disco conectado": ["Disk connected", "Disco collegato"],
        "No se pudo expulsar": ["Couldn't eject", "Impossibile espellere"],
        "Algún programa lo está usando": ["An app is still using it", "Un'app lo sta usando"],
        "En uso": ["In use", "In uso"],
        "Disco casi lleno": ["Disk almost full", "Disco quasi pieno"],
        "Sin conexión": ["No connection", "Nessuna connessione"],
        "Sin red": ["Offline", "Offline"],
        "Conectado por cable": ["Connected by cable", "Connesso via cavo"],
        "Cable": ["Cable", "Cavo"],
        "Conexión compartida": ["Personal hotspot", "Hotspot personale"],
        "Compartida": ["Hotspot", "Hotspot"],
        "Conectado por Wi-Fi": ["Connected to Wi-Fi", "Connesso al Wi-Fi"],
        "Se ha perdido Internet": ["Internet connection lost", "Connessione a Internet persa"],
        "Vuelve a haber Internet": ["Back online", "Di nuovo online"],
        "Desbloqueado": ["Unlocked", "Sbloccato"],
        "Hola": ["Hello", "Ciao"],
        "Pequeño": ["Small", "Piccolo"],
        "Normal": ["Normal", "Normale"],
        "Grande": ["Large", "Grande"],
        "Bandeja de archivos": ["File shelf", "Vassoio dei file"],
        "Temporizador": ["Timer", "Timer"],
        "Uso del Mac": ["Mac usage", "Uso del Mac"],
        "Batería y carga": ["Battery and charging", "Batteria e ricarica"],
        "Volumen y brillo": ["Volume and brightness", "Volume e luminosità"],
        "AirPods y Bluetooth": ["AirPods and Bluetooth", "AirPods e Bluetooth"],
        "Descargas": ["Downloads", "Download"],
        "Micrófono y cámara": ["Microphone and camera", "Microfono e fotocamera"],
        "Discos y USB": ["Disks and USB", "Dischi e USB"],
        "Capturas de pantalla": ["Screenshots", "Istantanee"],
        "Cambio de red": ["Network change", "Cambio di rete"],
        "Desbloqueo": ["Unlock", "Sblocco"],
        "Canción, carátula y controles; aviso al cambiar de canción": ["Song, artwork and controls; notice when the song changes", "Brano, copertina e controlli; avviso al cambio di brano"],
        "Lista rápida de pendientes": ["Quick to-do list", "Lista rapida di cose da fare"],
        "Últimos textos copiados": ["Recently copied text", "Ultimi testi copiati"],
        "Suelta archivos en el notch y sácalos después": ["Drop files on the notch and take them out later", "Rilascia i file sul notch e riprendili dopo"],
        "Cuenta atrás visible junto al notch": ["Countdown shown next to the notch", "Conto alla rovescia accanto al notch"],
        "Procesador, memoria y espacio libre; aviso si el disco se llena": ["CPU, memory and free space; notice when the disk fills up", "Processore, memoria e spazio libero; avviso se il disco si riempie"],
        "Aviso al enchufar, desenchufar y con batería baja": ["Notice when plugging in, unplugging and on low battery", "Avviso quando colleghi o scolleghi il caricabatterie e con batteria scarica"],
        "Nivel al cambiar el volumen o el brillo": ["Level shown when volume or brightness changes", "Livello quando cambi volume o luminosità"],
        "Aviso al conectar o desconectar un dispositivo": ["Notice when a device connects or disconnects", "Avviso quando un dispositivo si connette o disconnette"],
        "Progreso en reposo y aviso al terminar": ["Progress at rest and a notice when finished", "Avanzamento a riposo e avviso al termine"],
        "Punto naranja (micro) o verde (cámara) cuando están en uso": ["Orange dot (mic) or green dot (camera) while in use", "Punto arancione (microfono) o verde (fotocamera) quando sono in uso"],
        "Aviso al conectar un disco, con botón de expulsar": ["Notice when a disk is connected, with an eject button", "Avviso quando colleghi un disco, con pulsante per espellerlo"],
        "Miniatura para arrastrar o copiar la captura": ["Thumbnail to drag or copy the screenshot", "Miniatura per trascinare o copiare l'istantanea"],
        "Aviso al perder o recuperar la conexión": ["Notice when the connection drops or comes back", "Avviso quando la connessione cade o ritorna"],
        "Animación de candado al desbloquear el Mac": ["Lock animation when the Mac is unlocked", "Animazione del lucchetto allo sblocco del Mac"],
        "Ajustes de MagicDock": ["MagicDock Settings", "Impostazioni di MagicDock"],
        "Funciones": ["Features", "Funzioni"],
        "Comportamiento": ["Behaviour", "Comportamento"],
        "Aspecto": ["Appearance", "Aspetto"],
        "Umbrales": ["Thresholds", "Soglie"],
        "En la isla desplegada": ["In the expanded island", "Nell'isola aperta"],
        "El tamaño decide cuánto sitio ocupa cada sección: las grandes se ven más anchas o más altas, las pequeñas se quedan en una línea. Apagada, la sección desaparece.": ["Size decides how much room each section takes: large ones are wider or taller, small ones shrink to a single line. When off, the section disappears.", "La dimensione decide quanto spazio occupa ogni sezione: quelle grandi sono più larghe o più alte, quelle piccole stanno su una riga. Se disattivata, la sezione scompare."],
        "Avisos e indicadores junto al notch": ["Notices and indicators next to the notch", "Avvisi e indicatori accanto al notch"],
        "Pequeño: el aviso solo ensancha las alas del notch. Normal: baja una pastilla. Grande: una pastilla más ancha y alta. Bluetooth, Descargas y Capturas piden permiso a macOS la primera vez.": ["Small: the notice only widens the wings of the notch. Normal: a pill drops down. Large: a wider, taller pill. Bluetooth, Downloads and Screenshots ask macOS for permission the first time.", "Piccolo: l'avviso allarga solo le ali del notch. Normale: scende una pillola. Grande: una pillola più larga e alta. Bluetooth, Download e Istantanee chiedono il permesso a macOS la prima volta."],
        "Avisos": ["Notices", "Avvisi"],
        "Duración de los avisos": ["How long notices stay", "Durata degli avvisi"],
        "Sonido al terminar el temporizador": ["Sound when the timer finishes", "Suono al termine del timer"],
        "Ocultar el indicador de volumen y brillo de macOS": ["Hide the macOS volume and brightness indicator", "Nascondi l'indicatore di volume e luminosità di macOS"],
        "Activo: solo sale el aviso de MagicDock.": ["Active: only the MagicDock notice appears.", "Attivo: appare solo l'avviso di MagicDock."],
        "La función «Volumen y brillo» está apagada: sale el indicador de macOS.": ["“Volume and brightness” is off: the macOS indicator appears.", "«Volume e luminosità» è disattivato: appare l'indicatore di macOS."],
        "Falta el permiso de Accesibilidad. Hasta que lo des, sale el indicador de macOS.": ["Accessibility permission is missing. Until you grant it, the macOS indicator appears.", "Manca il permesso di Accessibilità. Finché non lo concedi, appare l'indicatore di macOS."],
        "Dar permiso…": ["Grant permission…", "Concedi permesso…"],
        "Indicadores del sistema": ["System indicators", "Indicatori di sistema"],
        "MagicDock recoge las teclas de volumen y brillo y hace el cambio él mismo. Con Opción pulsada las teclas siguen siendo de macOS.": ["MagicDock catches the volume and brightness keys and makes the change itself. With Option held down, the keys still belong to macOS.", "MagicDock intercetta i tasti di volume e luminosità e applica la modifica. Tenendo premuto Opzione, i tasti restano di macOS."],
        "Espera antes de abrirse con el ratón": ["Delay before opening on hover", "Attesa prima di aprirsi con il mouse"],
        "Al instante": ["Instantly", "Subito"],
        "Abrir la isla": ["Opening the island", "Apertura dell'isola"],
        "Con más espera, la isla no se abre si el ratón solo pasa por el notch de camino a un menú.": ["With a longer delay, the island won't open when the pointer just passes over the notch on its way to a menu.", "Con più attesa, l'isola non si apre se il puntatore passa sul notch solo per raggiungere un menu."],
        "Inicio": ["Startup", "Avvio"],
        "Abrir MagicDock al iniciar sesión": ["Open MagicDock at login", "Apri MagicDock al login"],
        "Otro": ["Other", "Altro"],
        "Color de acento": ["Accent colour", "Colore di contrasto"],
        "Se usa en las tareas, el temporizador, el portapapeles y la música cuando no hay carátula.": ["Used for tasks, the timer, the clipboard and music when there is no artwork.", "Usato per attività, timer, appunti e musica quando non c'è copertina."],
        "Teñir la isla con el color de la carátula": ["Tint the island with the artwork colour", "Colora l'isola con il colore della copertina"],
        "Rebote de las animaciones": ["Animation bounce", "Rimbalzo delle animazioni"],
        "Sin rebote": ["No bounce", "Nessun rimbalzo"],
        "Suave": ["Gentle", "Leggero"],
        "Marcado": ["Bouncy", "Marcato"],
        "Muy elástico": ["Very springy", "Molto elastico"],
        "Movimiento": ["Motion", "Movimento"],
        "Afecta a cómo se abre la isla, a los avisos y a las filas que entran y salen.": ["Affects how the island opens, the notices and rows moving in and out.", "Influisce su come si apre l'isola, sugli avvisi e sulle righe che entrano ed escono."],
        "Batería": ["Battery", "Batteria"],
        "Disco": ["Disk", "Disco"],
        "Son los tres botones de duración que salen en la isla.": ["These are the three duration buttons shown in the island.", "Sono i tre pulsanti di durata che appaiono nell'isola."],
        "Tamaño": ["Size", "Dimensione"],
        "Activada": ["Enabled", "Attiva"],
        "Idioma": ["Language", "Lingua"],
        "Automático (el del Mac)": ["Automatic (same as the Mac)", "Automatico (quello del Mac)"],
        "Idioma de MagicDock": ["MagicDock language", "Lingua di MagicDock"],
        "%d %% de batería": ["%d%% battery", "%d %% di batteria"],
        "Queda un %d %%. Enchufa el cargador.": ["%d%% left. Plug in the charger.", "Resta il %d %%. Collega il caricabatterie."],
        "%d segundos": ["%d seconds", "%d secondi"],
        "Quedan %@ libres": ["%@ free", "Restano %@ liberi"],
        "Avisar de batería baja al %d %%": ["Warn about low battery at %d%%", "Avvisa di batteria scarica al %d %%"],
        "Avisar cuando queden menos de %d GB libres": ["Warn when less than %d GB is free", "Avvisa quando restano meno di %d GB liberi"],
        "Botón %d: %d min": ["Button %d: %d min", "Pulsante %d: %d min"],
    ]
}

/// Texto en el idioma elegido.
func tr(_ spanish: String) -> String {
    switch Lang.code {
    case "en": return Lang.table[spanish]?[0] ?? spanish
    case "it": return Lang.table[spanish]?[1] ?? spanish
    default: return spanish
    }
}

/// Texto con huecos (%d, %@) en el idioma elegido.
func tr(_ spanish: String, _ args: CVarArg...) -> String {
    String(format: tr(spanish), arguments: args)
}
