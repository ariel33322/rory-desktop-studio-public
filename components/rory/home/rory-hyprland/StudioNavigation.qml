pragma ComponentBehavior: Bound
import QtQuick
import "StudioStyle.js" as S

// "Cambiar a": jumps between Studio sections through StudioController.open().
StudioCombo {
    id: navigation
    required property var studio
    required property var targetScreen
    required property string destination
    objectName: "studioNavigation"
    visible: studio !== null
    Accessible.name: "Cambiar de sección de Rory Desktop Studio"
    readonly property var entries: studio ? studio.destinations : []
    // Same order as StudioController.destinations; labels match the home cards.
    model: entries.map(entry => S.section(entry.id).label)
    symbols: entries.map(entry => S.section(entry.id).symbol)
    currentIndex: entries.findIndex(entry => entry.id === destination)
    displayText: currentIndex >= 0 ? "Cambiar a… · " + model[currentIndex] : "Cambiar a…"
    onActivated: index => {
        studio.open(entries[index].id, targetScreen)
        currentIndex = Qt.binding(() => entries.findIndex(entry => entry.id === destination))
    }
}
