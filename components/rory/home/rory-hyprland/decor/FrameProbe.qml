import QtQuick

// Counts the frames that its window presents, while Rory System Monitor asks
// for it (DecorBus.instrument). It tells which surfaces keep redrawing, which
// is how animations and decorations show up in the monitor.
Item {
    id: probe
    required property string surface
    width: 0
    height: 0
    visible: false
    Connections {
        target: DecorBus.instrument ? probe.Window.window : null
        ignoreUnknownSignals: true
        function onFrameSwapped() { DecorBus.frame(probe.surface) }
    }
}
