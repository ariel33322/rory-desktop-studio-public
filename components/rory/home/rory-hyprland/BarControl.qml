pragma ComponentBehavior: Bound
import QtQuick
import "BarGraphics.js" as G
import "BarData.js" as D
import "BarModules.js" as M

// Rory Bar Studio · fase 5 · control interactivo de un menú (botón, interruptor,
// casilla, deslizador, control circular, segmentado, desplegable, búsqueda,
// campo de texto, pestañas, progreso, separador). Dibujado con primitivas
// propias (no con el aspecto de Qt Quick Controls), con teclado y accesibilidad.
//
// Valor = dato compartido (fase 3) · cambio = orden del vocabulario cerrado
// (BarData.setters) que la superficie envía al servicio real o al simulado.
// Estados: normal · hover · pressed · active · disabled · focus · pending · error;
// «pending» dura hasta que el servicio confirma el valor (nunca un éxito falso).
Item {
    id: ctl
    required property var el                   // BarElement
    readonly property var c: el.rs.control
    readonly property var lk: c.look
    readonly property var colors: el.colors
    readonly property var host: el.view.host
    readonly property var hub: el.view.hub
    readonly property var values: el.values
    readonly property var item: values.item ?? null
    readonly property bool editing: !!host.editing
    function col(v) { return String(G.hex(v, colors)) }
    function fmt(t) { return t && t.indexOf("{") >= 0 ? D.format(t, values, {}) : t }

    // ------------------------------------------------------------ valor y estado
    readonly property var setter: c.target ? D.setters[c.target] : null
    readonly property var read: c.value ? D.read(values, c.value) : {status: "ok", value: null}
    // Solo «no disponible» o «error» desactivan el control: un servicio apagado o
    // desconectado (Wi-Fi apagado) debe poder volver a encenderse.
    readonly property bool unavailable: !!c.value && (read.status === "unavailable" || read.status === "error" || read.status === "waiting")
    readonly property var raw: setter && setter.kind === "page" ? (host.menuPage ?? "") : setter && setter.kind === "text" ? (host.menuSearch ?? "") : read.value
    readonly property string pendKey: c.target ? c.target + (item && c.target.indexOf("item.") === 0 ? ":" + item.id : "") : ""
    readonly property bool pending: !!hub && !!pendKey && !!hub.pendingOf && hub.pendingOf(pendKey)
    readonly property string error: !!hub && !!pendKey && !!hub.errorOf ? hub.errorOf(pendKey) || localError : localError
    property string localError: ""
    Timer { id: errTimer; interval: 4000; onTriggered: ctl.localError = "" }
    readonly property bool disabled: unavailable || (!!c.target && !setter)
    readonly property real num: typeof raw === "number" ? raw : typeof raw === "boolean" ? (raw ? c.max : c.min) : c.min
    property real dragValue: NaN                // mientras se arrastra (sin esperar al servicio)
    readonly property real shown: Number.isFinite(dragValue) ? dragValue : num
    readonly property real ratio: Math.max(0, Math.min(1, (shown - c.min) / (c.max - c.min)))
    readonly property bool on: typeof raw === "boolean" ? raw : !!raw
    readonly property bool hovered: mouse.containsMouse
    readonly property bool pressed: mouse.pressed
    readonly property string state_: disabled ? "disabled" : error ? "error" : pending ? "pending" : pressed ? "pressed" : activeFocus ? "focus" : hovered ? "hover" : on && (c.type === "switch" || c.type === "check" || c.type === "button") && setter ? "active" : ""
    onState_Changed: el.ctlState = state_
    Component.onCompleted: el.ctlState = state_
    opacity: disabled ? ctl.lk.disabledOpacity : 1

    // Opciones (segmentado, desplegable, pestañas): las propias o las de la lista del servicio.
    readonly property var options: {
        if (c.type === "tabs" && (!c.options.length || (setter && setter.kind === "page"))) return (host.menuPages ?? []).map(p => ({value: p.id, label: p.name, icon: "", action: {do: "none", arg: ""}}))
        if (c.options.length) return c.options
        if (setter && setter.list && hub && hub.list) return hub.list(setter.list).map(x => ({value: x.value ?? x.id, label: x.name, icon: "", action: {do: "none", arg: ""}, activeNow: x.active}))
        return []
    }
    readonly property int current: {
        const i = options.findIndex(o => o.value !== "" && (o.value === raw || o.activeNow))
        return i
    }

    // ------------------------------------------------------------ órdenes
    function send(v) {
        if (editing || disabled) return
        if (!setter) return
        const r = host.setControl ? host.setControl(c.target, v, item, c.pendingMs) : "No disponible"
        if (r) { localError = r; errTimer.restart() }
    }
    function activate() {
        if (editing || disabled) return
        switch (c.type) {
        case "switch": case "check": send(!on); break
        case "button": if (setter && setter.kind === "bool") send(!on); else if (M.hasActions(el.spec.actions)) el.view.run(el.spec.actions.left, el); break
        case "select": dropdown.open = !dropdown.open; break
        case "search": case "input": field.forceActiveFocus(); break
        }
    }
    function pick(i) {
        const o = options[i]
        if (!o || editing || disabled) return
        if (o.action && o.action.do !== "none") el.view.run(o.action, el)
        if (setter) send(setter.kind === "number" ? Number(o.value) : o.value)
        dropdown.open = false
    }
    function step(delta) {
        if (c.type === "slider" || c.type === "knob" || c.type === "progress") {
            const v = Math.max(c.min, Math.min(c.max, num + delta * (c.step || 1)))
            send(setter && setter.kind === "seek" ? v : Math.round(v))
        } else if (c.type === "segmented" || c.type === "tabs" || c.type === "select") pick(Math.max(0, Math.min(options.length - 1, (current < 0 ? 0 : current) + delta)))
    }
    function valueAt(x, y) {
        if (c.type === "knob") {
            const cx = width / 2, cy = height / 2
            let a = Math.atan2(y - cy, x - cx) * 180 / Math.PI - ctl.lk.startAngle
            while (a < 0) a += 360
            while (a >= 360) a -= 360
            const r = a > ctl.lk.sweep ? (a - ctl.lk.sweep < (360 - ctl.lk.sweep) / 2 ? 1 : 0) : a / ctl.lk.sweep
            return c.min + r * (c.max - c.min)
        }
        const r = c.orientation === "vertical" ? 1 - y / height : x / width
        return c.min + Math.max(0, Math.min(1, r)) * (c.max - c.min)
    }
    function snap(v) { return c.step > 0 ? Math.round(v / c.step) * c.step : v }

    // ------------------------------------------------------------ teclado y accesibilidad
    activeFocusOnTab: !disabled && c.type !== "separator" && c.type !== "progress" || (c.type === "progress" && !!setter)
    Keys.onPressed: event => {
        if (editing) return
        const horiz = c.orientation !== "vertical"
        if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { activate(); event.accepted = true }
        else if (event.key === Qt.Key_Right || (event.key === Qt.Key_Up && (!horiz || c.type === "knob"))) { step(1); event.accepted = true }
        else if (event.key === Qt.Key_Left || (event.key === Qt.Key_Down && (!horiz || c.type === "knob"))) { step(-1); event.accepted = true }
        else if (event.key === Qt.Key_Escape && dropdown.open) { dropdown.open = false; event.accepted = true }
    }
    Accessible.role: ({button: Accessible.Button, switch: Accessible.CheckBox, check: Accessible.CheckBox, slider: Accessible.Slider, knob: Accessible.Dial,
        segmented: Accessible.PageTabList, select: Accessible.ComboBox, search: Accessible.EditableText, input: Accessible.EditableText, tabs: Accessible.PageTabList,
        progress: Accessible.ProgressBar, separator: Accessible.Separator})[c.type] ?? Accessible.Button
    Accessible.name: fmt(c.label) || el.spec.name
    Accessible.checkable: c.type === "switch" || c.type === "check"
    Accessible.checked: on
    Accessible.description: error || (pending ? "Esperando la confirmación del servicio" : disabled ? "No disponible" : "")
    Accessible.onPressAction: activate()

    // ------------------------------------------------------------ puntero
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: !ctl.editing && ctl.c.type !== "separator" && ctl.c.type !== "search" && ctl.c.type !== "input"
        cursorShape: ctl.disabled ? Qt.ArrowCursor : Qt.PointingHandCursor
        readonly property bool drags: ctl.c.type === "slider" || ctl.c.type === "knob" || (ctl.c.type === "progress" && !!ctl.setter)
        onPressed: m => { ctl.forceActiveFocus(); if (drags && !ctl.disabled) ctl.dragValue = ctl.snap(ctl.valueAt(m.x, m.y)) }
        onPositionChanged: m => { if (pressed && drags && !ctl.disabled) { ctl.dragValue = ctl.snap(ctl.valueAt(m.x, m.y)); if (ctl.c.type !== "progress") liveSend.restart() } }
        onReleased: { if (drags && Number.isFinite(ctl.dragValue)) { ctl.send(ctl.setter && ctl.setter.kind === "seek" ? ctl.dragValue : Math.round(ctl.dragValue)); release.restart() } }
        onCanceled: ctl.dragValue = NaN
        onClicked: m => {
            if (drags) return
            if (ctl.c.type === "segmented" || ctl.c.type === "tabs") { const n = Math.max(1, ctl.options.length); ctl.pick(Math.floor(m.x / (ctl.width / n))) }
            else ctl.activate()
        }
        onWheel: w => { if (!ctl.disabled && (drags || ctl.c.type === "segmented")) ctl.step(w.angleDelta.y > 0 ? 1 : -1) }
    }
    // Arrastrar envía como mucho 12 órdenes por segundo; al soltar, la última.
    Timer { id: liveSend; interval: 80; onTriggered: if (Number.isFinite(ctl.dragValue)) ctl.send(Math.round(ctl.dragValue)) }
    Timer { id: release; interval: 600; onTriggered: ctl.dragValue = NaN }

    // ------------------------------------------------------------ dibujo
    component Glyph: Canvas {
        property string name: ""
        property string tint: "#ffffff"
        visible: name !== ""
        onNameChanged: requestPaint(); onTintChanged: requestPaint(); onWidthChanged: requestPaint()
        onPaint: { const g = getContext("2d"); g.reset(); if (name) M.paintIcon(g, name, width, height, tint, null) }
    }
    readonly property string textCol: col(on && setter && c.type === "button" ? ctl.lk.activeText : ctl.lk.text)
    // Anillo del foco del teclado.
    Rectangle {
        anchors.fill: parent; anchors.margins: -ctl.lk.focusWidth - 1
        visible: ctl.activeFocus && ctl.lk.focusWidth > 0
        color: "transparent"; border.width: ctl.lk.focusWidth; border.color: ctl.col(ctl.lk.focus); radius: ctl.lk.radius + ctl.lk.focusWidth + 1
    }
    Loader {
        anchors.fill: parent
        sourceComponent: ({button: buttonView, switch: switchView, check: checkView, slider: sliderView, progress: sliderView, knob: knobView, segmented: segView, tabs: segView,
            select: selectView, search: fieldView, input: fieldView, separator: sepView})[ctl.c.type] ?? null
    }
    // Indicador de pendiente / error (pequeño punto; el texto en la descripción accesible).
    Rectangle {
        visible: ctl.pending || ctl.error !== ""
        width: 6; height: 6; radius: 3
        x: parent.width - 4; y: -2
        color: ctl.error ? "#ff5a6e" : ctl.col(ctl.lk.fill)
        SequentialAnimation on opacity { running: ctl.pending && ctl.visible; loops: Animation.Infinite; NumberAnimation { to: .25; duration: 450 } NumberAnimation { to: 1; duration: 450 } }
    }

    Component {
        id: buttonView
        Item {
            Rectangle {   // fondo propio solo si el elemento no tiene apariencia (si la tiene, la dibuja BarElement)
                anchors.fill: parent; radius: ctl.lk.radius
                visible: !G.paints(ctl.el.rs.appearance)
                color: ctl.col(ctl.on && ctl.setter ? ctl.lk.activeFill : ctl.lk.inactiveFill)
                opacity: ctl.pressed ? .95 : ctl.hovered ? .85 : (ctl.on && ctl.setter ? 1 : .55)
            }
            Row {
                anchors.verticalCenter: parent.verticalCenter
                x: ctl.lk.align === "start" ? 10 : ctl.lk.align === "end" ? parent.width - width - 10 : (parent.width - width) / 2
                spacing: ctl.lk.gap
                Glyph { name: ctl.c.icon; tint: ctl.textCol; width: ctl.lk.iconSize; height: ctl.lk.iconSize; anchors.verticalCenter: parent.verticalCenter }
                Image { visible: ctl.c.iconRes !== ""; source: ctl.c.iconRes ? ctl.el.view.layerHost.resolveSource(ctl.c.iconRes) : ""; width: ctl.lk.iconSize; height: ctl.lk.iconSize; fillMode: Image.PreserveAspectFit; anchors.verticalCenter: parent.verticalCenter }
                Text { visible: text !== ""; text: ctl.fmt(ctl.c.label); color: ctl.textCol; font.pixelSize: ctl.lk.textSize; font.weight: ctl.lk.textWeight; font.family: ctl.lk.font || Qt.application.font.family; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight }
            }
        }
    }
    Component {
        id: switchView
        Item {
            readonly property real tw: Math.min(parent.width, ctl.lk.thickness * 3.6 + 12)
            readonly property real th: Math.min(parent.height, Math.max(14, ctl.lk.thickness * 2 + 6))
            Row {
                anchors.verticalCenter: parent.verticalCenter; spacing: ctl.lk.gap
                Glyph { name: ctl.c.icon; tint: ctl.textCol; width: ctl.lk.iconSize; height: ctl.lk.iconSize; anchors.verticalCenter: parent.verticalCenter }
                Text { visible: text !== ""; text: ctl.fmt(ctl.c.label); color: ctl.col(ctl.lk.text); font.pixelSize: ctl.lk.textSize; font.weight: ctl.lk.textWeight; font.family: ctl.lk.font || Qt.application.font.family; anchors.verticalCenter: parent.verticalCenter }
            }
            Rectangle {
                id: track
                width: parent.tw; height: parent.th; radius: height / 2
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                color: ctl.on ? ctl.col(ctl.lk.fill) : ctl.col(ctl.lk.track)
                opacity: ctl.on ? 1 : ctl.lk.trackOpacity + .3
                Behavior on color { ColorAnimation { duration: 140 } }
                Rectangle {
                    width: parent.height - 6; height: width; radius: width / 2; y: 3
                    x: ctl.on ? parent.width - width - 3 : 3
                    color: ctl.col(ctl.lk.thumb)
                    Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                }
            }
        }
    }
    Component {
        id: checkView
        Row {
            anchors.verticalCenter: parent.verticalCenter; spacing: ctl.lk.gap
            Rectangle {
                width: Math.min(ctl.height, ctl.lk.thumbSize + 2); height: width; radius: Math.min(ctl.lk.radius, width / 3)
                color: ctl.on ? ctl.col(ctl.lk.fill) : "transparent"; border.width: 2; border.color: ctl.on ? ctl.col(ctl.lk.fill) : ctl.col(ctl.lk.track)
                anchors.verticalCenter: parent.verticalCenter
                Glyph { anchors.centerIn: parent; width: parent.width * .7; height: width; name: ctl.on ? "check" : ""; tint: ctl.col(ctl.lk.thumb) }
            }
            Text { text: ctl.fmt(ctl.c.label); color: ctl.col(ctl.lk.text); font.pixelSize: ctl.lk.textSize; font.weight: ctl.lk.textWeight; font.family: ctl.lk.font || Qt.application.font.family; anchors.verticalCenter: parent.verticalCenter }
        }
    }
    Component {
        id: sliderView
        Item {
            readonly property bool vert: ctl.c.orientation === "vertical"
            readonly property real lead: ctl.c.icon && !vert && ctl.lk.thickness < ctl.height - 4 ? ctl.lk.iconSize + ctl.lk.gap : 0
            readonly property real tail: ctl.c.showValue && !vert ? 36 : 0
            Glyph { name: parent.vert || parent.lead === 0 ? "" : ctl.c.icon; tint: ctl.col(ctl.lk.text); width: ctl.lk.iconSize; height: ctl.lk.iconSize; anchors.verticalCenter: parent.verticalCenter }
            Item {
                id: bar
                x: parent.lead; width: parent.width - parent.lead - parent.tail; height: parent.height
                readonly property real thick: Math.min(ctl.lk.thickness, parent.vert ? width : height)
                Rectangle {   // pista
                    x: parent.parent.vert ? (parent.width - parent.thick) / 2 : 0; y: parent.parent.vert ? 0 : (parent.height - parent.thick) / 2
                    width: parent.parent.vert ? parent.thick : parent.width; height: parent.parent.vert ? parent.height : parent.thick
                    radius: Math.min(ctl.lk.radius, parent.thick / 2); color: ctl.col(ctl.lk.track); opacity: ctl.lk.trackOpacity
                }
                Rectangle {   // relleno
                    readonly property bool v: parent.parent.vert
                    x: v ? (parent.width - parent.thick) / 2 : 0; width: v ? parent.thick : Math.max(parent.thick, parent.width * ctl.ratio)
                    height: v ? Math.max(parent.thick, parent.height * ctl.ratio) : parent.thick; y: v ? parent.height - height : (parent.height - parent.thick) / 2
                    radius: Math.min(ctl.lk.radius, parent.thick / 2); color: ctl.col(ctl.lk.fill)
                    visible: ctl.ratio > 0 || ctl.c.type !== "progress"
                }
                Glyph {   // icono dentro de un deslizador grueso (estilo teléfono)
                    name: parent.parent.vert || parent.parent.lead === 0 && ctl.lk.thickness >= ctl.height - 4 ? ctl.c.icon : ""
                    tint: ctl.col(ctl.lk.thumb); width: ctl.lk.iconSize; height: ctl.lk.iconSize
                    x: parent.parent.vert ? (parent.width - width) / 2 : 8; y: parent.parent.vert ? parent.height - height - 10 : (parent.height - height) / 2
                }
                Rectangle {   // tirador
                    visible: ctl.lk.thumbSize > 0 && ctl.c.type !== "progress"
                    width: ctl.lk.thumbSize; height: ctl.lk.thumbSize; radius: width / 2; color: ctl.col(ctl.lk.thumb)
                    x: parent.parent.vert ? (parent.width - width) / 2 : ctl.ratio * (parent.width - width)
                    y: parent.parent.vert ? (1 - ctl.ratio) * (parent.height - height) : (parent.height - height) / 2
                }
            }
            Text {
                visible: parent.tail > 0
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                text: ctl.unavailable ? "—" : ctl.shown.toFixed(ctl.c.decimals) + (ctl.setter && (ctl.setter.kind === "number" || ctl.setter.kind === "seek") ? "%" : "")
                color: ctl.col(ctl.lk.text); font.pixelSize: ctl.lk.textSize - 1; font.family: ctl.lk.font || Qt.application.font.family
            }
        }
    }
    Component {
        id: knobView
        Item {
            Canvas {
                anchors.fill: parent
                readonly property string key: ctl.ratio + "|" + width + "|" + ctl.col(ctl.lk.fill) + ctl.col(ctl.lk.track) + ctl.lk.thickness + ctl.lk.startAngle + ctl.lk.sweep + ctl.lk.trackOpacity
                onKeyChanged: requestPaint()
                onPaint: {
                    const g = getContext("2d"); g.reset()
                    const r = Math.min(width, height) / 2 - ctl.lk.thickness / 2 - 2, cx = width / 2, cy = height / 2
                    const a0 = ctl.lk.startAngle * Math.PI / 180, a1 = (ctl.lk.startAngle + ctl.lk.sweep) * Math.PI / 180
                    g.lineCap = "round"; g.lineWidth = ctl.lk.thickness
                    g.globalAlpha = ctl.lk.trackOpacity; g.strokeStyle = ctl.col(ctl.lk.track); g.beginPath(); g.arc(cx, cy, r, a0, a1, false); g.stroke()
                    g.globalAlpha = 1; g.strokeStyle = ctl.col(ctl.lk.fill); g.beginPath(); g.arc(cx, cy, r, a0, a0 + (a1 - a0) * ctl.ratio, false); g.stroke()
                    if (ctl.lk.thumbSize > 0) { const a = a0 + (a1 - a0) * ctl.ratio; g.fillStyle = ctl.col(ctl.lk.thumb); g.beginPath(); g.arc(cx + Math.cos(a) * r, cy + Math.sin(a) * r, ctl.lk.thumbSize / 2, 0, Math.PI * 2); g.fill() }
                }
            }
            Column {
                anchors.centerIn: parent
                Glyph { name: ctl.c.icon; tint: ctl.col(ctl.lk.text); width: ctl.lk.iconSize; height: ctl.lk.iconSize; anchors.horizontalCenter: parent.horizontalCenter }
                Text { visible: ctl.c.showValue; text: ctl.unavailable ? "—" : Math.round(ctl.shown) + "%"; color: ctl.col(ctl.lk.text); font.pixelSize: ctl.lk.textSize + 2; font.weight: 600; font.family: ctl.lk.font || Qt.application.font.family; anchors.horizontalCenter: parent.horizontalCenter }
                Text { visible: text !== ""; text: ctl.fmt(ctl.c.label); color: ctl.col(ctl.lk.text); opacity: .7; font.pixelSize: ctl.lk.textSize - 2; anchors.horizontalCenter: parent.horizontalCenter }
            }
        }
    }
    Component {
        id: segView
        Item {
            Rectangle { anchors.fill: parent; radius: ctl.lk.radius; color: ctl.col(ctl.lk.inactiveFill); opacity: ctl.lk.trackOpacity; visible: !G.paints(ctl.el.rs.appearance) }
            Rectangle {   // selección deslizante
                readonly property real cw: parent.width / Math.max(1, ctl.options.length)
                visible: ctl.current >= 0
                x: ctl.current * cw + 2; y: 2; width: cw - 4; height: parent.height - 4
                radius: Math.max(0, ctl.lk.radius - 2); color: ctl.col(ctl.lk.activeFill)
                Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            }
            Row {
                anchors.fill: parent
                Repeater {
                    model: ctl.options
                    delegate: Item {
                        id: seg
                        required property var modelData
                        required property int index
                        width: ctl.width / Math.max(1, ctl.options.length); height: ctl.height
                        clip: true
                        readonly property string tint: ctl.col(index === ctl.current ? ctl.lk.activeText : ctl.lk.text)
                        Row {
                            anchors.centerIn: parent; spacing: 4
                            Glyph { visible: !!seg.modelData.icon && seg.width >= ctl.lk.iconSize + 40; name: seg.modelData.icon || ""; tint: seg.tint; width: ctl.lk.iconSize; height: ctl.lk.iconSize; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: seg.modelData.label; color: seg.tint; font.pixelSize: ctl.lk.textSize; font.weight: ctl.lk.textWeight; font.family: ctl.lk.font || Qt.application.font.family; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                                width: Math.max(0, Math.min(implicitWidth, seg.width - 8 - (parent.children[0].visible ? ctl.lk.iconSize + 4 : 0))) }
                        }
                    }
                }
            }
        }
    }
    Component {
        id: selectView
        Item {
            Rectangle { anchors.fill: parent; radius: ctl.lk.radius; color: ctl.col(ctl.lk.inactiveFill); opacity: .8; border.color: ctl.col(ctl.lk.track); visible: !G.paints(ctl.el.rs.appearance) }
            Row {
                x: 10; anchors.verticalCenter: parent.verticalCenter; spacing: ctl.lk.gap; width: parent.width - 34
                Glyph { name: ctl.c.icon; tint: ctl.col(ctl.lk.text); width: ctl.lk.iconSize; height: ctl.lk.iconSize; anchors.verticalCenter: parent.verticalCenter }
                Text { text: ctl.current >= 0 ? ctl.options[ctl.current].label : (ctl.fmt(ctl.c.label) || "Elegir…"); color: ctl.col(ctl.lk.text); font.pixelSize: ctl.lk.textSize; font.family: ctl.lk.font || Qt.application.font.family
                    elide: Text.ElideRight; width: parent.width - ctl.lk.iconSize - ctl.lk.gap; anchors.verticalCenter: parent.verticalCenter }
            }
            Glyph { name: "chevron-down"; tint: ctl.col(ctl.lk.text); width: 12; height: 12; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter }
        }
    }
    // Lista del desplegable: dentro del menú (sin ventana aparte), encima de lo demás.
    QtObject { id: dropdown; property bool open: false
        onOpenChanged: { const h = ctl.host.popupHost ?? ctl.host; if (h.popups !== undefined) h.popups = Math.max(0, h.popups + (open ? 1 : -1)); ctl.host.queueInput() } }
    Component.onDestruction: { const h = ctl.host.popupHost ?? ctl.host; if (dropdown.open && h.popups !== undefined) h.popups = Math.max(0, h.popups - 1) }
    Rectangle {
        visible: dropdown.open && ctl.c.type === "select"
        z: 100
        y: ctl.height + 4; width: ctl.width
        height: Math.min(220, ctl.options.length * 30 + 8)
        radius: ctl.lk.radius; color: ctl.col(ctl.lk.inactiveFill); border.color: ctl.col(ctl.lk.track)
        clip: true
        ListView {
            anchors.fill: parent; anchors.margins: 4
            model: dropdown.open ? ctl.options : []
            boundsBehavior: Flickable.StopAtBounds
            delegate: Rectangle {
                id: opt
                required property var modelData
                required property int index
                width: ListView.view.width; height: 30; radius: Math.max(0, ctl.lk.radius - 3)
                color: optMouse.containsMouse || index === ctl.current ? ctl.col(ctl.lk.activeFill) : "transparent"
                opacity: index === ctl.current || optMouse.containsMouse ? 1 : .9
                Text { x: 8; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 16; elide: Text.ElideRight; text: opt.modelData.label; font.pixelSize: ctl.lk.textSize; font.family: ctl.lk.font || Qt.application.font.family
                    color: ctl.col(optMouse.containsMouse || opt.index === ctl.current ? ctl.lk.activeText : ctl.lk.text) }
                MouseArea { id: optMouse; anchors.fill: parent; hoverEnabled: true; onClicked: ctl.pick(opt.index) }
            }
        }
    }
    Component {
        id: fieldView
        Item {
            Rectangle { anchors.fill: parent; radius: ctl.lk.radius; color: ctl.col(ctl.lk.inactiveFill); opacity: .85; border.width: field.activeFocus ? ctl.lk.focusWidth : 1; border.color: field.activeFocus ? ctl.col(ctl.lk.focus) : ctl.col(ctl.lk.track); visible: !G.paints(ctl.el.rs.appearance) }
            Glyph { id: fic; name: ctl.c.icon; tint: ctl.col(ctl.lk.text); width: ctl.lk.iconSize; height: ctl.lk.iconSize; x: 10; anchors.verticalCenter: parent.verticalCenter }
            Text { x: field.x; anchors.verticalCenter: parent.verticalCenter; visible: !field.text; text: ctl.c.placeholder; color: ctl.col(ctl.lk.text); opacity: .5; font.pixelSize: ctl.lk.textSize; font.family: ctl.lk.font || Qt.application.font.family }
        }
    }
    TextInput {
        id: field
        visible: ctl.c.type === "search" || ctl.c.type === "input"
        enabled: visible && !ctl.editing && !ctl.disabled
        x: (ctl.c.icon ? ctl.lk.iconSize + 10 + ctl.lk.gap : 10); width: ctl.width - x - 10
        y: (ctl.height - height) / 2
        color: ctl.col(ctl.lk.text); font.pixelSize: ctl.lk.textSize; font.family: ctl.lk.font || Qt.application.font.family
        selectionColor: ctl.col(ctl.lk.fill); clip: true
        maximumLength: 200
        text: ctl.c.type === "search" ? (ctl.host.menuSearch ?? "") : ""
        onTextEdited: if (ctl.c.type === "search" && ctl.host.setControl) ctl.host.setControl("menu.search", text, null, 0)
        Keys.onEscapePressed: event => { if (text) { text = ""; if (ctl.c.type === "search" && ctl.host.setControl) ctl.host.setControl("menu.search", "", null, 0); event.accepted = true } else event.accepted = false }
        Accessible.name: ctl.c.placeholder
    }
    Component {
        id: sepView
        Item {
            Rectangle {
                readonly property bool v: ctl.c.orientation === "vertical"
                x: v ? (parent.width - width) / 2 : 0; y: v ? 0 : (parent.height - height) / 2
                width: v ? Math.max(1, ctl.lk.thickness / 3) : parent.width; height: v ? parent.height : Math.max(1, ctl.lk.thickness / 3)
                color: ctl.col(ctl.lk.track); opacity: ctl.lk.trackOpacity
            }
        }
    }
}
