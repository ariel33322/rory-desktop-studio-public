pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import "ClockStudio.js" as Studio
import "WallpaperIdentity.js" as Wallpaper
import "StudioStyle.js" as S

// Rory Clock Studio › Elementos: what the clock shows and which part is selected.
ColumnLayout {
    id: panel
    required property ClockSettings settings
    required property var manager
    signal pointerRequested()
    readonly property var ui: S.of(palette)
    readonly property var doc: settings.studioView
    readonly property var e: settings.primaryElement
    readonly property var blank: Object.assign(Studio.elementDefaults("text"), {id: "", visible: false})
    spacing: 10

    function elementLabel(el) { return el && el.name && el.name.trim() ? el.name : (el ? Studio.NAMES[el.kind] || el.kind : "") }
    function select(id, extend) {
        if (extend) settings.selection = settings.selection.indexOf(id) >= 0 ? settings.selection.filter(s => s !== id) : settings.selection.concat([id])
        else settings.selection = [id]
    }
    // Last piece removed here; its notice lasts until the design changes again.
    property string removedName: ""
    property string removedData: ""
    readonly property bool showRemovedNotice: removedData !== "" && settings.studioData === removedData
    function removeElement(id) {
        const target = Studio.find(doc.elements, id)
        if (!target) return
        const name = elementLabel(target)
        settings.selection = settings.selection.filter(s => s !== id)
        if (!settings.editStudio(d => Studio.removeElements(d, [id]), "")) return
        removedName = name
        removedData = settings.studioData
    }
    function setKind(kind, visible) {
        // The part may have been removed: showing it again brings a new one.
        if (visible && doc && !doc.elements.some(x => x.kind === kind)) { addElement(kind); return }
        settings.editStudio(d => { const list = d.elements.filter(x => x.kind === kind); if (!list.length) return false; for (const x of list) x.visible = visible }, "")
    }
    function anyVisible(kind) { return !!doc && doc.elements.some(x => x.kind === kind && x.visible) }
    function addElement(kind, props) {
        let added = ""
        settings.editStudio(d => {
            const x = Object.assign(Studio.elementDefaults(kind), props || {})
            x.id = Studio.newId(d, "e")
            x.x = Math.round(settings.widgetWidth / 2 - 40); x.y = Math.round(settings.widgetHeight / 2 - 20)
            const text = d.elements.find(o => Studio.isText(o.kind))
            if (text && Studio.isText(kind)) { x.family = text.family; x.weight = text.weight; x.fill.color = text.fill.color }
            d.elements.push(x)
            added = x.id
        }, "")
        if (added) settings.selection = [added]
    }
    function set(path, value) { if (panel.e) settings.setElements([panel.e.id], path, value) }

    FileDialog {
        id: imagePicker
        title: "Imagen local para el reloj"
        nameFilters: ["Imágenes (*.png *.jpg *.jpeg *.webp *.svg *.gif)"]
        onAccepted: {
            const url = Wallpaper.normalize(String(selectedFile))
            if (panel.e && panel.e.kind === "image") panel.set("source", url)
            else panel.addElement("image", {source: url, width: 160, height: 160})
        }
    }

    StudioCaption { text: "Contenido" }
    StudioToggle { objectName: "studio24h"; text: "Formato de 24 horas"; checked: panel.settings.use24Hour; onToggled: panel.settings.use24Hour = checked }
    StudioToggle {
        objectName: "studioSeconds"; text: "Mostrar segundos"; checked: panel.anyVisible("seconds")
        onToggled: { panel.settings.showSeconds = checked; panel.setKind("seconds", checked) }
    }
    StudioToggle {
        objectName: "studioDate"; text: "Mostrar fecha"; checked: panel.anyVisible("date")
        onToggled: { panel.settings.showDate = checked; panel.setKind("date", checked) }
    }

    StudioCaption { text: "Elementos del reloj" }
    StudioHint { text: "Haz clic para seleccionar; Mayús + clic añade a la selección. El ojo muestra u oculta, el candado impide moverlo y la papelera elimina solo esa pieza." }
    Repeater {
        model: panel.doc ? panel.doc.elements.length : 0
        delegate: Rectangle {
            id: row
            required property int index
            readonly property var item: panel.doc && panel.doc.elements[index] ? panel.doc.elements[index] : panel.blank
            readonly property bool chosen: panel.settings.selection.indexOf(item.id) >= 0
            Layout.fillWidth: true
            implicitHeight: 34
            radius: 6
            color: chosen ? Qt.rgba(1, 0.31, 0.49, 0.18) : "transparent"
            border.width: chosen ? 1 : 0
            border.color: panel.ui.accent
            objectName: "studioElementRow_" + item.id
            MouseArea { anchors.fill: parent; onClicked: mouse => panel.select(row.item.id, mouse.modifiers & Qt.ShiftModifier) }
            RowLayout {
                anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 6; spacing: 6
                StudioToolButton {
                    text: row.item.visible ? "◉" : "○"; Accessible.name: row.item.visible ? "Ocultar" : "Mostrar"
                    onClicked: panel.settings.setElements([row.item.id], "visible", !row.item.visible)
                }
                Label {
                    Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight; color: row.item.visible ? panel.ui.label : panel.ui.faint
                    text: row.item.name + (row.item.group ? "  · grupo" : "")
                }
                Label { text: Studio.NAMES[row.item.kind]; color: panel.ui.faint; font.pixelSize: 11 }
                StudioToolButton {
                    text: row.item.locked ? "🔒" : "🔓"; Accessible.name: row.item.locked ? "Desbloquear" : "Bloquear"
                    onClicked: panel.settings.setElements([row.item.id], "locked", !row.item.locked)
                }
                StudioToolButton {
                    objectName: "studioElementDelete_" + row.item.id
                    text: "🗑"; symbol: "trash"; Accessible.name: "Eliminar «" + panel.elementLabel(row.item) + "»"
                    onClicked: panel.removeElement(row.item.id)
                }
            }
        }
    }
    StudioButton { Layout.fillWidth: true; text: "Reloj completo"; symbol: "clock"; kind: panel.settings.primaryId === "clock" ? "primary" : "normal"; onClicked: panel.settings.selection = [] }
    StudioButton { objectName: "studioPointer"; Layout.fillWidth: true; text: "Ajustar con puntero"; symbol: "pointer"; kind: "primary"; onClicked: panel.pointerRequested() }
    StudioHint { text: "En el escritorio: arrastra un elemento para moverlo (los elementos agrupados se mueven juntos), el espacio vacío para mover el reloj completo y clic derecho para volver." }

    StudioSection {
        objectName: "studioAddElements"
        title: "Añadir elementos"
        summary: "Textos, símbolos, formas, imágenes y partes del reloj"
        symbol: "plus"
        expanded: false
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { objectName: "studioAddText"; text: "Texto"; onClicked: panel.addElement("text") }
            StudioButton { text: "Símbolo"; onClicked: panel.addElement("symbol", {text: "✦"}) }
            StudioButton { text: "Línea"; onClicked: panel.addElement("line") }
            StudioButton { text: "Rectángulo"; onClicked: panel.addElement("rect", {fill: {enabled: true, color: "#40ffffff"}, radius: 8}) }
            StudioButton { text: "Círculo"; onClicked: panel.addElement("circle", {fill: {enabled: true, color: "#40ffffff"}}) }
            StudioButton { text: "Imagen…"; symbol: "image"; onClicked: { panel.settings.selection = []; imagePicker.open() } }
        }
        Label { text: "Partes del reloj"; color: panel.ui.label }
        Flow {
            Layout.fillWidth: true; spacing: 6
            Repeater {
                model: ["hours", "minutes", "seconds", "sep", "ampm", "date"]
                delegate: StudioButton { required property string modelData; text: Studio.NAMES[modelData]; onClicked: panel.addElement(modelData) }
            }
        }
    }

    StudioSection {
        objectName: "studioSelectedElement"
        visible: !!panel.e
        title: panel.e ? panel.e.name : "Elemento"
        summary: "Nombre, texto y formato"
        symbol: "sliders"
        Label { text: "Nombre"; color: panel.ui.label }
        StudioField { Layout.fillWidth: true; text: panel.e ? panel.e.name : ""; onTextEdited: panel.set("name", text) }
        Label { visible: !!panel.e && ["text", "symbol", "sep"].indexOf(panel.e.kind) >= 0; text: "Texto"; color: panel.ui.label }
        StudioField {
            objectName: "studioElementText"
            Layout.fillWidth: true
            visible: !!panel.e && ["text", "symbol", "sep"].indexOf(panel.e.kind) >= 0
            text: panel.e ? panel.e.text : ""
            onTextEdited: panel.set("text", text)
        }
        StudioChoiceRow {
            visible: !!panel.e && panel.e.kind === "date"
            title: "Formato de fecha"
            ids: ["dddd, d 'de' MMMM", "d 'de' MMMM 'de' yyyy", "dd/MM/yyyy", "ddd d MMM", "dddd", "MMMM yyyy"]
            labels: ["Martes, 8 de diciembre", "8 de diciembre de 2026", "08/12/2026", "Mar 8 dic", "Martes", "Diciembre 2026"]
            current: panel.e ? panel.e.format : ""
            onChosen: value => panel.set("format", value)
        }
        StudioField {
            Layout.fillWidth: true
            visible: !!panel.e && panel.e.kind === "date"
            placeholderText: "Formato propio (Qt): d, dd, ddd, dddd, M, MM, MMM, MMMM, yy, yyyy"
            text: panel.e ? panel.e.format : ""
            onTextEdited: panel.set("format", text)
        }
        StudioToggle { visible: !!panel.e && panel.e.kind === "hours"; text: "Horas con dos dígitos (09)"; checked: !!panel.e && panel.e.pad; onToggled: panel.set("pad", checked) }
        StudioToggle { visible: !!panel.e && panel.e.kind === "ampm"; text: "En minúsculas (am/pm)"; checked: !!panel.e && panel.e.lower; onToggled: panel.set("lower", checked) }
        StudioButton { visible: !!panel.e && panel.e.kind === "image"; text: "Cambiar imagen…"; symbol: "image"; onClicked: imagePicker.open() }
    }
}
