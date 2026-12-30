pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "BarEngine.js" as E
import "BarGraphics.js" as G

// Rory Bar Studio · apariencia de una barra, contenedor o capa: relleno,
// contorno y efectos. Todo empieza desactivado; nada se aplica solo.
ColumnLayout {
    id: ap
    required property var ctx
    required property var target          // elemento con «appearance»
    property bool showFill: true
    readonly property var a: target && target.appearance ? target.appearance : null
    readonly property string p: "appearance"
    Layout.fillWidth: true
    spacing: 12
    visible: !!a
    function set(path, value, mergeKey) { ctx.set(target, p + "." + path, value, mergeKey) }

    // ---------- degradados (paradas, dirección y posición)
    component Stops: ColumnLayout {
        id: st
        required property string path        // «fill» o «stroke»
        readonly property var host: ap.a ? ap.a[path] : null
        readonly property var list: host ? host.stops : []
        Layout.fillWidth: true
        spacing: 6
        Rectangle {
            Layout.fillWidth: true; implicitHeight: 18; radius: 4
            color: "transparent"
            border.color: ap.ctx.ui.border
            Canvas {
                id: preview
                anchors.fill: parent; anchors.margins: 1
                onPaint: {
                    const ctx = getContext("2d"); ctx.clearRect(0, 0, width, height)
                    const g = ctx.createLinearGradient(0, 0, width, 0)
                    for (const s of st.list) g.addColorStop(s.at, G.rgba(s.color, s.opacity, ap.ctx.colors))
                    ctx.fillStyle = g; ctx.fillRect(0, 0, width, height)
                }
                Connections { target: st; function onListChanged() { preview.requestPaint() } }
            }
        }
        Repeater {
            model: visible ? (st.list) : []   // fase 6: oculto = sin delegados
            delegate: ColumnLayout {
                id: stop
                required property var modelData
                required property int index
                Layout.fillWidth: true
                spacing: 2
                RowLayout {
                    Layout.fillWidth: true
                    Label { text: "Parada " + (stop.index + 1); color: ap.ctx.ui.muted; Layout.fillWidth: true }
                    StudioToolButton { text: "✕"; enabled: st.list.length > 2; Accessible.name: "Quitar la parada"
                        onClicked: ap.set(st.path + ".stops", st.list.filter((s, k) => k !== stop.index), "") }
                }
                BarColor { ctx: ap.ctx; target: ap.target; path: ap.p + "." + st.path + ".stops." + stop.index + ".color"; opacityPath: ap.p + "." + st.path + ".stops." + stop.index + ".opacity"; label: "Color" }
                BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + "." + st.path + ".stops." + stop.index + ".at"; label: "Posición"; from: 0; to: 1; decimals: 2 }
            }
        }
        StudioButton {
            text: "Añadir parada"; symbol: "plus"; kind: "ghost"; enabled: st.list.length < 16
            onClicked: {
                const l = st.list.slice().sort((x, y) => x.at - y.at)
                let gap = 0, at = .5, color = l[0].color
                for (let i = 0; i + 1 < l.length; ++i) if (l[i + 1].at - l[i].at > gap) { gap = l[i + 1].at - l[i].at; at = (l[i].at + l[i + 1].at) / 2; color = l[i].color }
                ap.set(st.path + ".stops", l.concat([{at: Math.round(at * 100) / 100, color: color, opacity: 1}]).sort((x, y) => x.at - y.at), "")
            }
        }
        StudioButton { text: "Invertir el degradado"; kind: "ghost"; onClicked: ap.set(st.path + ".stops", st.list.map(s => Object.assign({}, s, {at: Math.round((1 - s.at) * 1000) / 1000})).reverse(), "") }
    }

    // ---------- Relleno
    StudioSection {
        objectName: "barsFill"
        visible: ap.showFill
        title: "Relleno"
        summary: ap.a ? G.fillNames[ap.a.fill.type] : ""
        symbol: "fill"
        BarPick { ctx: ap.ctx; target: ap.target; path: ap.p + ".fill.type"; title: "Tipo"; ids: G.fillTypes; labels: G.fillTypes.map(t => G.fillNames[t]) }
        BarColor { ctx: ap.ctx; target: ap.target; path: ap.p + ".fill.color"; opacityPath: ap.p + ".fill.opacity"; label: "Color"; visible: !!ap.a && ap.a.fill.type === "solid" }
        BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".fill.opacity"; label: "Opacidad del relleno"; from: 0; to: 1; decimals: 2; visible: !!ap.a && ap.a.fill.type !== "none" && ap.a.fill.type !== "solid" }
        Stops { path: "fill"; visible: !!ap.a && ["linear", "radial", "conic"].indexOf(ap.a.fill.type) >= 0 }
        BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".fill.angle"; label: "Dirección"; from: -180; to: 180; suffix: "°"; visible: !!ap.a && (ap.a.fill.type === "linear" || ap.a.fill.type === "conic") }
        BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".fill.cx"; label: "Centro horizontal"; from: -1; to: 2; decimals: 2; visible: !!ap.a && (ap.a.fill.type === "radial" || ap.a.fill.type === "conic") }
        BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".fill.cy"; label: "Centro vertical"; from: -1; to: 2; decimals: 2; visible: !!ap.a && (ap.a.fill.type === "radial" || ap.a.fill.type === "conic") }
        BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".fill.radius"; label: "Radio"; from: .01; to: 3; decimals: 2; visible: !!ap.a && ap.a.fill.type === "radial" }
        ColumnLayout {
            Layout.fillWidth: true; spacing: 6
            visible: !!ap.a && ap.a.fill.type === "image"
            BarResourcePick { ctx: ap.ctx; target: ap.target; path: ap.p + ".fill.image"; label: "Imagen o textura" }
            BarPick { ctx: ap.ctx; target: ap.target; path: ap.p + ".fill.fit"; title: "Ajuste"; ids: ["cover", "contain", "stretch", "tile"]; labels: ["Llenar (recortando)", "Contener", "Estirar", "Repetir (mosaico)"] }
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".fill.scale"; label: "Escala"; from: .05; to: 8; decimals: 2 }
            BarColor { ctx: ap.ctx; target: ap.target; path: ap.p + ".fill.tint"; label: "Tinte"; allowEmpty: true }
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".fill.tintAmount"; label: "Intensidad del tinte"; from: 0; to: 1; decimals: 2; visible: !!ap.a && ap.a.fill.tint !== "" }
        }
        BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".opacity"; label: "Opacidad del elemento"; from: 0; to: 1; decimals: 2 }
    }

    // ---------- Contorno
    StudioSection {
        objectName: "barsStroke"
        title: "Contorno"
        summary: ap.a ? (ap.a.stroke.enabled ? ap.a.stroke.width + " px · " + ({inside: "interior", outside: "exterior", center: "centrado"})[ap.a.stroke.align] : "Sin contorno") : ""
        symbol: "brush"
        expanded: !!ap.a && ap.a.stroke.enabled
        BarFlag { ctx: ap.ctx; target: ap.target; path: ap.p + ".stroke.enabled"; text: "Dibujar contorno" }
        ColumnLayout {
            Layout.fillWidth: true; spacing: 8
            visible: !!ap.a && ap.a.stroke.enabled
            BarFlag { ctx: ap.ctx; target: ap.target; path: ap.p + ".stroke.gradient"; text: "Contorno con degradado" }
            BarColor { ctx: ap.ctx; target: ap.target; path: ap.p + ".stroke.color"; opacityPath: ap.p + ".stroke.opacity"; label: "Color"; visible: !!ap.a && !ap.a.stroke.gradient }
            Stops { path: "stroke"; visible: !!ap.a && ap.a.stroke.gradient }
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".stroke.angle"; label: "Dirección del degradado"; from: -180; to: 180; suffix: "°"; visible: !!ap.a && ap.a.stroke.gradient }
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".stroke.width"; label: "Grosor"; from: 0; to: 40; decimals: 1; suffix: " px" }
            BarPick { ctx: ap.ctx; target: ap.target; path: ap.p + ".stroke.align"; title: "Posición"; ids: ["inside", "center", "outside"]; labels: ["Interior", "Centrado", "Exterior"] }
            BarPick { ctx: ap.ctx; target: ap.target; path: ap.p + ".stroke.style"; title: "Trazo"; ids: ["solid", "dashed", "dotted"]; labels: ["Continuo", "Discontinuo", "Punteado"] }
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".stroke.dash"; label: "Longitud de los trazos"; from: .5; to: 80; decimals: 1; suffix: " px"; visible: !!ap.a && ap.a.stroke.style === "dashed" }
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".stroke.gap"; label: "Separación"; from: 0; to: 80; decimals: 1; suffix: " px"; visible: !!ap.a && ap.a.stroke.style !== "solid" }
            BarPick { ctx: ap.ctx; target: ap.target; path: ap.p + ".stroke.cap"; title: "Extremos"; ids: ["butt", "round", "square"]; labels: ["Planos", "Redondeados", "Cuadrados"] }
            BarPick { ctx: ap.ctx; target: ap.target; path: ap.p + ".stroke.join"; title: "Uniones"; ids: ["miter", "round", "bevel"]; labels: ["En ángulo", "Redondeadas", "Biseladas"] }
            Label { text: "Bordes parciales (formas rectangulares)"; color: ap.ctx.ui.label; visible: !!ap.a && (ap.a.shape.kind === "rect" || ap.a.shape.kind === "capsule") }
            Flow {
                Layout.fillWidth: true; spacing: 10
                visible: !!ap.a && (ap.a.shape.kind === "rect" || ap.a.shape.kind === "capsule")
                BarFlag { ctx: ap.ctx; target: ap.target; path: ap.p + ".stroke.sides.top"; text: "Arriba" }
                BarFlag { ctx: ap.ctx; target: ap.target; path: ap.p + ".stroke.sides.right"; text: "Derecha" }
                BarFlag { ctx: ap.ctx; target: ap.target; path: ap.p + ".stroke.sides.bottom"; text: "Abajo" }
                BarFlag { ctx: ap.ctx; target: ap.target; path: ap.p + ".stroke.sides.left"; text: "Izquierda" }
            }
        }
    }

    // ---------- Efectos
    StudioSection {
        objectName: "barsEffects"
        title: "Efectos"
        readonly property var on: ap.a ? ["shadow", "inner", "glow", "neon", "blur", "adjust"].filter(k => ap.a.effects[k].enabled) : []
        summary: on.length ? on.length + (on.length === 1 ? " activo" : " activos") : "Ninguno"
        symbol: "sparkle"
        expanded: on.length > 0
        StudioHint { text: "Todos los efectos empiezan desactivados. Sombra, resplandor y neón se dibujan alrededor del elemento y pueden sobresalir de la barra (sin recibir el puntero)." }
        component Effect: ColumnLayout {
            id: fx
            required property string key
            required property string title
            default property alias body: inner.data
            Layout.fillWidth: true
            spacing: 4
            BarFlag { ctx: ap.ctx; target: ap.target; path: ap.p + ".effects." + fx.key + ".enabled"; text: fx.title }
            ColumnLayout { id: inner; Layout.fillWidth: true; Layout.leftMargin: 16; spacing: 4; visible: !!ap.a && ap.a.effects[fx.key].enabled }
        }
        Effect {
            key: "shadow"; title: "Sombra exterior"
            BarColor { ctx: ap.ctx; target: ap.target; path: ap.p + ".effects.shadow.color"; opacityPath: ap.p + ".effects.shadow.opacity"; label: "Color" }
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".effects.shadow.x"; label: "Desplazamiento X"; from: -60; to: 60; suffix: " px" }
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".effects.shadow.y"; label: "Desplazamiento Y"; from: -60; to: 60; suffix: " px" }
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".effects.shadow.blur"; label: "Difuminado"; from: 0; to: 64; suffix: " px" }
        }
        Effect {
            key: "inner"; title: "Sombra interior"
            BarColor { ctx: ap.ctx; target: ap.target; path: ap.p + ".effects.inner.color"; opacityPath: ap.p + ".effects.inner.opacity"; label: "Color" }
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".effects.inner.x"; label: "Desplazamiento X"; from: -40; to: 40; suffix: " px" }
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".effects.inner.y"; label: "Desplazamiento Y"; from: -40; to: 40; suffix: " px" }
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".effects.inner.blur"; label: "Difuminado"; from: 0; to: 60; suffix: " px" }
        }
        Effect {
            key: "glow"; title: "Resplandor"
            BarColor { ctx: ap.ctx; target: ap.target; path: ap.p + ".effects.glow.color"; opacityPath: ap.p + ".effects.glow.opacity"; label: "Color" }
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".effects.glow.blur"; label: "Alcance"; from: 0; to: 64; suffix: " px" }
        }
        Effect {
            key: "neon"; title: "Neón (contorno luminoso)"
            BarColor { ctx: ap.ctx; target: ap.target; path: ap.p + ".effects.neon.color"; opacityPath: ap.p + ".effects.neon.opacity"; label: "Color" }
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".effects.neon.width"; label: "Grosor del tubo"; from: .5; to: 12; decimals: 1; suffix: " px" }
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".effects.neon.blur"; label: "Halo"; from: 0; to: 48; suffix: " px" }
        }
        Effect {
            key: "blur"; title: "Desenfoque del dibujo del elemento"
            StudioHint { text: "Difumina lo que dibuja este elemento (su relleno, imagen o texto). NO desenfoca el escritorio ni las ventanas de detrás: para eso usa «Desenfoque real de Hyprland» en la apariencia de la barra." }
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".effects.blur.amount"; label: "Cantidad"; from: 0; to: 64; suffix: " px" }
        }
        Effect {
            key: "adjust"; title: "Brillo, contraste y saturación"
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".effects.adjust.brightness"; label: "Brillo"; from: -1; to: 1; decimals: 2 }
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".effects.adjust.contrast"; label: "Contraste"; from: -1; to: 1; decimals: 2 }
            BarNum { ctx: ap.ctx; target: ap.target; path: ap.p + ".effects.adjust.saturation"; label: "Saturación"; from: -1; to: 1; decimals: 2 }
        }
    }
}
