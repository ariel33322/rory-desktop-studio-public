pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

// Indicador compacto de Rory AI Monitor. Por defecto: icono del proveedor + barras pequeñas de consumo (una por cada
// cuota que el servicio publica de verdad). Sin textos ni porcentajes: el detalle está en el panel (clic).
// `lookOverride` permite vistas previas en Studio; `only` limita a un proveedor (módulos de Bar Studio).
Row {
    id: badge
    required property var service
    property var lookOverride: null
    property string only: ""
    property bool force: false                 // mostrar aunque «show» esté apagado (vistas previas, partes de Bar Studio)
    spacing: lk.spacing ?? 6
    readonly property var cfg: service ? service.config : ({})
    readonly property var lk: lookOverride || (service ? service.look : ({})) || ({})
    readonly property string mode: lk.style || "bars"
    readonly property var list: !service || !(force || cfg.show) ? [] : only ? (service.providers.includes(only) ? [only] : []) : service.badges
    opacity: lk.opacity ?? 1

    Repeater {
        model: badge.list
        Item {
            id: chip
            required property string modelData
            readonly property var d: badge.service[modelData]
            readonly property var lims: badge.service.summary(modelData)
            readonly property var shown: badge.mode !== "bars" ? [] : lims.filter(q =>
                (modelData === "antigravity" ? q.kind : q.id) === "session" ? badge.lk.showSession !== false : (modelData === "antigravity" ? q.kind : q.id) === "week" ? badge.lk.showWeek !== false : !!badge.lk.showModels)
            readonly property bool vertical: badge.lk.orientation !== "horizontal"
            readonly property real thick: badge.lk.barThickness ?? 4
            readonly property real len: badge.lk.barLength ?? 16
            readonly property real gap: badge.lk.gap ?? 2
            readonly property int side: badge.mode === "bars" ? (badge.lk.iconSize ?? 16) : (badge.cfg.size || 19)
            readonly property string ownIcon: badge.lk[modelData + "Icon"] || ""
            readonly property color accent: badge.lk.perProvider === false ? (badge.lk.color || "#75dfce") : modelData === "antigravity" ? (badge.lk.antigravityColor || "#87bcff") : (modelData === "claude" ? (badge.lk.claudeColor || "#f6b188") : (badge.lk.codexColor || "#75dfce"))
            readonly property color ink: ["error","exhausted"].includes(d.state) ? "#ff697b" : d.state === "approval" ? "#ffbf67" : badge.mode === "bars" ? accent : badge.service.paletteAI[((badge.cfg.color || 0) + (modelData === "codex" ? 1 : 0)) % 4]
            implicitWidth: row.implicitWidth
            implicitHeight: row.implicitHeight
            objectName: "aiBadge-" + modelData
            Row {
                id: row
                spacing: Math.max(2, Math.round(chip.gap * 1.5))
                anchors.verticalCenter: parent.verticalCenter
                // ---- icono (vectorial incluido o imagen propia)
                Item {
                    width: chip.side; height: chip.side
                    visible: badge.mode !== "bars" || badge.lk.showIcon !== false
                    anchors.verticalCenter: parent.verticalCenter
                    Canvas {
                        id: ring
                        anchors.fill: parent
                        visible: ["ring","week","context"].includes(badge.mode)
                        property var amount: badge.mode === "context" ? chip.d.context : badge.mode === "week" ? chip.d.weekly : chip.d.used
                        property color ink: chip.ink
                        onAmountChanged: requestPaint()
                        onInkChanged: requestPaint()
                        onPaint: {
                            const c = getContext("2d"), r = width / 2
                            c.reset(); if (amount == null) return; c.lineWidth = 2; c.lineCap = "round"
                            c.strokeStyle = "#504559"; c.beginPath(); c.arc(r, r, r - 1.5, 0, Math.PI * 2); c.stroke()
                            if (amount > 0) { c.strokeStyle = ink; c.beginPath(); c.arc(r, r, r - 1.5, -Math.PI / 2, Math.PI * (Math.min(amount, 100) / 50 - .5)); c.stroke() }
                        }
                    }
                    // Icono oficial del proveedor (o el propio elegido en Studio); el símbolo queda como respaldo.
                    Image {
                        id: own
                        anchors.fill: parent
                        anchors.margins: ring.visible ? Math.round(chip.side * .24) : 0
                        visible: status === Image.Ready && chip.d.state !== "approval"
                        source: badge.service ? badge.service.icon(chip.modelData) : ""
                        sourceSize: Qt.size(chip.side * 2, chip.side * 2)
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true; smooth: true; mipmap: true
                        SequentialAnimation on opacity {
                            running: chip.d.busy && !!badge.cfg.animate; loops: Animation.Infinite
                            NumberAnimation { to: .35; duration: 530 }
                            NumberAnimation { to: 1; duration: 530 }
                            onStopped: own.opacity = 1
                        }
                    }
                    Text {
                        id: mark
                        anchors.centerIn: parent
                        visible: !own.visible
                        color: chip.ink; font.bold: true
                        font.pixelSize: Math.round(chip.side * (chip.modelData === "claude" ? .78 : .6))
                        text: chip.d.state === "approval" ? "?" : chip.modelData === "claude" ? "✳" : chip.modelData === "antigravity" ? "A" : "›_"
                        SequentialAnimation on opacity {
                            running: chip.d.busy && !!badge.cfg.animate; loops: Animation.Infinite
                            NumberAnimation { to: .35; duration: 530 }
                            NumberAnimation { to: 1; duration: 530 }
                            onStopped: mark.opacity = 1
                        }
                    }
                }
                // ---- barras de consumo (estilo «bars»): una por cuota real
                Item {
                    id: bars
                    visible: badge.mode === "bars"
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property int n: Math.max(1, chip.shown.length)
                    width: chip.vertical ? n * chip.thick + (n - 1) * chip.gap : chip.len
                    height: chip.vertical ? chip.len : n * chip.thick + (n - 1) * chip.gap
                    layer.enabled: !!badge.lk.neon && visible
                    layer.effect: MultiEffect {
                        shadowEnabled: true
                        shadowColor: badge.lk.neonColor || chip.accent
                        shadowBlur: 1
                        blurMax: Math.round(badge.lk.neonSize ?? 6) * 2
                        shadowHorizontalOffset: 0; shadowVerticalOffset: 0
                        shadowScale: 1.0 + (badge.lk.neonSize ?? 6) / 40
                        autoPaddingEnabled: true
                    }
                    Repeater {
                        model: chip.shown.length ? chip.shown : [null]
                        Item {
                            id: cell
                            required property var modelData
                            required property int index
                            readonly property var q: modelData
                            readonly property bool known: !!q && !q.resetPassed
                            readonly property real v: known ? Math.max(0, Math.min(100, q.used)) / 100 : 0
                            readonly property bool fresh: known && badge.service.valid(q)
                            readonly property color fill: badge.lk.colorMode === "usage" ? badge.service.usageColor(known ? q.used : null, chip.modelData) : chip.accent
                            objectName: "aiBar-" + chip.modelData + "-" + (q ? q.id : "none")
                            x: chip.vertical ? index * (chip.thick + chip.gap) : 0
                            y: chip.vertical ? 0 : index * (chip.thick + chip.gap)
                            width: chip.vertical ? chip.thick : chip.len
                            height: chip.vertical ? chip.len : chip.thick
                            opacity: fresh ? 1 : (badge.lk.staleOpacity ?? .45)
                            Rectangle {               // pista
                                anchors.fill: parent
                                radius: badge.lk.radius ?? 2
                                color: badge.lk.track || "#ffffff"
                                opacity: badge.lk.trackOpacity ?? .18
                            }
                            Rectangle {               // relleno: crece desde abajo (vertical) o desde la izquierda
                                id: fillRect
                                readonly property real amount: cell.known ? Math.max(cell.v > 0 ? Math.min(parent.width, parent.height) : 0, cell.v * (chip.vertical ? parent.height : parent.width)) : 0
                                x: 0
                                y: chip.vertical ? parent.height - amount : 0
                                width: chip.vertical ? parent.width : amount
                                height: chip.vertical ? amount : parent.height
                                radius: badge.lk.radius ?? 2
                                visible: amount > 0
                                color: cell.fill
                                gradient: badge.lk.colorMode === "gradient" ? grad : null
                                Gradient {
                                    id: grad
                                    orientation: chip.vertical ? Gradient.Vertical : Gradient.Horizontal
                                    GradientStop { position: 0; color: chip.vertical ? (badge.lk.color2 || "#a69bff") : (badge.lk.color || "#75dfce") }
                                    GradientStop { position: 1; color: chip.vertical ? (badge.lk.color || "#75dfce") : (badge.lk.color2 || "#a69bff") }
                                }
                            }
                            Rectangle {               // contorno opcional
                                anchors.fill: parent
                                visible: !!badge.lk.outline
                                color: "transparent"
                                radius: badge.lk.radius ?? 2
                                border.color: badge.lk.outlineColor || "#000000"
                                border.width: badge.lk.outlineWidth ?? 1
                            }
                        }
                    }
                }
                // ---- estilos clásicos (v1)
                Text {
                    anchors.verticalCenter: parent.verticalCenter; color: chip.ink; font.pixelSize: 12
                    text: badge.mode === "count" ? String(chip.d.count ?? "—") : ["timer","weekTimer"].includes(badge.mode) ? chip.d[badge.mode] || "—" : ""
                    visible: text !== ""
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property var value: badge.mode === "progress" ? chip.d.progress : chip.d.used
                    visible: ["bar","progress"].includes(badge.mode); width: 38; height: 6; radius: 3; color: "#574759"
                    Rectangle { height: parent.height; radius: 3; color: chip.ink; width: parent.width * Math.min(1, (parent.value || 0) / 100) }
                }
            }
        }
    }
}
