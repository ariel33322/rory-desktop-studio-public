pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S
import "BarDock.js" as Dock

// Rory Bar Studio · selector de barra compacto (siempre visible en la cabecera):
// barra principal, cada barra modular (los docks se marcan) y cada menú. Sustituye
// a las tres tarjetas grandes; elige qué se edita sin cambiar de categoría.
RowLayout {
    id: picker
    objectName: "barTargetPicker"
    required property var studio
    required property var store
    readonly property var ui: S.of(palette)
    spacing: 8
    readonly property string target: studio ? studio.barsTarget : "rory"
    readonly property var entries: {
        const out = []
        const s = picker.store
        if (!s) return out
        out.push({target: "rory", id: s.mainBar ? s.mainBar.id : "", label: "Barra principal · RoryBar", symbol: "topbar"})
        if (s.bars.length === 0) out.push({target: "modular", id: "", label: "Barras modulares · ninguna todavía", symbol: "taskbar"})
        for (const b of s.bars) out.push({target: "modular", id: b.id, label: (Dock.isDockBar(b) ? "Dock · " : "Barra · ") + b.name + (b.enabled ? "" : " (oculta)"), symbol: Dock.isDockBar(b) ? "grid" : "taskbar"})
        if (s.menus.length === 0) out.push({target: "menus", id: "", label: "Menús · ninguno todavía", symbol: "list"})
        for (const m of s.menus) out.push({target: "menus", id: m.id, label: "Menú · " + m.name, symbol: "list"})
        return out
    }
    readonly property int currentIndex: {
        const id = store && store.bar ? store.bar.id : ""
        let i = entries.findIndex(e => e.target === target && e.id === id)
        if (i < 0) i = entries.findIndex(e => e.target === target)
        return i
    }
    function pick(i) {
        const e = entries[i]
        if (!e || !studio || !store) return
        if (studio.barsTarget !== e.target) { store.dragging = false; studio.barsTarget = e.target }
        if (e.id) store.select(e.id, [])
    }
    Text {
        text: "Editando"
        color: picker.ui.faint
        font.pixelSize: S.type.caption
        font.weight: Font.DemiBold
    }
    StudioCombo {
        id: combo
        objectName: "barTargetCombo"
        Layout.fillWidth: true
        model: picker.entries.map(e => e.label)
        symbols: picker.entries.map(e => e.symbol)
        Accessible.name: "Barra que se edita"
        // ComboBox reinicia su índice al cambiar la lista (barra creada, renombrada…):
        // se vuelve a fijar siempre desde el estado real.
        function sync() { if (currentIndex !== picker.currentIndex) currentIndex = picker.currentIndex }
        onModelChanged: Qt.callLater(sync)
        onActivated: index => { picker.pick(index); Qt.callLater(sync) }
        Component.onCompleted: sync()
    }
    onCurrentIndexChanged: Qt.callLater(combo.sync)
}
