pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import "../StudioStyle.js" as S
import "Escritorio.js" as E

// Alt+Tab con miniaturas de todos los escritorios, por uso reciente. hyprland.lua envía los
// atajos globales rory:ventana-siguiente / -anterior y, al soltar Alt, rory:ventana-elegir.
Scope {
    id: sel
    property string theme: "crimson"
    readonly property var ui: S.tokens(S.valid(theme) ? theme : "crimson")
    property bool abierto: false
    property var lista: []
    property int indice: 0
    property var historial: []
    readonly property var elegida: lista[indice] ?? null

    function anota() {
        const t = Hyprland.activeToplevel
        if (!t) return
        const id = E.direccion(t)
        if (historial[0] !== id) historial = [id, ...historial.filter(h => h !== id)].slice(0, 60)
    }
    function mover(paso) {
        if (!abierto) {
            anota()
            Hyprland.refreshToplevels()                       // posiciones al día para «irA»
            lista = E.ordenar(Hyprland.toplevels.values.filter(t => t.workspace), historial)
            if (!lista.length) return
            const activa = lista.length && Hyprland.activeToplevel && E.direccion(lista[0]) === E.direccion(Hyprland.activeToplevel)
            indice = paso > 0 ? (activa && lista.length > 1 ? 1 : 0) : lista.length - 1
            abierto = true
        } else if (lista.length) indice = (indice + paso + lista.length) % lista.length
    }
    function cancelar() { abierto = false }
    function elegir() {
        if (!abierto) return
        const t = elegida
        abierto = false
        if (t) ir(t)
    }
    function ir(t) {
        pendiente = t
        salto.restart()
    }
    property var pendiente: null
    // Primero se suelta el teclado de la capa; después se enfoca, o Hyprland devolvería el foco a la anterior.
    Timer {
        id: salto
        interval: 40
        onTriggered: {
            const t = sel.pendiente
            sel.pendiente = null
            if (!t) return
            for (const orden of E.irA(t, Hyprland.toplevels.values, t.monitor)) Hyprland.dispatch(orden)
        }
    }
    Component.onCompleted: anota()
    Connections {
        target: Hyprland
        function onActiveToplevelChanged() { sel.anota() }
    }
    Connections {                                             // una ventana se cerró con el selector abierto
        target: Hyprland.toplevels
        function onValuesChanged() {
            if (!sel.abierto) return
            const vivas = Hyprland.toplevels.values
            const queda = sel.lista.filter(t => vivas.includes(t))
            if (queda.length === sel.lista.length) return
            sel.lista = queda
            sel.indice = Math.max(0, Math.min(sel.indice, queda.length - 1))
            if (!queda.length) sel.cancelar()
        }
    }
    GlobalShortcut { appid: "rory"; name: "ventana-siguiente"; description: "Ventana siguiente"; onPressed: sel.mover(1) }
    GlobalShortcut { appid: "rory"; name: "ventana-anterior"; description: "Ventana anterior"; onPressed: sel.mover(-1) }
    GlobalShortcut { appid: "rory"; name: "ventana-elegir"; description: "Ir a la ventana elegida"; onPressed: sel.elegir() }

    LazyLoader {
        active: sel.abierto
        PanelWindow {
            id: capa
            screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
            WlrLayershell.namespace: "rory-ventanas"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            color: "#66000000"
            MouseArea { anchors.fill: parent; onClicked: sel.cancelar() }
            Item {
                focus: true
                Keys.onPressed: event => {
                    const k = event.key
                    if (k === Qt.Key_Escape) sel.cancelar()
                    else if (k === Qt.Key_Right || k === Qt.Key_Down) sel.mover(1)
                    else if (k === Qt.Key_Left || k === Qt.Key_Up) sel.mover(-1)
                    else if (k === Qt.Key_Return || k === Qt.Key_Enter) sel.elegir()
                    else return
                    event.accepted = true
                }
            }
            Rectangle {
                id: marco
                readonly property int columnas: Math.max(1, Math.min(sel.lista.length, Math.floor((capa.width - 120) / 268)))
                anchors.centerIn: parent
                width: columnas * 268 + 28
                height: Math.min(capa.height - 80, Math.ceil(sel.lista.length / columnas) * 204 + 28)
                radius: 20
                color: S.alpha(sel.ui.bg, .96)
                border.color: sel.ui.borderStrong
                MouseArea { anchors.fill: parent }
                GridView {
                    id: rejilla
                    anchors { fill: parent; margins: 14 }
                    clip: true
                    cellWidth: 268; cellHeight: 204
                    model: sel.lista
                    currentIndex: sel.indice
                    onCurrentIndexChanged: positionViewAtIndex(currentIndex, GridView.Contain)
                    delegate: Item {
                        id: celda
                        required property int index
                        required property var modelData
                        readonly property bool actual: index === sel.indice
                        readonly property string clase: modelData?.wayland?.appId || modelData?.lastIpcObject?.class || ""
                        width: 268; height: 204
                        Rectangle {
                            anchors { fill: parent; margins: 5 }
                            radius: 14
                            color: celda.actual ? sel.ui.selected : raton.containsMouse ? sel.ui.hover : sel.ui.surface
                            border { width: celda.actual ? 2 : 1; color: celda.actual ? sel.ui.accent : sel.ui.border }
                            Item {
                                x: 9; y: 9; width: parent.width - 18; height: 138
                                ScreencopyView {
                                    id: mini
                                    anchors.centerIn: parent
                                    constraintSize: Qt.size(parent.width, parent.height)
                                    captureSource: celda.modelData?.wayland ?? null
                                    live: celda.actual
                                }
                                Image {
                                    anchors.centerIn: parent
                                    visible: !mini.hasContent
                                    width: 56; height: 56; sourceSize: Qt.size(56, 56)
                                    source: icono.source
                                }
                            }
                            Image {
                                id: icono
                                x: 11; y: 156; width: 24; height: 24; sourceSize: Qt.size(24, 24)
                                source: Quickshell.iconPath(DesktopEntries.heuristicLookup(celda.clase)?.icon ?? celda.clase, "application-x-executable")
                            }
                            Text {
                                x: 43; anchors.verticalCenter: icono.verticalCenter
                                width: parent.width - 43 - 36
                                text: celda.modelData?.title || celda.clase
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: celda.actual ? sel.ui.strong : sel.ui.text
                                font { pixelSize: 13; bold: celda.actual }
                            }
                            Rectangle {
                                anchors { right: parent.right; rightMargin: 9; verticalCenter: icono.verticalCenter }
                                width: 22; height: 20; radius: 6
                                color: sel.ui.raised
                                Text { anchors.centerIn: parent; text: (celda.modelData?.workspace?.id ?? 0) > 0 ? celda.modelData.workspace.id : "★"; color: sel.ui.muted; font.pixelSize: 11 }
                            }
                            MouseArea {
                                id: raton
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { sel.indice = celda.index; sel.elegir() }
                            }
                        }
                    }
                }
            }
        }
    }
}
