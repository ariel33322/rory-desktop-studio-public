import QtQuick

// Rory Update Center · icono con estado y contador (RoryBar, partes nativas y panel).
// Estados: updated, available, checking, downloading, installing, error, reboot, unknown.
Item {
    id: icon
    property string status: "unknown"
    property int count: 0
    property color ink: "#ff6676"
    property color badgeColor: "#ff6676"
    property color badgeText: "#ffffff"
    property bool showBadge: true
    property bool animate: true
    property real size: 20
    implicitWidth: size
    implicitHeight: size
    readonly property bool spinning: animate && (status === "checking" || status === "installing")
    Canvas {
        id: canvas
        anchors.fill: parent
        property real phase: 0
        rotation: icon.status === "checking" ? phase * 360 : 0
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.scale(width / 16, height / 16)
            ctx.strokeStyle = icon.ink
            ctx.fillStyle = icon.ink
            ctx.lineWidth = 1.3
            ctx.lineCap = "round"
            ctx.lineJoin = "round"
            ctx.beginPath()
            switch (icon.status) {
            case "checking":     // flechas en círculo
                ctx.arc(8, 8, 5.2, 0.2 * Math.PI, 1.05 * Math.PI)
                ctx.moveTo(13.2, 8); ctx.arc(8, 8, 5.2, 0, 0)
                ctx.moveTo(8, 8); ctx.arc(8, 8, 5.2, 1.2 * Math.PI, 2.05 * Math.PI)
                ctx.stroke(); ctx.beginPath()
                ctx.moveTo(2.2, 9.6); ctx.lineTo(2.8, 6.9); ctx.lineTo(4.9, 8.6)
                ctx.moveTo(13.8, 6.4); ctx.lineTo(13.2, 9.1); ctx.lineTo(11.1, 7.4)
                break
            case "error":        // triángulo con exclamación
                ctx.moveTo(8, 2.2); ctx.lineTo(14.3, 13.4); ctx.lineTo(1.7, 13.4); ctx.closePath()
                ctx.moveTo(8, 6.3); ctx.lineTo(8, 9.4)
                ctx.moveTo(8, 11.4); ctx.lineTo(8, 11.6)
                break
            case "reboot":       // flecha circular
                ctx.arc(8, 8.6, 5.2, -0.35 * Math.PI, 1.35 * Math.PI)
                ctx.moveTo(10.2, 1.9); ctx.lineTo(10.6, 4.1); ctx.lineTo(8.4, 4.6)
                ctx.moveTo(8, 6.3); ctx.lineTo(8, 9.4)
                break
            case "installing":   // caja abierta con engranaje sencillo
                ctx.moveTo(2.5, 6.5); ctx.lineTo(8, 9.2); ctx.lineTo(13.5, 6.5)
                ctx.moveTo(2.5, 6.5); ctx.lineTo(2.5, 12); ctx.lineTo(8, 14.6); ctx.lineTo(13.5, 12); ctx.lineTo(13.5, 6.5)
                ctx.moveTo(8, 9.2); ctx.lineTo(8, 14.6)
                ctx.moveTo(8, 1.4); ctx.lineTo(8, 5.6)
                ctx.moveTo(6.2, 4); ctx.lineTo(8, 5.8); ctx.lineTo(9.8, 4)
                break
            case "updated":      // círculo con marca
                ctx.arc(8, 8, 6, 0, 2 * Math.PI)
                ctx.moveTo(5.2, 8.2); ctx.lineTo(7.2, 10.2); ctx.lineTo(10.9, 6.2)
                break
            default:             // available, downloading, unknown: flecha hacia la bandeja
                ctx.moveTo(8, 1.8); ctx.lineTo(8, 9.6)
                ctx.moveTo(4.8, 6.6); ctx.lineTo(8, 9.8); ctx.lineTo(11.2, 6.6)
                ctx.moveTo(2.2, 10.5); ctx.lineTo(2.2, 13.6); ctx.lineTo(13.8, 13.6); ctx.lineTo(13.8, 10.5)
            }
            ctx.stroke()
        }
        Connections { target: icon; function onStatusChanged() { canvas.requestPaint() } function onInkChanged() { canvas.requestPaint() } }
        onWidthChanged: requestPaint()
        NumberAnimation on phase { from: 0; to: 1; duration: 1400; loops: Animation.Infinite; running: icon.animate && icon.status === "checking" && icon.visible }
    }
    // Descarga: la flecha baja y sube suavemente (solo mientras dura).
    SequentialAnimation on opacity {
        running: icon.animate && (icon.status === "downloading" || icon.status === "installing") && icon.visible
        loops: Animation.Infinite
        NumberAnimation { to: .45; duration: 650; easing.type: Easing.InOutSine }
        NumberAnimation { to: 1; duration: 650; easing.type: Easing.InOutSine }
        onRunningChanged: if (!running) icon.opacity = 1
    }
    Rectangle {
        visible: icon.showBadge && (icon.count > 0 && icon.status === "available" || icon.status === "error" || icon.status === "reboot")
        x: parent.width - width * .55; y: -height * .35
        height: Math.max(9, Math.round(icon.size * .55)); width: Math.max(height, badge.implicitWidth + 6)
        radius: height / 2
        color: icon.badgeColor
        Text {
            id: badge
            anchors.centerIn: parent
            text: icon.status === "available" ? (icon.count > 99 ? "99+" : String(icon.count)) : "!"
            color: icon.badgeText
            font.pixelSize: Math.max(7, Math.round(parent.height * .75)); font.bold: true
        }
    }
}
