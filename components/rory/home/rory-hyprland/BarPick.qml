import QtQuick
import "BarEngine.js" as E

// Lista de opciones de un elemento de Rory Bar Studio.
StudioChoiceRow {
    id: pick
    required property var ctx
    required property var target
    required property string path
    visible: !!target
    enabled: !ctx.barLocked
    current: target ? String(E.getPath(target, path)) : ""
    onChosen: value => pick.ctx.set(pick.target, pick.path, value, "")
}
