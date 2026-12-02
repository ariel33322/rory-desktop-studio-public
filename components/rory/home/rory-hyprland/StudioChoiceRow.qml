pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S

// Label on the left, selector on the right. Works with ids instead of indexes.
RowLayout {
    id: row
    required property string title
    required property var ids
    required property var labels
    required property string current
    property real comboWidth: 190
    signal chosen(string value)
    readonly property var ui: S.of(palette)
    Layout.fillWidth: true
    spacing: 10
    Label { Layout.fillWidth: true; Layout.preferredWidth: 1; text: row.title; color: row.ui.label; wrapMode: Text.WordWrap }
    StudioCombo {
        Layout.preferredWidth: row.comboWidth
        Layout.minimumWidth: 120
        model: row.labels
        currentIndex: Math.max(0, row.ids.indexOf(row.current))
        onActivated: index => {
            row.chosen(row.ids[index])
            currentIndex = Qt.binding(() => Math.max(0, row.ids.indexOf(row.current)))
        }
    }
}
