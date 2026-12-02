pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S
import "decor"
import "decor/DecorKit.js" as Kit

// Inspector of one decoration layer (Studio › Decoraciones › Capas).
// Every control writes through editor.set(path, value); the layer is
// normalized by DecorKit on save, so out-of-range values cannot persist.
ColumnLayout {
    id: inspector
    required property var editor
    required property var spec
    readonly property var ui: S.of(palette)
    readonly property var l: spec ?? Kit.defaultLayer()
    readonly property bool particles: l.kind === "particles"
    property string tab: S.remembered("decor.inspector") ?? "shape"
    onTabChanged: S.remember("decor.inspector", tab)
    spacing: 10

    component Num: VisualizerSlider {
        id: num
        required property string path
        property real fallback: 0
        Layout.fillWidth: true
        controller: inspector.editor.inputs
        explanation: ""
        value: { const v = path.split(".").reduce((o, k) => o === undefined ? undefined : o[k], inspector.l); return v === undefined ? fallback : v }
        onValueEdited: v => inspector.editor.set(num.path, decimals > 0 ? v : Math.round(v))
    }
    component Choice: StudioChoiceRow {
        id: choice
        required property string path
        current: path.split(".").reduce((o, k) => o === undefined ? "" : o[k], inspector.l) ?? ""
        onChosen: v => inspector.editor.set(choice.path, v)
    }

    readonly property var tabs: particles ? [
        {id: "particles", title: "Partículas", symbol: "particles"},
        {id: "color", title: "Color", symbol: "palette"},
        {id: "react", title: "Reacciones", symbol: "wave"}
    ] : [
        {id: "shape", title: "Forma y posición", symbol: "shape"},
        {id: "color", title: "Color", symbol: "palette"},
        {id: "motion", title: "Animación", symbol: "motion"},
        {id: "react", title: "Interacción", symbol: "pointer"}
    ]
    readonly property string current: tabs.some(t => t.id === tab) ? tab : tabs[0].id

    RowLayout {
        Layout.fillWidth: true
        StudioIcon { name: inspector.particles ? "particles" : "brush"; size: 16; color: inspector.ui.accent }
        StudioField {
            Layout.fillWidth: true
            text: inspector.l.name
            placeholderText: "Nombre de la capa"
            onEditingFinished: if (text !== inspector.l.name) inspector.editor.set("name", text.slice(0, 60))
        }
    }
    StudioTabs {
        Layout.fillWidth: true
        model: inspector.tabs
        currentIndex: Math.max(0, inspector.tabs.findIndex(t => t.id === inspector.current))
        onActivated: index => inspector.tab = inspector.tabs[index].id
    }

    // ── Shape and position ─────────────────────────────────────────────
    ColumnLayout {
        Layout.fillWidth: true
        visible: inspector.current === "shape"
        spacing: 8
        Choice { path: "motif"; title: "Dibujo"; comboWidth: 230
            ids: Kit.motifIds().concat(inspector.l.motif === "image" ? ["image"] : [])
            labels: Kit.motifIds().map(id => Kit.family(id.split(".")[0]).label + " · " + Kit.motifLabel(id)).concat(inspector.l.motif === "image" ? ["Imagen importada"] : []) }
        Choice { path: "placement"; title: "Plano"; ids: Kit.placements; labels: Kit.placementLabels }
        Choice { path: "distribution"; title: "Distribución"; ids: Kit.distributions; labels: Kit.distributionLabels }
        Choice { path: "anchor"; title: "Punto de anclaje"; ids: Kit.anchors; labels: Kit.anchorLabels }
        Choice { path: "symmetry"; title: "Simetría"; ids: Kit.symmetries; labels: Kit.symmetryLabels }
        Num { path: "count"; label: "Cantidad"; from: 1; to: 24; visible: inspector.l.distribution !== "single" }
        Num { path: "spacing"; label: "Separación"; from: -40; to: 200; suffix: " px"; visible: ["row", "column", "edge", "frame"].includes(inspector.l.distribution) }
        Num { path: "size"; label: "Tamaño"; from: 4; to: 260; suffix: " px" }
        Num { path: "scale"; label: "Escala"; from: .1; to: 4; decimals: 2 }
        Num { path: "aspect"; label: "Alargamiento (0 = proporción natural)"; from: 0; to: 40; decimals: 1; visible: Kit.stretchable.includes(inspector.l.motif) }
        Num { path: "x"; label: "Desplazamiento horizontal"; from: -400; to: 400; suffix: " px" }
        Num { path: "y"; label: "Desplazamiento vertical"; from: -400; to: 400; suffix: " px" }
        Num { path: "inset"; label: "Margen respecto al borde"; from: -80; to: 80; suffix: " px" }
        Num { path: "rotation"; label: "Rotación"; from: -360; to: 360; suffix: "°" }
        Num { path: "rotationStep"; label: "Rotación adicional por pieza"; from: -180; to: 180; suffix: "°"; visible: inspector.l.distribution !== "single" }
        Num { path: "jitter"; label: "Variación aleatoria"; from: 0; to: 1; decimals: 2; visible: inspector.l.distribution !== "single" }
        Num { path: "seed"; label: "Semilla de la variación"; from: 1; to: 9999; visible: inspector.l.jitter > 0 || inspector.l.distribution === "scatter" }
        StudioToggle { text: "Recortar al contorno del componente"; checked: inspector.l.clip; onToggled: inspector.editor.set("clip", checked) }
    }

    // ── Particles ───────────────────────────────────────────────────────
    ColumnLayout {
        Layout.fillWidth: true
        visible: inspector.current === "particles"
        spacing: 8
        Choice { path: "particle.sprite"; title: "Forma de la partícula"; comboWidth: 230
            ids: ["particles.dot", "particles.ember", "sakura.petal", "sakura.blossom", "roses.bud", "stars.sparkle", "stars.star", "butterflies.butterfly", "crystals.snowflake", "crystals.gem", "feathers.feather", "ink.splash", "celestial.crescent"]
            labels: ["Punto de luz", "Brasa", "Pétalo de cerezo", "Flor de cerezo", "Capullo de rosa", "Destello", "Estrella", "Mariposa", "Copo de cristal", "Gema", "Pluma", "Gota de tinta", "Luna creciente"] }
        Choice { path: "particle.mode"; title: "Cuándo aparecen"; ids: Kit.particleModes; labels: Kit.particleModeLabels }
        Choice { path: "particle.flow"; title: "Movimiento"; ids: Kit.particleFlows; labels: Kit.particleFlowLabels }
        Choice { path: "particle.area"; title: "Zona"; ids: Kit.particleAreas; labels: Kit.particleAreaLabels }
        Choice { path: "placement"; title: "Plano"; ids: Kit.placements; labels: Kit.placementLabels }
        Num { path: "particle.count"; label: "Cantidad (el perfil de rendimiento puede limitarla)"; from: 1; to: 120 }
        Num { path: "particle.life"; label: "Duración de cada partícula"; from: 400; to: 12000; suffix: " ms"; step: 100 }
        Num { path: "particle.speed"; label: "Velocidad"; from: .1; to: 4; decimals: 2 }
        Num { path: "particle.size"; label: "Tamaño"; from: 2; to: 64; suffix: " px" }
        Num { path: "particle.wind"; label: "Viento"; from: -2; to: 2; decimals: 2 }
        Num { path: "particle.spin"; label: "Giro"; from: 0; to: 3; decimals: 2 }
        Num { path: "particle.spread"; label: "Dispersión"; from: 0; to: 1; decimals: 2 }
        Text { Layout.fillWidth: true; visible: DecorBus.perf.particleLimit < inspector.l.particle.count
            text: "El perfil «" + Kit.profileLabels[Kit.profileIds.indexOf(DecorBus.perf.profile)] + "» limita las partículas a " + DecorBus.perf.particleLimit + " por capa."
            color: inspector.ui.warning ?? inspector.ui.muted; font.pixelSize: 12; wrapMode: Text.WordWrap }
    }

    // ── Color ───────────────────────────────────────────────────────────
    ColumnLayout {
        Layout.fillWidth: true
        visible: inspector.current === "color"
        spacing: 8
        Num { path: "opacity"; label: "Opacidad"; from: 0; to: 1; decimals: 2 }
        Num { path: "intensity"; label: "Intensidad de las animaciones"; from: .2; to: 3; decimals: 2 }
        Num { path: "glow"; label: "Resplandor (desactivado en calidad baja)"; from: 0; to: 1; decimals: 2; visible: !inspector.particles }
        Num { path: "strokeScale"; label: "Grosor de los trazos"; from: .2; to: 4; decimals: 2; visible: !inspector.particles }
        Text {
            Layout.fillWidth: true
            text: "Sin color propio, cada parte sigue la paleta del tema actual (Crimson o Sakura) y cambia con él."
            color: inspector.ui.muted; font.pixelSize: 12; wrapMode: Text.WordWrap
        }
        Repeater {
            model: Kit.roles
            ColumnLayout {
                id: roleRow
                required property string modelData
                readonly property string custom: inspector.l.colors[modelData] ?? ""
                readonly property string themed: Kit.colorsFor(inspector.editor.studio.roryBarTheme, {})[modelData]
                Layout.fillWidth: true
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true
                    Rectangle { width: 16; height: 16; radius: 8; color: roleRow.custom || roleRow.themed; border.color: inspector.ui.border }
                    Label { Layout.fillWidth: true; text: Kit.roleLabels[roleRow.modelData] + (roleRow.custom ? "" : " · del tema"); color: inspector.ui.label }
                    StudioButton { text: roleRow.custom ? "Usar el del tema" : "Personalizar"; kind: "ghost"
                        onClicked: inspector.editor.mutate(d => { const x = inspector.editor.layerIn(d, inspector.l.id); if (roleRow.custom) delete x.colors[roleRow.modelData]; else x.colors[roleRow.modelData] = roleRow.themed }) }
                }
                StudioColorEditor {
                    Layout.fillWidth: true
                    visible: roleRow.custom !== ""
                    controller: inspector.editor.inputs
                    contextKey: "decor/" + inspector.l.id + "/" + roleRow.modelData
                    value: roleRow.custom || roleRow.themed
                    onColorEdited: c => inspector.editor.mutate(d => { inspector.editor.layerIn(d, inspector.l.id).colors[roleRow.modelData] = c })
                }
            }
        }
        StudioResetRow { text: "Restaurar color y opacidad de la capa"; onConfirmed: inspector.editor.resetSection(["colors", "opacity", "intensity", "glow", "strokeScale"]) }
    }

    // ── Animation ───────────────────────────────────────────────────────
    ColumnLayout {
        Layout.fillWidth: true
        visible: inspector.current === "motion"
        spacing: 8
        StudioCaption { text: "Entrada"; hint: "Al mostrarse el componente (abrir un panel, aparecer la barra, encender el teléfono)." }
        Choice { path: "entry.type"; title: "Efecto"; ids: Kit.entryTypes; labels: Kit.entryLabels }
        Choice { path: "entry.easing"; title: "Curva"; ids: Kit.easings; labels: Kit.easingLabels; visible: inspector.l.entry.type !== "none" }
        Choice { path: "entry.direction"; title: "Dirección"; ids: Kit.directions; labels: Kit.directionLabels; visible: ["slide", "stagger", "draw"].includes(inspector.l.entry.type) }
        Num { path: "entry.duration"; label: "Duración"; from: 0; to: 4000; step: 20; suffix: " ms"; visible: inspector.l.entry.type !== "none" }
        Num { path: "entry.delay"; label: "Retraso"; from: 0; to: 4000; step: 20; suffix: " ms"; visible: inspector.l.entry.type !== "none" }
        Num { path: "entry.stagger"; label: "Escalonado entre piezas"; from: 0; to: 600; step: 10; suffix: " ms"; visible: inspector.l.entry.type !== "none" && inspector.l.distribution !== "single" }
        StudioCaption { text: "Salida"; hint: "Al ocultarse el componente, si su ventana sigue visible durante la transición." }
        Choice { path: "exit.type"; title: "Efecto"; ids: Kit.exitTypes; labels: Kit.exitLabels }
        Choice { path: "exit.easing"; title: "Curva"; ids: Kit.easings; labels: Kit.easingLabels; visible: inspector.l.exit.type !== "none" }
        Num { path: "exit.duration"; label: "Duración"; from: 0; to: 4000; step: 20; suffix: " ms"; visible: inspector.l.exit.type !== "none" }
        StudioCaption { text: "Ambiental"; hint: "Movimiento continuo y opcional. Se detiene cuando el componente no se ve, en pantalla completa (según el perfil) y en el perfil Ahorro." }
        Choice { path: "ambient.type"; title: "Movimiento"; ids: Kit.ambientTypes; labels: Kit.ambientLabels }
        Num { path: "ambient.speed"; label: "Velocidad (frecuencia)"; from: .1; to: 4; decimals: 2; visible: inspector.l.ambient.type !== "none" }
        Num { path: "ambient.amount"; label: "Amplitud"; from: 0; to: 1; decimals: 2; visible: inspector.l.ambient.type !== "none" }
        Text { Layout.fillWidth: true; visible: inspector.l.ambient.type !== "none" && !DecorBus.perf.ambient
            text: "Las animaciones ambientales están en pausa ahora mismo" + (DecorBus.perf.reasons.length ? " (" + DecorBus.perf.reasons.join(", ") + ")." : " por el perfil de rendimiento.")
            color: inspector.ui.muted; font.pixelSize: 12; wrapMode: Text.WordWrap }
        StudioResetRow { text: "Restaurar las animaciones de la capa"; onConfirmed: inspector.editor.resetSection(["entry", "exit", "ambient"]) }
    }

    // ── Interaction and reactions ───────────────────────────────────────
    ColumnLayout {
        Layout.fillWidth: true
        visible: inspector.current === "react"
        spacing: 8
        StudioCaption { visible: !inspector.particles; text: "Cursor" }
        Choice { visible: !inspector.particles; path: "interaction.type"; title: "Reacción al cursor"; ids: Kit.interactionTypes; labels: Kit.interactionLabels }
        Num { path: "interaction.amount"; label: "Intensidad"; from: 0; to: 1; decimals: 2; visible: !inspector.particles && inspector.l.interaction.type !== "none" }
        StudioCaption { text: "Reacciones"; hint: "El audio solo llega mientras CAVA está activo (visualizador encendido); en el teléfono no hay audio." }
        Choice { path: "reactive.source"; title: "Reacciona a"; ids: Kit.reactiveSources; labels: Kit.reactiveSourceLabels }
        Choice { path: "reactive.type"; title: "Efecto"; ids: Kit.reactiveTypes; labels: Kit.reactiveLabels; visible: inspector.l.reactive.source !== "none" && !inspector.particles }
        Num { path: "reactive.amount"; label: "Intensidad"; from: 0; to: 1; decimals: 2; visible: inspector.l.reactive.source !== "none" }
        Text { Layout.fillWidth: true; visible: inspector.l.reactive.source === "audio" && !DecorBus.perf.audioReactive
            text: "El perfil de rendimiento actual desactiva la reactividad al audio."; color: inspector.ui.muted; font.pixelSize: 12; wrapMode: Text.WordWrap }
        StudioResetRow { text: "Restaurar interacción y reacciones"; onConfirmed: inspector.editor.resetSection(["interaction", "reactive"]) }
    }
}
