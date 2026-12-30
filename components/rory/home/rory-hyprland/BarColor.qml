import QtQuick
import QtQuick.Layouts
import "BarEngine.js" as E

// Color de un elemento (con opacidad opcional en otra ruta).
BarColorField {
    id: c
    required property var ctx
    required property var target
    property string path: ""
    property string opacityPath: ""
    store: ctx.store
    controller: ctx.inputs
    colors: ctx.colors
    visible: !!target
    enabled: !ctx.barLocked
    contextKey: "bars/" + (target ? target.id : "") + "/" + path
    value: target ? String(E.getPath(target, path) ?? "") : ""
    showOpacity: opacityPath !== ""
    opacityValue: target && opacityPath ? Number(E.getPath(target, opacityPath)) : 1
    onPicked: v => c.ctx.set(c.target, c.path, v)
    onOpacityPicked: v => c.ctx.set(c.target, c.opacityPath, v)
}
