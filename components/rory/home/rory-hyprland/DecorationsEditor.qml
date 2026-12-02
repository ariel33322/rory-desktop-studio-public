pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "StudioStyle.js" as S
import "decor"
import "decor/DecorKit.js" as Kit

// Studio › Decoraciones: a visual studio to give any desktop component its own
// ornaments, drawings, particles and animations. Pick a component, add layers
// from the gallery or a ready-made combination, and tune each layer in its
// inspector. Everything applies live to the real component; while RoryBar or
// the phone is selected it stays visible so the result is seen in place.
ColumnLayout {
    id: editor
    objectName: "decorationsEditor"
    required property var studio
    readonly property var ui: S.of(palette)
    readonly property var inputs: studio.roryCrimsonInputs
    readonly property var doc: DecorBus.document
    readonly property string target: Kit.componentIds.includes(studio.decorTarget) ? studio.decorTarget : "rorybar"
    readonly property var info: Kit.component(target)
    readonly property var config: doc.components[target] ?? Kit.emptyComponent()
    readonly property var layers: config.layers
    property string selectedId: ""
    readonly property var selected: layers.find(l => l.id === selectedId) ?? layers[0] ?? null
    property string category: S.remembered("decor.category") ?? "layers"
    onCategoryChanged: S.remember("decor.category", category)
    property string importError: ""
    property string notice: ""
    spacing: 12


    // ── Editing helpers (all writes go through DecorBus) ────────────────
    function mutate(fn) { DecorBus.edit(fn) }
    function layerIn(d, id) { return d.components[target].layers.find(l => l.id === id) }
    function setLayer(id, path, value) {
        mutate(d => {
            const l = layerIn(d, id)
            if (!l) return
            const keys = path.split(".")
            let o = l
            for (let i = 0; i < keys.length - 1; i++) o = o[keys[i]]
            o[keys[keys.length - 1]] = value
        })
    }
    function set(path, value) { if (selected) setLayer(selected.id, path, value) }
    function addLayer(layer) {
        const l = Kit.normalizeLayer(layer)
        mutate(d => d.components[target].layers.push(l))
        selectedId = l.id
        category = "layers"
    }
    function addMotif(motifId) {
        const shape = info.shape
        const l = Kit.defaultLayer(motifId)
        l.size = shape === "bar" ? 26 : shape === "phone" ? 42 : 44
        if (Kit.stretchable.includes(motifId)) { l.anchor = "bottom"; l.aspect = 6; l.size = shape === "bar" ? 16 : 22 }
        addLayer(l)
    }
    function duplicate(id) {
        mutate(d => {
            const list = d.components[target].layers
            const index = list.findIndex(l => l.id === id)
            if (index < 0) return
            const copy = Kit.copy(list[index])
            copy.id = Kit.newId()
            copy.name = copy.name + " (copia)"
            copy.x += 12
            list.splice(index + 1, 0, copy)
            editor.selectedId = copy.id
        })
    }
    function remove(id) {
        const index = layers.findIndex(l => l.id === id)
        mutate(d => { d.components[target].layers = d.components[target].layers.filter(l => l.id !== id) })
        const rest = layers.filter(l => l.id !== id)
        selectedId = rest.length ? rest[Math.min(index, rest.length - 1)].id : ""
    }
    function move(id, delta) {
        mutate(d => {
            const list = d.components[target].layers
            const i = list.findIndex(l => l.id === id), j = i + delta
            if (i < 0 || j < 0 || j >= list.length) return
            const [item] = list.splice(i, 1)
            list.splice(j, 0, item)
        })
    }
    function resetSection(keys) {
        if (!selected) return
        const base = selected.kind === "particles" ? Kit.particleLayer(selected.particle.sprite) : Kit.defaultLayer(selected.motif)
        mutate(d => {
            const l = layerIn(d, selected.id)
            for (const k of keys) l[k] = Kit.copy(base[k])
        })
    }
    function replay() { preview.replay(); DecorBus.replayRequested(target) }

    // ── Header: component selector ───────────────────────────────────────
    Text {
        Layout.fillWidth: true
        text: "Elige un componente y dale ornamentos, dibujos, partículas y animaciones. Puedes combinar varias capas y guardarlas como perfiles."
        color: editor.ui.muted; font.pixelSize: S.type.body; wrapMode: Text.WordWrap
    }
    Flow {
        Layout.fillWidth: true
        spacing: 6
        Repeater {
            model: Kit.components
            delegate: AbstractButton {
                id: pick
                required property var modelData
                readonly property bool current: modelData.id === editor.target
                readonly property int count: (editor.doc.components[modelData.id]?.layers ?? []).length
                objectName: "decorComponent_" + modelData.id
                hoverEnabled: true
                implicitHeight: 32
                implicitWidth: pickRow.implicitWidth + 22
                Accessible.name: modelData.label
                onClicked: editor.studio.decorTarget = modelData.id
                ToolTip.visible: hovered
                ToolTip.text: modelData.description
                ToolTip.delay: 500
                background: Rectangle {
                    radius: 16
                    color: pick.current ? editor.ui.selected : pick.hovered ? editor.ui.hover : editor.ui.field
                    border.color: pick.current ? S.alpha(editor.ui.accent, .6) : editor.ui.border
                    Behavior on color { ColorAnimation { duration: S.fast } }
                }
                contentItem: Item {
                    Row {
                        id: pickRow
                        anchors.centerIn: parent
                        spacing: 6
                        StudioIcon { anchors.verticalCenter: parent.verticalCenter; name: pick.modelData.symbol; size: 15; color: pick.current ? editor.ui.accent : editor.ui.muted }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: pick.modelData.label; color: pick.current ? editor.ui.strong : editor.ui.text; font.pixelSize: S.type.body }
                        Rectangle {
                            visible: pick.count > 0
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(16, badge.implicitWidth + 8); height: 16; radius: 8
                            color: editor.ui.accentSoft
                            Text { id: badge; anchors.centerIn: parent; text: pick.count; color: editor.ui.accent; font.pixelSize: 10 }
                        }
                    }
                }
            }
        }
    }

    // ── Live preview ─────────────────────────────────────────────────────
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: previewBox.height + 70
        radius: 14
        color: S.alpha(editor.ui.field, .9)
        border.color: editor.ui.border
        clip: true
        Item {
            id: previewBox
            x: 0; y: 12
            width: parent.width
            height: editor.info.shape === "bar" ? 150 : editor.info.shape === "clock" ? 190 : 270
            Rectangle {
                id: mock
                readonly property string shape: editor.info.shape
                anchors.horizontalCenter: parent.horizontalCenter
                y: shape === "bar" ? 26 : (parent.height - height) / 2
                width: shape === "bar" ? Math.min(parent.width - 60, 520) : shape === "phone" ? 130 : shape === "ring" ? 190 : shape === "clock" ? 260 : shape === "window" ? 300 : 230
                height: shape === "bar" ? 40 : shape === "phone" ? 250 : shape === "ring" ? 190 : shape === "clock" ? 110 : shape === "window" ? 210 : 230
                radius: shape === "ring" ? width / 2 : shape === "phone" ? 24 : shape === "bar" ? 10 : 14
                color: shape === "clock" || shape === "ring" ? "transparent" : S.alpha(editor.ui.bg, .95)
                border.color: shape === "clock" ? "transparent" : editor.ui.borderStrong
                border.width: shape === "ring" ? 2 : 1
                Text {
                    anchors.centerIn: parent
                    visible: mock.shape === "clock"
                    text: Qt.formatTime(new Date(), "HH:mm")
                    color: editor.ui.strong; font.pixelSize: 48; font.weight: Font.Light
                }
                Row {
                    visible: mock.shape === "bar"
                    anchors.verticalCenter: parent.verticalCenter
                    x: 14; spacing: 6
                    Repeater { model: 4; Rectangle { width: 22; height: 22; radius: 6; color: index === 0 ? editor.ui.selected : editor.ui.hover; required property int index } }
                }
                DecorHost {
                    id: preview
                    anchors.fill: parent
                    component: editor.target
                    theme: editor.studio.roryBarTheme
                    layersOverride: editor.config.enabled ? editor.layers : []
                    open: true
                    colorMs: 0
                }
            }
        }
        RowLayout {
            x: 12; y: previewBox.y + previewBox.height + 8
            width: parent.width - 24
            spacing: 8
            Text {
                Layout.fillWidth: true
                text: editor.layers.length ? "Vista previa · también se aplica al " + editor.info.label + " real" : "Sin capas: el " + editor.info.label + " conserva su aspecto original."
                color: editor.ui.faint; font.pixelSize: S.type.caption; wrapMode: Text.WordWrap
            }
            StudioButton { text: "Probar"; symbol: "play"; enabled: editor.layers.length > 0; onClicked: editor.replay() }
            StudioButton { iconOnly: true; text: "Probar la salida"; symbol: "motion"; kind: "ghost"; enabled: editor.layers.length > 0; onClicked: { preview.leave(); outTimer.restart() } }
            Timer { id: outTimer; interval: Math.max(300, preview.exitMs + 350); onTriggered: preview.play() }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 2
        StudioToggle {
            text: "Decoraciones del " + editor.info.label
            checked: editor.config.enabled
            onToggled: editor.mutate(d => d.components[editor.target].enabled = checked)
        }
        StudioToggle {
            text: "Sistema de decoraciones activo"
            checked: editor.doc.enabled
            onToggled: editor.mutate(d => d.enabled = checked)
        }
    }
    StudioNotice {
        Layout.fillWidth: true
        visible: DecorBus.error !== ""
        title: "No se pudo leer el archivo de decoraciones"
        text: DecorBus.error + " Tus decoraciones siguen en memoria; el próximo cambio reescribe el archivo."
    }
    StudioNotice {
        Layout.fillWidth: true
        visible: editor.target === "rorybar" || editor.target === "panels" || editor.target === "control" || editor.target === "notifications"
        symbol: "petal"
        title: "Las decoraciones integradas siguen en «Barras»"
        text: "Las esquinas florales, la cresta central, las ramas Sakura y sus pétalos se ajustan en Barras › Decoración. Aquí se añaden capas nuevas encima o debajo, sin duplicar aquellos controles."
        StudioButton { text: "Abrir Barras"; symbol: "chevron-right"; kind: "ghost"; onClicked: { editor.studio.barsTarget = "rory"; S.remember("bars.category", "decoration"); editor.studio.open("taskbars", editor.studio.targetScreen) } }
    }

    // ── Categories ──────────────────────────────────────────────────────
    readonly property var categories: [
        {id: "layers", title: "Capas", symbol: "layers"},
        {id: "gallery", title: "Galería", symbol: "grid"},
        {id: "combos", title: "Combinaciones y perfiles", symbol: "star"},
        {id: "images", title: "Imágenes propias", symbol: "image"},
        {id: "reset", title: "Restaurar", symbol: "refresh"}
    ]
    StudioTabs {
        Layout.fillWidth: true
        model: editor.categories
        currentIndex: Math.max(0, editor.categories.findIndex(c => c.id === editor.category))
        onActivated: index => editor.category = editor.categories[index].id
    }

    // ── Layers ──────────────────────────────────────────────────────────
    ColumnLayout {
        Layout.fillWidth: true
        visible: editor.category === "layers"
        spacing: 8
        StudioCaption { Layout.fillWidth: true; text: editor.layers.length + (editor.layers.length === 1 ? " capa" : " capas"); hint: "Se dibujan en este orden: la última queda encima." }
        Flow {
            Layout.fillWidth: true
            spacing: 6
            StudioButton { text: "Añadir dibujo"; symbol: "plus"; kind: "primary"; onClicked: editor.category = "gallery" }
            StudioButton { text: "Añadir partículas"; symbol: "particles"; onClicked: editor.addLayer(Kit.particleLayer(editor.studio.roryBarTheme === "sakura" ? "sakura.petal" : "roses.bud")) }
        }
        Repeater {
            model: editor.layers
            delegate: Rectangle {
                id: row
                required property var modelData
                required property int index
                readonly property bool current: modelData.id === editor.selected?.id
                Layout.fillWidth: true
                implicitHeight: 52
                radius: 10
                color: current ? editor.ui.selected : rowHover.hovered ? editor.ui.hover : editor.ui.surface
                border.color: current ? S.alpha(editor.ui.accent, .55) : editor.ui.border
                HoverHandler { id: rowHover }
                TapHandler { onTapped: editor.selectedId = row.modelData.id }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8; anchors.rightMargin: 6
                    spacing: 8
                    Rectangle {
                        Layout.preferredWidth: 38; Layout.preferredHeight: 38
                        radius: 8; color: editor.ui.field
                        DecorMotif {
                            anchors.fill: parent; anchors.margins: 4
                            visible: row.modelData.kind !== "particles"
                            motifId: row.modelData.motif
                            imageUrl: row.modelData.motif === "image" ? DecorBus.assetUrl(row.modelData.image) : ""
                            colors: Kit.colorsFor(editor.studio.roryBarTheme, row.modelData.colors)
                            colorMs: 0
                        }
                        StudioIcon { anchors.centerIn: parent; visible: row.modelData.kind === "particles"; name: "particles"; size: 20; color: editor.ui.accent }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text { Layout.fillWidth: true; text: row.modelData.name || Kit.motifLabel(row.modelData.motif); color: row.modelData.enabled ? editor.ui.strong : editor.ui.faint; font.pixelSize: 13; elide: Text.ElideRight }
                        Text {
                            Layout.fillWidth: true
                            text: (row.modelData.kind === "particles" ? "Partículas · " + Kit.particleModeLabels[Kit.particleModes.indexOf(row.modelData.particle.mode)]
                                : Kit.motifLabel(row.modelData.motif) + " · " + Kit.distributionLabels[Kit.distributions.indexOf(row.modelData.distribution)])
                                + " · " + (row.modelData.placement === "back" ? "detrás" : "delante")
                                + (row.modelData.ambient.type !== "none" ? " · ambiental" : "")
                            color: editor.ui.muted; font.pixelSize: 11; elide: Text.ElideRight
                        }
                    }
                    StudioButton { iconOnly: true; kind: "ghost"; symbol: row.modelData.enabled ? "eye" : "eye-off"; text: row.modelData.enabled ? "Ocultar capa" : "Mostrar capa"
                        onClicked: editor.setLayer(row.modelData.id, "enabled", !row.modelData.enabled) }
                    StudioButton { iconOnly: true; kind: "ghost"; symbol: "up"; text: "Subir"; enabled: row.index > 0; onClicked: editor.move(row.modelData.id, -1) }
                    StudioButton { iconOnly: true; kind: "ghost"; symbol: "down"; text: "Bajar"; enabled: row.index < editor.layers.length - 1; onClicked: editor.move(row.modelData.id, 1) }
                    StudioButton { iconOnly: true; kind: "ghost"; symbol: "copy"; text: "Duplicar"; onClicked: editor.duplicate(row.modelData.id) }
                    StudioButton { iconOnly: true; kind: "ghost"; symbol: "trash"; text: "Eliminar"; onClicked: editor.remove(row.modelData.id) }
                }
            }
        }
        Text {
            Layout.fillWidth: true
            visible: editor.layers.length === 0
            text: "Este componente todavía no tiene capas. Añade un dibujo desde la galería o aplica una combinación."
            color: editor.ui.muted; font.pixelSize: 12; wrapMode: Text.WordWrap
        }
        DecorLayerInspector {
            Layout.fillWidth: true
            visible: editor.selected !== null
            editor: editor
            spec: editor.selected
        }
    }

    // ── Gallery ─────────────────────────────────────────────────────────
    ColumnLayout {
        Layout.fillWidth: true
        visible: editor.category === "gallery"
        spacing: 10
        Text {
            Layout.fillWidth: true
            text: editor.selected && editor.selected.kind !== "particles" ? "Toca un dibujo para añadirlo como capa nueva, o mantén Mayús para cambiar el dibujo de «" + editor.selected.name + "»." : "Toca un dibujo para añadirlo como capa nueva."
            color: editor.ui.muted; font.pixelSize: 12; wrapMode: Text.WordWrap
        }
        Repeater {
            model: Kit.families.filter(f => f.motifs.length)
            delegate: ColumnLayout {
                id: fam
                required property var modelData
                Layout.fillWidth: true
                spacing: 6
                RowLayout {
                    StudioIcon { name: fam.modelData.symbol; size: 15; color: editor.ui.accent }
                    Text { text: fam.modelData.label; color: editor.ui.strong; font.pixelSize: 13; font.weight: Font.DemiBold }
                    Text { Layout.fillWidth: true; text: fam.modelData.description; color: editor.ui.faint; font.pixelSize: 11; elide: Text.ElideRight }
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: fam.modelData.motifs
                        delegate: AbstractButton {
                            id: tile
                            required property var modelData
                            readonly property string motifId: fam.modelData.id + "." + modelData[0]
                            objectName: "decorTile_" + motifId
                            hoverEnabled: true
                            implicitWidth: 92; implicitHeight: 92
                            Accessible.name: modelData[1]
                            onClicked: {
                                if ((tileTap.modifiers & Qt.ShiftModifier) && editor.selected && editor.selected.kind !== "particles") {
                                    editor.set("motif", tile.motifId); editor.set("name", tile.modelData[1])
                                } else editor.addMotif(tile.motifId)
                            }
                            TapHandler { id: tileTap; acceptedButtons: Qt.NoButton }
                            background: Rectangle {
                                radius: 10
                                color: tile.hovered ? editor.ui.hover : editor.ui.surface
                                border.color: tile.hovered ? editor.ui.accent : editor.ui.border
                                Behavior on color { ColorAnimation { duration: S.fast } }
                            }
                            contentItem: Item {
                                DecorMotif {
                                    id: thumb
                                    readonly property bool stretched: Kit.stretchable.includes(tile.motifId)
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: stretched ? 30 : 8
                                    width: stretched ? 80 : 56; height: stretched ? 22 : 56
                                    motifId: tile.motifId
                                    aspect: stretched ? 3.6 : 0
                                    colors: Kit.colorsFor(editor.studio.roryBarTheme, {})
                                    colorMs: 0
                                    draw: tile.hovered ? drawAnim.value : 1
                                    NumberAnimation on draw { id: drawAnim; running: false }
                                    property real drawValue: 1
                                }
                                Text {
                                    anchors.bottom: parent.bottom; anchors.bottomMargin: 6
                                    width: parent.width; horizontalAlignment: Text.AlignHCenter
                                    text: tile.modelData[1]; color: editor.ui.text; font.pixelSize: 10; elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Combinations and profiles ───────────────────────────────────────
    ColumnLayout {
        Layout.fillWidth: true
        visible: editor.category === "combos"
        spacing: 10
        StudioCaption { text: "Combinaciones de Rory"; hint: "Varias capas pensadas juntas. Se adaptan a la forma del componente." }
        GridLayout {
            Layout.fillWidth: true
            columns: width > 560 ? 2 : 1
            columnSpacing: 8; rowSpacing: 8
            Repeater {
                model: Kit.combos
                delegate: Rectangle {
                    id: combo
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 128
                    radius: 12
                    color: comboHover.hovered ? editor.ui.hover : editor.ui.surface
                    border.color: comboHover.hovered ? editor.ui.accent : editor.ui.border
                    clip: true
                    HoverHandler { id: comboHover }
                    Rectangle {
                        id: miniBar
                        x: 12; y: 14; width: parent.width - 24; height: 26; radius: 7
                        color: S.alpha(editor.ui.bg, .95); border.color: editor.ui.borderStrong
                        DecorHost {
                            anchors.fill: parent
                            component: "rorybar"
                            theme: editor.studio.roryBarTheme
                            layersOverride: comboHover.hovered ? Kit.comboLayers(combo.modelData.id, "rorybar").map(l => Object.assign(l, {size: l.size * .7})) : []
                            open: comboHover.hovered
                            pointerEnabled: false
                            colorMs: 0
                        }
                    }
                    ColumnLayout {
                        x: 12; y: 54; width: parent.width - 24
                        spacing: 2
                        Text { text: combo.modelData.label; color: editor.ui.strong; font.pixelSize: 13; font.weight: Font.DemiBold }
                        Text { Layout.fillWidth: true; text: combo.modelData.description; color: editor.ui.muted; font.pixelSize: 11; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight }
                        RowLayout {
                            StudioButton { text: "Aplicar"; kind: "primary"; onClicked: { editor.mutate(d => d.components[editor.target].layers = Kit.comboLayers(combo.modelData.id, editor.target)); editor.selectedId = ""; editor.category = "layers"; editor.replay() } }
                            StudioButton { text: "Añadir"; kind: "ghost"; onClicked: { editor.mutate(d => d.components[editor.target].layers = d.components[editor.target].layers.concat(Kit.comboLayers(combo.modelData.id, editor.target))); editor.replay() } }
                        }
                    }
                }
            }
        }
        StudioCaption { text: "Tus perfiles"; hint: "Un perfil guarda las capas de uno o de todos los componentes." }
        RowLayout {
            Layout.fillWidth: true
            StudioField { id: profileName; Layout.fillWidth: true; placeholderText: "Nombre del perfil" }
            StudioButton {
                text: "Guardar este componente"; symbol: "save"; enabled: profileName.text.trim() !== ""
                onClicked: {
                    const name = profileName.text.trim()
                    editor.mutate(d => { d.profiles[name] = {components: {[editor.target]: Kit.copy(d.components[editor.target])}, created: Date.now()}; d.activeProfile = name })
                    editor.notice = "Perfil «" + name + "» guardado con el " + editor.info.label + "."
                    profileName.text = ""
                }
            }
            StudioButton {
                text: "Guardar todo"; symbol: "save"; kind: "primary"; enabled: profileName.text.trim() !== ""
                onClicked: {
                    const name = profileName.text.trim()
                    editor.mutate(d => { d.profiles[name] = {components: Kit.copy(d.components), created: Date.now()}; d.activeProfile = name })
                    editor.notice = "Perfil «" + name + "» guardado con todos los componentes."
                    profileName.text = ""
                }
            }
        }
        Text { Layout.fillWidth: true; visible: editor.notice !== ""; text: editor.notice; color: editor.ui.saved; font.pixelSize: 12; wrapMode: Text.WordWrap }
        Repeater {
            model: Object.keys(editor.doc.profiles)
            delegate: Rectangle {
                id: prof
                required property string modelData
                readonly property var entry: editor.doc.profiles[modelData]
                readonly property var parts: Object.keys(entry.components)
                Layout.fillWidth: true
                implicitHeight: 50
                radius: 10
                color: editor.doc.activeProfile === modelData ? editor.ui.selected : editor.ui.surface
                border.color: editor.ui.border
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 6
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text { text: prof.modelData; color: editor.ui.strong; font.pixelSize: 13; elide: Text.ElideRight; Layout.fillWidth: true }
                        Text { Layout.fillWidth: true; text: prof.parts.map(id => Kit.component(id)?.label ?? id).join(" · "); color: editor.ui.muted; font.pixelSize: 11; elide: Text.ElideRight }
                    }
                    StudioButton { text: "Aplicar"; kind: "primary"; onClicked: { editor.mutate(d => { for (const id of prof.parts) d.components[id] = Kit.copy(prof.entry.components[id]); d.activeProfile = prof.modelData }); editor.replay() } }
                    StudioButton { iconOnly: true; kind: "ghost"; symbol: "save"; text: "Actualizar con lo actual"
                        onClicked: editor.mutate(d => { for (const id of prof.parts) d.profiles[prof.modelData].components[id] = Kit.copy(d.components[id]) }) }
                    StudioButton { iconOnly: true; kind: "ghost"; symbol: "copy"; text: "Duplicar"
                        onClicked: editor.mutate(d => { d.profiles[prof.modelData + " (copia)"] = Kit.copy(d.profiles[prof.modelData]) }) }
                    StudioButton { iconOnly: true; kind: "ghost"; symbol: "trash"; text: "Eliminar"
                        onClicked: editor.mutate(d => { delete d.profiles[prof.modelData]; if (d.activeProfile === prof.modelData) d.activeProfile = "" }) }
                }
            }
        }
        Text { Layout.fillWidth: true; visible: Object.keys(editor.doc.profiles).length === 0; text: "Todavía no hay perfiles guardados."; color: editor.ui.faint; font.pixelSize: 12 }
    }

    // ── Imported images ─────────────────────────────────────────────────
    ColumnLayout {
        Layout.fillWidth: true
        visible: editor.category === "images"
        spacing: 8
        Text {
            Layout.fillWidth: true
            text: "Importa tus propios dibujos en SVG o PNG (hasta 4 MiB). Rory comprueba cada archivo, rechaza los SVG con scripts o referencias externas y guarda una copia en decor-assets/ dentro del proyecto."
            color: editor.ui.muted; font.pixelSize: 12; wrapMode: Text.WordWrap
        }
        RowLayout {
            StudioButton { text: importer.running ? "Comprobando…" : "Importar SVG o PNG…"; symbol: "import"; kind: "primary"; enabled: !importer.running; onClicked: picker.open() }
            Text { Layout.fillWidth: true; visible: editor.importError !== ""; text: editor.importError; color: editor.ui.danger; font.pixelSize: 12; wrapMode: Text.WordWrap }
        }
        Flow {
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: editor.doc.imports
                delegate: Rectangle {
                    id: imp
                    required property var modelData
                    width: 150; height: 150; radius: 12
                    color: editor.ui.surface; border.color: editor.ui.border
                    Image {
                        x: 15; y: 10; width: 120; height: 80
                        source: "file://" + DecorBus.assetDir + imp.modelData.file
                        sourceSize: Qt.size(240, 160)
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                    }
                    Text { x: 8; y: 94; width: parent.width - 16; text: imp.modelData.name + " · " + imp.modelData.kind.toUpperCase(); color: editor.ui.text; font.pixelSize: 11; elide: Text.ElideRight }
                    Row {
                        x: 8; y: 114; spacing: 4
                        StudioButton { text: "Usar"; kind: "primary"; onClicked: { const l = Kit.defaultLayer("image"); l.motif = "image"; l.image = imp.modelData.id; l.name = imp.modelData.name; l.size = 40; editor.addLayer(l) } }
                        StudioButton { iconOnly: true; kind: "ghost"; symbol: "trash"; text: "Quitar de la lista (el archivo se conserva)"
                            onClicked: editor.mutate(d => { d.imports = d.imports.filter(i => i.id !== imp.modelData.id) }) }
                    }
                }
            }
        }
        FileDialog {
            id: picker
            title: "Importar decoración"
            nameFilters: ["Decoraciones (*.svg *.png)"]
            onAccepted: { editor.importError = ""; importer.source = String(selectedFile); importer.running = true }
        }
        Process {
            id: importer
            property string source: ""
            command: ["python3", "-I", decodeURIComponent(Qt.resolvedUrl("scripts/decor-import.py").toString().replace("file://", "")), source, DecorBus.assetDir]
            stdout: StdioCollector {
                onStreamFinished: {
                    let result
                    try { result = JSON.parse(text) } catch (_) { editor.importError = "La comprobación no devolvió un resultado válido."; return }
                    if (!result.ok) { editor.importError = result.error; return }
                    editor.mutate(d => {
                        d.imports = d.imports.filter(i => i.id !== result.id).concat([{id: result.id, name: result.name, file: result.file, width: result.width, height: result.height}])
                    })
                }
            }
        }
    }

    // ── Restore ─────────────────────────────────────────────────────────
    ColumnLayout {
        Layout.fillWidth: true
        visible: editor.category === "reset"
        spacing: 8
        Text { Layout.fillWidth: true; text: "Restaurar no toca las decoraciones integradas de cada componente ni tus perfiles guardados, salvo que lo elijas abajo."; color: editor.ui.muted; font.pixelSize: 12; wrapMode: Text.WordWrap }
        StudioResetRow { text: "Quitar todas las capas del " + editor.info.label; onConfirmed: { editor.mutate(d => d.components[editor.target] = Kit.emptyComponent()); editor.selectedId = "" } }
        StudioResetRow { text: "Quitar las animaciones de las capas del " + editor.info.label; detail: "Las capas se conservan; sus animaciones vuelven a los valores iniciales."
            onConfirmed: editor.mutate(d => { const base = Kit.defaultLayer(); for (const l of d.components[editor.target].layers) { l.entry = Kit.copy(base.entry); l.exit = Kit.copy(base.exit); l.ambient = Kit.copy(base.ambient); l.interaction = Kit.copy(base.interaction); l.reactive = Kit.copy(base.reactive) } }) }
        StudioResetRow { text: "Volver a los colores del tema en el " + editor.info.label; detail: "Quita los colores personalizados de todas sus capas."
            onConfirmed: editor.mutate(d => { for (const l of d.components[editor.target].layers) l.colors = {} }) }
        StudioResetRow { text: "Quitar las capas de todos los componentes"; detail: "El escritorio vuelve al aspecto original. Los perfiles y las imágenes importadas se conservan."
            onConfirmed: { editor.mutate(d => { for (const id of Kit.componentIds) d.components[id] = Kit.emptyComponent(); d.activeProfile = "" }); editor.selectedId = "" } }
        StudioResetRow { text: "Eliminar todos los perfiles de decoración"; onConfirmed: editor.mutate(d => { d.profiles = {}; d.activeProfile = "" }) }
    }
}
