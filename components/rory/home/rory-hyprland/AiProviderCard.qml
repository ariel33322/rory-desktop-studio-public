pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// Tarjeta compacta de un proveedor (Monitoreo de IA). Destaca porcentaje, barra y restablecimiento; los detalles de
// las sesiones van en una sección desplegable. Colores del tema activo de Rory o propios (Studio › Indicador › Panel).
// Solo datos verificables: un dato que falta se dice; una cuota restablecida sin lectura nueva no muestra porcentaje.
Rectangle {
    id: card
    required property string provider
    required property var service
    required property var pal                      // {card, border, text, muted, track, accent, warn, bad, good}
    property bool sessionsOpen: false
    readonly property var lk: service.look
    readonly property var i: service.info(provider)
    readonly property string conn: i ? i.conn.state : "unknown"
    readonly property bool agy: provider === "antigravity"
    readonly property color accent: agy ? (lk.antigravityAccent || "#87bcff") : provider === "claude" ? (lk.claudeAccent || "#e0896a") : (lk.codexAccent || "#8f9cff")
    // El panel muestra todas las cuotas publicadas. En Antigravity, por familias; la que no se ha usado queda en una línea.
    readonly property var groups: {
        if (!agy || !i) return []
        const names = [...new Set(i.limits.map(q => q.group || ""))].sort((a, b) => /gemini/i.test(b) - /gemini/i.test(a) || a.localeCompare(b))
        return names.map(n => ({name: n, limits: i.limits.filter(q => (q.group || "") === n).sort((a, b) => (a.kind === "week") - (b.kind === "week"))}))
    }
    readonly property var idle: {
        const free = groups.filter(g => g.limits.every(q => !(q.used > 0) && !q.reset))
        return free.length === groups.length ? free.slice(1) : free
    }
    readonly property var shown: !i ? [] : agy ? [].concat(...groups.filter(g => !idle.includes(g)).map(g => g.limits)) : i.limits
    function groupName(n) { return /gemini/i.test(n) ? "Modelos Gemini" : /claude/i.test(n) ? "Modelos Claude y GPT" : n }
    readonly property var live: service.sessions.filter(s => s.provider === provider && s.alive)
    readonly property bool anyStale: shown.some(q => !q.resetPassed && !service.valid(q))
    readonly property color connInk: conn === "ok" || conn === "local" ? pal.good
                                   : conn === "error" || conn === "missing" || conn === "unlinked" ? pal.bad : pal.warn
    readonly property real lastAt: {
        let t = i && i.conn.lastOk ? i.conn.lastOk : 0
        for (const q of shown) t = Math.max(t, q.at || 0)
        return t
    }
    objectName: "aiPanelCard-" + provider
    implicitWidth: 268
    implicitHeight: body.implicitHeight + 24
    radius: 12
    color: pal.card
    border.color: pal.border
    border.width: 1

    // Datos desactualizados ≠ desconectado: se explica por qué la lectura es antigua.
    function staleNote() {
        if (conn === "idle") return "Sin sesión de Claude Code abierta: se muestran los últimos datos conocidos."
        if (provider === "claude") return "Datos de la última respuesta de Claude Code; no incluyen el consumo posterior."
        if (conn === "local") return "Consulta desactivada: datos de los registros locales de sesión."
        return "Datos desactualizados: la última consulta correcta es antigua."
    }
    function shortLabel(q) { return q.kind === "session" ? "5 horas" : q.kind === "week" ? "Semanal" : q.label }

    ColumnLayout {
        id: body
        x: 12; y: 12; width: card.width - 24
        spacing: 9

        // ---- cabecera: icono real, nombre y conexión
        RowLayout {
            Layout.fillWidth: true; spacing: 8
            Image {
                Layout.preferredWidth: 24; Layout.preferredHeight: 24
                source: card.service.icon(card.provider)
                sourceSize: Qt.size(48, 48); fillMode: Image.PreserveAspectFit
                smooth: true; mipmap: true; asynchronous: true
            }
            ColumnLayout {
                Layout.fillWidth: true; spacing: 0
                Text {
                    Layout.fillWidth: true; Layout.minimumWidth: 0; wrapMode: Text.Wrap
                    text: card.service.title(card.provider); color: card.accent
                    font.pixelSize: 15; font.bold: true
                }
                Text {
                    Layout.fillWidth: true; Layout.minimumWidth: 0; wrapMode: Text.Wrap
                    visible: text !== ""
                    readonly property var dd: card.service[card.provider]
                    text: [dd && dd.model ? dd.model : "", card.i && card.i.plan ? card.i.plan.charAt(0).toUpperCase() + card.i.plan.slice(1) : ""].filter(x => x).join(" · ")
                    color: card.pal.muted; font.pixelSize: 11
                }
            }
            Rectangle {
                objectName: "aiPanelConn-" + card.provider
                implicitWidth: connRow.implicitWidth + 14; implicitHeight: 20; radius: 10
                color: Qt.alpha(card.connInk, .14); border.color: Qt.alpha(card.connInk, .45)
                Row {
                    id: connRow
                    anchors.centerIn: parent; spacing: 5
                    Rectangle { width: 6; height: 6; radius: 3; color: card.connInk; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: card.service.connWords[card.conn] || "Sin datos"; color: card.connInk; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter }
                }
            }
        }

        // ---- aviso de estado (solo si hace falta)
        Text {
            Layout.fillWidth: true; wrapMode: Text.Wrap
            visible: text !== ""
            objectName: "aiPanelNote-" + card.provider
            color: card.i && card.i.exhausted ? card.pal.bad : card.pal.muted; font.pixelSize: 12
            text: !card.i ? "" : card.agy && card.i.conn.error ? card.i.conn.error
                : card.agy && card.i.exhausted ? "Cuota agotada en " + card.shown.filter(q => q.fresh && q.used >= 100).map(q => q.label).join(", ")
                : card.i.exhausted ? "Cuota agotada" + (card.i.reached ? " (" + card.i.reached + ")" : "")
                : card.conn === "unlinked" ? card.service.connTips.unlinked
                : card.conn === "error" && card.i.conn.error ? "Error: " + card.i.conn.error
                : !card.shown.length ? (card.conn === "waiting" ? card.service.connTips.waiting : "Cuotas no disponibles todavía.")
                : card.anyStale ? card.staleNote() : ""
        }
        Rectangle {
            visible: card.provider === "claude" && card.conn === "unlinked"
            Layout.alignment: Qt.AlignLeft
            implicitWidth: linkText.implicitWidth + 22; implicitHeight: 26; radius: 8
            color: linkMouse.containsMouse ? Qt.alpha(card.pal.accent, .32) : Qt.alpha(card.pal.accent, .2); border.color: card.pal.accent
            objectName: "aiPanelLinkClaude"
            Text { id: linkText; anchors.centerIn: parent; text: "Conectar Claude Code"; color: card.pal.text; font.pixelSize: 12; font.bold: true }
            MouseArea { id: linkMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: card.service.linkClaude(true) }
        }

        Text {
            visible: card.agy && !card.shown.some(q => q.kind === "week")
            Layout.fillWidth: true; wrapMode: Text.Wrap
            text: "Cuota semanal · No disponible"
            color: card.pal.muted; font.pixelSize: 12
        }
        // ---- cuotas
        Repeater {
            model: card.shown
            ColumnLayout {
                id: lim
                required property var modelData
                required property int index
                readonly property var q: modelData
                readonly property bool fresh: card.service.valid(q)
                readonly property bool passed: !!q.resetPassed
                objectName: "aiPanelLimit-" + card.provider + "-" + q.id
                Layout.fillWidth: true; spacing: 4
                Text {
                    visible: card.agy && (lim.index === 0 || card.shown[lim.index - 1].group !== lim.q.group)
                    Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
                    text: card.groupName(lim.q.group || "")
                    color: card.pal.muted; font.pixelSize: 12
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    Text { Layout.minimumWidth: 0; wrapMode: Text.Wrap; text: card.shortLabel(lim.q); color: card.pal.muted; font.pixelSize: 12; Layout.alignment: Qt.AlignBottom }
                    Rectangle {
                        visible: !lim.fresh
                        implicitWidth: tag.implicitWidth + 10; implicitHeight: 16; radius: 8; Layout.alignment: Qt.AlignVCenter
                        color: Qt.alpha(lim.passed ? card.pal.muted : card.pal.warn, .16)
                        Text { id: tag; anchors.centerIn: parent; font.pixelSize: 10; color: lim.passed ? card.pal.muted : card.pal.warn; text: lim.passed ? "restablecida" : "desactualizada" }
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        objectName: "aiPanelPct-" + card.provider + "-" + lim.q.id
                        text: lim.passed ? "—" : (lim.q.remaining > 0 && lim.q.used < 100 ? Math.min(99, Math.round(lim.q.used)) : Math.round(lim.q.used)) + " %"
                        color: lim.passed ? card.pal.muted : lim.fresh ? card.service.usageColor(lim.q.used, card.provider) : Qt.alpha(card.service.usageColor(lim.q.used, card.provider), .6)
                        font.pixelSize: 22; font.bold: true
                    }
                }
                Rectangle {
                    Layout.fillWidth: true; implicitHeight: card.lk.panelBar || 7; radius: height / 2
                    color: card.pal.track
                    Rectangle {
                        width: lim.passed ? 0 : parent.width * Math.max(0, Math.min(100, lim.q.used)) / 100
                        height: parent.height; radius: height / 2
                        color: card.service.usageColor(lim.q.used, card.provider)
                        opacity: lim.fresh ? 1 : .45
                    }
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    Text {
                        Layout.fillWidth: true; Layout.minimumWidth: 0; wrapMode: Text.Wrap
                        color: card.pal.text; font.pixelSize: 12
                        text: lim.passed ? "Se restableció " + card.service.date(lim.q.reset) + " · sin lectura nueva"
                            : lim.q.reset ? "↻ " + card.service.date(lim.q.reset) : "Restablecimiento no publicado"
                    }
                    Text {
                        visible: !lim.passed && !!lim.q.reset
                        text: "en " + card.service.remaining(lim.q.reset)
                        color: card.accent; font.pixelSize: 12; font.bold: true
                    }
                }
            }
        }
        Repeater {
            model: card.idle
            Text {
                required property var modelData
                Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
                text: card.groupName(modelData.name) + " · sin usar"
                color: card.pal.muted; font.pixelSize: 12
            }
        }
        Text {
            Layout.fillWidth: true; visible: !!card.i && !!card.i.credits && !card.i.credits.unlimited
            text: card.i && card.i.credits ? "Créditos adicionales: " + (card.i.credits.has ? (card.i.credits.balance || "sí") : "ninguno") : ""
            color: card.pal.muted; font.pixelSize: 11
        }

        // ---- pie: frescura y consulta manual
        RowLayout {
            Layout.fillWidth: true; spacing: 6
            Text {
                Layout.fillWidth: true; Layout.minimumWidth: 0; wrapMode: Text.Wrap
                objectName: "aiPanelUpdated-" + card.provider
                color: card.pal.muted; font.pixelSize: 11
                text: card.lastAt ? "Datos " + card.service.ago(card.lastAt) : "Sin lecturas todavía"
            }
            Text {
                visible: card.agy || card.provider === "codex" && card.service.config.codexQuery === true
                text: "↻ Consultar"; color: refreshMouse.containsMouse ? card.pal.text : card.accent; font.pixelSize: 11; font.bold: true
                MouseArea { id: refreshMouse; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: card.agy ? card.service.refreshAntigravity() : card.service.refresh() }
            }
        }

        // ---- sesiones (desplegable)
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: card.pal.border }
        Text {
            visible: card.agy
            Layout.fillWidth: true; wrapMode: Text.Wrap
            text: "Modelo activo · No verificable"
            color: card.pal.muted; font.pixelSize: 12
        }
        Item {
            visible: !card.agy
            Layout.fillWidth: true; implicitHeight: 20
            objectName: "aiPanelSessions-" + card.provider
            Text {
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                text: (card.sessionsOpen ? "▾ " : "▸ ") + "Sesiones abiertas: " + card.live.length
                color: sessMouse.containsMouse ? card.pal.text : card.pal.muted; font.pixelSize: 12
            }
            MouseArea { id: sessMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: card.sessionsOpen = !card.sessionsOpen }
        }
        Repeater {
            model: card.sessionsOpen ? (card.live.length ? card.live : [null]) : []
            Text {
                required property var modelData
                Layout.fillWidth: true; wrapMode: Text.Wrap
                color: card.pal.text; font.pixelSize: 12
                text: !modelData ? "Ninguna sesión abierta." : "• " + (modelData.project || "sin proyecto") + " · " + (modelData.model || "modelo no disponible") + " · " + card.service.stateText(modelData)
            }
        }
    }
}
