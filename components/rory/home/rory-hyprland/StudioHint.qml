import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S

// Short explanation under a control, in plain words.
Label {
    readonly property var ui: S.of(palette)
    Layout.fillWidth: true
    wrapMode: Text.WordWrap
    color: ui.faint
    font.pixelSize: S.type.caption + 1
    lineHeight: 1.08
}
