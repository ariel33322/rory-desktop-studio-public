pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "../StudioStyle.js" as S
import "Escritorio.js" as E

// Buscador central (Super+Espacio): programas, ventanas, archivos, modos, acciones, cuentas y
// preguntas a Rory. Super+M lo abre solo con los modos.
Scope {
    id: bus
    property string theme: "crimson"
    property var modos: null
    property var rory: null                 // RoryAssistantLink
    property var selector: null             // SelectorVentanas: sabe ir a una ventana
    property var studio: null
    property var portapapeles: null
    readonly property var ui: S.tokens(S.valid(theme) ? theme : "crimson")
    property bool abierto: false
    property bool soloModos: false
    property string consulta: ""
    property var archivos: []
    property int indice: 0
    readonly property string casa: Quickshell.env("HOME")
    readonly property var resultados: abierto ? reunir(consulta, archivos, soloModos) : []
    onResultadosChanged: indice = Math.max(0, Math.min(indice, resultados.length - 1))
    signal aviso(string titulo, string texto)

    function abrir(modosSolo) {
        if (selector) selector.cancelar()
        soloModos = !!modosSolo
        consulta = ""; archivos = []; indice = 0
        abierto = true
    }
    function cerrar() { abierto = false; espera.stop(); fd.running = false }
    function alternar(modosSolo) { if (abierto && soloModos === !!modosSolo) cerrar(); else abrir(modosSolo) }

    readonly property var acciones: [
        {n: "Capturar una región", p: "captura pantalla recorte", c: ["python3", casa + "/.config/hypr/screenshot.py", "region"]},
        {n: "Capturar la pantalla", p: "captura completa", c: ["python3", casa + "/.config/hypr/screenshot.py", "screen"]},
        {n: "Grabar o detener la grabación", p: "video pantalla grabar", c: ["python3", casa + "/.config/hypr/screen-record.py", "screen"]},
        {n: "Cambiar el fondo", p: "wallpaper imagen", c: [casa + "/.local/share/rory-deck-native/control", "picker"]},
        {n: "Abrir Rory Studio", p: "ajustes reloj visualizador barra personalizar configuracion", f: () => bus.studio && bus.studio.home(null)},
        {n: "Monitor del sistema", p: "cpu memoria temperatura rendimiento", f: () => bus.studio && bus.studio.openMonitor(null, "")},
        {n: "Abrir el chat de Rory", p: "asistente ia hablar", f: () => bus.rory && bus.rory.openChat()},
        {n: "Historial del portapapeles", p: "copiar pegar clipboard imagenes", f: () => bus.portapapeles && bus.portapapeles.abrir()}
    ]
    function deModo(m) { return {tipo: "Modo", icono: m.id, nombre: "Modo " + m.nombre.toLowerCase(), detalle: m.detalle, marca: modos && modos.actual === m.id, hacer: () => modos && modos.poner(m.id)} }
    function deVentana(t) {
        const clase = t.wayland?.appId || t.lastIpcObject?.class || ""
        return {tipo: "Ventana", imagen: DesktopEntries.heuristicLookup(clase)?.icon ?? clase, nombre: t.title || clase, detalle: clase + (t.workspace ? " · escritorio " + t.workspace.name : ""), hacer: () => selector.ir(t)}
    }
    function dePrograma(d) { return {tipo: "Programa", imagen: d.icon, nombre: d.name, detalle: d.comment || d.genericName, hacer: () => lanzar(d)} }
    function deArchivo(ruta) {
        const carpeta = ruta.endsWith("/"), limpia = ruta.replace(/\/$/, ""), corte = limpia.lastIndexOf("/")
        return {tipo: carpeta ? "Carpeta" : "Archivo", icono: carpeta ? "carpeta" : "archivo", nombre: limpia.slice(corte + 1), detalle: limpia.slice(0, corte).replace(casa, "~"), ruta: limpia, hacer: () => abrirArchivo(limpia)}
    }
    function lanzar(d) {
        const orden = [...d.command]
        Quickshell.execDetached({command: ["systemd-run", "--user", "--collect", "--quiet", "--", ...(d.runInTerminal ? ["ghostty", "-e"] : []), ...orden], workingDirectory: d.workingDirectory || casa})
    }
    // Un resultado de archivo nunca ejecuta programas: esos se muestran en su carpeta.
    function abrirArchivo(ruta) {
        const programa = /\.(desktop|sh|appimage|exe|run|bat|msi|jar)$/i.test(ruta)
        Quickshell.execDetached(["xdg-open", programa ? ruta.slice(0, ruta.lastIndexOf("/")) : ruta])
    }
    function preguntar(texto) {
        if (!rory || !rory.available) return aviso("Rory no está disponible", "Su asistente está apagado")
        if (!rory.ask(texto, err => aviso("Rory no pudo contestar", err))) return aviso("Rory no está disponible", "Su asistente está apagado")
    }

    function reunir(texto, hallados, modosSolo) {
        const q = texto.trim(), salida = []
        const mete = (nota, r) => { if (nota > 0) salida.push(Object.assign(r, {nota: nota})) }
        if (modosSolo) return E.MODOS.filter(m => !q || E.puntos(q, m.nombre, m.palabras)).map(deModo)
        const ventanas = E.ordenar(Hyprland.toplevels.values.filter(t => t.workspace), selector ? selector.historial : [])
        if (!q) return ventanas.slice(0, 6).map(deVentana).concat(E.MODOS.filter(m => m.id !== modos?.actual).map(deModo))
        if (q[0] === "?") { const p = q.slice(1).trim(); return p ? [pregunta(p)] : [] }
        const total = E.cuenta(q)
        if (total !== null) mete(200, {tipo: "Cuenta", icono: "cuenta", nombre: total, detalle: "Intro copia el resultado", hacer: () => Quickshell.execDetached(["wl-copy", "--", total])})
        for (const d of DesktopEntries.applications.values) {
            if (d.noDisplay) continue
            mete(E.puntos(q, d.name, [d.genericName, d.id, ...(d.keywords ?? [])].join(" ")) * 1.05, dePrograma(d))
        }
        for (const t of ventanas) mete(E.puntos(q, t.title, t.wayland?.appId) * 1.1, deVentana(t))
        for (const m of E.MODOS) mete(E.puntos(q, "Modo " + m.nombre, m.palabras), deModo(m))
        for (const a of acciones) mete(E.puntos(q, a.n, a.p) * .95, {tipo: "Acción", icono: "", nombre: a.n, detalle: "", hacer: a.f ?? (() => Quickshell.execDetached(a.c))})
        salida.sort((a, b) => b.nota - a.nota)
        return salida.slice(0, 7).concat(pregunta(q), hallados.map(deArchivo))
    }
    function pregunta(p) { return {tipo: "Rory", icono: "gata", nombre: "Preguntarle a Rory", detalle: "«" + p + "»", hacer: () => preguntar(p)} }

    function usar(i, enCarpeta) {
        const r = resultados[i]
        if (!r) return
        cerrar()
        // La capa suelta el teclado antes de abrir nada (una captura no debe incluir el buscador).
        despues.tarea = enCarpeta && r.ruta ? () => Quickshell.execDetached(["xdg-open", r.ruta.slice(0, r.ruta.lastIndexOf("/"))]) : r.hacer
        despues.restart()
    }
    Timer { id: despues; property var tarea: null; interval: 60; onTriggered: { const t = tarea; tarea = null; if (t) t() } }

    onConsultaChanged: {
        archivos = []; fd.running = false
        if (!soloModos && consulta.trim().length >= 3 && !/^[?=]/.test(consulta.trim())) espera.restart(); else espera.stop()
    }
    Timer {
        id: espera
        interval: 200
        onTriggered: {
            fd.para = bus.consulta
            // fd omite ocultos (claves y ajustes) y lo que excluye cada .gitignore.
            fd.command = ["sh", "-c", "p=\"$1\"; exec timeout 4 fd --color=never --ignore-case --max-results=12 --type=f --type=d --exclude=node_modules --exclude=__pycache__ -- \"$p\" \"$HOME\"", "_", E.patron(bus.consulta)]
            fd.running = true
        }
    }
    Process {
        id: fd
        property string para: ""
        stdout: StdioCollector { onStreamFinished: if (bus.abierto && fd.para === bus.consulta) bus.archivos = text.split("\n").filter(l => l) }
    }
    GlobalShortcut { appid: "rory"; name: "buscador"; description: "Buscador central"; onPressed: bus.alternar(false) }
    GlobalShortcut { appid: "rory"; name: "modos"; description: "Modos del escritorio"; onPressed: bus.alternar(true) }

    LazyLoader {
        active: bus.abierto
        PanelWindow {
            id: capa
            screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
            WlrLayershell.namespace: "rory-buscador"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            color: "#59000000"
            MouseArea { anchors.fill: parent; onClicked: bus.cerrar() }
            Rectangle {
                id: marco
                anchors.horizontalCenter: parent.horizontalCenter
                y: Math.round(parent.height * .16)
                width: Math.min(680, capa.width - 40)
                height: 68 + (bus.resultados.length ? lista.height + 12 : 0) + pie.height
                radius: 20
                color: S.alpha(bus.ui.bg, .97)
                border.color: bus.ui.borderStrong
                MouseArea { anchors.fill: parent }
                IconoOsd { x: 22; y: 23; width: 22; height: 22; tipo: bus.soloModos ? bus.modos?.actual ?? "" : "lupa"; tinta: bus.ui.accent }
                TextField {
                    id: campo
                    x: 54; y: 10; width: parent.width - 74; height: 48
                    focus: true
                    background: null
                    color: bus.ui.strong
                    placeholderText: bus.soloModos ? "Elige un modo" : "Buscar o preguntarle a Rory"
                    placeholderTextColor: bus.ui.faint
                    selectionColor: bus.ui.selection
                    font.pixelSize: 19
                    maximumLength: 400
                    Component.onCompleted: forceActiveFocus()
                    onTextChanged: { bus.indice = 0; bus.consulta = text }
                    Keys.onPressed: event => {
                        const k = event.key, n = bus.resultados.length
                        if (k === Qt.Key_Escape) bus.cerrar()
                        else if (k === Qt.Key_Down || k === Qt.Key_Tab) { if (n) bus.indice = (bus.indice + 1) % n }
                        else if (k === Qt.Key_Up || k === Qt.Key_Backtab) { if (n) bus.indice = (bus.indice + n - 1) % n }
                        else if (k === Qt.Key_Return || k === Qt.Key_Enter) bus.usar(bus.indice, event.modifiers & Qt.ShiftModifier)
                        else return
                        event.accepted = true
                    }
                }
                Rectangle { x: 16; y: 66; width: parent.width - 32; height: 1; color: bus.ui.border; visible: bus.resultados.length > 0 }
                ListView {
                    id: lista
                    x: 10; y: 74; width: parent.width - 20
                    height: Math.min(contentHeight, 9 * 52, capa.height * .68)
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: bus.resultados
                    currentIndex: bus.indice
                    onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                    delegate: Rectangle {
                        id: fila
                        required property int index
                        required property var modelData
                        readonly property bool actual: index === bus.indice
                        width: ListView.view.width; height: 52; radius: 12
                        color: actual ? bus.ui.selected : raton.containsMouse ? bus.ui.hover : "transparent"
                        Image {
                            x: 12; anchors.verticalCenter: parent.verticalCenter
                            visible: fila.modelData.imagen !== undefined
                            width: 30; height: 30; sourceSize: Qt.size(30, 30)
                            source: !visible ? "" : String(fila.modelData.imagen).startsWith("/") ? "file://" + fila.modelData.imagen : Quickshell.iconPath(fila.modelData.imagen || "application-x-executable", "application-x-executable")
                        }
                        IconoOsd {
                            x: 16; anchors.verticalCenter: parent.verticalCenter
                            visible: fila.modelData.imagen === undefined
                            width: 22; height: 22; tipo: fila.modelData.icono ?? ""; tinta: fila.actual ? bus.ui.strong : bus.ui.accent
                        }
                        Column {
                            x: 54; anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 54 - etiqueta.width - 24
                            Text { width: parent.width; text: fila.modelData.nombre; textFormat: Text.PlainText; elide: Text.ElideRight; color: fila.actual ? bus.ui.strong : bus.ui.text; font.pixelSize: 15 }
                            Text { width: parent.width; visible: text !== ""; text: fila.modelData.detalle ?? ""; textFormat: Text.PlainText; elide: Text.ElideMiddle; maximumLineCount: 1; color: bus.ui.muted; font.pixelSize: 12 }
                        }
                        Text {
                            id: etiqueta
                            anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                            text: fila.modelData.marca ? "Activo" : fila.modelData.tipo
                            color: fila.modelData.marca ? bus.ui.accent : bus.ui.faint
                            font.pixelSize: 12
                        }
                        MouseArea { id: raton; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: mouse => bus.usar(fila.index, mouse.modifiers & Qt.ShiftModifier) }
                    }
                }
                Text {
                    id: pie
                    anchors { bottom: parent.bottom; left: parent.left; right: parent.right; leftMargin: 22; rightMargin: 22 }
                    visible: !!bus.resultados[bus.indice]?.ruta
                    height: visible ? 30 : 0
                    text: "Intro abre · Mayús+Intro abre su carpeta"
                    color: bus.ui.faint
                    font.pixelSize: 12
                }
            }
        }
    }
}
