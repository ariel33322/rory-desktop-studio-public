pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland

// Rory Desktop Studio · capa común de guías. Una por pantalla y SOLO mientras se edita
// sobre el escritorio (shell.qml la crea y la destruye). No recibe ningún clic
// (región de entrada vacía): nunca bloquea aplicaciones ni componentes. Dibuja:
// cuadrícula, guías manuales y, durante un arrastre, las guías de alineación (entre
// elementos y entre componentes), las de espaciado y las distancias. Sin
// fotogramas en reposo: todo son elementos estáticos que cambian con los datos.
PanelWindow {
    id: layer
    required property ShellScreen modelData
    readonly property var p: EditBus.prefs
    readonly property bool here: EditBus.editing && EditBus.sameScreen(EditBus.screen, modelData)
    screen: modelData
    visible: here
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    mask: Region { width: 0; height: 0 }
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "rory-studio-guides"

    readonly property color guideColor: Qt.color(p.guideColor)
    readonly property color crossColor: "#36d6ff"
    function tone(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

    // Cuadrícula: se repinta solo cuando cambia su configuración o el tamaño.
    Canvas {
        id: grid
        objectName: "studioGrid"
        anchors.fill: parent
        visible: layer.here && layer.p.grid.show
        readonly property string key: [layer.p.grid.size, layer.p.grid.color, layer.p.grid.opacity, width, height].join("|")
        onKeyChanged: if (visible) requestPaint()
        onVisibleChanged: if (visible) requestPaint()
        onPaint: {
            const ctx = getContext("2d"), g = layer.p.grid, c = Qt.color(g.color)
            ctx.reset()
            ctx.strokeStyle = Qt.rgba(c.r, c.g, c.b, g.opacity)
            ctx.lineWidth = 1
            ctx.beginPath()
            for (let x = 0; x <= width; x += g.size) { ctx.moveTo(x + 0.5, 0); ctx.lineTo(x + 0.5, height) }
            for (let y = 0; y <= height; y += g.size) { ctx.moveTo(0, y + 0.5); ctx.lineTo(width, y + 0.5) }
            ctx.stroke()
        }
    }
    // Guías manuales (con su coordenada).
    Repeater {
        objectName: "studioManualGuides"
        model: layer.here && layer.p.manualGuides ? layer.p.guides : []
        delegate: Item {
            required property var modelData
            readonly property bool vertical: modelData.axis === "x"
            x: vertical ? modelData.pos : 0
            y: vertical ? 0 : modelData.pos
            width: vertical ? 1 : layer.width
            height: vertical ? layer.height : 1
            Rectangle { anchors.fill: parent; color: layer.tone(layer.crossColor, modelData.locked ? .45 : .75) }
            Label2 { x: parent.vertical ? 4 : 8; y: parent.vertical ? 8 : 4; text: (parent.vertical ? "x " : "y ") + modelData.pos + (modelData.locked ? " · bloqueada" : "") }
        }
    }
    // Guías activas del arrastre.
    Repeater {
        objectName: "studioActiveGuides"
        model: layer.here ? EditBus.guides : []
        delegate: Item {
            id: g
            required property var modelData
            readonly property bool spacing: modelData.kind === "spacing"
            readonly property bool vertical: modelData.axis === "x"
            readonly property bool cross: modelData.kind === "component" || modelData.kind === "component-center"
            readonly property color c: cross ? layer.crossColor : layer.guideColor
            // Línea de alineación: vertical (eje x) u horizontal (eje y), entre los dos elementos.
            x: spacing ? (vertical ? modelData.a : modelData.at - 6) : (vertical ? modelData.pos : modelData.from - 12)
            y: spacing ? (vertical ? modelData.at - 6 : modelData.a) : (vertical ? modelData.from - 12 : modelData.pos)
            width: spacing ? (vertical ? modelData.b - modelData.a : 12) : (vertical ? 1 : modelData.to - modelData.from + 24)
            height: spacing ? (vertical ? 12 : modelData.b - modelData.a) : (vertical ? modelData.to - modelData.from + 24 : 1)
            Rectangle {
                visible: !g.spacing
                anchors.fill: parent
                color: layer.tone(g.c, layer.p.guideOpacity)
            }
            // Espaciado: un segmento con topes y su medida.
            Rectangle {
                visible: g.spacing
                x: g.vertical ? 0 : 5; y: g.vertical ? 5 : 0
                width: g.vertical ? parent.width : 2; height: g.vertical ? 2 : parent.height
                color: layer.tone(layer.crossColor, layer.p.guideOpacity)
            }
            Label2 { visible: g.spacing; anchors.centerIn: parent; text: g.modelData.gap !== undefined ? g.modelData.gap + " px" : "" }
        }
    }
    // Distancias a los vecinos y a los bordes.
    Repeater {
        objectName: "studioDistances"
        model: layer.here && layer.p.distances ? EditBus.distances : []
        delegate: Item {
            required property var modelData
            x: Math.min(modelData.x1, modelData.x2) - (modelData.axis === "y" ? 0 : 0)
            y: Math.min(modelData.y1, modelData.y2)
            width: Math.max(1, Math.abs(modelData.x2 - modelData.x1))
            height: Math.max(1, Math.abs(modelData.y2 - modelData.y1))
            Rectangle { anchors.fill: parent; color: layer.tone(layer.guideColor, modelData.edge ? .35 : .7) }
            Label2 { anchors.centerIn: parent; text: modelData.value + " px"; visible: modelData.value > 0 }
        }
    }

    component Label2: Rectangle {
        property alias text: t.text
        width: t.implicitWidth + 8; height: t.implicitHeight + 2
        radius: 3
        color: "#d0170a12"
        Text { id: t; anchors.centerIn: parent; color: "#ffe6f0"; font.pixelSize: 10 }
    }
}
