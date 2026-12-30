pragma ComponentBehavior: Bound
import QtQuick
import "BarGraphics.js" as G
import "BarMenu.js" as Menu
import "BarModules.js" as M

// Rory Bar Studio · fase 5 · calendario personalizable (sin eventos inventados:
// solo el mes, el día actual y la selección, que vive en memoria).
// Cálculo propio de meses, años bisiestos y primer día de la semana (BarMenu.js).
Item {
    id: cal
    required property var el                   // BarElement
    readonly property var c: el.rs.calendar
    readonly property var colors: el.colors
    readonly property bool editing: !!el.view.host.editing
    function col(v) { return String(G.hex(v, colors)) }
    readonly property date now: el.values.clock && el.values.clock.now ? el.values.clock.now : new Date()
    property int year: now.getFullYear()
    property int month: now.getMonth()
    property string selected: ""
    function go(delta) { const n = Menu.monthOf(year, month + delta); year = n.year; month = n.month }
    function today() { year = now.getFullYear(); month = now.getMonth() }
    readonly property var cells: Menu.monthCells(year, month, c.firstDay, now, c.weekend)
    readonly property var labels: Menu.weekdayLabels(c.firstDay, c.dayNames)
    function look(cell, hover) {
        const L = c.looks
        let o = Object.assign({}, L.normal)
        const over = s => { for (const k in s) if (s[k] !== "" && s[k] !== undefined) o[k] = s[k] }
        if (cell.weekend) over(L.weekend)
        if (cell.other) over(L.other)
        if (hover) over(L.hover)
        if (cell.key === selected) over(L.selected)
        if (cell.today) over(L.today)
        return o
    }
    readonly property real headH: c.header ? c.headerSize + 14 : 0
    readonly property real weekH: c.dayNames !== "none" ? c.weekdaySize + 10 : 0
    activeFocusOnTab: !editing
    Keys.onLeftPressed: go(-1)
    Keys.onRightPressed: go(1)
    Keys.onPressed: event => { if (event.key === Qt.Key_Home) { today(); event.accepted = true } }
    Accessible.role: Accessible.Table
    Accessible.name: Menu.monthLabel(year, month, "long", "long")

    // Encabezado: mes y año, navegación y «hoy».
    Item {
        visible: cal.c.header
        width: parent.width; height: cal.headH
        Text {
            anchors.verticalCenter: parent.verticalCenter
            x: cal.c.nav ? 0 : (parent.width - width) / 2
            text: Menu.monthLabel(cal.year, cal.month, cal.c.monthStyle, cal.c.yearStyle)
            color: cal.col(cal.c.looks.header.color || "@text"); opacity: cal.c.looks.header.opacity
            font.pixelSize: cal.c.headerSize; font.weight: 600; font.family: cal.c.font || Qt.application.font.family
        }
        Row {
            visible: cal.c.nav
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 4
            Repeater {
                model: [{t: "chevron-left", d: -1, n: "Mes anterior"}, {t: "dot", d: 0, n: "Hoy"}, {t: "chevron-right", d: 1, n: "Mes siguiente"}].filter(b => b.d !== 0 || cal.c.todayButton)
                delegate: Rectangle {
                    id: nb
                    required property var modelData
                    width: cal.c.headerSize + 10; height: width; radius: width / 2
                    readonly property var lk: cal.c.looks.nav
                    color: lk.fill ? cal.col(lk.fill) : "transparent"; opacity: nbm.containsMouse ? 1 : Math.max(.2, lk.fillOpacity)
                    Canvas { anchors.centerIn: parent; width: parent.width * .55; height: width
                        onPaint: { const g = getContext("2d"); g.reset(); M.paintIcon(g, nb.modelData.t, width, height, cal.col(nb.lk.color || "@text"), null) } }
                    MouseArea { id: nbm; anchors.fill: parent; hoverEnabled: true; enabled: !cal.editing; onClicked: nb.modelData.d === 0 ? cal.today() : cal.go(nb.modelData.d) }
                    Accessible.role: Accessible.Button; Accessible.name: modelData.n
                }
            }
        }
    }
    // Nombres de los días.
    Row {
        y: cal.headH
        visible: cal.c.dayNames !== "none"
        spacing: cal.c.gap
        Repeater {
            model: cal.labels
            delegate: Text {
                required property string modelData
                width: cal.c.cell; height: cal.weekH
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                text: modelData; font.pixelSize: cal.c.weekdaySize; font.family: cal.c.font || Qt.application.font.family
                color: cal.col(cal.c.looks.weekday.color || "@text"); opacity: cal.c.looks.weekday.opacity
            }
        }
    }
    // Días: 6 × 7 celdas.
    Grid {
        y: cal.headH + cal.weekH
        columns: 7; spacing: cal.c.gap
        Repeater {
            model: 42
            delegate: Item {
                id: day
                required property int index
                readonly property var cell: cal.cells[index]
                readonly property var lk: cal.look(cell, dm.containsMouse)
                width: cal.c.cell; height: cal.c.cell
                Rectangle {
                    anchors.fill: parent
                    visible: cal.c.shape !== "none" && (!!day.lk.fill || (!!day.lk.stroke && day.lk.strokeWidth > 0))
                    radius: cal.c.shape === "circle" ? width / 2 : cal.c.shape === "rounded" ? width / 4 : 0
                    color: day.lk.fill ? cal.col(day.lk.fill) : "transparent"
                    opacity: day.lk.fill ? day.lk.fillOpacity : 1
                    border.width: day.lk.stroke ? day.lk.strokeWidth : 0; border.color: day.lk.stroke ? cal.col(day.lk.stroke) : "transparent"
                }
                Text {
                    anchors.centerIn: parent
                    text: day.cell.d
                    color: cal.col(day.lk.color || "@text"); opacity: day.lk.opacity
                    font.pixelSize: cal.c.size; font.weight: day.cell.today ? 700 : cal.c.weight; font.family: cal.c.font || Qt.application.font.family
                }
                MouseArea { id: dm; anchors.fill: parent; hoverEnabled: !cal.editing; enabled: !cal.editing && cal.c.selectable
                    onClicked: { cal.selected = cal.selected === day.cell.key ? "" : day.cell.key; if (day.cell.other) cal.go(day.cell.m === Menu.monthOf(cal.year, cal.month + 1).month ? 1 : -1) } }
            }
        }
    }
    MouseArea { anchors.fill: parent; enabled: !cal.editing; acceptedButtons: Qt.NoButton; onWheel: w => cal.go(w.angleDelta.y > 0 ? -1 : 1); z: -1 }
}
