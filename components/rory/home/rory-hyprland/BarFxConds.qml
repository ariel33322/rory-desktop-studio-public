pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import "BarFx.js" as F
import "BarData.js" as D

// Rory Bar Studio · fase 4 · editor visual de un grupo de condiciones
// (Todas / Cualquiera, negación, grupos dentro de grupos). Sin código: cada
// condición es un dato, un estado, una aplicación, un espacio de trabajo…
ColumnLayout {
    id: grp
    required property var fe                    // BarFxEditor
    required property var group
    property int depth: 1
    signal changed(var group)
    Layout.fillWidth: true
    spacing: 6
    readonly property var ui: fe.ui
    function emitWith(mut) { const g = F.copy(group); mut(g); changed(g) }
    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        StudioCombo {
            Layout.fillWidth: true
            enabled: !grp.fe.locked
            model: ["SI se cumplen TODAS", "SI se cumple CUALQUIERA"]
            currentIndex: grp.group.op === "any" ? 1 : 0
            onActivated: i => grp.emitWith(g => { g.op = i === 1 ? "any" : "all" })
        }
        StudioToggle { text: "Negar"; enabled: !grp.fe.locked; checked: grp.group.not; onToggled: grp.emitWith(g => { g.not = checked }) }
    }
    Label { visible: grp.group.items.length === 0; text: "Sin condiciones: siempre se cumple."; color: grp.ui.muted; font.italic: true }
    Repeater {
        model: grp.group.items.length
        delegate: Rectangle {
            id: row
            required property int index
            readonly property var c: grp.group.items[index]
            Layout.fillWidth: true
            implicitHeight: body.implicitHeight + 12
            radius: 8
            color: "transparent"
            border.color: grp.ui.border
            function put(mut) { grp.emitWith(g => mut(g.items[row.index])) }
            ColumnLayout {
                id: body
                x: 6; y: 6; width: parent.width - 12
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true
                    Label { Layout.fillWidth: true; text: F.condNames[row.c.type]; color: grp.ui.label; font.bold: true; elide: Text.ElideRight }
                    StudioToggle { text: "No"; enabled: !grp.fe.locked; checked: row.c.not; onToggled: row.put(c => { c.not = checked }) }
                    StudioToolButton { text: "×"; enabled: !grp.fe.locked; Accessible.name: "Quitar condición"; onClicked: grp.emitWith(g => g.items.splice(row.index, 1)) }
                }
                // Dato de un módulo
                RowLayout {
                    Layout.fillWidth: true
                    visible: row.c.type === "data"
                    StudioCombo {
                        Layout.fillWidth: true; Layout.preferredWidth: 3
                        enabled: !grp.fe.locked
                        readonly property var keys: D.keys(false)
                        model: keys.map(k => D.keyLabel(k))
                        currentIndex: Math.max(0, keys.indexOf(row.c.key))
                        onActivated: i => row.put(c => { c.key = keys[i] })
                    }
                    StudioCombo {
                        Layout.fillWidth: true; Layout.preferredWidth: 2
                        enabled: !grp.fe.locked
                        model: D.ops.map(o => D.opNames[o])
                        currentIndex: Math.max(0, D.ops.indexOf(row.c.op))
                        onActivated: i => row.put(c => { c.op = D.ops[i] })
                    }
                    StudioField {
                        Layout.preferredWidth: 70
                        visible: ["eq", "ne", "gt", "ge", "lt", "le"].indexOf(row.c.op) >= 0
                        enabled: !grp.fe.locked
                        text: row.c.type === "data" ? String(row.c.value) : ""
                        onEditingFinished: if (text !== String(row.c.value)) row.put(c => { c.value = text.slice(0, 80) })
                    }
                }
                // Estado de un elemento / visibilidad de una barra
                RowLayout {
                    Layout.fillWidth: true
                    visible: row.c.type === "state" || row.c.type === "visible"
                    StudioCombo {
                        Layout.fillWidth: true
                        enabled: !grp.fe.locked
                        readonly property var opts: row.c.type === "visible" ? grp.fe.barRefs : grp.fe.refOptions
                        model: opts.map(o => o.label)
                        currentIndex: Math.max(0, opts.findIndex(o => o.ref === row.c.target))
                        onActivated: i => row.put(c => { c.target = opts[i].ref })
                    }
                    StudioCombo {
                        Layout.fillWidth: true
                        visible: row.c.type === "state"
                        enabled: !grp.fe.locked
                        readonly property var sts: row.c.type === "state" ? grp.fe.statesOf(row.c.target) : []
                        model: sts.map(s => s.name)
                        currentIndex: Math.max(0, sts.findIndex(s => s.id === row.c.state))
                        onActivated: i => row.put(c => { c.state = sts[i].id })
                    }
                }
                StudioField {
                    Layout.fillWidth: true
                    visible: row.c.type === "app"
                    enabled: !grp.fe.locked
                    placeholderText: "Clase o identificador (p. ej. firefox, org.kde.dolphin)"
                    text: row.c.type === "app" ? row.c.value : ""
                    onEditingFinished: if (/^[A-Za-z0-9._+ -]{0,120}$/.test(text)) row.put(c => { c.value = text.trim() })
                }
                StudioField {
                    Layout.preferredWidth: 90
                    visible: row.c.type === "workspace"
                    enabled: !grp.fe.locked
                    text: row.c.type === "workspace" ? String(row.c.value) : ""
                    onEditingFinished: { const n = parseInt(text); if (n >= 1 && n <= 999) row.put(c => { c.value = n }) }
                }
                StudioCombo {
                    Layout.fillWidth: true
                    visible: row.c.type === "monitor"
                    enabled: !grp.fe.locked
                    readonly property var names: Quickshell.screens.map(s => s.name)
                    model: names
                    currentIndex: Math.max(0, names.indexOf(row.c.value))
                    onActivated: i => row.put(c => { c.value = names[i] })
                }
                // Grupo anidado
                Loader {
                    id: nested
                    Layout.fillWidth: true
                    active: row.c.type === "group"
                    Component.onCompleted: if (row.c.type === "group") setSource(Qt.resolvedUrl("BarFxConds.qml"), {fe: grp.fe, group: row.c, depth: grp.depth + 1})
                    Binding { target: nested.item; property: "group"; value: row.c; when: !!nested.item && row.c.type === "group" }
                    Connections { target: nested.item; ignoreUnknownSignals: true; function onChanged(g) { grp.emitWith(x => { x.items[row.index] = g }) } }
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        StudioCombo {
            id: addType
            Layout.fillWidth: true
            enabled: !grp.fe.locked
            readonly property var types: F.condTypes.filter(t => t !== "group" || grp.depth < 4)
            model: types.map(t => F.condNames[t])
        }
        StudioButton {
            text: "Añadir condición"; symbol: "plus"; kind: "ghost"
            enabled: !grp.fe.locked && grp.group.items.length < 16
            onClicked: grp.emitWith(g => g.items.push(F.condDefaults(addType.types[addType.currentIndex])))
        }
    }
}
