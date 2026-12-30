import QtQuick
import "BarEngine.js" as E

// Casilla de un elemento de Rory Bar Studio.
StudioToggle {
    id: flag
    required property var ctx
    required property var target
    required property string path
    visible: !!target
    enabled: !ctx.barLocked || path === "locked" || path === "enabled"
    checked: !!target && E.getPath(target, path) === true
    onToggled: ctx.set(flag.target, flag.path, checked, "")
}
