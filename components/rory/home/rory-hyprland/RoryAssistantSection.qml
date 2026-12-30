pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "RoryTheme.js" as Theme
import "RoryAssistantLook.js" as Look

// Apartado permanente de Rory en el centro de notificaciones, encima de las notificaciones del sistema.
// Independiente de ellas: «Limpiar notificaciones» no lo toca. Todos los datos llegan de Rory Assistant por IPC
// (RoryAssistantLink); sin el asistente, muestra solo la cabecera con un aviso discreto.
Rectangle {
    id: section
    required property var link             // RoryAssistantLink
    required property var options          // ajustes del apartado (StudioController.roryAssistantOptions)
    required property string theme
    readonly property var info: link?.info ?? null
    readonly property bool ready: !!link && link.available && !!info
    readonly property var emo: ready ? info.emotion : null
    readonly property bool showEmotion: options?.showEmotion ?? true
    readonly property bool showContent: options?.showContent ?? true
    readonly property color tint: emo && showEmotion ? Look.look(emo.state).color : Theme.tone(theme, "#a3122f", "#FF5B9A")
    readonly property color ink: Theme.tone(theme, "#ffe9ee", "#F7C7DA")
    readonly property color muted: Theme.tone(theme, "#c9a9b4", "#d9b3c6")
    property bool historyOpen: false
    property bool dedicated: false         // centro exclusivo de Rory: sin contraer, con pendientes e historial
    readonly property var pending: (info?.history ?? []).filter(h => !h.read)
    property real now: Date.now() / 1000

    implicitHeight: body.implicitHeight + 18
    radius: 12
    color: Theme.tone(theme, "#1c0f15", "#22101C")
    border.width: 1
    border.color: Qt.rgba(tint.r, tint.g, tint.b, 0.55)

    Timer {                                   // «hace N min»: solo mientras se ve
        interval: 30000; repeat: true; running: section.visible
        triggeredOnStart: true
        onTriggered: section.now = Date.now() / 1000
    }
    function textOf(item) {
        if (!item) return ""
        return section.showContent ? item.text : "Rory te escribió un mensaje."
    }

    component Lbl: Label {
        color: section.ink
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }
    component NoticeRow: Rectangle {
        id: row
        required property var modelData
        objectName: modelData.read ? "roryAssistantHistoryRow" : "roryAssistantNotice"
        Layout.fillWidth: true
        implicitHeight: rowText.implicitHeight + 8
        radius: 7
        color: rowArea.containsMouse ? Theme.tone(section.theme, "#2b1620", "#2E1426") : "transparent"
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 6; anchors.rightMargin: 6
            spacing: 6
            Rectangle { implicitWidth: 6; implicitHeight: 6; radius: 3; color: section.tint; opacity: row.modelData.read ? 0 : 1 }
            Lbl {
                id: rowText
                Layout.fillWidth: true
                font.pixelSize: 11
                text: section.textOf(row.modelData)
                opacity: row.modelData.read ? 0.7 : 1
            }
            Lbl { text: Look.ago(section.now - row.modelData.t); color: section.muted; font.pixelSize: 10 }
        }
        MouseArea {
            id: rowArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: section.link.openNotice(row.modelData.id)
        }
    }
    component Act: RoryButton {
        theme: section.theme
        tooltipEnabled: false
    }

    ColumnLayout {
        id: body
        anchors.fill: parent
        anchors.margins: 9
        spacing: 6

        RowLayout {                            // cabecera: siempre visible cuando el apartado está habilitado
            Layout.fillWidth: true
            spacing: 9
            RoryAssistantEmblem {
                objectName: "roryAssistantEmblem"
                Layout.preferredWidth: 34
                Layout.preferredHeight: 34
                Layout.leftMargin: 3
                emotion: section.emo && section.showEmotion ? section.emo.state : ""
                intensity: section.emo ? section.emo.intensity : 0
                animate: (section.options?.animate ?? true) && !(section.emo?.paused ?? false)
                gain: section.options?.animIntensity ?? 1
                speed: section.options?.animSpeed ?? 1
                portrait: section.info?.portrait ?? ""
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Lbl {
                    Layout.fillWidth: true
                    text: section.ready ? (section.info.name || "Rory").toUpperCase() : "RORY"
                    font.bold: true
                    font.letterSpacing: 2
                    font.family: "Liberation Serif"
                }
                Lbl {
                    objectName: "roryAssistantMood"
                    Layout.fillWidth: true
                    visible: section.ready && section.showEmotion && !!section.emo
                    color: section.tint
                    font.pixelSize: 11
                    text: section.emo ? Look.look(section.emo.state).icon + " " + section.emo.label + " · " + section.emo.intensity
                        + "  " + Look.trend(section.emo.trend) + (section.emo.paused ? " · en pausa" : "") : ""
                }
                Lbl {
                    Layout.fillWidth: true
                    visible: !section.ready
                    color: section.muted
                    font.pixelSize: 11
                    text: "Rory Assistant no está disponible."
                }
            }
            Rectangle {                         // contador de mensajes sin leer
                objectName: "roryAssistantUnread"
                visible: section.ready && (section.info.unread || 0) > 0
                implicitWidth: Math.max(18, unreadText.implicitWidth + 10); implicitHeight: 18; radius: 9
                color: Theme.tone(section.theme, "#a3122f", "#FF5B9A")
                Label { id: unreadText; anchors.centerIn: parent; text: section.info?.unread ?? 0; color: "#fff3f5"; font.pixelSize: 11; font.bold: true }
            }
            Act {
                visible: section.ready && !section.dedicated
                text: section.options?.collapsed ? "▾" : "▴"
                onClicked: section.options.collapsed = !section.options.collapsed
            }
        }

        ColumnLayout {                          // cuerpo (contraíble)
            Layout.fillWidth: true
            visible: section.ready && (section.dedicated || !(section.options?.collapsed ?? false))
            spacing: 6

            Lbl {                               // centro exclusivo: motivo y tiempo en el estado
                objectName: "roryAssistantCause"
                Layout.fillWidth: true
                visible: section.dedicated && section.showEmotion && !!section.emo
                wrapMode: Text.Wrap
                color: section.muted
                font.pixelSize: 11
                text: section.emo ? "Motivo: " + (section.emo.cause || "—") + (section.emo.since_s !== null && section.emo.since_s !== undefined
                    ? " · así desde " + Look.ago(section.emo.since_s) : "")
                    + ((section.emo.secondary ?? []).length ? " · también " + section.emo.secondary.join(", ").toLowerCase() : "") : ""
            }
            Lbl {                               // indicador de que Rory quiere hablar
                objectName: "roryAssistantWants"
                Layout.fillWidth: true
                visible: section.dedicated && !!section.info?.wants_talk
                wrapMode: Text.Wrap
                color: section.tint
                font.pixelSize: 11
                text: section.info?.wants_talk ? "✦ Tiene ganas de hablar (" + section.info.wants_talk.label.toLowerCase() + ")"
                    + (section.info.wants_talk.blocked ? ", pero ahora no le parece oportuno" : "") : ""
            }

            Rectangle {                         // último mensaje
                Layout.fillWidth: true
                visible: !section.dedicated
                implicitHeight: lastCol.implicitHeight + 12
                radius: 9
                color: lastArea.containsMouse && section.info?.last ? Theme.tone(section.theme, "#2b1620", "#2E1426") : Theme.tone(section.theme, "#24131b", "#28111F")
                border.color: (section.info?.last && !section.info.last.read) ? Qt.rgba(section.tint.r, section.tint.g, section.tint.b, 0.5) : "transparent"
                ColumnLayout {
                    id: lastCol
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 2
                    Lbl {
                        Layout.fillWidth: true
                        visible: !!section.info?.last
                        color: section.muted
                        font.pixelSize: 11
                        text: section.info?.last ? (section.info.last.label || "Mensaje de Rory") + " · " + Look.ago(section.now - section.info.last.t) : ""
                    }
                    Lbl {
                        objectName: "roryAssistantLast"
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        color: section.info?.last ? section.ink : section.muted
                        text: section.info?.last ? section.textOf(section.info.last) : "Sin mensajes de Rory por ahora."
                    }
                }
                MouseArea {
                    id: lastArea
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: !!section.info?.last
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: section.link.openNotice(section.info.last.id)
                }
            }
            Lbl {
                visible: section.dedicated
                text: section.pending.length ? "Mensajes pendientes (" + section.pending.length + ")" : "Sin mensajes pendientes."
                color: section.pending.length ? section.ink : section.muted
                font.bold: section.pending.length > 0
            }
            Repeater {
                model: section.dedicated ? section.pending : []
                delegate: NoticeRow {}
            }
            Flow {
                Layout.fillWidth: true
                spacing: 5
                Act { text: "Abrir chat"; onClicked: section.link.openChat() }
                Act { text: "Estado emocional"; onClicked: section.link.openEmotion() }
                Act {
                    readonly property int n: Math.max(0, (section.info?.history?.length ?? 0) - 1)
                    visible: !section.dedicated && n > 0          // el centro de Rory solo muestra pendientes
                    text: (section.historyOpen ? "Ocultar historial" : "Historial") + " (" + n + ")"
                    onClicked: section.historyOpen = !section.historyOpen
                }
                Act {
                    visible: (section.info?.unread ?? 0) > 0
                    text: "Marcar leídos"
                    onClicked: section.link.markAllRead()
                }
            }
            Repeater {                          // historial desplegable
                model: section.historyOpen && !section.dedicated ? (section.info?.history ?? []).slice(1) : []
                delegate: NoticeRow {}
            }
        }
    }
}
