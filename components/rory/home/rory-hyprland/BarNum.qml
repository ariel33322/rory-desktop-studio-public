import QtQuick
import QtQuick.Layouts
import "BarEngine.js" as E

// Valor numérico de un elemento de Rory Bar Studio (deslizador + campo).
VisualizerSlider {
    id: num
    required property var ctx
    required property var target
    required property string path
    Layout.fillWidth: true
    controller: ctx.inputs
    explanation: ""
    visible: !!target
    enabled: !ctx.barLocked
    value: { const v = target ? E.getPath(target, path) : undefined; return typeof v === "number" ? v : from }
    onValueEdited: v => num.ctx.set(num.target, num.path, decimals > 0 ? v : Math.round(v))
}
