pragma ComponentBehavior: Bound
import QtQuick
import Quickshell

// RoryBar REAL con dos centros independientes: el de notificaciones del sistema (campana) y el exclusivo de Rory
// (icono propio). Comprueba la separación, el contador, el indicador de «quiere hablar», la apertura de cada panel,
// la privacidad, ocultar el icono y el funcionamiento sin Rory Assistant. Guarda capturas si RORY_TEST_SHOTS existe.
ShellRoot {
    id: test
    function check(condition, label) { if (!condition) throw new Error(label) }
    function find(root, name) {
        if (!root) return null
        if (root.objectName === name) return root
        for (const child of root.children ?? []) {
            const found = find(child, name)
            if (found) return found
        }
        return null
    }
    property real h0: 0
    function findText(root, t) {
        if (!root) return false
        if (root.visible !== false && root.text === t) return true
        for (const child of root.children ?? []) if (findText(child, t)) return true
        return false
    }
    function shot(item, name) {
        const dir = Quickshell.env("RORY_TEST_SHOTS")
        if (dir && item) item.grabToImage(r => r.saveToFile(dir + "/" + name + ".png"))
    }
    SystemState { id: services }
    WallpaperSettings { id: wallpaper; studioVisibility: false }
    ClockSettings { id: clock; storagePath: Qt.resolvedUrl("clock.ini") }
    StudioController {
        id: studio
        storagePath: Qt.resolvedUrl("studio.ini")
        clockSettings: clock
        wallpaperSettings: wallpaper
        clockManager: null
        audioManager: null
    }
    CrimsonCoordinator { id: crimson; services: services }
    QtObject {
        id: link
        property bool available: true
        readonly property int unread: available ? info.unread : 0
        property var info: ({name: "Rory Armidel", quiet: [], unread: 2, wants_talk: {action: "pregunta_curiosa", label: "Preguntar por curiosidad", blocked: true},
            emotion: {state: "curiosa", label: "Curiosa", intensity: 74, trend: "aumentando", cause: "Mensaje recibido", since_s: 420, paused: false, secondary: ["Alegre"]},
            last: {id: 9, conv: 1, text: "¿Ya terminaste lo de la notificación?", label: "Pregunta por curiosidad", t: Date.now() / 1000 - 300, read: false},
            history: [{id: 9, conv: 1, text: "¿Ya terminaste lo de la notificación?", label: "Pregunta por curiosidad", t: Date.now() / 1000 - 300, read: false},
                      {id: 8, conv: 1, text: "Cinco días en Oaxaca pasan volando.", label: "Comentario espontáneo", t: Date.now() / 1000 - 1500, read: false},
                      {id: 7, conv: 1, text: "Hoy hace un buen día para no hacer nada.", label: "Comentario espontáneo", t: Date.now() / 1000 - 9000, read: true}]})
        property var opened: []
        function openNotice(id) { opened = opened.concat([id]) }
        function openChat() {}
        function openEmotion() {}
        function markAllRead() {}
    }
    QtObject {
        id: note
        property string appName: "Prueba"; property string appIcon: ""; property string desktopEntry: "test"
        property string summary: "Notificación del sistema"; property string body: "Contenido"; property var actions: []
        function dismiss() { fixture.notifications = [] }
    }
    QtObject {
        id: fixture
        property var notifications: [note]
        property string receiverStatus: "ready"
        property var rory: link
        property var roryOptions: studio.roryAssistantOptions
        function timeFor(n) { return null }
        function clear() { notifications = [] }
    }
    RoryBar {
        id: bar
        modelData: Quickshell.screens[0]
        services: services; wallpaperSettings: wallpaper
        theme: "crimson"
        crimson: crimson; crimsonConfig: studio.effectiveRoryCrimson
        notificationOptions: studio.notificationOptions
        notificationSource: fixture
    }
    Timer {
        running: true; repeat: true; interval: 350
        property int step: -1
        onTriggered: {
            try {
                const rory = test.find(bar.contentItem, "roryBarRoryIndicator")
                const bell = test.find(bar.contentItem, "roryBarNotificationIndicator")
                const panel = bar.testControls ? bar.testControls.contentItem : null
                if (step === -1) {
                    bar.showBar(false)
                } else if (step === 0) {
                    test.check(!!rory && rory.visible && !!bell && bell.visible, "icono propio de Rory junto a la campana")
                    test.check(rory.x > bell.x && rory.x - bell.x < 60, "situado junto a la campana")
                    const badge = test.find(rory, "roryBarUnread")
                    test.check(badge && badge.visible && badge.children[0].text == "2", "contador de sin leer en el icono de Rory")
                    test.check(!test.find(rory, "roryBarWants").visible, "con mensajes sin leer manda el contador, no el punto")
                    fixture.clear()
                } else if (step === 1) {
                    const dot = bell.contentItem.children[1]
                    test.check(!dot.visible, "los mensajes de Rory nunca encienden el punto de la campana")
                    test.shot(bar.contentItem, "barra")
                    rory.clicked()
                } else if (step === 2) {
                    test.check(bar.activePage === "rory", "pulsar el icono abre el centro exclusivo de Rory")
                    const sec = test.find(panel, "roryAssistantCenterSection")
                    test.check(!!sec && sec.pending.length === 2, "el centro de Rory muestra los pendientes")
                    test.check(!test.find(panel, "roryAssistantHistoryRow"), "sin historial de notificaciones ni botón de historial en el centro")
                    test.check(test.find(panel, "roryAssistantMood").text.indexOf("Curiosa") >= 0, "estado emocional, intensidad y tendencia")
                    test.check(test.find(panel, "roryAssistantCause").visible && test.find(panel, "roryAssistantWants").visible, "motivo e indicador de que quiere hablar")
                } else if (step === 3) {
                    test.shot(panel, "centro-rory")
                    test.h0 = test.find(panel, "roryAssistantCenterSection").implicitHeight
                    const read = link.info.history.map(h => Object.assign({}, h, {read: true}))
                    link.info = Object.assign({}, link.info, {unread: 0, history: read, last: read[0], wants_talk: null})   // abiertas
                } else if (step === 4) {
                    const sec = test.find(panel, "roryAssistantCenterSection")
                    test.check(!test.find(panel, "roryAssistantNotice") && !test.find(panel, "roryAssistantHistoryRow"), "tras abrirlas desaparecen por completo del centro")
                    test.check(test.findText(panel, "Sin mensajes pendientes."), "sin pendientes: solo «Sin mensajes pendientes»")
                    test.check(sec.implicitHeight < test.h0 - 40 && bar.testControls.contentItem.children.length >= 0, "la altura del centro se ajusta al contenido", sec.implicitHeight, test.h0)
                    test.shot(panel, "centro-rory-vacio")
                    fixture.notifications = [note]
                    bell.clicked()
                } else if (step === 5) {
                    test.check(bar.activePage === "notifications", "la campana abre el centro de notificaciones del sistema")
                    test.check(!test.find(panel, "roryAssistantCenterSection") && !test.find(panel, "roryAssistantEmblem"), "el centro del sistema ya no contiene el apartado de Rory")
                } else if (step === 6) {
                    test.shot(panel, "centro-notificaciones")
                    bell.clicked()
                } else if (step === 7) {
                    link.info = Object.assign({}, link.info, {unread: 0, wants_talk: {action: "comentario", label: "Comentario espontáneo", blocked: false}})
                    test.check(test.find(rory, "roryBarWants").visible, "sin pendientes: punto de «quiere hablar»")
                    studio.roryAssistantOptions.show = false
                } else if (step === 8) {
                    test.check(!rory.visible, "el icono puede ocultarse desde los ajustes")
                    studio.roryAssistantOptions.show = true
                    link.available = false
                } else if (step === 9) {
                    test.check(rory.visible && test.find(rory, "roryBarEmblem").opacity < 0.7, "sin Rory Assistant: el icono sigue visible, atenuado")
                    fixture.rory = null
                } else {
                    test.check(!rory.visible, "sin enlace (escritorio sin el asistente): no hay icono y la barra funciona igual")
                    console.log("RORY_ASSISTANT_CENTER_TEST_PASS")
                    Qt.exit(0)
                }
                step++
            } catch (error) { console.log("RORY_ASSISTANT_CENTER_TEST_FAIL", error.message); Qt.exit(1) }
        }
    }
}
